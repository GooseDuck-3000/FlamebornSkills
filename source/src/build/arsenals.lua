-- PREGAME: copies of enemy arsenals (the attacks an Enemy01 AI chooses from) under our own GUID (e.g.
-- Rat King: a rat that only charges). Arsenals are not resources of their own: they are entries of the one
-- keen::enemy::EnemyArsenalRegistryResource (`arsenals`, entries { guid, attacks, behaviors }), referenced from a
-- template's keen::ecs::EnemyArsenalReference.arsenal (a GUID). Research: docs/mechanics/templates-and-summons.md#how-to.
--
-- Registry entries read from the resource are LIVE (changing the read entry changes the vanilla one). So: 1. append the unchanged source entry and assign the list (the assignment writes new storage),
-- 2. change the appended duplicate (fresh read), 3. re-read and compare the source ("source arsenal unchanged");
-- if it changed anyway, restore it and give up on the copy (error).
--
-- spec = { source = "<arsenal guid>",
--          keep = { "<attack guid>", ... },            -- the attacks the copy has (others dropped), order kept
--          set = { { attack = "<attack guid>", path = "selectionConstrain[1].value.min", value = 0 }, ... },
--          keep_behaviors = { "<behavior guid>", ... } }   -- optional; the arsenal behaviours the copy keeps
--                                                          -- (flee, pack logic, ...); {} = none; absent = all
-- Kept attacks get new GUIDs (guid_for("<key>:attack:<n>")), so no attack GUID exists twice.
-- Returns the copy's GUID.
local log = require("lib.log")
local ids = require("lib.ids")

local M = {}

local REGISTRY_TYPE = "keen::enemy::EnemyArsenalRegistryResource"

function M.guid_for(key) return ids.guid_for(key .. ":arsenal") end

