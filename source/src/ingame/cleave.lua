-- Cleave (runtime part). The DLL (native/src/hits.cpp) rolls once per real sword or
-- greatsword hit. This module tells it whether the node is owned and keeps its list of nearby enemies current.
-- Case file: docs/flameborn-skills/skills/cleave.md.
-- Versatile Combatant (docs/flameborn-skills/skills/versatile-combatant.md): while that node is owned too and an axe or mace primer
-- is on the player with a sword in hand, the DLL's next sword hit rolls for sure (cleave.prime, a one-shot flag the hit clears;
-- re-armed every update while a primer is on, cleared once when it is gone). Skill node program skills/cleave.lua removes the
-- primers on the sword hit. One BuffContainer read per update, only while both nodes are owned and a sword is held.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): the primer part.
local log = require("lib.log")
local native = require("native.bridge")
local enemy_scan = require("ingame.targets")
local ids = require("lib.ids")

local function buff_hash(name)
    return tonumber(ids.guid_hash(ids.guid_for("versatile_combatant:" .. name .. ":buff")))
end
local primer_ids        -- { [axe primer id] = true, [mace primer id] = true }, built on first use
local versatile, primed_sent = false, false

local M = {}

local CHANCE = 0.15       -- one enemy: 15 % per real hit (also in the node text)
local CHANCE_TWO = 0.10   -- two enemies: 10 % (same roll, so 25 % in all; a Versatile Combatant primed hit always two)
local RADIUS = 5.0        -- metres around the struck enemy
local SCAN_RANGE = 11.0   -- metres around the player: melee reach + RADIUS
local OWNED_EVERY = 4     -- updates between ownership checks (about 1 s)

local tick_count, owned, player_id, sent_chance, sent_id = 0, false, nil, nil, nil
local announced

local function holds_sword(held)
    return held and (held:find("Sword", 1, true) or held:find("_Lore", 1, true)) ~= nil
end

local function send_enemies(player)
    local list = enemy_scan.around(player, SCAN_RANGE, { exclude = player, what = "player", health = true })
    if not list then return end
    local parts = {}
    for _, id in ipairs(list) do
        local at, int_id = list.info[id], math.tointeger(id)
        if at and int_id then parts[#parts + 1] = string.format("%d,%.2f,%.2f,%.2f,%d", int_id, at.x, at.y, at.z,
            math.max(1, math.floor(at.health))) end
    end
    native.call("cleave.set_enemies", table.concat(parts, ";"))
end

function M.tick(player, h)
    tick_count = tick_count + 1
    if tick_count % OWNED_EVERY == 1 then owned = h.owned(player, "cleave") end
    if owned then
        local id = enemy_scan.actor_info(player)   -- 0 while idle: the last id seen is kept
        if id and id ~= 0 then player_id = math.tointeger(id) or player_id end
    end
    local chance = owned and player_id and CHANCE or 0
    if chance ~= sent_chance or player_id ~= sent_id then
        if native.call("cleave.configure", player_id or 0, chance, RADIUS, CHANCE_TWO) then
            sent_chance, sent_id = chance, player_id
            if chance > 0 and not announced then
                announced = true
                log.info(string.format("cleave: active (one %.0f %%, two %.0f %%, radius %.1f m, player %s)", chance * 100, CHANCE_TWO * 100, RADIUS,
                    tostring(player_id)))
            end
        end
    end
    if tick_count % OWNED_EVERY == 1 then versatile = owned and h.owned(player, "versatile_combatant") or false end
    local sword = chance ~= 0 and holds_sword(h.held_item(player))
    -- Versatile Combatant: arm the certain roll while an axe or mace primer is on
    local primed = false
    if versatile and sword then
        if not primer_ids then primer_ids = { [buff_hash("primer_axe")] = true, [buff_hash("primer_mace")] = true } end
        primed = h.has_any_buff(player, primer_ids)
    end
    if primed or primed_sent then
        if native.call("cleave.prime", primed) then primed_sent = primed end
    end
    if not sword then return end
    if tick_count % OWNED_EVERY == 2 then enemy_scan.warm() end
    send_enemies(player)
end

return M
