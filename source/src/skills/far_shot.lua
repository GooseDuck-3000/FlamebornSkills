-- Far Shot (Ranger node, 3 levels)
-- Arrows shot from a bow leave it 15 % faster per level (+45 % at level 3), so they fly farther and drop less.
-- How: a flag node. The DLL scales the launch velocity in each shot's spawn request (native/src/far_shot.cpp); Lua only
-- reports the level as a velocity factor and the player id (ingame/far_shot.lua). No data copies: every arrow type at once,
-- nothing to conflict with Arrow Burst's patched arrow program.
-- Docs: docs/flameborn-skills/skills/far-shot.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620

return {
    slug = "far_shot",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 1, max_level = 3,
        name = { En_Us = "Far Shot" },
        description = { En_Us = "Arrows leave your <b>bow</b> <b>%k</b> faster: they fly farther and drop less." },
        per_level = { En_Us = "<b>+%k</b> arrow speed" },
        configs = { { config_id = 168593383, scale_factor = 0.15 } },   -- only for the tooltip's %k; the effect: ingame/far_shot.lua PER_LEVEL
    },
}
