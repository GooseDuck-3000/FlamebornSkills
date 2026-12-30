-- Focus Gain: Weapons (Neutral node, 1 level)
-- +1 focus on each of the owner's weapon hits on an enemy. Each weapon type follows the vanilla rule: no focus
-- before its Specialization is owned. Wands are not affected; staffs have no Specialization node, so no gate.
-- How: a node program (lib/focus_hits.lua), per player; no shared item data.
-- Docs: docs/flameborn-skills/skills/focus-gain.md
local focus = require("lib.focus_hits")
return {
    slug = "focus_all_weapons",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = 2584030793, clone_expect = "Cull the Herd",
        cost = 2, max_level = 0,
        name = { En_Us = "Focus Gain: Weapons" },
        description = { En_Us = "Increases the Focus gained per hit by <b>1</b> with weapons. Wands are not affected." },
        configs = { { config_id = 168593383, scale_factor = 1.0 } },   -- Value = the level (unused: one level)
        program = focus.program({ per_level = 1, levels = 1, groups = {
            { mask = focus.MASK_ONE_HANDED, skill = focus.ONE_HANDED },
            { mask = focus.MASK_TWO_HANDED, skill = focus.TWO_HANDED },
            { mask = focus.MASK_DAGGER, skill = focus.DAGGER },
            { mask = focus.MASK_BOW, skill = focus.BOW },
            { mask = focus.MASK_STAFF },
        } }),
    },
}
