-- Recovery (Warrior node; the melee answer to the Mage's Water Aura)
-- You (only you) regenerate 1 Health per 2 points of Constitution every 2 seconds while injured. Rapid Recovery
-- (skills/rapid_recovery.lua, 3 levels) raises it to 2 / 3 / 4 with its own heal buffs; while it is owned, this program
-- steps aside (one heal per tick).
-- -- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): the node program's
-- every-frame path is one time comparison; every 2 s (Water Aura's own interval) it fetches Health / Health_Max and,
-- alive and injured, applies the heal buff to the player (no range query: self only). The heal itself is vanilla.
--
-- Built from vanilla Water Aura (nothing vanilla is changed; detached copies):
--   * the heal buff = a copy of Water Aura's own self buff (150e334e…, id 228046961: 2.1 s, slot Buff, ResetTime, its
--     icon), running our patched copy of the heal program 6fbf23f3 (`patches.heal` below);
--   * the patch changes two hard-coded variables, nothing in the code: FetchIntelligence::attributeRef (data offset 400)
--     Intelligence -> Constitution, and Skill::skill (offset 448) Waters Of Life (c2afb659…, node 2152967169) -> none
--     (zero GUID: Rapid Recovery has its own copies). The heal stays a Healing-type hit every 2 s (green numbers,
--     healing modifiers apply).
-- Docs: docs/flameborn-skills/skills/recovery.md
local ids = require("lib.ids")

local REBOUND = 2166505620
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local HEALTH = "61f22138-a061-4b3f-a15e-35953e731112"
local HEALTH_MAX = "f774bdd4-13a8-4f62-a33e-9630f601b285"
local CONSTITUTION = "39f48442-6747-4606-86e8-1e39b99c3266"
local HEAL_PROGRAM = "6fbf23f3-8988-4715-b52a-0403b1a27ada"   -- Water Aura's heal (buff program)
local WATER_AURA_SELF_BUFF = 228046961                           -- 150e334e…, the aura owner's heal buff
local TICK_NS = 2000000000                                       -- Water Aura's interval (its WaitDuration)
local BUFF_NS = 2100000000                                       -- the vanilla buff's lifetime

return {
    slug = "recovery",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 0,
        name = { En_Us = "Recovery" },
        description = { En_Us = "You regenerate <b>1</b> Health every 2 seconds per <b>2</b> points of "
            .. "<b>Constitution</b> while injured." },
        buff = {
            base_id = WATER_AURA_SELF_BUFF, slot = "Buff",
            name = "Recovery",
            description = "You regenerate Health based on your Constitution.",
            lifetime_ns = BUFF_NS, apply_type = "ResetTime",
            hidden = false, saved = false,
            impact = ids.guid_for("recovery:heal"),   -- the patched copy below (build/impact_patch.lua GUID)
            configs = {},
            effects_from = "base",   -- keep Water Aura's heal-buff visual (if it has one: research buff_effects.jsonl)
        },
        patches = { {
            name = "heal",
            source = HEAL_PROGRAM, expect_id = 3753929827, expect_words = 191,
            set_data = {
                -- FetchIntelligence::attributeRef: Intelligence 461946f8-… -> Constitution
                { offset = 400, expect = "f846194643b4ec4d8dfd3f2b63e38a60", guid = CONSTITUTION },
                -- Skill::skill: Waters Of Life -> none (Rapid Recovery heals with its own copies, by level)
                { offset = 448, expect = "c2afb6598adc014a982d30ade4ddcbf9", guid = "00000000-0000-0000-0000-000000000000" },
            },
        } },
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
                    { "rapid", "skilltree_nodes.NodeReference", guid = ids.node_guid("rapid_recovery") },
                    { "buff", "BuffTypeReference", guid = "buff" },
                },
                code = {
                    "frame:",
                    -- every 2 s
                    { "ltime" }, { "gload", "$next" }, { "ilt" }, { "brt", "idle" },          -- now < next
                    { "ltime" }, { "gload", "$period" }, { "iadd" }, { "gstore", "$next" },
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    { "ecall", "fetchAttribute", "$h", "$hattr", "$root" }, { "pop" },
                    { "gload", "$h" }, { "iconst0" }, { "ileq" }, { "brt", "idle" },          -- dead
                    { "ecall", "fetchAttribute", "$hmax", "$hmaxattr", "$root" }, { "pop" },
                    { "gload", "$h" }, { "gload", "$hmax" }, { "ilt" }, { "brf", "idle" },    -- not injured
                    { "ecall", "IsSkillUnlocked", "$rapid", "$root" }, { "brt", "idle" },      -- Rapid Recovery heals instead
                    { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$life" }, { "pop" },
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
