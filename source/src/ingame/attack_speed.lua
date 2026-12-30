-- Per-player attack speed: the ONE owner of the melee attack speed bonus. Adds up every
-- contributor into one total per player and sends it to the DLL (native/src/attack_speed.cpp), which scales that
-- player's own combo follow-up slots: next attack at original / (1 + total). Nothing shared is written (never edit the shared attack
-- sequences; docs/flameborn-skills/skills/cornered-beast-indomitable.md).
--
-- Contributors (additive):
--   * Momentum (slug momentum): +3 % per tier I-X (the tier buffs of skills/momentum.lua);
--   * Indomitable (slug indomitable): +1 % per INDOMITABLE_STEP (4) % Health missing, counted up to INDOMITABLE_CAP
--     (80) % missing: the full +20 % at 20 % Health, no more below.
-- Only while a melee weapon is held (Momentum and Indomitable are melee bonuses).
--
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): ownership of both
-- nodes in one UnlockedSkillNodes read once a second; nothing else when neither is owned; held item, Health and the
-- tier read only for an owned contributor; the DLL is called only when the total (in permille) or the player id
-- changed. Single player for now (the player of ingame/hotkey.lua); every player in the overhaul's single listener.
local log = require("lib.log")
local ids = require("lib.ids")
local items = require("ingame.items")
local native = require("native.bridge")
local targets = require("ingame.targets")

local M = {}

local OWNED_EVERY = 4                -- once a second
local MOMENTUM_PER_TIER = 0.03       -- +3 % per tier
local MOMENTUM_TIERS = 10
local INDOMITABLE_STEP = 4           -- +1 % per 4 % missing
local INDOMITABLE_CAP = 80           -- missing Health counted up to 80 %: full +20 % at 20 % Health (plateau)
local INDOMITABLE_PER_STEP = 0.01
local HEALTH = 2394442133            -- attribute hashes (reference/attributes.md)
local HEALTH_MAX = 3699595454
local SLUGS = { "momentum", "indomitable" }
-- items.classify kinds (lower case: TX items spell "Greatsword"/"Greataxe")
local MELEE = { sword = true, axe = true, mace = true, daggers = true, greatsword = true, greataxe = true,
    hammer = true }

local function num(x) return tonumber(tostring(x)) end

-- Momentum's tier buff ids: extra buff "tier<k>" = ids.guid_for("momentum:tier<k>:buff").
local tier_ids
local function momentum_tier(player)
    if not tier_ids then
        tier_ids = {}
        for k = 1, MOMENTUM_TIERS do
            tier_ids[num(ids.guid_hash(ids.guid_for("momentum:tier" .. k .. ":buff")))] = k
        end
    end
    local bc = runtime.ecs.read(player, "keen::ecs::BuffContainer")
    if not bc then return 0 end
    local tier = 0
    pcall(function()
        for _, b in ipairs(bc.genericBuffs) do
            local k = tier_ids[num(b.typeId.value)]
            if k and k > tier then tier = k end
        end
    end)
    return tier
end

-- Whole percent of Health missing (0..100); nil when unreadable.
local function missing_percent(player)
    local okh, h = pcall(runtime.ecs.read_attribute, player, HEALTH)
    local okm, hmax = pcall(runtime.ecs.read_attribute, player, HEALTH_MAX)
    h, hmax = okh and num(h), okm and num(hmax)
    if not h or not hmax or hmax <= 0 then return nil end
    local p = math.floor((hmax - h) * 100 / hmax)
    if p < 0 then p = 0 elseif p > 100 then p = 100 end
    return p
end

local tick_count, owned, session, player_id = 0, {}, nil, nil
local sent_permille, sent_id, refused, last_line

function M.tick(player, h)
    tick_count = tick_count + 1
    local s = runtime.world.session_id()
    if s ~= session then session, player_id, sent_id, sent_permille = s, nil, nil, nil end   -- new world
    if tick_count % OWNED_EVERY == 1 then owned = h.owned_many(player, SLUGS) end

    local total, parts = 0, nil
    local any = owned.momentum or owned.indomitable
    if any then
        local name = h.held_item(player)
        local c = name and items.classify(name)
        if c and c.family == "weapon" and MELEE[c.kind:lower()] then
            parts = {}
            if owned.momentum then
                local tier = momentum_tier(player)
                total = total + tier * MOMENTUM_PER_TIER
                parts[#parts + 1] = "momentum tier " .. tier
            end
            if owned.indomitable then
                local p = missing_percent(player)
                if p then
                    local step = math.floor(math.min(p, INDOMITABLE_CAP) / INDOMITABLE_STEP)
                    total = total + step * INDOMITABLE_PER_STEP
                    parts[#parts + 1] = "indomitable " .. p .. "% missing"
                end
            end
        end
    end
    local permille = math.floor(total * 1000 + 0.5)

    -- The player's entity id (the DLL scales only this actor): read once a second while unknown, only with a bonus.
    if permille > 0 and not player_id and tick_count % OWNED_EVERY == 1 then
        local id = targets.actor_info(player)   -- 0 while idle: tried again next second
        if id and id ~= 0 then player_id = math.floor(id) end
    end
    if not player_id then return end
    if permille == sent_permille and player_id == sent_id then return end
    -- A new id while the old one still had a bonus: free the old entry first.
    if sent_id and sent_id ~= player_id and (sent_permille or 0) > 0 then native.call("attack_speed.set", sent_id, 0) end
    local ok, why = native.call("attack_speed.set", player_id, permille)
    if ok then
        sent_permille, sent_id = permille, player_id
        if h.dev() then
            local line = string.format("attack speed: +%.1f%% (%s)", permille / 10,
                parts and #parts > 0 and table.concat(parts, ", ") or "no melee weapon / no contributor")
            if line ~= last_line then log.info(line) end
            last_line = line
        end
    elseif tostring(why) ~= refused then
        refused = tostring(why)
        log.err("attack speed: DLL refused: " .. refused)
    end
end

return M
