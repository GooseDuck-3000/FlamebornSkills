-- Maim test diagnostics (core 0.51.1; only with "Load test skills", remove before release: docs/PRE-RELEASE.md release to-do 10).
-- While the node is owned and an axe is held, logs each nearby enemy's faction once and whenever the Maimed debuff
-- appears on it or leaves it. Read-only.
local log = require("lib.log")
local ids = require("lib.ids")
local items = require("ingame.items")
local enemy_scan = require("ingame.targets")

local M = {}

local AXES = { family = "weapon", kinds = { "Axe", "GreatAxe" } }
local RANGE = 10.0
local MAX_LINES = 120
local buff_id = tonumber(ids.guid_hash(ids.guid_for("maim:maimed:buff")))
local tick_count, owned, lines = 0, false, 0
local MOVEMENT_MOD = 58236430
local state, seen, mods = {}, {}, {}
local UPDATE_SECONDS, MOVING, FASTEST = 0.25, 0.3, 15.0   -- one update; slower = standing, faster = a teleport
local REPORT_EVERY, MAX_REPORTS = 40, 40                  -- about every 10 s
local function new_speeds()
    return { maimed = { n = 0, sum = 0, max = 0 }, normal = { n = 0, sum = 0, max = 0 } }
end
local speeds, last_pos, reports = new_speeds(), {}, 0

local function say(text)
    lines = lines + 1
    if lines <= MAX_LINES then log.info("maim debug: " .. text) end
end

function M.tick(player, h)
    if not h.dev() then return end
    tick_count = tick_count + 1
    if tick_count % 4 == 1 then owned = h.owned(player, "maim") end
    if not owned then return end
    local held = h.held_item(player)
    if not held or not items.matches(held, AXES) then return end
    if tick_count % 4 == 2 then enemy_scan.warm() end
    local list = enemy_scan.around(player, RANGE, { exclude = player, what = "player" })
    if not list then return end
    for e, id in pairs(list.handles) do
        local fac = runtime.ecs.read(e, "keen::ecs::Faction")
        local name = fac and tostring(fac.faction) or "?"
        if not seen[id] then
            seen[id] = true
            local readable = runtime.ecs.read(e, "keen::ecs::BuffContainer") ~= nil
            say(string.format("enemy %s faction %s, buff list %s", tostring(id), name, readable and "readable" or "UNREADABLE"))
        end
        local has = h.has_buff(e, buff_id)
        local okm, value = pcall(runtime.ecs.read_attribute, e, MOVEMENT_MOD)
        local mod = okm and type(value) == "number" and string.format("%.2f", value) or "?"
        if has ~= (state[id] or false) then
            state[id] = has
            say(string.format("enemy %s (%s): Maimed %s, Movement_Mod %s", tostring(id), name, has and "APPLIED" or "gone", mod))
        elseif mods[id] and mods[id] ~= mod then
            say(string.format("enemy %s (%s): Movement_Mod %s -> %s", tostring(id), name, mods[id], mod))
        end
        mods[id] = mod
        -- Measured ground speed of moving enemies (0.51.3): does the stat change their real motion?
        local at, before = list.info[id], last_pos[id]
        if at then
            if before and before.tick == tick_count - 1 then
                local speed = math.sqrt((at.x - before.x) ^ 2 + (at.z - before.z) ^ 2) / UPDATE_SECONDS
                if speed >= MOVING and speed <= FASTEST then
                    local b = has and speeds.maimed or speeds.normal
                    b.n, b.sum, b.max = b.n + 1, b.sum + speed, math.max(b.max, speed)
                end
            end
            last_pos[id] = { x = at.x, z = at.z, tick = tick_count }
        end
    end
    if tick_count % REPORT_EVERY == 0 and (speeds.maimed.n > 0 or speeds.normal.n > 0) and reports < MAX_REPORTS then
        reports = reports + 1
        local function avg(b) return b.n > 0 and b.sum / b.n or 0 end
        log.info(string.format("maim debug: moving speed m/s: Maimed avg %.2f max %.2f (%d samples), normal avg %.2f max %.2f (%d samples)",
            avg(speeds.maimed), speeds.maimed.max, speeds.maimed.n, avg(speeds.normal), speeds.normal.max, speeds.normal.n))
        speeds = new_speeds()
    end
end

return M
