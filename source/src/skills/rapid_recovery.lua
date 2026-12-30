-- Rapid Recovery (Warrior node, 3 levels; named after the similar skill in Pillars of Eternity II: Deadfire)
-- Recovery's healing becomes 1 + level Health per 2 Constitution (level 1: 2, as Waters Of Life does for Water Aura;
-- level 2: 3; level 3: 4).
-- -- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): the every-frame path
-- is one time comparison; every 2 s, alive and injured, it applies the heal buff of its level to the player. Recovery's
-- own program steps aside while this node is owned (one heal number per tick, not two).
--
-- The heal: three buffs (rr1-rr3), copies of Water Aura's heal buff (228046961), each running its own patched copy of
-- the vanilla heal program 6fbf23f3 (`set_data` only): Intelligence -> Constitution, the Waters Of Life check -> none
-- (zero GUID), and BaseDamge (offset 0, vanilla 1) -> 2 / 3 / 4.
-- ASSUMED: BaseDamge multiplies the heal (heal = BaseDamge x Constitution x 0.5). Check: the dumper's programs.jsonl
-- disassembly, and the heal numbers (20 Constitution: 20 / 30 / 40 per tick).
-- The level reaches the program through a level-scaled node config (Rebound's Value 168593383, scale 1 per level:
-- 1.0 / 2.0 / 3.0), compared as float bits (positive floats order like their integer bits).
-- `id_guid = true`: the node id is the hash of its GUID, so Recovery can check it with IsSkillUnlocked.
-- Docs: docs/flameborn-skills/skills/recovery.md
local REBOUND = 2166505620
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local HEALTH = "61f22138-a061-4b3f-a15e-35953e731112"
local HEALTH_MAX = "f774bdd4-13a8-4f62-a33e-9630f601b285"
local CONSTITUTION = "39f48442-6747-4606-86e8-1e39b99c3266"
local ZERO = "00000000-0000-0000-0000-000000000000"
local HEAL_PROGRAM = "6fbf23f3-8988-4715-b52a-0403b1a27ada"   -- Water Aura's heal (buff program)
local WATER_AURA_SELF_BUFF = 228046961
local LEVELS = 3
local TICK_NS = 2000000000
local BUFF_NS = 2100000000
local FLOAT_1_5 = 0x3FC00000   -- 1.5f: level >= 2 above it
local FLOAT_2_5 = 0x40200000   -- 2.5f: level 3 above it
local ids = require("lib.ids")

local patches, buffs = {}, {}
for l = 1, LEVELS do
    patches[l] = {
        name = "heal" .. l,
        source = HEAL_PROGRAM, expect_id = 3753929827, expect_words = 191,
        set_data = {
            { offset = 0, expect = "01000000", u32 = l + 1 },                                -- BaseDamge: x(1 + level)
            { offset = 400, expect = "f846194643b4ec4d8dfd3f2b63e38a60", guid = CONSTITUTION },   -- Intelligence -> CON
            { offset = 448, expect = "c2afb6598adc014a982d30ade4ddcbf9", guid = ZERO },           -- no Waters Of Life
        },
    }
    buffs[l] = {
        name = "rr" .. l,
        base_id = WATER_AURA_SELF_BUFF, slot = "Buff",
        name_text = "Rapid Recovery",
        description = "You regenerate Health based on your Constitution.",
        lifetime_ns = BUFF_NS, apply_type = "ResetTime",
        hidden = false, saved = false,
        impact = ids.guid_for("rapid_recovery:heal" .. l),
        configs = {},
        effects_from = "base",
    }
end

return {
    slug = "rapid_recovery",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 1, max_level = LEVELS,
        id_guid = true,
        configs = {
            { config_id = 168593383, scale_factor = 1.0 },   -- Value = the level (1.0 / 2.0 / 3.0), read by the program
        },
        name = { En_Us = "Rapid Recovery" },
        description = { En_Us = "<b>Recovery</b> heals you for more: every 2 seconds you regain <b>2</b> / <b>3</b> / <b>4</b> "
            .. "Health (level 1 / 2 / 3) instead of 1 for every <b>2</b> points of <b>Constitution</b>." },
        per_level = { En_Us = "<b>+1</b> Health per 2 points of Constitution" },
        extra_buffs = buffs,
        patches = patches,
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "next", "Time" },
                    { "period", "Time", ns = TICK_NS },
                    { "life", "Time", ns = BUFF_NS },
                    { "hattr", "AttributeReference", guid = HEALTH },
                    { "hmaxattr", "AttributeReference", guid = HEALTH_MAX },
                    { "h", "sint32" }, { "hmax", "sint32" },
                    { "lvl", "float32", config = 168593383 },
                    { "rr1", "BuffTypeReference", guid = "buff:rr1" },
                    { "rr2", "BuffTypeReference", guid = "buff:rr2" },
                    { "rr3", "BuffTypeReference", guid = "buff:rr3" },
                },
                code = {
                    "frame:",
                    { "ltime" }, { "gload", "$next" }, { "ilt" }, { "brt", "idle" },          -- now < next
                    { "ltime" }, { "gload", "$period" }, { "iadd" }, { "gstore", "$next" },
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    { "ecall", "fetchAttribute", "$h", "$hattr", "$root" }, { "pop" },
                    { "gload", "$h" }, { "iconst0" }, { "ileq" }, { "brt", "idle" },          -- dead
                    { "ecall", "fetchAttribute", "$hmax", "$hmaxattr", "$root" }, { "pop" },
                    { "gload", "$h" }, { "gload", "$hmax" }, { "ilt" }, { "brf", "idle" },    -- not injured
                    { "gload", "$lvl" }, { "iconst", FLOAT_2_5 }, { "ilt" }, { "brf", "l3" }, -- level 3
                    { "gload", "$lvl" }, { "iconst", FLOAT_1_5 }, { "ilt" }, { "brf", "l2" }, -- level 2
                    { "ecall", "applyBuff", "$rr1", "$root", "_", "_", "$life" }, { "pop" },
                    { "br", "idle" },
                    "l2:",
                    { "ecall", "applyBuff", "$rr2", "$root", "_", "_", "$life" }, { "pop" },
                    { "br", "idle" },
                    "l3:",
                    { "ecall", "applyBuff", "$rr3", "$root", "_", "_", "$life" }, { "pop" },
                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" },
                },
                shutdown = { { "halt" } },
            },
        },
    },
}
