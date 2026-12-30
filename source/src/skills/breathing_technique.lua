-- Breathing Technique (Warrior node, Athlete group, 3 levels)
-- Stamina Regeneration builds up to its full speed in 25 % less time per level: 1.5 / 1.0 / 0.5 s instead of 2 s. The pause before it
-- starts (0.5 s, Fresh Air's subject) and the full speed itself stay.
--
-- How:
--   * node: a clone of Rebound (2166505620); its value config (168593383) holds the share per level, for the tooltip and the program.
--   * node program: Stamina_RechargeRampup (sint32, player value 2000, milliseconds) -500 per level, Add. Once a second it compares
--     the level with the one applied and, when another level was bought, reverts and applies again. Shutdown (respec, death, world
--     exit): revert. Scratch variables are zeroed before every apply (as Fresh Air).
-- Docs: docs/flameborn-skills/skills/breathing-technique.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24):
-- runs only for owners, in the game's VM, one compare a second.
local REBOUND = 2166505620
local RECHARGE_RAMPUP = "612d5342-7474-2d72-666e-76383b00d16b"   -- Stamina_RechargeRampup (constructed; docs/data/attributes.md)
local PER_LEVEL = 0.25                          -- of the player's 2000 ms; the steps d1 to d3 below are the same in ms
local LEVEL2, LEVEL3 = 0x3EC00000, 0x3F200000   -- floats 0.375 / 0.625: the value is above them at level 2 / 3

local function ramp(native)
    return { "ecall", native, "$attr", "$op", "$store", "$sign", "$root", "_", "$delta", site = "ramp" }
end

return {
    slug = "breathing_technique",
    node = {
        class = "Warrior",   -- Athlete
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        id_guid = true,
        cost = 1, max_level = 3,
        name = { En_Us = "Breathing Technique" },
        description = { En_Us = "Your Stamina Regeneration builds up to its full speed in <b>%k</b> less time." },
        per_level = { En_Us = "<b>-%k</b> build-up time" },
        configs = {
            { config_id = 168593383, scale_factor = PER_LEVEL },
        },
        program = {
            template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Rebound's)
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "wait", "Time", ns = 1000000000 },
                    { "val", "float32", config = 168593383 },
                    { "was", "float32" },                             -- the value applied now; 0 = nothing applied
                    { "attr", "AttributeReference", guid = RECHARGE_RAMPUP },
                    { "op", "impact_nodes.ValuesMathOperator" },      -- 0 = Add
                    { "delta", "sint32" },
                    { "d1", "sint32", u32 = 0xFFFFFE0C },             -- -500
                    { "d2", "sint32", u32 = 0xFFFFFC18 },             -- -1000
                    { "d3", "sint32", u32 = 0xFFFFFA24 },             -- -1500
                    { "store", "sint32" },
                    { "sign", "bool" },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    { "gload", "$val" }, { "gload", "$was" }, { "ieq" }, { "brt", "wait" },
                    { "gload", "$was" }, { "brf", "apply" },
                    ramp("revertApplyAttributeValue"), { "pop" },
                    "apply:",
                    { "gload", "$val" }, { "gstore", "$was" },
                    { "gload", "$d1" }, { "gstore", "$delta" },
                    { "gload", "$val" }, { "iconst", LEVEL2 }, { "ilt" }, { "brt", "picked" },   -- positive floats order like integers
                    { "gload", "$d2" }, { "gstore", "$delta" },
                    { "gload", "$val" }, { "iconst", LEVEL3 }, { "ilt" }, { "brt", "picked" },
                    { "gload", "$d3" }, { "gstore", "$delta" },
                    "picked:",
                    { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },   -- fresh scratch
                    ramp("applyAttributeValue"), { "pop" },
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
                    ramp("revertApplyAttributeValue"), { "pop" },
                    "done:",
                    { "halt" },
                },
            },
        },
    },
}
