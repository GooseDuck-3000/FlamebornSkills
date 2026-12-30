-- Kick launch height.
-- Docs: docs/flameborn-skills/skills/v-kick.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
-- The DLL (native/src/launch.cpp) swaps the enemies' launch sequence 13c924a6 for our copy (skills/v_kick.lua, sequence
-- "launch") when the enemy was just hit by our kick's program. This module only tells the DLL the three ids while
-- Kick (vanilla node 3830325263) is owned, and all zeros when not: one owned-nodes read per second, a DLL call only on a
-- change. The DLL's log lines ("launch: ...") are on with "Load test skills".
local log = require("lib.log")
local ids = require("lib.ids")
local native = require("native.bridge")

local M = {}

local KICK = 3830325263
local OWNED_EVERY = 4   -- once a second
local VANILLA_LAUNCH = "13c924a6-09cf-47d7-8816-2497fdb5a696"

local function id_of(guid) return (math.tointeger or math.floor)(tonumber(ids.guid_hash(guid))) end
local PROGRAM = id_of(ids.guid_for("v_kick:kick_hit"))       -- impact_patch key "<slug>:<patch name>"
local FROM = id_of(VANILLA_LAUNCH)
local TO = id_of(ids.guid_for("v_kick:launch:sequence"))     -- sequences.copy key "<slug>:<name>" .. ":sequence"

local tick_count, sent_owned, sent_log, refused = 0, nil, nil, nil

local function owns_kick(player)
    local skills = runtime.ecs.read(player, "keen::ecs::UnlockedSkillNodes")
    if not skills or not skills.initialized then return false end
    for i, node in ipairs(skills.knownSkillNodes) do
        if tonumber(tostring(node.value)) == KICK then
            return (tonumber(tostring(skills.unlockLevel[i].value)) or 0) > 0
        end
    end
    return false
end

function M.tick(player, h)
    tick_count = tick_count + 1
    if tick_count % OWNED_EVERY ~= 1 then return end
    local owned = owns_kick(player)
    local dev = owned and h.dev()
    if owned == sent_owned and dev == sent_log then return end
    local ok, why = native.call("launch.configure", owned and PROGRAM or 0, owned and FROM or 0, owned and TO or 0, dev)
    if ok then
        sent_owned, sent_log = owned, dev
        log.info(string.format("kick launch: DLL %s (kick program %08X, launch %08X -> %08X)",
            owned and "configured" or "off", PROGRAM, FROM, TO))
    elseif tostring(why) ~= refused then
        refused = tostring(why)
        log.err("kick launch: DLL refused: " .. refused)
    end
end

return M
