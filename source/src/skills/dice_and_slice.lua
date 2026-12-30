-- Dice and Slice (Ranger node): the inverse of the vanilla Slice And Dice (2968145550: after a
-- dagger crit, the next bow attack within 10 s deals 50 % more). Here: after a critical hit with a BOW, the next MELEE
-- attack (any melee weapon, fists included) within 10 s deals 50 % more damage.
--
-- Vanilla (dumper): the node program b1dc7f2f watches dagger crits (HasWeaponCategory Daggers) and applies
-- buff dc69c8b2 (10 s, "Buff" slot); the buff's program 55733f88 adds the node's 0.5 to WeaponCategoryDamageMod_Bow
-- (ApplyDamageChange) and watches the next bow hit. Ours does it all in the node program, as Momentum / Riposte
-- (docs/flameborn-skills/skills/dice-and-slice.md), per frame over forEachHitEvent:
--   * a crit (slot 4) by the player (rootEntity = root) with a bow (WeaponCategoryType bit 4, mask 0x0010) -> the
--     visible buff (a copy of the vanilla one, icon kept, indicator program) for 10 s, and once: +0.5 (Add) on the five
--     melee WeaponCategoryDamageMod_* (Single, TwoHand, GreatSword, Dagger, Unarmed; Spellblade's / Momentum's route);
--     another bow crit while it is on only renews the 10 s;
--   * while it is on, a melee hit by the player (mask 0x2F8F: every melee type) on an enemy (hasFaction
--     Faction_AllEnemies: a crate does not use it up) -> revert, remove the buff. The hit event comes after the hit, so
--     the bonus still applies to that hit and every hit of the same frame (VERIFIED for Riposte,
--     docs/mechanics/hits-and-reactions.md);
--   * the buff ran out (10 s) -> revert.
-- Shutdown reverts. Built to the performance best practice (`docs/mechanics/core-architecture.md#performance-design`,
-- 2026-11-24): an event-driven node program, nothing in Lua.
local hitcat = require("lib.hit_category")
local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local SLICE_AND_DICE_BUFF = 554119735   -- dc69c8b2-8822-48d1-a36c-3e637cdfbf68: the vanilla buff (record, icon)
-- WeaponCategoryDamageMod_* of the melee types (real GUIDs, as Momentum)
local MELEE_MODS = {
    "57cffa3d-61d1-4fca-a403-e7522f2465df",   -- _Single (one-handed)
    "9dc579ef-427c-4fe2-a1b2-9b511e3946d7",   -- _TwoHand
    "d593b4af-abee-44d6-85c6-402f44a784f1",   -- _GreatSword
    "dec5450a-bf9c-43d3-a5cb-77e2ed342043",   -- _Dagger
    "39eb8f7f-1888-41c8-b11f-574603d64c53",   -- _Unarmed
}
local BONUS = "0000003f"        -- 0.5f (little endian), the vanilla node's value
local BOW_MASK = "1000"         -- WeaponCategoryTypeMask 0x0010: RangedBow (bit 4), raw bytes
-- 0x2F8F: OneHandAxe 0, OneHandClub 1, OneHandSword 2, OneHandWeapon 3, TwoHandAxe 7, TwoHandClub 8, TwoHandHammer 9,
-- GreatSword 10, UnarmedFists 11, Dagger 13 (keen::WeaponCategoryType, docs/flameborn-skills/skills/flurry.md)
local MELEE_MASK = "8f2f"
local ENEMY_MASK = "7ce6"       -- Faction_AllEnemies, raw bytes as in vanilla 4abf7534
local LIFETIME_NS = 10 * 1000000000   -- the vanilla node's 10 s

