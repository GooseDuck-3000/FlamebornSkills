-- Skill tree zoom-out level badge hiding, a screenshot setting (docs/flameborn-skills/neon-research.md thread 1).
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
-- Syncs the live toggle `tree_hide_badges_zoomed_out` from extended.mod.json to native/src/tree_badges.cpp on change only.
local log = require("lib.log")
local native = require("native.bridge")

local M = {}

local THRESHOLD = 1.49   -- just below vanilla's farthest zoom step (1.5)
local CHECK_EVERY = 4    -- once a second

local tick_count = 0
local sent_on, refused

function M.sync(force)
    -- Default off: the public release leaves this setting out, and a missing setting must mean badges shown
    -- (otherwise every player would lose the level badges).
    local on = shroudforge.settings.get("tree_hide_badges_zoomed_out", false) == true
    if not force and on == sent_on then return end
    local ok, why = native.call("tree_badges.configure", on, THRESHOLD)
    if ok then
        sent_on = on
        log.info("tree badges: " .. (on and ("hide below zoom " .. THRESHOLD) or "always shown"))
    elseif force and tostring(why):find("is not registered", 1, true) then
        -- the pregame call (src/mod.lua) runs about 6 s before the DLL is loaded; the in-game tick applies
        -- the setting once it is (log "tree badges: ..."). Not an error.
        return
    elseif not on and tostring(why):find("is not registered", 1, true) then
        -- The hook is not installed (its own DLL line says why, e.g. Kiln hooks the node draw): badges are shown
        -- as in vanilla, which is what "off" asks for. Only asking to hide them is an error.
        sent_on = on
    elseif tostring(why) ~= refused then
        refused = tostring(why)
        log.err("tree badges: DLL refused: " .. refused)
    end
end

function M.tick()
    tick_count = tick_count + 1
    if tick_count % CHECK_EVERY ~= 1 then return end
    M.sync(false)
end

return M
