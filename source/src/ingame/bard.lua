-- Melody: Heartseeker (slug bards_melody) + Melody of the Sun (slug night_song), runtime part. The slugs and the
-- log prefixes ("night song:") keep the working names.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24):
--   * Not owned = zero ECS reads and zero DLL calls (only pushes night_song.configure on ownership change).
--   * Bard's Melody: reads held item_id (O(1) table lookup across the 15 Instrument_* items) + NetworkActor
--     PlayingInstrument state; after 10 s (40 x 250 ms updates) of continuous play, applies the matching tier buff
--     (Common / Rare / Epic -> +2/4/6 % crit chance, +5/10/15 % crit damage for 30 min) via skills.apply_buff.
--   * Night Song: pushes node ownership + dev logging flag to native/src/night_song.cpp on change only.
local log = require("lib.log")
local ids = require("lib.ids")
local native = require("native.bridge")

local M = {}

local SLUG = "bards_melody"
local TIER_GUIDS = {
    ids.guid_for(SLUG .. ":tier1:buff"),
    ids.guid_for(SLUG .. ":tier2:buff"),
    ids.guid_for(SLUG .. ":tier3:buff"),
}
local TIER_NAMES = { "Common (+2%/+5%)", "Rare (+4%/+10%)", "Epic (+6%/+15%)" }

-- All 15 Instrument_* item_ids (items.jsonl, category == "Instrument"): 1 = Common, 2 = Rare, 3 = Epic.
local INSTRUMENT_TIER = {
    [1892437103] = 1,   -- Instrument_Lute
    [2971345775] = 1,   -- Instrument_Flute
    [134682651]  = 1,   -- Instrument_Harp
    [2247014936] = 1,   -- Instrument_Drum
    [2038549065] = 1,   -- Instrument_Hangdrum
    [1094517700] = 2,   -- Instrument_Lute_Rare
    [1353321355] = 2,   -- Instrument_Flute_Rare
    [2412532922] = 2,   -- Instrument_Harp_Rare
    [69172143]   = 2,   -- Instrument_Drum_Rare
    [23035970]   = 2,   -- Instrument_Hangdrum_Rare
    [3302809729] = 3,   -- Instrument_Lute_Epic
    [4077419426] = 3,   -- Instrument_Flute_Epic
    [945847733]  = 3,   -- Instrument_Harp_Epic
    [1325385401] = 3,   -- Instrument_Drum_Epic
    [697485895]  = 3,   -- Instrument_Hangdrum_Epic
}

local PLAY_TICKS_REQUIRED = 40   -- 40 x 250 ms = 10 s (matches timePerInstrumentUntilMaxBuff)

local last_ns_owned, last_ns_dev
local play_ticks = 0
local play_tier = nil
local granted_this_play = false

local function num(v) return tonumber(tostring(v)) end

local function has_playing_flag(player)
    local na = runtime.ecs.read(player, "keen::ecs::NetworkActor")
    if not na then return false, nil end
    for _, field in ipairs({ "currentState", "setStateMask" }) do
        local hit = false
        pcall(function()
            for _, f in pairs(na[field]) do
                if tostring(f) == "PlayingInstrument" then hit = true; break end
            end
        end)
        if hit then return true, field end
    end
    return false, nil
end

local function held_instrument_tier(player)
    local eq = runtime.ecs.read(player, "keen::ecs::Equipment")
    if not eq then return nil end
    local tier
    pcall(function()
        local id = num(eq.equipmentImpacts[1].itemInstance.itemId.value)
        if id and id ~= 0 then tier = INSTRUMENT_TIER[id] end
    end)
    return tier
end

function M.tick(player, h)
    -- 1. Night Song: report ownership + dev flag to DLL only on change.
    local ns_owned = h.owned(player, "night_song")
    local dev = h.dev()
    if ns_owned ~= last_ns_owned or dev ~= last_ns_dev then
        last_ns_owned, last_ns_dev = ns_owned, dev
        local ok, why = native.call("night_song.configure", ns_owned, dev)
        if dev then
            if ok then log.info("night song: DLL configured (owned=" .. tostring(ns_owned) .. ")")
            else log.info("night song: DLL configure failed (" .. tostring(why) .. ")") end
        end
    end

    -- 2. Bard's Melody: not owned = no reads.
    if not h.owned(player, SLUG) then
        play_ticks, play_tier, granted_this_play = 0, nil, false
        return
    end

    local playing, where = has_playing_flag(player)
    local tier = playing and held_instrument_tier(player) or nil
    if not playing or not tier then
        if play_ticks > 0 and dev and not granted_this_play then
            log.info(string.format("bards melody: stopped playing after %.1f s (need 10.0 s)", play_ticks * 0.25))
        end
        play_ticks, play_tier, granted_this_play = 0, nil, false
        return
    end

    if tier ~= play_tier then
        play_ticks, play_tier, granted_this_play = 1, tier, false
        if dev then
            log.info("bards melody: started playing " .. TIER_NAMES[tier] .. " (state in " .. tostring(where) .. ")")
        end
        return
    end

    play_ticks = play_ticks + 1
    if not granted_this_play and play_ticks >= PLAY_TICKS_REQUIRED then
        local link = h.player_link(player)
        local ok, why = link and native.call("skills.apply_buff", link, TIER_GUIDS[tier])
        if ok then
            granted_this_play = true
            if dev then log.info("bards melody: granted " .. TIER_NAMES[tier] .. " (30 min)") end
        elseif dev then
            log.info("bards melody: apply_buff refused (" .. tostring(why) .. ")")
        end
    end
end

return M
