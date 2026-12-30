-- Long Throw (slug long_throw): Explosive Powder Balls of all tiers (T1, T3, T4) fly +15 % faster per level (3 levels ->
-- +45 % at level 3).
-- Docs: docs/flameborn-skills/skills/long-throw.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
-- The DLL (native/src/far_shot.cpp) scales the launch velocity of each powder ball as it is spawned. This module only
-- reports the level (as a factor), the player's entity id, and the log switch: one node read per second, a DLL call only
-- when something changed.
local log = require("lib.log")
local native = require("native.bridge")
local targets = require("ingame.targets")

local M = {}

local SLUG = "long_throw"
local PER_LEVEL = 0.15       -- +15 % launch velocity per level
local MAX_LEVEL = 3
local OWNED_EVERY = 4        -- once a second

local tick_count, level, player_id, session = 0, 0, nil, nil
local sent_level, sent_id, sent_log, refused

function M.tick(player, h)
    tick_count = tick_count + 1
    if tick_count % OWNED_EVERY ~= 1 then return end
    local s = runtime.world.session_id()
    if s ~= session then session, player_id, sent_id = s, nil, nil end
    local l = h.level(player, SLUG)
    if l > MAX_LEVEL then l = MAX_LEVEL end
    if l ~= level then
        log.info("long throw: level " .. l)
        level = l
    end
    local owned = level > 0
    if owned and not player_id then
        local id = targets.actor_info(player)
        if id and id ~= 0 then player_id = math.tointeger(id) end
    end
    local dev = owned and h.dev()
    if level == sent_level and player_id == sent_id and dev == sent_log then return end
    local factor = 1.0 + PER_LEVEL * level
    local ok, why = native.call("far_shot.configure_powder", player_id or 0, owned, factor, dev)
    if ok then
        sent_level, sent_id, sent_log = level, player_id, dev
        if dev then
            log.info(string.format("long throw: DLL configured (player entity %s, 0 = any; level %d, velocity x%.2f)",
                tostring(player_id or 0), level, factor))
        end
    elseif tostring(why) ~= refused then
        refused = tostring(why)
        log.err("long throw: DLL refused: " .. refused)
    end
end

return M
