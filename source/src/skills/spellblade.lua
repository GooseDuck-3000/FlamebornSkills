-- Spellblade (Mage node, 3 levels)
-- One-handed weapon damage scales with Intelligence: +3 / 4 / 5 % per point at level 1 / 2 / 3. VERIFIED:
-- raises one-handed damage, no other weapon types.
--
-- How (Veil of Night's pattern, docs/flameborn-skills/skills/veil-of-night.md; no DLL):
--   * node: a Rebound clone with our own program; its config 168593383 carries 0.01 per level.
--     Levels, so that an item's skill bonus can raise it (it only raises nodes with levels).
--   * node program: every second fetchAttribute(Intelligence, a sint32) -> bonus = Intelligence x (0.02 + 0.01 x level) (the `mul`
--     native takes mixed types and writes the result variable's type: vanilla 1704a6f1 multiplies sint32 x float32,
--     1d083395 fetches the player level into a float result) -> add the bonus to WeaponCategoryDamageMod_Single
--     (the one-handed weapon category damage multiplier, player value 1.05). When the bonus changes, revert the old
--     change and apply the new one (fresh scratch variables, as Veil of Night). Buff renewed every second.
--     Shutdown (respec, death, world exit): revert and remove.
--   * buff "Spellblade": hidden marker, no effect of its own (Nemesis's program, values 0).
-- Docs: docs/flameborn-skills/skills/spellblade.md
local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local INTELLIGENCE = "461946f8-b443-4dec-8dfd-3f2b63e38a60"         -- sint32, the attribute points
local ONE_HANDED_DAMAGE = "57cffa3d-61d1-4fca-a403-e7522f2465df"   -- WeaponCategoryDamageMod_Single (float32)
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"         -- only for the indicator buff's zero configs
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local BASE_HEX = "0ad7a33c"                                         -- 0.02f (little endian): + PER_LEVEL x level per point
local PER_LEVEL = 0.01

local function change(native)
    return { "ecall", native, "$attr", "$op", "$store", "$sign", "$root", "_", "$val", site = "change" }
end

return {
    slug = "spellblade",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 3,
        name = { En_Us = "Spellblade" },
        -- %k = the config at the current level; the 2 is BASE_HEX, which the config does not hold
        description = { En_Us = "Your <b>One-Handed</b> weapon damage is increased by <b>(2 + %k)</b> per point of <b>Intelligence</b>." },
        per_level = { En_Us = "<b>+%k</b> one-handed damage per point of Intelligence" },
        configs = { { config_id = 168593383, scale_factor = PER_LEVEL } },   -- 0.01 / 0.02 / 0.03
        buff = {
            base_id = 3819962759,   -- plain "Buff" slot record (as Veil of Night)
            hidden = true,          -- no icon: a permanent bonus needs no reminder
            name = "Spellblade",
            description = "One-handed weapon damage increased by 3 / 4 / 5 percent per point of Intelligence (skill level 1 / 2 / 3).",   -- no % sign: buff texts with % are untested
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
                    { "active", "bool" },                             -- 1 while a change is applied
                    { "intattr", "AttributeReference", guid = INTELLIGENCE },
                    { "int", "sint32" },
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },   -- 2 = Mul
                    { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },   -- 0 = Add
                    { "base", "float32", hex = BASE_HEX },
                    { "lvl", "float32", config = 168593383 },         -- 0.01 x level
                    { "per", "float32" },                             -- the bonus per point
                    { "bonus", "float32" },
                    { "last", "float32" },                            -- the bonus currently applied
                    { "eqop", "impact_nodes.ValuesCompareOperator" }, -- 0 = equal
                    { "attr", "AttributeReference", guid = ONE_HANDED_DAMAGE },
                    { "val", "float32" },
                    { "op", "impact_nodes.ValuesMathOperator" },      -- 0 = Add
                    { "store", "float32" },
                    { "sign", "bool" },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    { "ecall", "fetchAttribute", "$int", "$intattr", "$root" }, { "pop" },
                    { "ecall", "add", "$per", "$addop", "$base", "$lvl" }, { "pop" },
                    { "ecall", "mul", "$bonus", "$mulop", "$int", "$per" }, { "pop" },
                    { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$life" }, { "pop" },
                    { "gload", "$active" }, { "brf", "apply" },
                    { "ecall", "equal", "$eqop", "$bonus", "$last" }, { "brt", "wait" },   -- unchanged
                    change("revertApplyAttributeValue"), { "pop" },
                    { "iconst0" }, { "gstore", "$active" },
                    "apply:",
                    { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },   -- fresh scratch
                    { "gload", "$bonus" }, { "gstore", "$val" },
                    change("applyAttributeValue"), { "pop" },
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
                    change("revertApplyAttributeValue"), { "pop" },
                    "done:",
                    { "halt" },
                },
            },
        },
    },
}
