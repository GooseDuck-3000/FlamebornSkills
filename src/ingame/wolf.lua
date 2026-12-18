-- Wolf Companion (runtime part): the shared Skill key (ingame/hotkey.lua) with a bow in
-- hand. Lua decides and asks the DLL (skills.apply_buff) for a short hidden trigger buff on the player; the node's
-- program does the rest (skills/wolf_companion.lua):
--   * no wolf ("alive" buff absent on the player), out of combat and no summon cooldown (5 min) -> "summon"
--     (anywhere, not only inside a base area);
--   * wolf alive and out of combat (neither InCombat nor HasAggro) -> "recall".
-- Tracking (development log, setting "Load test skills"): the wolf is the actor carrying the "wolf" buff (its own
-- program puts it on itself); "alive" appearing/disappearing on the player is logged; its
-- position is logged on summon/recall and its distance to the player before and about 1 s after a recall (the
-- SetTransform experiment); its Health component is read once per wolf to see whether HP is readable from Lua.
local log = require("lib.log")
local ids = require("lib.ids")
local pets = require("lib.pets")
local native = require("native.bridge")

local assist = require("ingame.wolf_assist")
local targets = require("ingame.targets")

local M = {}

local SLUG = pets.SLUG          -- the shared pet buffs keep this slug (lib/pets.lua)
-- the companion slugs live in lib/pets.lua (pets.SLUGS)
local function pet_owned(player, h)
    for _, s in ipairs(pets.SLUGS) do if h.owned(player, s) then return true end end
    return false
end
local function guid(name) return ids.guid_for(SLUG .. ":" .. name .. ":buff") end
local SUMMON, RECALL = guid("summon"), guid("recall")
local EMOTE_BECKON = 3591134147   -- "%k beckons someone" (keen::EmoteResource ba29e2d5…, devscan)
local id_cache = {}
local function buff_id(name)
    if not id_cache[name] then id_cache[name] = tonumber(ids.guid_hash(guid(name))) end
    return id_cache[name]
end

-- After a request, ignore presses for about a second (a held key repeats every update; the trigger buff takes a
-- few hundred ms to show up).
local GUARD_UPDATES = 4
local guard = 0
local after, after_label  -- updates left until the delayed position log, and its label
local scan_tick = 0
local health_logged = {} -- wolf handle -> true (Health component read once per wolf)
local was_alive          -- development: last seen state of the "alive" buff
-- (wolf_assist.lua) the wolf's handle (a plain number) while it is alive, and the updates until the next scan for it
local assist_wolf
local assist_scan = 0
local ASSIST_SCAN_EVERY = 8
-- (pet_turn.cpp) real game entity id of the active pet, sent to the DLL only on change (0 = none)
local pet_turn_id
-- Every DLL feature that needs the active pet's entity id, sent each only when its arguments change.
-- pet_turn.cpp (body faces the velocity), pet_bar.cpp (health bar while hurt), hits.cpp (hits on
-- the pet keep the pet as root, so on-hit effects such as poison land on the pet, not the player; issue 16).
local PET_SINKS = {
    { fn = "pet_turn.configure", label = "pet turn", with_dev = true },
    { fn = "pet_bar.configure", label = "pet bar" },
    { fn = "hits.set_pet", label = "pet hits" },
    -- (pet_root.cpp) collision events (projectiles, explosions) see the pet as its own root: a Poison Spitter's
    -- projectile poisons otherRootEntity, otherwise the player
    { fn = "pet_root.configure", label = "pet root" },
}
local function resolve_pet_id(wolf)
    local id = targets.actor_info(wolf)
    if id and id ~= 0 then return math.tointeger(id) end
    local list = native.call("skills.actor_ids")
    if type(list) == "string" then
        for v in list:gmatch("%d+") do
            local nid = math.tointeger(tonumber(v))
            if nid and runtime.ecs.resolve(nid) == wolf then return nid end
        end
    end
    return nil
end
local function sync_pet_turn(id, dev)
    id = id or 0
    for _, s in ipairs(PET_SINKS) do
        local log_arg = s.with_dev and dev or nil
        if id ~= s.sent_id or log_arg ~= s.sent_log then
            local ok, why
            if s.with_dev then ok, why = native.call(s.fn, id, dev) else ok, why = native.call(s.fn, id) end
            if ok then
                s.sent_id, s.sent_log = id, log_arg
                if dev then log.info(s.label .. ": DLL configured (pet entity " .. tostring(id) .. ")") end
            else
                -- refused (feature not installed, e.g. its code check failed): logged once per reason, retried on change
                s.sent_id, s.sent_log = id, log_arg
                if tostring(why) ~= s.refused then
                    s.refused = tostring(why)
                    log.err(s.label .. ": DLL refused: " .. s.refused)
                end
            end
        end
    end
