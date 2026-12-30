-- Steady Aim: the held-aim timer. The node program (skills/steady_aim.lua)
-- turns the tier buff into the bow damage bonus; this module decides the tier.
-- Docs: docs/flameborn-skills/skills/steady-aim.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): ownership
-- once a second; the held item and one read_fields per update only while owned; a DLL call only while a tier is earned.
--
-- The game's charge is complete when now - stateStartTime >= chargeDuration in state 2 (AimAndCharge)
-- (docs/mechanics/attack-speed-and-animation.md, ranged charge and fire). Lua has no clock (no `os`), so the time is counted
-- in updates (0.25 s each) from the first update that sees this charge (same stateStartTime): up to one update late, never
-- early. Held = counted - chargeDuration; tier = 1 at full draw + whole seconds held, up to 5. The tier buff is applied every update while
-- earned (renewal; it lives 0.8 s), so it outlasts the release until the arrow has spawned.
local log = require("lib.log")
local ids = require("lib.ids")
local items = require("ingame.items")
local native = require("native.bridge")

local M = {}

local SLUG = "steady_aim"
local RW = "keen::ecs::RangedWeapon"
local STATE = "stateMachine.currentState"
local START = "stateMachine.stateStartTime.value"
local CHARGE = "stateMachine.weaponParameters.chargeDuration.value"
local PATHS = { STATE, START, CHARGE }
local STATE_NO = { Holster = 0, Aim = 1, AimAndCharge = 2, Fire = 3, FireEaseOut = 4 }
local UPDATE_NS = 250000000
local SECOND_NS = 1000000000
local MAX_TIER = 5
local OWNED_EVERY = 4   -- once a second
local BOW = { family = "weapon", kinds = { "Bow" } }   -- as the Skill key's Wolf Companion context (ingame/hotkey.lua)

local TIER_GUID = {}
for k = 1, MAX_TIER do TIER_GUID[k] = ids.guid_for(SLUG .. ":tier" .. k .. ":buff") end

local owned, owned_tick = false, 0
local start, seen, tier, last_err = nil, 0, 0, nil

local function num(x) return tonumber(tostring(x)) end

local function reset(h, why)
    if tier > 0 and h.dev() then log.info("steady aim: " .. why .. " at tier " .. tier) end
    start, seen, tier = nil, 0, 0
end

function M.tick(player, h)
    owned_tick = owned_tick - 1
    if owned_tick <= 0 then
        owned_tick = OWNED_EVERY
        owned = h.owned(player, SLUG)
    end
    if not owned then if start then reset(h, "node not owned") end return end
    local held = h.held_item(player)
    if not (held and items.matches(held, BOW)) then if start then reset(h, "no bow in hand") end return end
    local ok, r = pcall(runtime.ecs.read_fields, player, RW, PATHS)
    if not ok or not r then return end
    local state = STATE_NO[tostring(r[STATE])] or num(r[STATE])
    local s, charge = num(r[START]), num(r[CHARGE]) or 0
    if state ~= 2 or not s then
        if start then reset(h, state == 3 and "shot" or "aim ended") end
        return
    end
    if s ~= start then start, seen, tier = s, 0, 0 end   -- a new charge
    seen = seen + 1
    local held_ns = (seen - 1) * UPDATE_NS - charge        -- counted from the first update that saw it: never early
    -- tier I at full draw (no extra second's wait), +1 per further second (V after 4 s)
    local t = held_ns >= 0 and math.min(MAX_TIER, math.floor(held_ns / SECOND_NS) + 1) or 0
    if t ~= tier then
        if h.dev() then log.info(string.format("steady aim: held %.2f s at full draw -> tier %d", held_ns / 1e9, t)) end
        tier = t
    end
    if tier == 0 then return end
    local link = h.player_link(player)
    if not link then return end
    local done, why = native.call("skills.apply_buff", link, TIER_GUID[tier])
    if not done and tostring(why) ~= last_err then
        last_err = tostring(why)
        if h.dev() then log.info("steady aim: buff request refused: " .. last_err) end   -- e.g. another request pending: next update
    end
end

return M
