-- Veil of Night (Neutral node, 3 levels, 1 point each)
-- At night, faster movement and less enemy attention (the inverse of Nemesis), shown as a buff: +5 % movement speed and
-- -5 % attention per level. VERIFIED.
-- Docs: docs/flameborn-skills/skills/veil-of-night.md
--
-- Built as data (how-to: docs/mechanics/impact-programs.md#how-to):
--   * node: a Nemesis clone (two attribute slots, two level-scaled values), as a PassiveSkill (Nemesis is an
--     ActiveSkill: big node with its own icon; passives have no icon). Its configs are
--     retargeted: Attribute (921759303) -> Movement_Mod, Value (168593383) = 0.05 x level;
--     Attribute2 (4261284165) -> EnemyTargetSelectionBonus, Value2 (1106870070) = 0.05 x level, positive
--     for the tooltip's %k; the program applies it as a minus.
--   * node program (ours, assembled): loop every second: at night apply the two attribute changes once (same call
--     sites as their reverts) and keep the buff applied (3 s lifetime, renewed); by day revert them and remove the
--     buff; on shutdown (respec, death, world exit) revert and remove.
--   * buff "Veil of Night": the indicator under the health bar (name, description, icon). It has no effect of its
--     own: it runs Nemesis's program with both values at 0.
-- The effect sits in the node, not the buff, so it scales with the level; Lua attribute writes and live config writes
-- do not work for this (docs/flameborn-skills/skills/veil-of-night.md).
-- Facts: attribute GUIDs and hash rule in docs/data/attributes.md. The texts' %k come from Ranger's
-- text arguments (args_from).
local NEMESIS_NODE = 2346031477
local RANGER = 521283386
local FLOAT_CONFIG_BUFF = 2886977219   -- a vanilla buff whose first simple config is a FloatImpactConfig
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"   -- EnemyTargetSelectionBonus

-- Apply / revert one attribute change. Same arguments and same site in every call of a pair.
-- VERIFIED (probe watch): night 1 Movement_Mod 1.04, day 1.00, night 2 **0.04**. Reusing
-- an apply after a revert at the same site with the old valueStorage/valueStorageSign behaves like
-- attribute - storage + value (vanilla applies once and reverts once at shutdown, never cycles). So the scratch
-- variables are zeroed before every apply.
local function change(native, n)
    return { "ecall", native, "$attr" .. n, "$op" .. n, "$store" .. n, "$sign" .. n, "$root", "_", "$val" .. n,
        site = "change" .. n }
end

return {
    slug = "veil_of_night",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = NEMESIS_NODE, clone_expect = "Nemesis",
        cost = 1, max_level = 3,
        args_from = RANGER,   -- its texts show 168593383, then 1106870070; Nemesis's only the second
        name = { En_Us = "Veil of Night" },
        description = { En_Us = "At night, you move <b>%k</b> faster and enemies notice you <b>%k</b> less." },
        per_level = { En_Us = "<b>+%k</b> movement speed and <b>-%k</b> enemy attention at night per level" },
        configs = {
            { config_id = 921759303, attribute = MOVEMENT_MOD },     -- Attribute
            { config_id = 168593383, scale_factor = 0.05 },          -- Value: +0.05 per level
            { config_id = 4261284165, attribute = ENEMY_ATTENTION }, -- Attribute2
            { config_id = 1106870070, scale_factor = 0.05 },         -- Value2: 0.05 per level; the program makes it negative
        },
        buff = {
            base_id = 3819962759,   -- plain visible "Buff" slot record, no configs (its icon for now)
            name = "Veil of Night",
            description = "Night: faster movement, enemies notice you less.",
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
            template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Silent Stride's)
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "buff", "BuffTypeReference", guid = "buff" },   -- this skill's buff
                    { "life", "Time", ns = 3000000000 },
                    { "wait", "Time", ns = 1000000000 },
                    { "was", "bool" },
                    { "active", "bool" },                             -- 1 while the changes are applied
                    { "attr1", "AttributeReference", config = 921759303 },
                    { "val1", "float32", config = 168593383 },
                    { "op1", "impact_nodes.ValuesMathOperator" },     -- 0 = Add
                    { "store1", "float32" },
                    { "sign1", "bool" },
                    { "attr2", "AttributeReference", config = 4261284165 },
                    { "less", "float32", config = 1106870070 },
                    { "minus", "float32", hex = "000080bf" },          -- -1.0f (little endian)
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },   -- 2 = Mul
                    { "val2", "float32" },                           -- the change applied: -less
                    { "op2", "impact_nodes.ValuesMathOperator" },
                    { "store2", "float32" },
                    { "sign2", "bool" },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    { "ecall", "isDaytime" }, { "brt", "day" },
                    -- night
                    { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$life" }, { "pop" },
                    { "gload", "$active" }, { "brt", "wait" },
                    { "iconst0" }, { "gstore", "$store1" }, { "iconst0" }, { "gstore", "$sign1" },   -- fresh scratch
                    { "iconst0" }, { "gstore", "$store2" }, { "iconst0" }, { "gstore", "$sign2" },   -- fresh scratch
                    { "ecall", "mul", "$val2", "$mulop", "$less", "$minus" }, { "pop" },
                    change("applyAttributeValue", 1), { "pop" },
                    change("applyAttributeValue", 2), { "pop" },
                    { "iconst1" }, { "gstore", "$active" },
                    { "br", "wait" },
                    "day:",
                    { "ecall", "removeBuff", "$was", "$buff", "$root" }, { "pop" },
                    { "gload", "$active" }, { "brf", "wait" },
                    change("revertApplyAttributeValue", 1), { "pop" },
                    change("revertApplyAttributeValue", 2), { "pop" },
                    { "iconst0" }, { "gstore", "$active" },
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
                    change("revertApplyAttributeValue", 1), { "pop" },
                    change("revertApplyAttributeValue", 2), { "pop" },
                    "done:",
                    { "halt" },
                },
            },
        },
    },
}
