-- Switches the DLL's hit log (native/src/hits.cpp) on while the setting "Load test skills" is on AND Cleave is owned
-- (Cleave's research observer: it serves only Cleave). Lines "hits: real ..." show each real hit the player lands (swing, enemy, body part, weapon category,
-- damage). The log changes nothing. Ownership is read once a second; nothing else runs while it is off.
local log = require("lib.log")
local native = require("native.bridge")
local targets = require("ingame.targets")

local M = {}
local OWNED_EVERY = 4
local sent_on, sent_id, player_id, announced
local tick_count, owned = 0, false

function M.tick(player, h)
    tick_count = tick_count + 1
    local dev = h.dev()
    if dev and tick_count % OWNED_EVERY == 1 then owned = h.owned(player, "cleave") end
    local on = dev and owned
    if not on and not sent_on then return end
    if on then
        local id = targets.actor_info(player)   -- 0 while idle: the last id seen is kept
        if id and id ~= 0 then player_id = math.tointeger(id) or player_id end
    end
    if on == sent_on and player_id == sent_id then return end
    if native.call("hits.set_log", on, player_id or 0) then
        sent_on, sent_id = on, player_id
        if on and not announced then
            announced = true
            log.info("hits: logging on (Load test skills, Cleave owned)")
        end
    end
end

return M
