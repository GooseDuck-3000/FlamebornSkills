-- Grabbing Hook (Neutral node)
-- Upgrades Grounding Hook: the grappling hook pulls ANY enemy to you, large ones included, not only flying ones. Hook Dash
-- (skills/hook_dash.lua) takes precedence when both are owned (vanilla style, as Blink over Strategic Maneuver; no buy
-- prevention).
-- How: a flag node. The hook code of the Kiln mod (aa-better-skills-kiln/src/HookDash.cs) changes the hook type for the
-- owner at the game's skill gate (PullTarget, gated as for a flying enemy: needs Grounding Hook) and again at the hook
-- attach, where the pull direction is decided. Nothing vanilla is written. Enemies without a hook anchor cannot be
-- targeted (adding anchors to their templates at start crashed the game: docs/mechanics/hookshot.md).
-- Docs: docs/skills/grabbing-hook.md, docs/mechanics/hookshot.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620

return {
    slug = "grabbing_hook",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 1, max_level = 0,   -- test cost (balancing pass); no levels (Rebound has 3 and a per-level text)
        name = { En_Us = "Grabbing Hook" },
        description = { En_Us = "<b>Grounding Hook</b> pulls <b>any</b> enemy towards you, not only flying ones.\n\n"
            .. "<b>Hook Dash</b> takes precedence over this skill." },
    },
}
