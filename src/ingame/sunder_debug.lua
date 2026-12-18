-- Sunder test diagnostics (core 0.53.0; only with "Load test skills", remove before release: docs/PRE-RELEASE.md release to-do 10).
-- While a mace or hammer is held, logs for nearby enemies: stamina changes, when stamina reaches 0 (with the actor's
-- state flags, to see whether it is really stunned), and, while the node is owned, the Sundered / Crushed / watcher
-- debuffs. Read-only.
-- 0.71.6: stamina drops are logged without the node too (tagged "owned=0"), as the baseline for the +25 % boss stamina
-- bonus (docs/skills/sunder.md, test checklist 4). Test code only: "Load test skills" gates it, so the "not owned = no
-- cost" rule (docs/mechanics/core-architecture.md#performance-design) is kept for players.
local log = require("lib.log")
local ids = require("lib.ids")
local items = require("ingame.items")
local enemy_scan = require("ingame.targets")

local M = {}

local MACES = { family = "weapon", kinds = { "Mace", "Hammer" } }
local RANGE = 10.0
local MAX_LINES = 300
local STAMINA, STAMINA_MAX = 79080075, 4098081808
local SUNDERED = tonumber(ids.guid_hash(ids.guid_for("sunder:sundered:buff")))
local CRUSHED = tonumber(ids.guid_hash(ids.guid_for("sunder:crushed:buff")))
local WATCH = tonumber(ids.guid_hash(ids.guid_for("sunder:watch:buff")))
local tick_count, owned, lines = 0, false, 0
local last = {}

local function say(text)
    lines = lines + 1
    if lines <= MAX_LINES then log.info("sunder debug: " .. text) end
end

local function attr(e, hash)
    local ok, v = pcall(runtime.ecs.read_attribute, e, hash)
    return ok and type(v) == "number" and v or nil
end

local function states(e)
    local na = runtime.ecs.read(e, "keen::ecs::NetworkActor")
    local out = {}
    if na then pcall(function() for _, name in pairs(na.currentState) do out[#out + 1] = tostring(name) end end) end
    table.sort(out)
    return table.concat(out, ",")
end

function M.tick(player, h)
    if not h.dev() then return end
    tick_count = tick_count + 1
    if tick_count % 4 == 1 then owned = h.owned(player, "sunder") end
    local held = h.held_item(player)
    if not held or not items.matches(held, MACES) then return end
    if tick_count % 4 == 2 then enemy_scan.warm() end
    local list = enemy_scan.around(player, RANGE, { exclude = player, what = "player" })
    if not list then return end
    for e, id in pairs(list.handles) do
        local s = last[id]
        if not s then s = { sundered = false, crushed = false, boss_watch = false }; last[id] = s end
        local stamina, max = attr(e, STAMINA), attr(e, STAMINA_MAX)
        if stamina and s.stamina and stamina < s.stamina then
            -- %.1f, not %d: the watcher's 25 % leaves fractional stamina, and %d fails on a non-integer float (Lua 5.3+).
            say(string.format("enemy %s stamina %.1f -> %.1f of %.1f (drop %.1f, owned=%d)", tostring(id), s.stamina,
                stamina, max or -1, s.stamina - stamina, owned and 1 or 0))
            if stamina <= 0 then say(string.format("enemy %s at 0 stamina, states: %s", tostring(id), states(e))) end
        end
        s.stamina = stamina
        if owned then
            for key, buff in pairs({ sundered = SUNDERED, crushed = CRUSHED, boss_watch = WATCH }) do
                local has = h.has_buff(e, buff)
                if has ~= s[key] then
                    s[key] = has
                    say(string.format("enemy %s: %s %s", tostring(id), key, has and "APPLIED" or "gone"))
                end
            end
        end
    end
end

return M
