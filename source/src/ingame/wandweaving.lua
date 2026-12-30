-- Wandweaving (slug wandweaving): the wand fires 8 % faster per level (3 levels, +24 % at level 3).
-- Docs: docs/flameborn-skills/skills/wandweaving.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
-- The DLL (native/src/persistent_caster.cpp, wand_write) shortens the wand's Fire state at each state change of the
-- player's wand, per frame. This module only reports the level (as a fire scale), the player's entity id and the log
-- switch: one node read per second, a DLL call only when something changed. On a level change (buy or
-- refund) the DLL rewrites the stored fire time at once (not at the game's next refresh, a shot or two later).
--
-- Shot time = vanilla / (1 + 0.08 x level); only Fire
-- is shortened, so fire(L) = shot(L) - CHARGE, sent as a scale of the vanilla fire time:
--   level 0: 0.666 s (fire 0.416, x1.000)   level 1: 0.617 s (fire 0.367, x0.881)
--   level 2: 0.574 s (fire 0.324, x0.779)   level 3: 0.537 s (fire 0.287, x0.690)
-- Floor without touching the sequence: 0.433 s (the shooting loop's start); +24 % stays well above it.
local log = require("lib.log")
local native = require("native.bridge")
local targets = require("ingame.targets")

local M = {}

local SLUG = "wandweaving"
local CHARGE = 0.250         -- vanilla wand chargeDuration, s (item data; the DLL log prints the live value)
local FIRE = 0.416           -- vanilla wand fireDuration, s
local RATE_PER_LEVEL = 0.08  -- +8 % shots per second per level
local SHOT_MIN = 0.433       -- the shooting loop's start: the floor without touching the sequence (guard only)
local MAX_LEVEL = 3
local OWNED_EVERY = 4        -- once a second

-- Fire scale for a level: shot time = vanilla / (1 + RATE_PER_LEVEL x level), never below SHOT_MIN.
local function scale_for(level)
    if level <= 0 then return 1.0 end
    if level > MAX_LEVEL then level = MAX_LEVEL end
    local shot = (CHARGE + FIRE) / (1 + RATE_PER_LEVEL * level)
    if shot < SHOT_MIN then shot = SHOT_MIN end
    return (shot - CHARGE) / FIRE
end

local tick_count, level, player_id, session = 0, 0, nil, nil
local sent_level, sent_id, sent_log, refused

function M.tick(player, h)
    tick_count = tick_count + 1
    if tick_count % OWNED_EVERY ~= 1 then return end
    local s = runtime.world.session_id()
    if s ~= session then session, player_id, sent_id = s, nil, nil end   -- new world: the entity id may change
    local l = h.level(player, SLUG)
    if l ~= level then
        log.info("wandweaving: level " .. l)
        level = l
    end
    local owned = level > 0
    if owned and not player_id then
        local id = targets.actor_info(player)   -- 0 while idle: tried again next second
        if id and id ~= 0 then player_id = math.tointeger(id) end
    end
    local dev = owned and h.dev()
    if level == sent_level and player_id == sent_id and dev == sent_log then return end
    local scale = scale_for(level)
    local ok, why = native.call("wand_speed.configure", player_id or 0, owned, scale, dev)
    if ok then
        sent_level, sent_id, sent_log = level, player_id, dev
        if dev then
            log.info(string.format("wandweaving: DLL configured (player entity %s, 0 = any; level %d, fire x%.3f, shot %.3f s)",
                tostring(player_id or 0), level, scale, CHARGE + FIRE * scale))
        end
    elseif tostring(why) ~= refused then
        refused = tostring(why)
        log.err("wandweaving: DLL refused: " .. refused)
    end
end

return M