local function split_path(path)
    local out = {}
    for part in path:gmatch("[^%.]+") do
        local name, rest = part:match("^([^%[]*)(.*)$")
        if name ~= "" then out[#out + 1] = name end
        for idx in rest:gmatch("%[(%d+)%]") do out[#out + 1] = tonumber(idx) end
    end
    return out
end

-- Sets a nested value below `root` (a copy), writing every level back up (nested reads are copies).
local function set_path(root, path, value)
    local keys = split_path(path)
    local chain = { root }
    for i = 1, #keys - 1 do
        local nxt = chain[i][keys[i]]
        if nxt == nil then error("path " .. path .. ": no '" .. tostring(keys[i]) .. "'") end
        chain[i + 1] = nxt
    end
    local old = chain[#keys][keys[#keys]]
    chain[#keys][keys[#keys]] = value
    for i = #keys - 1, 1, -1 do chain[i][keys[i]] = chain[i + 1] end
    return old
end

local function get_path(root, path)
    local v = root
    for _, k in ipairs(split_path(path)) do
        if type(v) ~= "table" and type(v) ~= "userdata" then return nil end
        v = v[k]
    end
    return v
end

local function registry()
    local list = game.assets.get_resources_by_type(REGISTRY_TYPE)
    if #list ~= 1 then error("expected one " .. REGISTRY_TYPE .. ", found " .. #list) end
    return list[1]
end

-- A comparable fingerprint of an arsenal entry: its GUID, attack GUIDs and every `set` path's value.
local function fingerprint(entry, spec)
    local parts = { tostring(entry.guid) }
    if spec.keep_behaviors then   -- the behaviours too (their GUIDs, in order)
        local okb = pcall(function()
            for _, b in ipairs(entry.behaviors) do parts[#parts + 1] = "b:" .. tostring(b.guid) end
        end)
        if not okb then parts[#parts + 1] = "b:?" end
    end
    for i, a in ipairs(entry.attacks) do
        parts[#parts + 1] = tostring(a.guid)
        for _, st in ipairs(spec.set or {}) do
            if tostring(a.guid) == st.attack then parts[#parts + 1] = st.path .. "=" .. tostring(get_path(a, st.path)) end
        end
        parts[#parts + 1] = "#" .. i
    end
    return table.concat(parts, ",")
end

-- Index of the entries with the source GUID and with ours (fresh read).
local function locate(data, src, mine)
    local si, mi
    for i, a in ipairs(data.arsenals) do
        local g = tostring(a.guid)
        if g == src and not si then si = i end
        if g == mine then mi = i end
    end
    return si, mi
end

function M.copy(key, spec)
    local guid = M.guid_for(key)
    local res = registry()
    local data = res.data
    local src_i, mine_i = locate(data, spec.source, guid)
    if not src_i then error("arsenal " .. spec.source .. " not in the registry (game update?)") end
    local before = fingerprint(data.arsenals[src_i], spec)
    -- Plain record of the source, for a restore if the duplicate turns out to share its data.
    local orig = { attacks = {}, set = {}, behaviors = {} }
    for i, a in ipairs(data.arsenals[src_i].attacks) do orig.attacks[i] = a end
    if spec.keep_behaviors then
        for i, b in ipairs(data.arsenals[src_i].behaviors) do orig.behaviors[i] = b end
    end

    -- 1. Duplicate the UNCHANGED source entry: the list assignment writes new storage for every entry.
    --    (Changing the entry first fails: entries read from the registry are LIVE, not copies, so the
    --    vanilla rat arsenal itself became ours: "SOURCE ARSENAL CHANGED ... now missing".)
    local list = {}
    for i, a in ipairs(data.arsenals) do list[i] = a end
    local at = mine_i or (#list + 1)
    list[at] = data.arsenals[src_i]
    data.arsenals = list
    res.data = data

    -- 2. Change the duplicate (fresh read; written back the same way).
    res = registry()
    data = res.data
    local arr = data.arsenals
    local entry = arr[at]
    local attacks, kept = {}, {}
    for _, a in ipairs(entry.attacks) do kept[tostring(a.guid)] = a end
    for n, ag in ipairs(spec.keep) do
        local a = kept[ag]
        if not a then error("arsenal " .. spec.source .. " has no attack " .. ag) end
        for _, st in ipairs(spec.set or {}) do
            if st.attack == ag then
                local old = set_path(a, st.path, st.value)
                orig.set[#orig.set + 1] = { attack = a, path = st.path, old = old }
                log.info(string.format("arsenals: %s: attack %s %s = %s (was %s)", key, ag, st.path,
                    tostring(st.value), tostring(old)))
            end
        end
        a.guid = ids.guid_for(key .. ":attack:" .. n)
        attacks[#attacks + 1] = a
    end
    entry.attacks = attacks
    -- keep only the listed behaviours (Boar Companion: no flee, no pack logic)
    if spec.keep_behaviors then
        local want, behaviors = {}, {}
        for _, g in ipairs(spec.keep_behaviors) do want[g] = true end
        local n_before = 0
        for _, b in ipairs(entry.behaviors) do
            n_before = n_before + 1
            if want[tostring(b.guid)] then behaviors[#behaviors + 1] = b end
        end
        entry.behaviors = behaviors
        log.info(string.format("arsenals: %s: behaviours %d of %d kept", key, #behaviors, n_before))
    end
    entry.guid = guid
    -- Write back as a new Lua list, like step 1: assigning one element of the native array (`arr[at] = entry`)
    -- is refused ("expected BlobArray<EnemyArsenalResource>, got userdata" at startup).
    local list2 = {}
    for i, a in ipairs(arr) do list2[i] = a end
    list2[at] = entry
    data.arsenals = list2
    res.data = data

    -- 3. Verify from fresh reads: the source as before, ours present.
    res = registry()
    data = res.data
    local s2, m2 = locate(data, spec.source, guid)
    local src_ok = s2 and fingerprint(data.arsenals[s2], spec) == before
    if not src_ok then
        -- The duplicate shares the source's data: put the source back (its GUID, attacks and changed fields),
        -- give up on the copy. Our rat then points at a missing arsenal (does not attack): logged as an error.
        log.err("arsenals: " .. key .. ": SOURCE ARSENAL CHANGED (" .. before .. " -> "
            .. (s2 and fingerprint(data.arsenals[s2], spec) or "missing") .. "); restoring it, no copy")
        local okr, errr = pcall(function()
            local d = registry().data
            local a2 = d.arsenals
            local e = a2[src_i]
            for _, u in ipairs(orig.set) do set_path(u.attack, u.path, u.old) end
            local back = {}   -- our attack GUID -> the vanilla one
            for n, kk in ipairs(spec.keep) do back[ids.guid_for(key .. ":attack:" .. n)] = kk end
            for _, a in ipairs(orig.attacks) do
                local v = back[tostring(a.guid)]
                if v then a.guid = v end
            end
            e.attacks = orig.attacks
            if spec.keep_behaviors then e.behaviors = orig.behaviors end
            e.guid = spec.source
            a2[src_i] = e
            d.arsenals = a2
            registry().data = d
        end)
        local d = registry().data
        local s3 = locate(d, spec.source, "-")
        log.err("arsenals: " .. key .. ": restore " .. (okr and "done" or ("failed: " .. tostring(errr))) .. "; source now "
            .. (s3 and fingerprint(d.arsenals[s3], spec) or "missing"))
        error("arsenal copy shares data with the source")
    end
    log.info("arsenals: " .. key .. ": source arsenal unchanged (" .. before .. ")")
    if not m2 then error("copy " .. guid .. " not found after writing the registry") end
    log.info(string.format("arsenals: %s = copy of %s as %s (%d attack(s); registry %d arsenals, %s)", key,
        spec.source, guid, #data.arsenals[m2].attacks, #data.arsenals, mine_i and "replaced" or "added"))
    return guid
end

return M
