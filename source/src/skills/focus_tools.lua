-- Focus Gain: Tools (Neutral node, 3 levels)
-- +1 focus per level on each of the owner's hits whose attack category is Tool (felling axes, pickaxes): tree hits need
-- Felling Axe Specialization, terrain hits Pickaxe Specialization (the hit does not tell the two tools apart, so what
-- was hit decides). VERIFIED.
-- How: a node program (lib/focus_hits.lua).
-- Docs: docs/flameborn-skills/skills/focus-gain.md
local focus = require("lib.focus_hits")
return {
    slug = "focus_tools",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = 2584030793, clone_expect = "Cull the Herd",
        cost = 1, max_level = 3,
        name = { En_Us = "Focus Gain: Tools" },
        description = { En_Us = "Increases the Focus gained per hit with felling axes and pickaxes by <b>%k</b>." },
        per_level = { En_Us = "<b>+1</b> Focus per hit" },
        tooltip_values = { 1 },
        configs = { { config_id = 168593383, scale_factor = 1.0 } },   -- Value = the level, read by the program
        -- tree hits need Felling Axe Specialization, terrain hits Pickaxe Specialization (lib/focus_hits.lua). Diagnosis: add `debug = true` and `extra_buffs = focus.debug_buffs("Tool")`.
        program = focus.program({ per_level = 1, tools = { felling = focus.FELLING, pickaxe = focus.PICKAXE } }),
    },
}
