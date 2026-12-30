-- Aerobatics (slug glider_turn): the glider turns 10 % faster per level (3 levels).
-- Docs: docs/flameborn-skills/skills/glider-turn.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
-- The DLL (native/src/glider_turn.cpp) scales the glider's turn rates for the owner as the game reads them. This module only
-- reports the level (as a factor), the player's entity id and the log switch: one node read per second, a DLL call only when
-- something changed.
local log = require("lib.log")
local native = require("native.bridge")
local targets = require("ingame.targets")

local M = {}

local SLUG = "glider_turn"
local PER_LEVEL = 0.10       -- +10 % per level
local OWNED_EVERY = 4        -- once a second

local tick_count, level, player_id, session = 0, 0, nil, nil
local sent_level, sent_id, sent_log, refused

function M.tick(player, h)
    tick_count = tick_count + 1
    if tick_count % OWNED_EVERY ~= 1 then return end
    local s = runtime.world.session_id()
    if s ~= session then session, player_id, sent_id = s, nil, nil end   -- new world: the entity id may change
    local l = h.level(player, SLUG)
    if l ~= level then
        log.info("aerobatics: level " .. l)
        level = l
    end
    local owned = level > 0
    if owned and not player_id then
        local id = targets.actor_info(player)   -- 0 while idle: tried again next second
        if id and id ~= 0 then player_id = math.tointeger(id) end
    end
    local dev = owned and h.dev()
    if level == sent_level and player_id == sent_id and dev == sent_log then return end
    local factor = 1 + PER_LEVEL * level
    local ok, why = native.call("glider_turn.configure", player_id or 0, owned, factor, dev)
    if ok then
        sent_level, sent_id, sent_log = level, player_id, dev
        if dev then log.info("aerobatics: DLL configured (player entity " .. tostring(player_id or 0) .. ", 0 = any; x" .. factor .. ")") end
    elseif tostring(why) ~= refused then
        refused = tostring(why)
        log.err("aerobatics: DLL refused: " .. refused)
    end
end

return M
