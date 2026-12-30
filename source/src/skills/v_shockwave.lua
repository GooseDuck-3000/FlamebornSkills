-- Shockwave (VANILLA skill changed; Warrior node): its shockwave hits every enemy in its 4 m sphere. Vanilla usually hits only the
-- parried one (vanilla bug V9, docs/data/vanilla-bugs.md). Trigger (parry, or breaking a block), range, look and values are
-- vanilla's: 20 + Strength stamina, a long stun at 0 stamina, else a light reaction; push-back Big; no damage.
-- Docs: docs/flameborn-skills/skills/v-shockwave.md
--
-- How: the vanilla shockwave template runs our blast (lib/shockwave.lua) instead of 19b143a8, which reads one collision batch and
-- destroys itself. The node and its program 48531bb8 stay vanilla; nothing else spawns this template (dump).
-- In-place edit of the template's program reference: the node spawns it by GUID. The retarget is this op's last step, so if
-- anything before it fails, the vanilla shockwave stays. Barbarian Shout's copy of the template is made before it (build order).
-- Limit: the debuff marks an enemy as hit for HIT_NS, so a second shockwave within that time skips it.
local ids = require("lib.ids")
local shockwave = require("lib.shockwave")

local SHOCKWAVE = 168513822
local HIT_NS = 600000000      -- 0.6 s, just over the 0.4 s collision window
local STAMINA_BASE = 20       -- vanilla

return {
    slug = "v_shockwave",
    ops = {
        { op = "vanilla_build", slug = "v_shockwave", node = SHOCKWAVE,
            patches = { shockwave.blast("blast", ids.guid_for("v_shockwave:hit:buff"), HIT_NS) },
            programs = {
                shockwave.hit_program("hit_program", {
                    vars = {
                        { "base", "sint32", u32 = STAMINA_BASE },
                        { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },  -- Add
                    },
                    code = { { "ecall", "add", "$sum", "$addop", "$base", "$str" }, { "pop" } },
                }),
            },
            extra_buffs = { shockwave.debuff("hit", "Shockwave", "Hit by a Shockwave.", "hit_program", HIT_NS) },
            retarget_templates = {
                { guid = shockwave.TEMPLATE, name = shockwave.TEMPLATE_NAME, expect_program = shockwave.VANILLA_PROGRAM,
                    program_patch = "blast" },
            } },
    },
}
