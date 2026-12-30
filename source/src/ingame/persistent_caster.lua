-- Concentration (slug persistent_caster): a staff cast that is cancelled before the
-- shot keeps its progress for 5 s. docs/flameborn-skills/skills/persistent-caster.md; the game's state machine:
-- docs/mechanics/attack-speed-and-animation.md (Ranged charge and fire).
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
-- The DLL (native/src/persistent_caster.cpp) does the work at the state change itself, every frame (a Lua
-- write of stateStartTime from here would be up to 250 ms late). This module only reports ownership and
-- the player's entity id: one UnlockedSkillNodes read per second, a DLL call only when something changed.
local log = require("lib.log")
local native = require("native.bridge")
local targets = require("ingame.targets")

local M = {}

local SLUG = "persistent_caster"
local OWNED_EVERY = 4        -- once a second

local tick_count, owned, player_id, session = 0, false, nil, nil
local sent_owned, sent_id, sent_log, refused

function M.tick(player, h)
    tick_count = tick_count + 1
    if tick_count % OWNED_EVERY ~= 1 then return end
    local s = runtime.world.session_id()
    if s ~= session then session, player_id, sent_id = s, nil, nil end   -- new world: the entity id may change
    local o = h.owned(player, SLUG) and true or false
    if o ~= owned then
        log.info("concentration: " .. (o and "owned" or "not owned"))
        owned = o
    end
    -- The player's entity id (the DLL acts only for this player; 0 = any player): read while unknown and owned.
    if owned and not player_id then
        local id = targets.actor_info(player)   -- 0 while idle: tried again next second
        if id and id ~= 0 then player_id = math.tointeger(id) end
    end
    local dev = owned and h.dev()
    if owned == sent_owned and player_id == sent_id and dev == sent_log then return end
    local ok, why = native.call("persistent_caster.configure", player_id or 0, owned, dev)
    if ok then
        sent_owned, sent_id, sent_log = owned, player_id, dev
        if dev then log.info("concentration: DLL configured (player entity " .. tostring(player_id or 0) .. ", 0 = any)") end
    elseif tostring(why) ~= refused then
        refused = tostring(why)
        log.err("concentration: DLL refused: " .. refused)
    end
end

return M
