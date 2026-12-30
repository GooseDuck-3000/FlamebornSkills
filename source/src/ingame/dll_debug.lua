-- DLL debug logging switch (default off; kept so players can report errors): the setting "DLL debug logging" (dll_debug) turns on every
-- channel of the DLL's debug log (native/src/debug_log.cpp); each channel writes its own "debug <channel>:" lines.
-- Separate from "Load test skills". Recipe: docs/mechanics/native-dll.md#how-to.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): one settings read per
-- update; the DLL is called only when the mask or the player id changed; the player id is read once a second, and
-- only while logging is on and the id is unknown; the player's position only while logging is on, and only when it moved.
local log = require("lib.log")
local native = require("native.bridge")
local targets = require("ingame.targets")

local M = {}

local ID_EVERY = 4   -- once a second
local channels       -- names in bit order (debug.channels), read once
local tick_count, player_id, session = 0, nil, nil
local sent_mask, sent_id, refused
local sent_pos   -- { x, y, z } last sent to debug.set_player_position
-- local leak_stream, leak_fetch   -- the pet root leak diagnostic (below): last seen pet_root.leaks counts (nil until the first read)

local function all_channels_mask()
    if not channels then
        local list = { native.call("debug.channels") }
        if list[1] == nil then return 0 end   -- DLL without debug channels (or not loaded): try again next update
        channels = list
        log.info("dll debug: channels " .. table.concat(channels, ", "))
    end
    local m = 0
    for i = 1, #channels do m = m + 2 ^ (i - 1) end   -- distinct bits (no |: Lua 5.1)
    return math.floor(m)
end

function M.tick(player)
    tick_count = tick_count + 1
    local s = runtime.world.session_id()
    if s ~= session then session, player_id = s, nil end   -- new world: the entity id may change
    local on = shroudforge.settings.get("dll_debug", false) == true
    local mask = on and all_channels_mask() or 0
    if on and not player_id and tick_count % ID_EVERY == 1 then
        local id = targets.actor_info(player)   -- 0 while idle: tried again next second
        if id and id ~= 0 then player_id = math.floor(id) end
    end
    local id = on and player_id or 0
    -- (Point Blank + Artillery research, docs/flameborn-skills/skills/point-blank-artillery.md): while logging is on, the player's position
    -- for the damage log's ranged distance; sent only when the player moved more than 5 cm.
    if on and player then
        local x, y, z = targets.position(player)
        if x and (not sent_pos or math.abs(x - sent_pos[1]) + math.abs(y - sent_pos[2]) + math.abs(z - sent_pos[3]) > 0.05) then
            if native.call("debug.set_player_position", x, y, z) then sent_pos = { x, y, z } end
        end
    elseif sent_pos then
        sent_pos = nil
    end
    -- The pet root leak diagnostic (pet_root.cpp, wolf-companion issue 16), OFF: to use it, set PET_ROOT_LEAKS 1 in
    -- pet_root.cpp and uncomment this block and the leak locals above. While logging is on, the collision
    -- stubs count every collision whose root resolves to the player while the struck entity is not the player; one line
    -- per change, with the last struck entity per route (compare with "pet root: DLL configured (pet entity N)").
    -- if on then
    --     local sc, sl, fc, fl = native.call("pet_root.leaks")
    --     if sc and (sc ~= leak_stream or fc ~= leak_fetch) then
    --         if leak_stream then
    --             log.info(string.format("dll debug: pet root leak: stream %d (last struck %d), event %d (last struck %d)",
    --                 sc, sl, fc, fl))
    --         end
    --         leak_stream, leak_fetch = sc, fc
    --     end
    -- end
    if mask == sent_mask and id == sent_id then return end
    local ok, why = native.call("debug.configure", mask, id)
    if ok then
        sent_mask, sent_id = mask, id
        log.info(string.format("dll debug: %s (mask %d, player entity %d)", mask ~= 0 and "on" or "off", mask, id))
    elseif tostring(why) ~= refused then
        refused = tostring(why)
        log.err("dll debug: DLL refused: " .. refused)
    end
end

return M
