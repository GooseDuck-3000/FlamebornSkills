-- Focus Gain: Daggers (Neutral node, 1 level; stacks with Focus Gain: Weapons)
-- +1 focus on each dagger hit on an enemy, once Dagger Specialization is owned. Daggers are recognised by the
-- hit's weapon category, so lore daggers count too.
-- How: a node program (lib/focus_hits.lua).
-- Docs: docs/flameborn-skills/skills/focus-gain.md
local focus = require("lib.focus_hits")
return {
    slug = "focus_daggers",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = 2584030793, clone_expect = "Cull the Herd",
        cost = 2, max_level = 0,
        name = { En_Us = "Focus Gain: Daggers" },
        description = { En_Us = "Increases the Focus gained per hit by <b>1</b> with daggers." },
        configs = { { config_id = 168593383, scale_factor = 1.0 } },   -- Value = the level (unused: one level)
        program = focus.program({ per_level = 1, levels = 1, groups = {
            { mask = focus.MASK_DAGGER, skill = focus.DAGGER },
        } }),
    },
}