end
-- Follow a fast travel (without it the wolf stays behind, still alive, so no new summon): a jump of the player's position by more than TELEPORT_M within one update (~250 ms; gliding and falling
-- stay far below) is a teleport (fast travel, respawn). FOLLOW_DELAY updates later (the destination has loaded) the
-- wolf is recalled automatically, if it is alive. The recall itself is the wolf's own (VERIFIED, also from
-- 260 m away).
local TELEPORT_M = 60
local FOLLOW_DELAY = 8
local last_x, last_y, last_z
local follow_in          -- updates until the automatic recall
local follow_tries = 0

local function state(player)
    local out = {}
    local na = runtime.ecs.read(player, "keen::ecs::NetworkActor")
    if na then pcall(function() for _, name in pairs(na.currentState) do out[tostring(name)] = true end end) end
    return out
end

local function fpos(e)
    local ct = runtime.ecs.read(e, "keen::ecs::CurrentTransform")
    if not ct then return nil end
    local p = ct.transform.position
    local function f(v) return (tonumber(tostring(v)) or 0) / 4294967296 end   -- 32.32 fixed point
    return f(p.x), f(p.y), f(p.z)
end

-- The wolf: the actor carrying our "wolf" buff (h.has_buff reads any entity's BuffContainer). Nil when not found
-- or the scan is not ready.
local function find_wolf(h)
    local ents = runtime.ecs.query("keen::ecs::NetworkActor")
    if not ents then return nil end
    for _, e in ipairs(ents) do
        if h.has_buff(e, buff_id("wolf")) then return e end
    end
    return nil
end

local function dist(a, b)
    local ax, ay, az = fpos(a)
    local bx, by, bz = fpos(b)
    if not ax or not bx then return nil end
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2)
end

