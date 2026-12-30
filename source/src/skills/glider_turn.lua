-- Aerobatics (Ranger node, 3 levels)
-- The glider turns faster: +10 % turn speed per level. VERIFIED.
-- How: a flag node with levels. The DLL scales the glider's yaw / pitch / roll rates for the owner as the game reads them
-- (native/src/glider_turn.cpp); Lua only reports ownership, the player id and the factor (ingame/glider_turn.lua).
-- Nothing vanilla is touched: every glider at once.
-- Docs: docs/flameborn-skills/skills/glider-turn.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620

return {
    slug = "glider_turn",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 1, max_level = 3,   -- cost and placement: balancing pass
        name = { En_Us = "Aerobatics" },
        description = { En_Us = "Your <b>glider</b> turns <b>%k</b> faster." },
        per_level = { En_Us = "<b>+%k</b> glider turn speed" },
        configs = { { config_id = 168593383, scale_factor = 0.10 } },   -- only for the tooltip's %k; the effect: ingame/glider_turn.lua PER_LEVEL
    },
}
