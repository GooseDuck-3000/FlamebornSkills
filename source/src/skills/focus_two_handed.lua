-- Focus Gain: Two-Handed (Neutral node, 1 level; stacks with Focus Gain: Weapons)
-- +1 focus on each hit with a two-handed melee weapon (great axe, great club, hammer, greatsword: weapon
-- category types 7-10) on an enemy, once Two-Handed Specialization is owned. Bows, staffs and daggers have their own
-- categories and do not count.
-- How: a node program (lib/focus_hits.lua).
-- Docs: docs/flameborn-skills/skills/focus-gain.md
local focus = require("lib.focus_hits")
return {
    slug = "focus_two_handed",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = 2584030793, clone_expect = "Cull the Herd",
        cost = 2, max_level = 0,
        name = { En_Us = "Focus Gain: Two-Handed" },
        description = { En_Us = "Increases the Focus gained per hit by <b>1</b> with greatswords, greataxes and hammers." },
        configs = { { config_id = 168593383, scale_factor = 1.0 } },   -- Value = the level (unused: one level)
        program = focus.program({ per_level = 1, levels = 1, groups = {
            { mask = focus.MASK_TWO_HANDED, skill = focus.TWO_HANDED },
        } }),
    },
}
