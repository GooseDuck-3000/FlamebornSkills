-- Fire Evocation (Mage node, 3 levels, test build only), values at level 1 / 2 / 3:
--   * Fire Ball hitting an enemy puts "Empowered Fire" on the caster for 15 s (a new hit renews it): Fire Bolt and Fire Ball deal
--     10 / 15 / 20 % more fire damage (5 % + 5 % per level), 5 / 10 / 15 % more movement speed, and the caster loses 1 / 2 / 3 % of max
--     health a second, lowered by magical and fire resistance, never below 1 health.
--   * Fire Bolt: 8 / 16 / 24 % chance for one extra bolt, 3 / 6 / 9 % for two (one roll). An extra bolt deals half damage and costs one more
--     spell and its Mana, as Multi Shot's arrows cost arrows; it is not fired when either is missing.
-- How: a flag node (no program). src/FireEvocation.cs does the hits, the burn, the damage and the extra bolts; the numbers live there.
-- Here: the buff, one record per level (the C# applies the one of the node's level). It shows the look of the vanilla buff
-- 3f1bfadb (a flickering light at the head) and runs our program "move<level>": Add on Movement_Mod, taken back when the buff ends (as
-- Thrown Traps' Vulnerable).
-- Docs: docs/flameborn-skills/skills/fire-evocation.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local LOOK_BUFF = 1058798299                                      -- 0x3f1bfadb: no name, no program, only the look
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"

local ROMAN = { "I", "II", "III" }
-- the change and its revert share one call site (they share the stored value)
local function change(native)
    return { "ecall", native, "$attr", "$addop", "$store", "$sign", "$e", "_", "$by", site = "move" }
end
local function move_program(level)
    return { name = "move" .. level, template = PROGRAM_STRUCT, source = {
        vars = {
            { "self", "ecs.EntityId" },
            { "e", "ecs.EntityId" },
            { "ttype", "ecs.TargetType" },
            { "attr", "AttributeReference", guid = MOVEMENT_MOD },
            { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },   -- Add
            { "by", "float32", u32 = (string.unpack("<I4", string.pack("<f", 0.05 * level))) },
            { "store", "float32" },
            { "sign", "bool" },
        },
        code = {
            { "ecall", "getSelf", "$self" }, { "pop" },
            { "ecall", "getLockedTarget", "$e", "$ttype", "$self" }, { "pop" },   -- the player that has the buff
            change("applyAttributeValue"), { "pop" },
            "wait:", { "rvm" }, { "br", "wait" }, { "halt" },
        },
        shutdown = { change("revertApplyAttributeValue"), { "pop" }, { "halt" } },
    } }
end

local buffs, programs = {}, {}
for level = 1, 3 do
    programs[level] = move_program(level)
    buffs[level] = {
        name = "empowered" .. level,
        base_id = 3819962759, slot = "Buff", hidden = false, saved = false,   -- plain "Buff" slot record (as Momentum)
        hide_duration = false,
        effects_from = LOOK_BUFF,
        name_text = "Empowered Fire " .. ROMAN[level],
        description = string.format("Fire Bolt and Fire Ball deal %d%%%% more fire damage and you move %d%%%% faster, but you burn for %d%%%% of "
            .. "your maximum health every second.", 5 + 5 * level, 5 * level, level),   -- game text: "%%" = a literal %
        lifetime_ns = 15 * 1000000000,   -- also in the C#
        apply_type = "ResetTime",
        program_own = "move" .. level,
        configs = {},
    }
end

return {
    slug = "fire_evocation",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        id_guid = true,
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 1, max_level = 3,
        name = { En_Us = "Fire Evocation" },
        -- %k = the value at the current level (tooltip_values x level); the 5 is the base, as in Spellblade's text
        -- Kept under 450 bytes with markup: from there on the game draws a narrow box (docs/mechanics/skill-tree.md "Inspect")
        description = { En_Us = "<b>Fire Ball</b> hits grant <b>Empowered Fire</b> for <b>15</b> seconds:\n"
            .. "<b>(5 + %k)</b> more damage with Fire Bolt and Fire Ball\n"
            .. "<b>%k</b> faster movement\n"
            .. "<b>%k</b> of max health burned per second\n\n"
            .. "<b>Fire Bolt</b> can fire extra bolts at <b>50%%</b> damage:\n"
            .. "<b>%k</b> chance for one, <b>%k</b> for two\n"
            .. "Each uses a spell and Mana" },
        -- One short line in the description's order (user): the card joins it to the description, and both share 12 lines
        per_level = { En_Us = "<b>+5%%/5%%/1%%/8%%/3%%</b> per level" },
        tooltip_values = { 0.05, 0.05, 0.01, 0.08, 0.03 },   -- per level; the effects: src/FireEvocation.cs
        programs = programs,
        extra_buffs = buffs,
    },
}
