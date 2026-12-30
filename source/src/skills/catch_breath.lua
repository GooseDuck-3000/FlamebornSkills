-- Fresh Air (Ranger node, Survivor group; slug catch_breath from its working name "Catch Your Breath")
-- While out of combat and out of the Shroud: +15 % Base Stamina Regeneration per level, and the stamina recharge starts
-- 0.1 s sooner per level (vanilla 0.5 s; 0.4 / 0.3 / 0.2 s). 3 levels. VERIFIED.
--
-- How (built like Veil of Night, docs/flameborn-skills/skills/veil-of-night.md):
--   * node: a clone of Rebound (2166505620, "Base Stamina Regeneration is increased by %k"), which already targets
--     StaminaRechargeMod (8eb2eaec…, player value 1) with a level-scaled value (168593383). Its vanilla program
--     (9781b46d) applies the change unconditionally, so the node gets our own program instead.
--   * node program: every second: if the player is InCombat (actor StateFlag 24), HasAggro (23) or InFog (13), revert
--     the changes and remove the buff; otherwise apply them once and keep the buff shown; a newly bought level reverts and applies
--     again. On shutdown (respec, death, world exit) revert and remove. Scratch variables are zeroed before every apply
--     (as Veil of Night).
--   * recharge delay: Stamina_RechargeTimeout (sint32, player value 500, milliseconds) -100 per level, Add, as the vanilla
--     equipment program 4b3320a6 writes it. The level is read from the size of the regeneration value.
--   * buff "Fresh Air": indicator only (Nemesis's program with its values at 0, as Veil of Night's).
-- The slug never changes: the node id is derived from it.
-- Docs: docs/flameborn-skills/skills/fresh-air.md
local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219   -- a vanilla buff whose first simple config is a FloatImpactConfig
local STAMINA_RECHARGE_MOD = "8eb2eaec-65f2-4a35-b671-be45eed8af0b"
local RECHARGE_TIMEOUT = "6014e445-afb8-44df-92bc-c04b5df94542"       -- Stamina_RechargeTimeout
local PER_LEVEL = 0.15
local LEVEL2, LEVEL3 = 0x3E666666, 0x3EC00000   -- floats 0.225 / 0.375: the value is above them at level 2 / 3
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"           -- only for the indicator buff's zero configs
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"

local function change(native)
    return { "ecall", native, "$attr", "$op", "$store", "$sign", "$root", "_", "$rate", site = "change" }
end
local function delay(native)
    return { "ecall", native, "$delayattr", "$op", "$dstore", "$dsign", "$root", "_", "$delay", site = "delay" }
end

return {
    slug = "catch_breath",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 3,
        name = { En_Us = "Fresh Air" },
        description = { En_Us = "While out of combat and out of the <b>Shroud</b>, your Base Stamina Regeneration is increased by <b>%k</b> "
            .. "and you get <b>-%ks</b> stamina recharge delay." },
        per_level = { En_Us = "<b>%k</b> Base Stamina Regeneration, <b>-0.1s</b> stamina recharge delay" },
        tooltip_values = { PER_LEVEL, "0.1" },   -- the seconds are the program's (100 ms per level); in quotes: with decimals
        configs = {
            { config_id = 921759303, attribute = STAMINA_RECHARGE_MOD },   -- Attribute (Rebound's own)
            { config_id = 168593383, scale_factor = PER_LEVEL },           -- Value: +15 % per level
        },
        buff = {
            base_id = 3819962759,   -- plain visible "Buff" slot record (as Veil of Night)
            name = "Fresh Air",
            description = "Out of combat and out of the Shroud: Stamina recharges sooner and faster.",
            lifetime_ns = 3000000000,
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        },
        program = {
            template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Silent Stride's / Rebound's)
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "buff", "BuffTypeReference", guid = "buff" },
                    { "life", "Time", ns = 3000000000 },
                    { "wait", "Time", ns = 1000000000 },
                    { "was", "bool" },
                    { "rate", "float32" },                            -- the value applied now; 0 = nothing applied
                    { "combat", "actor.StateFlag", u8 = 24 },         -- InCombat
                    { "aggro", "actor.StateFlag", u8 = 23 },          -- HasAggro
                    { "fog", "actor.StateFlag", u8 = 13 },            -- InFog
                    { "attr", "AttributeReference", config = 921759303 },
                    { "val", "float32", config = 168593383 },
                    { "op", "impact_nodes.ValuesMathOperator" },      -- 0 = Add
                    { "store", "float32" },
                    { "sign", "bool" },
                    { "delayattr", "AttributeReference", guid = RECHARGE_TIMEOUT },
                    { "delay", "sint32" },                            -- the delay change applied now
                    { "d1", "sint32", u32 = 0xFFFFFF9C },             -- -100
                    { "d2", "sint32", u32 = 0xFFFFFF38 },             -- -200
                    { "d3", "sint32", u32 = 0xFFFFFED4 },             -- -300
                    { "dstore", "sint32" },
                    { "dsign", "bool" },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    { "ecall", "isInState", "$combat", "$root" }, { "brt", "off" },
                    { "ecall", "isInState", "$aggro", "$root" }, { "brt", "off" },
                    { "ecall", "isInState", "$fog", "$root" }, { "brt", "off" },
                    -- calm and out of the Shroud
                    { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$life" }, { "pop" },
                    { "gload", "$val" }, { "gload", "$rate" }, { "ieq" }, { "brt", "wait" },
                    -- a first apply, or another level: the old change goes first
                    { "gload", "$rate" }, { "brf", "apply" },
                    change("revertApplyAttributeValue"), { "pop" },
                    delay("revertApplyAttributeValue"), { "pop" },
                    "apply:",
                    { "gload", "$val" }, { "gstore", "$rate" },
                    { "gload", "$d1" }, { "gstore", "$delay" },
                    { "gload", "$val" }, { "iconst", LEVEL2 }, { "ilt" }, { "brt", "picked" },   -- positive floats order like integers
                    { "gload", "$d2" }, { "gstore", "$delay" },
                    { "gload", "$val" }, { "iconst", LEVEL3 }, { "ilt" }, { "brt", "picked" },
                    { "gload", "$d3" }, { "gstore", "$delay" },
                    "picked:",
                    { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },   -- fresh scratch
                    { "iconst0" }, { "gstore", "$dstore" }, { "iconst0" }, { "gstore", "$dsign" },
                    change("applyAttributeValue"), { "pop" },
                    delay("applyAttributeValue"), { "pop" },
                    { "br", "wait" },
                    "off:",
                    { "ecall", "removeBuff", "$was", "$buff", "$root" }, { "pop" },
                    { "gload", "$rate" }, { "brf", "wait" },
                    change("revertApplyAttributeValue"), { "pop" },
                    delay("revertApplyAttributeValue"), { "pop" },
                    { "iconst0" }, { "gstore", "$rate" },
                    "wait:",
                    { "gload", "$wait" }, { "ltime" }, { "iadd" },
                    "tick:",
                    { "dup" }, { "ltime" }, { "ileq" }, { "brt", "go" }, { "rvm" }, { "br", "tick" },
                    "go:",
                    { "pop" },
                    { "br", "loop" },
                    { "halt" },
                },
                shutdown = {
                    { "ecall", "removeBuff", "$was", "$buff", "$root" }, { "pop" },
                    { "gload", "$rate" }, { "brf", "done" },
                    change("revertApplyAttributeValue"), { "pop" },
                    delay("revertApplyAttributeValue"), { "pop" },
                    "done:",
                    { "halt" },
                },
            },
        },
    },
}