-- Development: what the Health component looks like on the wolf (once per wolf).
local function log_health(wolf)
    if health_logged[wolf] then return end
    health_logged[wolf] = true
    local ok, hc = pcall(runtime.ecs.read, wolf, "keen::ecs::Health")
    if not ok or not hc then
        log.info("wolf: Health component unreadable (" .. tostring(hc) .. ")")
        return
    end
    local parts = {}
    pcall(function()
        for k, v in pairs(hc) do parts[#parts + 1] = tostring(k) .. "=" .. tostring(v) end
    end)
    table.sort(parts)
    log.info("wolf: Health component: " .. (#parts > 0 and table.concat(parts, " ") or tostring(hc)))
end

-- Development (stat scaling research): the wolf's stat block, once per wolf. Every attribute of the runtime
-- catalog the wolf has (runtime.ecs.read_attribute works on any entity), next to the player's value; then the
-- components that likely drive enemy scaling. Lines "wolf: stat ...".
local STAT_COMPONENTS = { "keen::ecs::Level", "keen::ecs::NetworkLevel", "keen::ecs::EnemyScaling",
    "keen::ecs::DamageMod", "keen::ecs::Stamina", "keen::ecs::OverrideLevel", "keen::ecs::CopyParentLevel",
    -- (research: the wolf as its own entity) how it is tied to the player
    "keen::ecs::OwnerRelationship", "keen::ecs::ImpactHierarchy", "keen::ecs::DespawnLink" }
local stats_logged = {}

local function ser(x, depth)
    depth = depth or 4
    local t = type(x)
    if t ~= "table" and t ~= "userdata" then return tostring(x) end
    if depth <= 0 then return tostring(x) end
    local parts = {}
    local ok = pcall(function() for k, v in pairs(x) do parts[#parts + 1] = tostring(k) .. "=" .. ser(v, depth - 1) end end)
    if not ok or #parts == 0 then pcall(function() for i, v in ipairs(x) do parts[#parts + 1] = ser(v, depth - 1) end end) end
    if #parts == 0 then return tostring(x) end
    table.sort(parts)
    return "{" .. table.concat(parts, " ") .. "}"
end

local function log_stats(player, wolf)
    if stats_logged[wolf] then return end
    stats_logged[wolf] = true
    local okc, cat, why = pcall(runtime.ecs.get_attributes)
    if not okc or not cat then
        log.info("wolf: stat: attribute catalog unavailable (" .. tostring(okc and why or cat) .. ")")
        stats_logged[wolf] = nil   -- try again with the next report
        return
    end
    local lines, n = {}, 0
    for _, a in ipairs(cat.entries or {}) do
        local okw, wv = pcall(runtime.ecs.read_attribute, wolf, a.hash)
        if okw and wv ~= nil then
            n = n + 1
            local okp, pv = pcall(runtime.ecs.read_attribute, player, a.hash)
            lines[#lines + 1] = string.format("%s=%s (player %s)", tostring(a.name), tostring(wv),
                okp and pv ~= nil and tostring(pv) or "-")
        end
    end
    table.sort(lines)
    log.info("wolf: stat: " .. n .. " attribute(s) on the wolf")
    for i = 1, #lines, 6 do   -- six per line
        log.info("wolf: stat: " .. table.concat(lines, ", ", i, math.min(i + 5, #lines)))
    end
    for _, comp in ipairs(STAT_COMPONENTS) do
        local okr, v = pcall(runtime.ecs.read, wolf, comp)
        log.info("wolf: stat: " .. comp .. " = " .. ((okr and v) and ser(v) or ("unreadable: " .. tostring(v))))
    end
    for _, comp in ipairs({ "keen::ecs::OwnerRelationship", "keen::ecs::ImpactHierarchy" }) do   -- compare
        local okr, v = pcall(runtime.ecs.read, player, comp)
        log.info("wolf: stat: player " .. comp .. " = " .. ((okr and v) and ser(v) or ("unreadable: " .. tostring(v))))
    end
    collectgarbage("collect")
end

-- Development (Wolf Vigor): the wolf's stats the node changes, logged whenever they change ("wolf: vigor").
local VIGOR_ATTRS = {   -- name, attribute id (docs/data/attributes.md)
    { "Health", 2394442133 }, { "Health_Max", 3699595454 }, { "Health_Max_Adder", 2345044215 },
    { "Physical", 4057253307 }, { "Cut", 274509437 }, { "Pierce", 790831786 }, { "Blunt", 3067741381 },
    { "Fire", 2578282314 }, { "Ice", 3807197964 }, { "Lightning", 3407227388 }, { "Poison", 911533118 },
    { "Fog", 876032173 }, { "Magical", 3203235113 },
}
local vigor_last
local function log_vigor(wolf)
    local parts = {}
    for _, a in ipairs(VIGOR_ATTRS) do
        local ok, v = pcall(runtime.ecs.read_attribute, wolf, a[2])
        local s = ok and v ~= nil and tostring(v) or "-"
        if type(v) == "number" and v ~= math.floor(v) then s = string.format("%.3f", v) end
        parts[#parts + 1] = a[1] .. "=" .. s
    end
    local line = table.concat(parts, " ")
    if line ~= vigor_last then
        vigor_last = line
        log.info("wolf: vigor: " .. line)
    end
end

local function report(player, h, what)
    local wolf = find_wolf(h)
    if not wolf then
        log.info("wolf: " .. what .. ": wolf not found in the actor scan")
        return
    end
    local x, y, z = fpos(wolf)
    local d = dist(player, wolf)
    log.info(string.format("wolf: %s: wolf %s at (%.1f, %.1f, %.1f), %.1f m from the player", what, tostring(wolf),
        x or 0, y or 0, z or 0, d or -1))
    log_health(wolf)
    log_stats(player, wolf)
end

function M.tick(player, h)
    if guard > 0 then guard = guard - 1 end
    if not (player and h and pet_owned(player, h)) then return end
    -- keep ShroudForge's incremental actor scan current (it only shows new entities after a refresh)
    scan_tick = scan_tick + 1
    if scan_tick >= 4 then
        scan_tick = 0
        pcall(runtime.ecs.query, "keen::ecs::NetworkActor")
    end
    local alive = h.has_buff(player, buff_id("alive"))
    -- attack what the player attacks (isolated: an error there must not cost the rest)
    if alive then
        local oka, erra = pcall(function()
            if assist_wolf and not h.has_buff(assist_wolf, buff_id("wolf")) then assist_wolf = nil; pet_turn_id = nil; assist.reset() end
            if not assist_wolf then
                assist_scan = assist_scan - 1
                if assist_scan <= 0 then assist_scan = ASSIST_SCAN_EVERY; assist_wolf = find_wolf(h) end
            end
            if assist_wolf then
                if not pet_turn_id then pet_turn_id = resolve_pet_id(assist_wolf) end
                assist.tick(assist_wolf, h, buff_id("mark"))
            end
        end)
        if not oka and tostring(erra) ~= M.assist_err then
            M.assist_err = tostring(erra)
            log.err("wolf assist: " .. M.assist_err)
        end
        sync_pet_turn(pet_turn_id or 0, h.dev())
    else
        if assist_wolf then
            assist_wolf = nil
            assist.reset()
        end
        pet_turn_id = nil
        sync_pet_turn(0, false)
    end
    if h.dev() then
        if alive ~= was_alive then
            if was_alive ~= nil or alive then log.info("wolf: \"alive\" on the player: " .. tostring(alive)) end
            was_alive = alive
        end
        -- the stat dump once per wolf, as soon as the actor scan shows it (1.5 s after a summon it never did yet)
        if alive and scan_tick == 0 then
            local wolf = find_wolf(h)
            if wolf and not stats_logged[wolf] then report(player, h, "found") end
            if wolf then pcall(log_vigor, wolf) end   -- Wolf Vigor values, on change (~1/s)
        end
    end
    -- fast travel: the wolf follows
    local x, y, z = fpos(player)
    if x and last_x and ((x - last_x) ^ 2 + (y - last_y) ^ 2 + (z - last_z) ^ 2) > TELEPORT_M ^ 2 then
        follow_in, follow_tries = FOLLOW_DELAY, 0
        if h.dev() then log.info(string.format("wolf: teleport detected (%.0f m)",
            math.sqrt((x - last_x) ^ 2 + (y - last_y) ^ 2 + (z - last_z) ^ 2))) end
    end
    if x then last_x, last_y, last_z = x, y, z end
    if follow_in then
        follow_in = follow_in - 1
        if follow_in <= 0 then
            follow_in = nil
            if h.has_buff(player, buff_id("alive")) then
                local link = h.player_link(player)
                local ok, why = link and native.call("skills.apply_buff", link, RECALL)
                if ok then
                    guard = GUARD_UPDATES
                    log.info("wolf: follows the teleport (recall requested)")
                    if h.dev() then after, after_label = 5, "after teleport follow" end
                else
                    follow_tries = follow_tries + 1   -- DLL busy (a request pending) or no link yet: retry shortly
                    if follow_tries < 10 then follow_in = 2 end
                    if h.dev() then log.info("wolf: teleport follow delayed (" .. tostring(why) .. ")") end
                end
            end
        end
    end
    if after then
        after = after - 1
        if after <= 0 then
            after = nil
            if h.dev() then report(player, h, after_label) end
        end
    end
end

function M.press(player, h, held)
    if guard > 0 then return end
    if not pet_owned(player, h) then
        if h.dev() then log.info("wolf: key pressed with a bow, but no pet node is owned") end
        return
    end
    local link = h.player_link(player)
    if not link then log.err("wolf: InventorySetup of the player unreadable"); return end
    local st = state(player)
    local alive = h.has_buff(player, buff_id("alive"))
    local request, what
    if alive then
        if st.InCombat or st.HasAggro then
            log.info("wolf: recall refused: in combat")
            return
        end
        request, what = RECALL, "recall"
        if h.dev() then report(player, h, "before recall"); after, after_label = 5, "after recall" end
    else
        -- anywhere out of combat, not while recovering
        if st.InCombat or st.HasAggro then
            log.info("wolf: summon refused: in combat")
            return
        end
        if h.has_buff(player, buff_id("cooldown")) then   -- applied by the node program on every summon
            log.info("wolf: summon refused: on cooldown")
            return
        end
        request, what = SUMMON, "summon"
        if h.dev() then after, after_label = 6, "after summon" end   -- where the new wolf is, ~1.5 s later
    end
    local ok, why = native.call("skills.apply_buff", link, request)
    if not ok then log.info("wolf: " .. what .. " refused by the DLL (" .. tostring(why) .. ")"); return end
    guard = GUARD_UPDATES
    log.info("wolf: " .. what .. " requested (holding " .. tostring(held) .. ")")
    -- "Come here": the player beckons (manual summon/recall only)
    local oke, ewhy = native.call("skills.emote", EMOTE_BECKON)
    if not oke then log.info("wolf: beckon emote not played (" .. tostring(ewhy) .. ")") end
end

-- "Come here". The howl is a sound effect the programs spawn (skills/wolf_companion.lua howl_fx).
-- The beckon emote: the DLL hands the emote
-- to the client command dispatcher as the emote wheel's event does (skills.emote, native/src: kRvaEmoteCase). Written from Lua (PlayerInput.fromClient.triggerEmoteAction, runtime.ecs.write_fields) it
-- is accepted once and back to 0 one update later: the game rebuilds the client input.

return M
