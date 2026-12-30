-- Melody: Heartseeker (Neutral node; slug bards_melody from its working name "Bard's Melody")
-- Playing a musical instrument for 10 seconds (reaching the instrument's max comfort threshold) grants a 30-minute
-- critical strike buff scaled by instrument quality:
--   Common: +2% Crit Chance
--   Rare:   +4% Crit Chance, +5% Crit Damage
--   Epic:   +6% Crit Chance, +10% Crit Damage
-- The slug never changes: the node id is derived from it.
-- Docs: docs/flameborn-skills/skills/bard-skills.md
--
-- Built to the performance best practice (`docs/mechanics/core-architecture.md#performance-design`, 2026-11-24):
--   * 3 tiered buffs (tier1 / tier2 / tier3), each running its own Impact program that applies CritChance_Adder and
--     CritDamageMod_Adder on start, clears the other two tiers so only one is active, and reverts both on shutdown.
--   * Runtime Lua (ingame/bard.lua): not owned = zero work; while owned, checks held instrument item_id (O(1) table
--     lookup) + NetworkActor PlayingInstrument state; after 10 s (40 updates) applies the matching tier buff via
--     skills.apply_buff.
local ids = require("lib.ids")

local SLUG = "bards_melody"
local VENOM_MASTERY = 2561298721   -- flag node (no vanilla program)
local BASE_BUFF = 3819962759   -- plain "Buff" slot record (as Spellblade / Flame, protect me)
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local CRIT_CHANCE = "332b1328-ff95-42ee-b84d-f2476c99e35f"   -- CritChance_Adder (float32; Fatal Precision)
local CRIT_DAMAGE = "5cb226d7-1e6a-4247-8913-3fc2e88a4b60"   -- CritDamageMod_Adder (float32; Fatal Precision)
local SEC = 1000000000
local DURATION_NS = 1800 * SEC   -- 30 minutes

local function buff_guid(name) return ids.guid_for(SLUG .. ":" .. name .. ":buff") end

-- One Impact program per tier: removes the other two tiers, applies CritChance_Adder + CritDamageMod_Adder on start,
-- idles until buff expires/removed, and reverts both on shutdown.
local function tier_program(name, chance_hex, dmg_hex, other_a, other_b)
    return {
        name = name,
        template = PROGRAM_STRUCT,
        source = {
            vars = {
                { "root", "ecs.EntityId" },
                { "oa", "BuffTypeReference", guid = buff_guid(other_a) },
                { "ob", "BuffTypeReference", guid = buff_guid(other_b) },
                { "cc_attr", "AttributeReference", guid = CRIT_CHANCE },
                { "cd_attr", "AttributeReference", guid = CRIT_DAMAGE },
                { "op", "impact_nodes.ValuesMathOperator", u8 = 0 },   -- Add
                { "cc_val", "float32", hex = chance_hex },
                { "cd_val", "float32", hex = dmg_hex },
                { "cc_s", "float32" }, { "cc_g", "bool" },
                { "cd_s", "float32" }, { "cd_g", "bool" },
            },
            code = {
                { "ecall", "getRoot", "$root" }, { "pop" },
                { "ecall", "removeBuff", "_", "$oa", "$root" }, { "pop" },
                { "ecall", "removeBuff", "_", "$ob", "$root" }, { "pop" },
                { "ecall", "applyAttributeValue", "$cc_attr", "$op", "$cc_s", "$cc_g", "$root", "_", "$cc_val",
                    site = "cc" }, { "pop" },
                { "ecall", "applyAttributeValue", "$cd_attr", "$op", "$cd_s", "$cd_g", "$root", "_", "$cd_val",
                    site = "cd" }, { "pop" },
                "idle:",
                { "rvm" },
                { "br", "idle" },
                { "halt" },
            },
            shutdown = {
                { "ecall", "revertApplyAttributeValue", "$cc_attr", "$op", "$cc_s", "$cc_g", "$root", "_", "$cc_val",
                    site = "cc" }, { "pop" },
                { "ecall", "revertApplyAttributeValue", "$cd_attr", "$op", "$cd_s", "$cd_g", "$root", "_", "$cd_val",
                    site = "cd" }, { "pop" },
                { "halt" },
            },
        },
    }
end

local function tier_buff(name, label, desc, prog_name)
    return {
        name = name,
        name_text = label,
        description = desc,
        base_id = BASE_BUFF,
        slot = "Buff",
        lifetime_ns = DURATION_NS,
        hidden = false,
        hide_duration = false,
        saved = false,
        despawn_on_death = true,
        apply_type = "ResetTime",
        program_own = prog_name,
    }
end

return {
    slug = SLUG,
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = VENOM_MASTERY, clone_expect = "Venom Mastery",
        cost = 2, max_level = 0,
        name = { En_Us = "Melody: Heartseeker" },
        description = { En_Us = "Playing a musical instrument for <b>10 seconds</b> grants a <b>30 minute</b> critical "
            .. "strike bonus based on instrument quality:\n"
            .. "Common: <b>+2%%</b> Critical Chance.\n"
            .. "Rare: <b>+4%%</b> Critical Chance, <b>+5%%</b> Critical Damage.\n"
            .. "Epic: <b>+6%%</b> Critical Chance, <b>+10%%</b> Critical Damage." },
        programs = {
            tier_program("prog_t1", "0ad7a33c", "00000000", "tier2", "tier3"),   -- +2% / 0
            tier_program("prog_t2", "0ad7233d", "cdcc4c3d", "tier1", "tier3"),   -- +4% / +5%
            tier_program("prog_t3", "8fc2753d", "cdcccc3d", "tier1", "tier2"),   -- +6% / +10%
        },
        extra_buffs = {
            tier_buff("tier1", "Melody: Heartseeker I", "+2%% Critical Chance.", "prog_t1"),
            tier_buff("tier2", "Melody: Heartseeker II", "+4%% Critical Chance and +5%% Critical Damage.", "prog_t2"),
            tier_buff("tier3", "Melody: Heartseeker III", "+6%% Critical Chance and +10%% Critical Damage.", "prog_t3"),
        },
    },
}
