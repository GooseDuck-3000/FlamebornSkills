-- Barbarian Shout (runtime part): the shared Skill key (ingame/hotkey.lua) while standing with a two-handed weapon. Lua
-- checks the node, the weapon and the cooldown, then asks the DLL to apply the skill's cooldown buff through the game's
-- ApplyBuffEvent. The node's own program sees the buff and spawns the shockwave on the player; the shockwave finds and hits the
-- enemies itself (skills/barbarian_shout.lua, lib/shockwave.lua). No enemy scan here; no buff, no shout.
-- Docs: docs/flameborn-skills/skills/barbarian-shout.md
local log = require("lib.log")
local ids = require("lib.ids")
local items = require("ingame.items")
local native = require("native.bridge")

local M = {}

-- Two-Handed Weapon Skill family (items.lua WEAPON_SKILL: GreatSword, GreatAxe, Hammer). Daggers are stored as 2H
-- too, so the kinds are listed explicitly.
local WEAPONS = { family = "weapon", kinds = { "GreatSword", "GreatAxe", "Hammer" } }

local BUFF_GUID = ids.guid_for("barbarian_shout:buff")
local buff_id
local function buff()
    if not buff_id then buff_id = tonumber(ids.guid_hash(BUFF_GUID)) end
    return buff_id
end

-- After a request, the buff takes a few hundred ms to show up in the BuffContainer; a held or repeated key would
-- request again (seen in game). Ignore presses for about a second after a request.
local GUARD_UPDATES = 4
local guard = 0

-- A request whose buff never shows up (seen in a test: mostly right after the previous cooldown ended; the next
-- press then worked) is sent once more after RETRY_AFTER updates (about 250 ms each).
local RETRY_AFTER = 3
local pending   -- { link, age, retried }

function M.tick(player, h)
    if guard > 0 then guard = guard - 1 end
    if not (pending and player and h) then return end
    if h.has_buff(player, buff()) then pending = nil; return end
    pending.age = pending.age + 1
    if pending.age < RETRY_AFTER then return end
    if pending.retried then
        log.info("shout: request lost twice; press again")
        pending = nil
        return
    end
    pending.retried, pending.age = true, 0
    local ok, why = native.call("skills.apply_buff", pending.link, BUFF_GUID)
    log.info("shout: buff not applied after " .. RETRY_AFTER * 250 .. " ms; request sent again"
        .. (ok and "" or (" - refused: " .. tostring(why))))
    guard = GUARD_UPDATES
    if not ok then pending = nil end
end

function M.press(player, h)
    if guard > 0 or pending then return end
    if not h.owned(player, "barbarian_shout") then
        if h.dev() then log.info("shout: key pressed, but the Barbarian Shout skill is not owned") end
        return
    end
    local held = h.held_item(player)
    if not held or not items.matches(held, WEAPONS) then
        if h.dev() then log.info("shout: needs a two-handed weapon in hand (holding " .. tostring(held) .. ")") end
        return
    end
    if h.has_buff(player, buff()) then
        if h.dev() then log.info("shout: on cooldown") end
        return
    end
    local link = h.player_link(player)
    if not link then log.err("shout: InventorySetup of the player unreadable"); return end
    local ok, why = native.call("skills.apply_buff", link, BUFF_GUID)
    if not ok then log.info("shout: refused (" .. tostring(why) .. ")"); return end
    guard = GUARD_UPDATES
    pending = { link = link, age = 0, retried = false }
    if h.dev() then log.info("shout: requested (" .. held .. ")") end
end

return M
