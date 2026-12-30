-- Hook Dash (Neutral node)
-- Upgrades Giant Slayer Hook: the grappling hook pulls you to any ground enemy, not only large ones. Flying enemies stay
-- vanilla (Grounding Hook still pulls them to you). VERIFIED on Foggers and wolves; flyers not tested.
-- How: a flag node. The DLL changes the hook type for the owner at the game's skill gate and again at the hook attach,
-- where the pull direction is decided (native/src/hookshot.cpp). Nothing vanilla is written. Ordinary enemies already
-- carry a hook anchor (312 of 401 enemy types); enemies without one cannot be targeted.
-- The counterpart Grabbing Hook is parked (its file deleted; git 520fc7b); the DLL still gives Hook Dash precedence if it
-- returns.
-- Docs: docs/flameborn-skills/skills/hook-dash.md, docs/mechanics/hookshot.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620

return {
    slug = "hook_dash",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 3, max_level = 0,
        name = { En_Us = "Hook Dash" },
        description = { En_Us = "<b>Giant Slayer Hook</b> pulls you towards <b>any</b> ground enemy, not only large ones." },
        -- No hook anchors are added to anchorless enemy templates: that crashed the game at start (docs/mechanics/hookshot.md).
    },
}
