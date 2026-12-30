-- Flame, protect me (Mage node, 2 levels, 3 points each)
-- +1 physical and +1 magical armor per point of Spirit per level (level 2 = 2 x Spirit on both armors). Each level cuts
-- damage taken by the Spirit amount (VERIFIED: 8 Spirit, the same hit 81 / 73 / 65 at level 0 / 1 / 2).
-- Docs: docs/flameborn-skills/skills/flame-protect-me.md
--
-- Built as data (Spellblade's pattern, skills/spellblade.lua; docs/flameborn-skills/skills/flame-protect-me.md; no DLL):
--   * node: a Rebound clone (any passive; its configs are unused), with our own program.
--   * node program: every second fetchAttribute(Spirit) (sint32; Spirit = Spirit_Base + Spirit_Flame_Base, OBSERVED
--     attributes.jsonl) -> the same number as a uint32 -> applyAttributeValue(Add) on ArmorPoints_Physical_Adder and
--     ArmorPoints_Magical_Adder (uint32; ArmorPoints_Physical = _Base + _Adder, the armor the equipment program 4b3320a6
--     raises the same way, OBSERVED). When Spirit changes: revert both, apply the new value (fresh scratch, one call site
--     per attribute). Indicator buff renewed every second. Shutdown: revert both, remove the buff.
--   * the level arrives through Rebound's config 168593383 (scale 1 per level: 1.0 / 2.0, as Rapid Recovery);
--     mul(sint32, Spirit x level) -> the existing add into the uint32 bonus (Spirit is whole, so the sint32 truncation of
--     mul is exact; Spellblade's mul of sint32 x float32 VERIFIED).
local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local SPIRIT = "612d5342-7474-2d72-666e-76e9bb030b13"             -- Spirit (sint32; constructed GUID, docs/data/attributes.md)
local ARMOR_PHYSICAL = "68a64242-abf2-4839-bf4c-6c9aaa04dac4"     -- ArmorPoints_Physical_Adder (uint32)
local ARMOR_MAGICAL = "48d6f3cd-212d-44a2-a26d-ce5e6885b377"      -- ArmorPoints_Magical_Adder (uint32)
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"         -- only for the indicator buff's zero configs
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"

-- one call site per attribute: apply and its revert share it (docs/mechanics/impact-programs.md "Natives we use")
local function change(native, which)
    return { "ecall", native, "$" .. which, "$op", "$store_" .. which, "$sign_" .. which, "$root", "_", "$val",
        site = which }
end

return {
    slug = "flame_protect_me",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 3, max_level = 2,
        name = { En_Us = "Flame, protect me" },
        description = { En_Us = "You gain <b>%k</b> physical and magical armor for each point of <b>Spirit</b>." },
        per_level = { En_Us = "<b>+1</b> physical and magical armor per point of Spirit" },
        tooltip_values = { 1 },
        configs = {
            { config_id = 168593383, scale_factor = 1.0 },   -- Value = the level (1.0 / 2.0), read by the program
        },
        buff = {
            base_id = 3819962759,   -- plain "Buff" slot record (as Spellblade)
            hidden = true,          -- no icon: the armor shows in the character screen
            name = "Flame, protect me",
            description = "Physical and magical armor raised per point of Spirit.",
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
                    { "active", "bool" },                             -- 1 while the change is applied
                    { "spattr", "AttributeReference", guid = SPIRIT },
                    { "sp", "sint32" },
                    { "zero", "sint32" },
                    { "lvl", "float32", config = 168593383 },          -- the node level (1.0 / 2.0)
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },   -- 2 = Mul
                    { "spl", "sint32" },                               -- Spirit x level
                    { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },   -- 0 = Add
                    { "bonus", "uint32" },                            -- Spirit as the armor type
                    { "last", "uint32" },                             -- the bonus currently applied
                    { "eqop", "impact_nodes.ValuesCompareOperator" }, -- 0 = equal
                    { "phys", "AttributeReference", guid = ARMOR_PHYSICAL },
                    { "mag", "AttributeReference", guid = ARMOR_MAGICAL },
                    { "val", "uint32" },
                    { "op", "impact_nodes.ValuesMathOperator" },      -- 0 = Add
                    { "store_phys", "uint32" }, { "sign_phys", "bool" },
                    { "store_mag", "uint32" }, { "sign_mag", "bool" },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    { "ecall", "fetchAttribute", "$sp", "$spattr", "$root" }, { "pop" },
                    { "ecall", "mul", "$spl", "$mulop", "$sp", "$lvl" }, { "pop" },      -- Spirit x level
                    { "ecall", "add", "$bonus", "$addop", "$spl", "$zero" }, { "pop" },  -- into the uint32
                    { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$life" }, { "pop" },
                    { "gload", "$active" }, { "brf", "apply" },
                    { "ecall", "equal", "$eqop", "$bonus", "$last" }, { "brt", "wait" },   -- unchanged
                    change("revertApplyAttributeValue", "phys"), { "pop" },
                    change("revertApplyAttributeValue", "mag"), { "pop" },
                    { "iconst0" }, { "gstore", "$active" },
                    "apply:",
                    { "iconst0" }, { "gstore", "$store_phys" }, { "iconst0" }, { "gstore", "$sign_phys" },   -- fresh scratch
                    { "iconst0" }, { "gstore", "$store_mag" }, { "iconst0" }, { "gstore", "$sign_mag" },
                    { "gload", "$bonus" }, { "gstore", "$val" },
                    change("applyAttributeValue", "phys"), { "pop" },
                    change("applyAttributeValue", "mag"), { "pop" },
                    { "gload", "$bonus" }, { "gstore", "$last" },
                    { "iconst1" }, { "gstore", "$active" },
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
                    { "gload", "$active" }, { "brf", "done" },
                    change("revertApplyAttributeValue", "phys"), { "pop" },
                    change("revertApplyAttributeValue", "mag"), { "pop" },
                    "done:",
                    { "halt" },
                },
            },
        },
    },
}