local N = #MELEE_MODS
-- One attribute change per call site (apply/revert share the modifier), own scratch variables.
local function all(native)
    local out = {}
    for n = 1, N do
        if native == "applyAttributeValue" then
            out[#out + 1] = { "iconst0" }; out[#out + 1] = { "gstore", "$store" .. n }
            out[#out + 1] = { "iconst0" }; out[#out + 1] = { "gstore", "$sign" .. n }
        end
        out[#out + 1] = { "ecall", native, "$attr" .. n, "$op", "$store" .. n, "$sign" .. n, "$root", "_", "$bonus",
            site = "dmg" .. n }
        out[#out + 1] = { "pop" }
    end
    return out
end
local function code(...)
    local out = {}
    for _, part in ipairs({ ... }) do
        local list = type(part) == "table" and (type(part[1]) == "table"
            or (type(part[1]) == "string" and part[1]:sub(-1) == ":"))
        if list then for _, ins in ipairs(part) do out[#out + 1] = ins end
        else out[#out + 1] = part end
    end
    return out
end
-- forEachHitEvent with the slots we read (25 arguments; the rest unconnected)
local function hit_event()
    local slots = { [4] = "$crit", [12] = "$wcat", [14] = "$hroot", [16] = "$troot", [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end

local vars = {
    { "root", "ecs.EntityId" },
    { "hroot", "ecs.EntityId" }, { "troot", "ecs.EntityId" },
    { "wcat", "WeaponCategoryReference" }, hitcat.var("wcat"),
    { "crit", "bool" },
    { "hidx", "uint32" }, { "htick", "uint32" },
    { "bowmask", "WeaponCategoryTypeMask", hex = BOW_MASK },
    { "meleemask", "WeaponCategoryTypeMask", hex = MELEE_MASK },
    { "enemy", "FactionMask", hex = ENEMY_MASK },
    { "buff", "BuffTypeReference", guid = "buff" },
    { "life", "Time", ns = LIFETIME_NS },
    { "active", "bool" }, { "bowcrit", "bool" }, { "melee", "bool" },
    { "op", "impact_nodes.ValuesMathOperator" },                 -- 0 = Add
    { "bonus", "float32", hex = BONUS },
}
for n, guid in ipairs(MELEE_MODS) do
    vars[#vars + 1] = { "attr" .. n, "AttributeReference", guid = guid }
    vars[#vars + 1] = { "store" .. n, "float32" }
    vars[#vars + 1] = { "sign" .. n, "bool" }
end

return {
    slug = "dice_and_slice",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 3, max_level = 0,   -- as the vanilla Slice And Dice
        name = { En_Us = "Dice and Slice" },
        description = { En_Us = "After a <b>Critical Strike</b> with a <b>Bow</b>, the damage of your next "
            .. "<b>melee</b> attack within 10 seconds is increased by <b>50%%</b>." },
        -- the visible buff: a copy of the vanilla Slice And Dice buff (its icon), the vanilla bow program replaced by
        -- the indicator-only program; the node program owns the bonus
        buff = {
            base_id = SLICE_AND_DICE_BUFF,
            slot = "Buff",
            name = "Dice and Slice",
            description = "Your next melee attack deals 50%% more damage.",
            hidden = false, hide_duration = false, saved = false,
            lifetime_ns = LIFETIME_NS,
            apply_type = "ResetTime",
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = vars,
                code = code(
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    -- the buff ran out (10 s without a melee hit) -> revert
                    { "gload", "$active" }, { "brf", "scan" },
                    { "ecall", "hasBuff", "$buff", "$root" }, { "brt", "scan" },
                    all("revertApplyAttributeValue"),
                    { "iconst0" }, { "gstore", "$active" },
                    -- this frame's hits by the player: a bow crit / a melee hit on an enemy
                    "scan:",
                    { "iconst0" }, { "gstore", "$bowcrit" },
                    { "iconst0" }, { "gstore", "$melee" },
                    { "iconst0" }, { "gstore", "$hidx" },
                    "hnext:",
                    hitcat.clear[1], hitcat.clear[2],   -- a hit without a weapon is no weapon hit
                    hit_event(), { "brf", "decide" },
                    { "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "hnext" },
                    { "ecall", "hasWeaponCategoryType", "$meleemask", "$wcat" }, { "brf", "bow" },
                    { "ecall", "hasFaction", "$enemy", "$troot", "_" }, { "brf", "hnext" },
                    { "iconst1" }, { "gstore", "$melee" },
                    { "br", "hnext" },
                    "bow:",
                    { "gload", "$crit" }, { "brf", "hnext" },
                    { "ecall", "hasWeaponCategoryType", "$bowmask", "$wcat" }, { "brf", "hnext" },
                    { "iconst1" }, { "gstore", "$bowcrit" },
                    { "br", "hnext" },
                    "decide:",
                    -- a melee hit while it is on: the bonus was on for it; use it up
                    { "gload", "$melee" }, { "brf", "arm" },
                    { "gload", "$active" }, { "brf", "arm" },
                    all("revertApplyAttributeValue"),
                    { "ecall", "removeBuff", "_", "$buff", "$root" }, { "pop" },
                    { "iconst0" }, { "gstore", "$active" },
                    -- a bow crit: the buff for 10 s (renewed if on), the bonus once
                    "arm:",
                    { "gload", "$bowcrit" }, { "brf", "idle" },
                    { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$life" }, { "pop" },
                    { "gload", "$active" }, { "brt", "idle" },
                    all("applyAttributeValue"),
                    { "iconst1" }, { "gstore", "$active" },
                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" }
                ),
                shutdown = code(
                    { "gload", "$active" }, { "brf", "done" },
                    all("revertApplyAttributeValue"),
                    { "ecall", "removeBuff", "_", "$buff", "$root" }, { "pop" },
                    "done:",
                    { "halt" }
                ),
            },
        },
    },
}
