-- Smithing (runtime part): sitting + the shared Skill key (ingame/hotkey.lua) repairs your equipment like a repair
-- kit. VERIFIED.
--
-- Lua decides, the DLL hands the game the events (docs/flameborn-skills/skills/smithing.md):
--   * conditions: the Smithing node is bought, the player is sitting, the cooldown buff is not on the player, the
--     native DLL reports "ready";
--   * the player's entity is recognised in the game by keen::ecs::InventorySetup.linksEntities[1];
--   * one RepairAllItems of 48 % (the repair kit's total: it fires six of 8 %), with the kit's own sound and sparkle once
--     (the DLL adds them to the effects system); STEPS / PERCENTAGE allow pacing again;
--   * then the "Cooldown: Smithing" buff (skills/smithing.lua) through the game's ApplyBuffEvent;
--   * always live: the DLL adds the event (the DLL's live flag is always true).
local log = require("lib.log")
local ids = require("lib.ids")
local native = require("native.bridge")

local M = {}

local STEPS = 1               -- one repair, sound and effect once (not the kit's 6 ticks)
local PERCENTAGE = 0.48        -- the repair kit's total (6 x 8 %); the tooltip in skills/smithing.lua says it too
local STEP_UPDATES = 3        -- 3 x 250 ms

-- Cooldown buff: build/buffs.lua creates it as guid_for("smithing:buff").
local COOLDOWN_GUID = ids.guid_for("smithing:buff")
local cooldown_id
local function cooldown()
    if not cooldown_id then cooldown_id = tonumber(ids.guid_hash(COOLDOWN_GUID)) end
    return cooldown_id
end

local run          -- { link, left, wait } while a repair is running


-- Every update: a running repair sends its steps; standing up cancels the rest.
function M.tick(player, h)
    if not run then return end
    if not h.sitting(player) then
        native.call("smithing.cancel")
        log.info("smithing: stopped (stood up)")
        run = nil
        return
    end
    run.wait = run.wait - 1
    if run.wait > 0 then return end
    local pending, why = native.call("smithing.request", run.link, PERCENTAGE, true, COOLDOWN_GUID)
    if not pending then
        log.info("smithing: stopped (request refused: " .. tostring(why) .. ")")
        run = nil
        return
    end
    run.left = run.left - 1
    run.wait = STEP_UPDATES
    if run.left <= 0 then run = nil; log.info("smithing: done") end
end

-- The Skill key while sitting.
function M.press(player, h)
    if run then return end
    if not native.available("smithing") then
        log.info("smithing: unavailable (" .. native.reason("smithing") .. ")")
        return
    end
    if not h.owned(player, "smithing") then   -- the key does nothing without the skill (a log line in development)
        if h.dev() then log.info("smithing: key pressed while sitting, but the Smithing skill is not owned") end
        return
    end
    if h.has_buff(player, cooldown()) then log.info("smithing: on cooldown"); return end
    local link = h.player_link(player)
    if not link then log.err("smithing: InventorySetup of the player unreadable"); return end
    run = { link = link, left = STEPS, wait = 1 }
    log.info(string.format("smithing: started (%d x %.0f %%, player link %d)", STEPS, PERCENTAGE * 100, link))
end

return M
