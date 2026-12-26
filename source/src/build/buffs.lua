-- PREGAME: our own buffs (records in the one keen::BuffTypeCollectionResource). Route A, experiment 2.
--
-- A buff is a keen::BuffType record (icon, name/description LocaTags, slot, lifetime, `impact` = the program the
-- buff entity runs, `impactValues` = config values bound into that program). The game finds records through the
-- collection's own static hash map (Kiln docs/re/gamedata.md, MIT; getBuffType 0xE8C5C0):
--   bucket = id & (#entries - 1); entries[bucket] = {start, count}; keys[start .. start+count) hold ids;
--   values[k] = the record's 0-based index in `buffs`.
-- We edit in pregame, before any world reads the collection, so we append records and rebuild that map. The map
-- format is self-checked on the vanilla data first (every vanilla id must resolve to its own index); on any
-- mismatch nothing is written.
-- A buff's id is FNV-1a of its GUID (game.guid.hash), the same rule as programs and attributes.
local log = require("lib.log")
local programs = require("build.programs")

local M = {}

local COLLECTION_TYPE = "keen::BuffTypeCollectionResource"
local TREE_TYPE = "keen::SkillTreeResource"
local LOCA_TYPE = "keen::LocaTag"

local pending = {}   -- { key, guid, id, spec }
local retargets = {} -- { key, buff_id, impact }: vanilla buffs whose program we replace with a patched copy

-- Points an existing (vanilla) buff at another program, e.g. our patched copy of its own program. Applied at commit.
function M.retarget(key, buff_id, impact)
    retargets[#retargets + 1] = { key = key, buff_id = buff_id, impact = impact }
end

function M.guid_for(key) return programs.guid_for(key .. ":buff") end

-- Registers a buff for commit(). Returns its GUID (usable right away, e.g. in a program's variables).
function M.add(key, spec)
    local guid = M.guid_for(key)
    pending[#pending + 1] = { key = key, guid = guid, id = tonumber(game.guid.hash(guid)), spec = spec }
    return guid
end

local function num(x) return tonumber(tostring(x)) end

-- Lookup through a map given as plain arrays (entries {start,count}, keys ids, values indexes).
local function lookup(entries, keys, values, id)
    local e = entries[id % #entries + 1]
    if not e then return nil end
    for k = e.start + 1, e.start + e.count do
        if keys[k] == id then return values[k] end
    end
end

local function read_map(m)
    local entries, keys, values = {}, {}, {}
    for i, e in ipairs(m.entries) do entries[i] = { start = num(e.start), count = num(e.count) } end
    for i, k in ipairs(m.keys) do keys[i] = num(k.value) end
    for i, v in ipairs(m.values) do values[i] = num(v) end
    return entries, keys, values
end

local function build_map(ids, nbuckets)
    local buckets = {}
    for b = 1, nbuckets do buckets[b] = {} end
    for index0, id in ipairs(ids) do
        local b = buckets[id % nbuckets + 1]
        b[#b + 1] = { id = id, index = index0 - 1 }
    end
    local entries, keys, values = {}, {}, {}
    for b = 1, nbuckets do
        entries[b] = { start = #keys, count = #buckets[b] }
        for _, x in ipairs(buckets[b]) do keys[#keys + 1] = x.id; values[#values + 1] = x.index end
    end
    return entries, keys, values
end

local function find_config(variants, config_id)
    for _, c in ipairs(variants) do
        if num(c.value.configId.value) == config_id then return c end
    end
end

-- Config sources: a vanilla skill node's config (from_node) or a vanilla buff's first simple config (from_buff).
local function config_source(coll, tree_data, c)
    if c.from_node then
        for _, n in ipairs(tree_data.nodes) do
            if num(n.id.value) == c.from_node then
                return find_config(n.configValues.simple, c.config_id) or find_config(n.configValues.scaled, c.config_id)
            end
        end
    elseif c.from_buff then
        for _, b in ipairs(coll.buffs) do
            if num(b.buffTypeId.value) == c.from_buff then
                -- `same = true`: the source buff's own entry with this config id (keeps its type, e.g.
                -- a Time or Buff config); otherwise its first entry as a typed template (a float).
                if c.same then
                    for _, e in ipairs(b.impactValues.simple) do
                        if num(e.value.configId.value) == c.config_id then return e end
                    end
                    return nil
                end
                return b.impactValues.simple[1]
            end
        end
    end
end

-- Texts: a buff's name/description is an ObjectReference<LocaTag> (a GUID). The UI does not read the LocaTag's
-- `keenglish`; it looks the text up in the language tag collections under id = FNV-1a(GUID) (the LocaTag alone shows no
-- text; Kiln docs: "locaId = FNV-1a(locaTag)"). So we create the LocaTag resource AND add a tag with that id to
-- every language (build/text.lua). commit() logs whether a vanilla buff's name resolves the same way.
local function textmod_plain(s, t, has_configs, label) return require("build.text").plain(s, t, nil, has_configs, label) end

local function loca(s, guid, text, args_from)
    local ok, res = pcall(game.assets.create_resource, { keenglish = text, description = "" }, LOCA_TYPE, guid, 0)
    if not ok or not res then error("LocaTag " .. guid .. ": " .. tostring(res)) end
    if s then
        local textmod = require("build.text")
        local id = tonumber(game.guid.hash(guid))
        if textmod.exists(s, id) then error("loca id " .. id .. " already exists") end
        textmod.add(s, id, type(text) == "table" and text or { En_Us = text }, args_from)
    end
    return guid
end

-- Custom icon (docs/mechanics/icons.md#how-to): a PNG from the mod's assets becomes our own
-- keen::UiTextureResource (uncompressed RGBA, one mip, as the vanilla icons). Built as a plain table; the base icon's
-- resource is only read. Returns the new texture's GUID, or raises (the caller then keeps the base icon).
local function create_icon(key, path, width, height, base_guid)
    if not width or not height then error("icon_width and icon_height are required") end
    local pixels = image.encode_texture(image.decode(io.read(path), "png"), "R8G8B8A8_unorm")
    local content = game.assets.create_content(pixels)
    if num(content.size) ~= width * height * 4 then
        error(string.format("%s is not %dx%d (%s bytes of pixels)", path, width, height, tostring(content.size)))
    end
    local base = game.assets.get_resource(base_guid, "keen::UiTextureResource")
    if not base then error("base icon " .. tostring(base_guid) .. " is not a UiTextureResource") end
    local ref = base.data.data
    local guid = programs.guid_for(key .. ":buff:icon")
    local value = {
        data = {
            hash = game.guid.to_content_hash(content.guid),
            category = { value = num(ref.category.value) },
            bundleId = num(ref.bundleId),
            sortKey = math.tointeger(num(ref.sortKey)) or 0,
        },
        debugName = "BetterSkills_" .. key,
        size = { x = width, y = height },
        type = "Texture2D",
        format = "R8G8B8A8_unorm",
        levelCount = 1,
        isTiled = false,
    }
    game.assets.create_resource(value, "keen::UiTextureResource", guid, 0)
    return guid
end

-- `s`: the open language collections from build/text.lua (flushed by the caller afterwards).
function M.commit(texts)
    if #pending == 0 and #retargets == 0 then return end
    local list = game.assets.get_resources_by_type(COLLECTION_TYPE)
    if #list ~= 1 then error("expected one " .. COLLECTION_TYPE .. ", found " .. #list) end
    local res = list[1]
    local data = res.data

    -- Retargets first (no array changes): an existing record gets another impact program.
    for _, t in ipairs(retargets) do
        local found = false
        for _, b in ipairs(data.buffs) do
            if num(b.buffTypeId.value) == t.buff_id then
                local before = tostring(b.impact)
                b.impact = t.impact
                found = true
                log.info(string.format("buffs: %s: buff %d impact %s -> %s", t.key, t.buff_id, before, t.impact))
                break
            end
        end
        if not found then log.err("buffs: " .. t.key .. ": buff " .. t.buff_id .. " not found; not retargeted") end
    end
    retargets = {}
    if #pending == 0 then res.data = data; return end

    -- 1. Self-check the map format on vanilla data.
    local entries, keys, values = read_map(data.buffMap)
    local nb = #entries
    local ids = {}
    for i, b in ipairs(data.buffs) do
        ids[i] = num(b.buffTypeId.value)
        if lookup(entries, keys, values, ids[i]) ~= i - 1 then
            error(string.format("buff map self-check failed at record %d (id %s); no buffs added", i, tostring(ids[i])))
        end
    end
    local pow2 = nb
    while pow2 > 1 and pow2 % 2 == 0 do pow2 = pow2 / 2 end   -- no bit operators in this Lua
    if nb == 0 or pow2 ~= 1 then error("buff map bucket count " .. nb .. " is not a power of two") end
    local tree_data = game.assets.get_resources_by_type(TREE_TYPE)[1].data
    -- Check the text rule on a vanilla buff (the base of the first pending buff).
    if texts then
        for _, b in ipairs(data.buffs) do
            if num(b.buffTypeId.value) == pending[1].spec.base_id then
                local g = tostring(b.name)
                local okh, h = pcall(game.guid.hash, g)
                log.info(string.format("buffs: text rule check: base buff name %s -> id %s, in tag collection: %s",
                    g, tostring(h), tostring(okh and require("build.text").exists(texts, tonumber(h)))))
                break
            end
        end
    end

    -- 2. Append one record per pending buff (copy of its base record), then fill it in.
    local buffs = {}
    for _, b in ipairs(data.buffs) do buffs[#buffs + 1] = b end
    local first_new = #buffs + 1
    for _, p in ipairs(pending) do
        for _, other in ipairs(ids) do
            if other == p.id then error(p.key .. ": buff id " .. p.id .. " collides with an existing buff") end
        end
        local base
        for _, b in ipairs(data.buffs) do if num(b.buffTypeId.value) == p.spec.base_id then base = b; break end end
        if not base then error(p.key .. ": base buff " .. tostring(p.spec.base_id) .. " not found") end
        buffs[#buffs + 1] = base
    end
    data.buffs = buffs
    -- Config value sources are read AFTER the swap: references into an array taken before it are stale.
    local sources = {}
    for i, p in ipairs(pending) do
        sources[i] = {}
        for j, c in ipairs(p.spec.configs or {}) do
            local src = config_source(data, tree_data, c)
            if not src then error(p.key .. ": config source for " .. c.config_id .. " not found") end
            sources[i][j] = src
        end
    end

    for i, p in ipairs(pending) do
        local r = data.buffs[first_new + i - 1]
        if num(r.buffTypeId.value) ~= p.spec.base_id then error("buff append is not copy-by-value; aborting") end
        local sp = p.spec
        r.buffTypeId.value = p.id
        r.slot = sp.slot or "Buff"
        r.applyType = sp.apply_type or "ResetTime"
        r.defaultLifeTime.value = math.floor(sp.lifetime_ns or 3000000000)
        -- Buff texts have no arguments, so a buff without configs shows them unformatted: "%%" written as "%" there
        -- (build/text.lua plain). Same type back (loca writes a string into the LocaTag).
        local function shown(field, v)
            if not texts or type(v) ~= "string" then return v end
            return textmod_plain(texts, { En_Us = v }, #(sp.configs or {}) > 0, p.key .. " buff " .. field).En_Us
        end
        r.name = loca(texts, programs.guid_for(p.key .. ":buff:name"), shown("name", sp.name))
        r.description = loca(texts, programs.guid_for(p.key .. ":buff:description"), shown("description", sp.description or ""))
        r.hideInUi = sp.hidden == true   -- `hidden = true`: no icon (vanilla has hidden helper buffs too)
        r.hideDurationInUi = sp.hide_duration ~= false
        r.isSaved = sp.saved == true                   -- `saved = true`: kept in the save (e.g. cooldowns)
        r.despawnOnDeath = sp.despawn_on_death ~= false  -- `despawn_on_death = false`: survives death
        r.impact = sp.impact
        r.uiValues = {}
        -- Effects: onCreate / whileApplied / onTimeout hold the buff's visuals (WhileAppliedHelper =
        -- VfxEffectParameterBase "vfx", IDA). Default: none. `effects_from = "base"`
        -- keeps the base buff's; `effects_from = <buff id>` copies another vanilla buff's (catalogue: dumper
        -- buff_effects.jsonl). docs/mechanics/buffs-and-attributes.md#how-to.
        local ef = sp.effects_from
        if ef == nil then
            r.onCreate = {}
            pcall(function() r.whileApplied = {} end)
            pcall(function() r.onTimeout = {} end)
        elseif ef ~= "base" then
            local src
            for _, b in ipairs(data.buffs) do if num(b.buffTypeId.value) == ef then src = b; break end end
            if not src then error(p.key .. ": effects_from buff " .. tostring(ef) .. " not found") end
            r.onCreate = src.onCreate
            pcall(function() r.whileApplied = src.whileApplied end)
            pcall(function() r.onTimeout = src.onTimeout end)
        end
        -- `effects_also = { <buff id>, ... }` (e.g. Frozen Poison: frost AND poison look): those vanilla buffs'
        -- whileApplied effects are appended after the record's own (30 vanilla records carry 2-4 whileApplied entries,
        -- buff_effects.jsonl). Built from a Lua list of element references, as impactValues.simple below.
        -- Cosmetic: a failure is logged and the record keeps its own effects (no error, which would stop every buff).
        if sp.effects_also then
            local ok, why = pcall(function()
                local list = {}
                for i = 1, #r.whileApplied do list[#list + 1] = r.whileApplied[i] end
                for _, id in ipairs(sp.effects_also) do
                    local src
                    for _, b in ipairs(data.buffs) do if num(b.buffTypeId.value) == id then src = b; break end end
                    if not src then error("buff " .. tostring(id) .. " not found") end
                    for i = 1, #src.whileApplied do list[#list + 1] = src.whileApplied[i] end
                end
                r.whileApplied = list
                return #r.whileApplied
            end)
            if ok then
                log.info(string.format("buffs: %s: whileApplied effects + %d buff(s) = %d", p.key, #sp.effects_also, why))
            else
                log.err(p.key .. ": effects_also failed (keeps its own effects): " .. tostring(why))
            end
        end
        -- `effects_params = { [entry] = { [word] = value, ... } }` (e.g. Static Shell's colour):
        -- overwrite parameter words of the record's whileApplied entries (1-based; dumper buff_effects.jsonl `parameters.data`,
        -- 16 words; Shielded's first three look like ARGB colours). The record is an appended copy; the base record's word is read
        -- back after the write, and a change there is reverted and logged as an error (never edit vanilla). Cosmetic: a failure is
        -- logged, the record keeps its effects.
        if sp.effects_params then
            local base
            for _, b in ipairs(data.buffs) do if num(b.buffTypeId.value) == sp.base_id then base = b; break end end
            local ok, why = pcall(function()
                local n = 0
                for e, words in pairs(sp.effects_params) do
                    local d = r.whileApplied[e].parameters.data
                    local bd = base and ef == "base" and base.whileApplied[e] and base.whileApplied[e].parameters.data
                    for w, v in pairs(words) do
                        local before = bd and bd[w]
                        d[w] = v
                        if bd and bd[w] ~= before then
                            bd[w] = before
                            error("whileApplied[" .. e .. "] word " .. w .. " is shared with the vanilla buff (reverted)")
                        end
                        n = n + 1
                    end
                end
                return n
            end)
            if ok then
                log.info(string.format("buffs: %s: %d effect parameter word(s) set", p.key, why))
            else
                log.err(p.key .. ": effects_params failed (keeps its effects): " .. tostring(why))
            end
        end
        if ef ~= nil then
            local function count(f) local ok, n = pcall(function() return #r[f] end); return ok and tostring(n) or "?" end
            log.info(string.format("buffs: %s: effects from %s (onCreate %s, whileApplied %s, onTimeout %s)", p.key,
                tostring(ef), count("onCreate"), count("whileApplied"), count("onTimeout")))
        end
        local simple = {}
        for j in ipairs(sp.configs or {}) do simple[j] = sources[i][j] end
        r.impactValues = { simple = simple, scaled = {} }
        for j, c in ipairs(sp.configs or {}) do
            local v = r.impactValues.simple[j].value
            v.configId.value = c.config_id
            if c.attribute then v.value = c.attribute
            elseif c.time_ns then   -- a TimeImpactConfig: its value is a struct { value = ns }
                local t = v.value
                t.value = c.time_ns
                v.value = t
            elseif c.value ~= nil then v.value = c.value end
        end
        -- `color`: the HUD tint, low 24 bits RGB. The status icon row skips a buff whose color is 0
        -- (sub_140BA64B0); white shows the icon's own colors.
        -- `color_from`: copy the color of another buff record, by buff id.
        local color = sp.color
        if sp.color_from then
            for _, b in ipairs(data.buffs) do
                if num(b.buffTypeId.value) == sp.color_from then color = num(b.color); break end
            end
            if color == nil then log.err(string.format("buffs: %s: color_from %d not found", p.key, sp.color_from)) end
        end
        if color ~= nil then
            log.info(string.format("buffs: %s: color %s -> %s (hex %08X)", p.key, tostring(r.color), tostring(color),
                math.tointeger(color) or 0))
            r.color = color
        end
        if sp.icon_file then   -- a failed icon must not cost the buff: it keeps its base record's icon
            local oki, icon = pcall(create_icon, p.key, sp.icon_file, sp.icon_width, sp.icon_height, tostring(r.icon.image))
            if oki then
                r.icon.image = icon
                log.info(string.format("buffs: %s: custom icon %s = %s", p.key, sp.icon_file, icon))
            else
                log.err(string.format("buffs: %s: custom icon %s not loaded (%s); keeps the base icon", p.key,
                    sp.icon_file, tostring(icon)))
            end
        end
        ids[#ids + 1] = p.id
    end

    -- 3. Rebuild the map with the same bucket count and verify every id again.
    local e2, k2, v2 = build_map(ids, nb)
    for i, id in ipairs(ids) do
        if lookup(e2, k2, v2, id) ~= i - 1 then error("rebuilt buff map fails for id " .. id .. "; not written") end
    end
    local entries_out, keys_out = {}, {}
    for i, e in ipairs(e2) do entries_out[i] = { start = e.start, count = e.count } end
    for i, k in ipairs(k2) do keys_out[i] = { value = k } end
    local m = data.buffMap
    m.entries = entries_out
    m.keys = keys_out
    m.values = v2
    data.buffMap = m
    res.data = data

    for _, p in ipairs(pending) do
        log.info(string.format("buffs: %s = %s (id %d), base %d, program %s, %d config(s)", p.key, p.guid, p.id,
            p.spec.base_id, tostring(p.spec.impact), #(p.spec.configs or {})))
    end
    log.info(string.format("buffs: collection now has %d buffs (%d added), %d map buckets", #ids, #pending, nb))
    pending = {}
end

-- node icons use the same texture route (Boar Companion; docs/mechanics/icons.md "Loading")
M.create_icon = create_icon

return M
