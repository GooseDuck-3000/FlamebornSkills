-- Far Shot: arrows from a bow leave it 15 % faster per level (speed only, gravity untouched).
-- Docs: docs/flameborn-skills/skills/far-shot.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
-- The DLL (native/src/far_shot.cpp) scales the launch velocity of each shot as it is spawned. This module only reports
-- the level (as a factor) and the player's entity id: one node read per second, a DLL call only when something changed.
local log = require("lib.log")
local native = require("native.bridge")
local targets = require("ingame.targets")

local M = {}

local SLUG = "far_shot"
local PER_LEVEL = 0.15       -- +15 % launch speed per level (the tooltip in skills/far_shot.lua says it too)
local MAX_LEVEL = 3
local OWNED_EVERY = 4        -- once a second

local tick_count, level, player_id, session = 0, 0, nil, nil
local sent_level, sent_id, sent_log, refused

function M.tick(player, h)
    tick_count = tick_count + 1
    if tick_count % OWNED_EVERY ~= 1 then return end
    local s = runtime.world.session_id()
    if s ~= session then session, player_id, sent_id = s, nil, nil end   -- new world: the entity id may change
    local l = h.level(player, SLUG)
    if l > MAX_LEVEL then l = MAX_LEVEL end
    if l ~= level then
        log.info("far shot: level " .. l)
        level = l
    end
    local owned = level > 0
    if owned and not player_id then
        local id = targets.actor_info(player)   -- 0 while idle: tried again next second
        if id and id ~= 0 then player_id = math.tointeger(id) end
    end
    local dev = owned and h.dev()
    if level == sent_level and player_id == sent_id and dev == sent_log then return end
    local factor = 1.0 + PER_LEVEL * level
    local ok, why = native.call("far_shot.configure", player_id or 0, owned, factor, dev)
    if ok then
        sent_level, sent_id, sent_log = level, player_id, dev
        if dev then
            log.info(string.format("far shot: DLL configured (player entity %s, 0 = any; level %d, x%.2f)",
                tostring(player_id or 0), level, factor))
        end
    elseif tostring(why) ~= refused then
        refused = tostring(why)
        log.err("far shot: DLL refused: " .. refused)
    end
end

return M
