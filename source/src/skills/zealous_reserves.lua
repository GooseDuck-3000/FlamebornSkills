-- Zealotry (Mage node, Healer group, 3 levels; the slug keeps the first name, Zealous Reserves: the node's id comes from it):
-- maximum Mana + 10 % per level of the equipped ward's parry value, half as much with a shield, whatever is in hand
--
-- How:
--   * src/ZealousReserves.cs works out the parry value from the item in the shield slot (a shield's counts half; not from the player's parry attribute,
--     which follows what is in hand) and keeps it per owner; the native flameborn-skills.ShieldMana (src/Natives.cs) gives the
--     share of it that the program asks for: Rebound's value config 168593383, 0.1 per level.
--   * node program: twice a second it compares that amount with the one applied; another one (shield or level changed)
--     reverts and applies again: Mana_Max_Adder (sint32, the attribute perks and rings raise), Add. Shutdown (respec, death, world
--     exit): revert. Scratch variables are zeroed before every apply.
-- Docs: docs/flameborn-skills/skills/zealous-reserves.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local MANA_MAX_ADDER = "8f8780ca-ff9f-4c5a-aadb-3aa0ee0ea3de"   -- docs/data/attributes.md

local function change(native)
    return { "ecall", native, "$attr", "$op", "$store", "$sign", "$root", "_", "$was", site = "mana" }
end

return {
    slug = "zealous_reserves",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = 2166505620, clone_expect = "Rebound",
        id_guid = true,
        cost = 2, max_level = 3,
        name = { En_Us = "Zealotry" },
        description = { En_Us = "Your maximum <b>Mana</b> is increased by <b>%k</b> of the <b>Parry</b> value of your equipped <b>Ward</b>, "
            .. "or by half as much with a <b>Shield</b>, even while you wield a <b>Staff</b>." },
        per_level = { En_Us = "<b>+%k</b> of the Parry value as maximum Mana" },
        configs = { { config_id = 168593383, scale_factor = 0.1 } },
        program = {
            template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Rebound's)
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "wait", "Time", ns = 500000000 },
                    { "share", "float32", config = 168593383 },
                    { "want", "sint32" },
                    { "was", "sint32" },                              -- the amount applied now; 0 = nothing applied
                    { "attr", "AttributeReference", guid = MANA_MAX_ADDER },
                    { "op", "impact_nodes.ValuesMathOperator" },      -- 0 = Add
                    { "store", "sint32" },
                    { "sign", "bool" },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    { "ecall", "flameborn-skills.ShieldMana", "$want", "$root", "$share" }, { "pop" },
                    { "gload", "$want" }, { "gload", "$was" }, { "ieq" }, { "brt", "wait" },
                    { "gload", "$was" }, { "brf", "apply" },
                    change("revertApplyAttributeValue"), { "pop" },
                    "apply:",
                    { "gload", "$want" }, { "gstore", "$was" },
                    { "gload", "$was" }, { "brf", "wait" },
                    { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },   -- fresh scratch
                    change("applyAttributeValue"), { "pop" },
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
                    { "gload", "$was" }, { "brf", "done" },
                    change("revertApplyAttributeValue"), { "pop" },
                    "done:",
                    { "halt" },
                },
            },
        },
    },
}
