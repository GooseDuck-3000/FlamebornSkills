-- Fortified nodes: hits do not stagger (interrupt) the player during
--   * Lightly Fortified (slug lightly_fortified): heavy attacks,
--   * Heavily Fortified (slug heavily_fortified): light attacks (tool swings included: they run as trigger 1),
--   * Steady Footing (slug steady_footing, working name): dodges (tool swings are light attacks: Heavily Fortified), and
--     drawing a bow (bit 8 "bow in hand", sent with Steady Footing's bit).
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
-- The Kiln part (native/kiln/stagger.cpp, a hook through Kiln's kiln.hooks) decides at the moment of the hit from the game
-- itself (state flags HeavyAttack / Dodging and the running action's trigger; VERIFIED: 58 hits, Lua's class never
-- disagreed). This module only
-- reports which of the three nodes are owned (and the player's entity id): one UnlockedSkillNodes read per second for all
-- three (hotkey.owned_many), a DLL call only when something changed. Nothing per update, no logging of its own.
-- Research and addresses: docs/flameborn-skills/skills/fortified.md.
local log = require("lib.log")
local native = require("native.bridge")
local enemy_scan = require("ingame.targets")

local M = {}

local OWNED_EVERY = 4        -- once a second
local SLUGS = { "heavily_fortified", "lightly_fortified", "steady_footing" }
local BITS = { heavily_fortified = 1, lightly_fortified = 2, steady_footing = 4 }
local BOW_IN_HAND = 8
local BOW = { family = "weapon", kinds = { "Bow" } }   -- as the Skill key's Wolf Companion context (ingame/hotkey.lua)
local items = require("ingame.items")

local tick_count, mask, player_id = 0, 0, nil
local sent_mask, sent_id, sent_log, refused, session

function M.tick(player, h)
    tick_count = tick_count + 1
    if tick_count % OWNED_EVERY ~= 1 then return end
    local s = runtime.world.session_id()
    if s ~= session then session, player_id, sent_id = s, nil, nil end   -- new world: the entity id may change
    local owned = h.owned_many(player, SLUGS)
    local m = 0
    for _, slug in ipairs(SLUGS) do if owned[slug] then m = m + BITS[slug] end end   -- distinct bits (no |: Lua 5.1)
    -- Steady Footing also protects drawing a bow. Bit 8 = a bow in hand, read only while
    -- Steady Footing is owned (not owned = no cost), at this module's 1 s rate; the DLL decides per hit.
    if owned.steady_footing then
        local held = h.held_item(player)
        if held and items.matches(held, BOW) then m = m + BOW_IN_HAND end
    end
    if m ~= mask then
        log.info(string.format("fortify: owned mask %d -> %d (1 light attacks and tool swings, 2 heavy attacks, 4 dodges, 8 bow in hand)", mask, m))
        mask = m
    end
    -- The player's entity id (the DLL protects only this player): read while unknown and only while a node is owned.
    if mask ~= 0 and not player_id then
        local id = enemy_scan.actor_info(player)   -- 0 while idle: tried again next second
        if id and id ~= 0 then player_id = math.tointeger(id) end
    end
    local dev = mask ~= 0 and h.dev()
    if mask == sent_mask and player_id == sent_id and dev == sent_log then return end
    local ok, why = native.call("stagger.configure", player_id or 0, mask, dev)
    if ok then
        sent_mask, sent_id, sent_log = mask, player_id, dev
    elseif tostring(why) ~= refused then
        refused = tostring(why)
        log.err("fortify: DLL refused: " .. refused)
    end
end

return M
