-- Steady Footing (Neutral node)
-- Dodges and drawing a bow cannot be staggered (the bow through the Kiln part's rule "bow in hand", native/kiln/stagger.cpp
-- kBowInHand; ingame/fortify.lua sends the bit). Tool swings are not covered here: they run as light attacks, so
-- Heavily Fortified covers them. Hits of reaction VeryLight..Heavy no longer interrupt; their flinch overlay, push-back
-- and damage stay. Boss hits, long/trap stuns and throws still interrupt.
-- How: the Kiln part (native/kiln/stagger.cpp) + ingame/fortify.lua; this node is a flag (its own program idles).
-- Docs: docs/flameborn-skills/skills/fortified.md, docs/mechanics/hits-and-reactions.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"

return {
    slug = "steady_footing",
    node = {
        class = "Neutral",
        -- ActiveSkill: only ActiveSkill nodes draw an icon (docs/mechanics/icons.md); the program is the same.
        type = "ActiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 3, max_level = 0,
        icon_files = {
            -- the vanilla-emulation pair (green bought, gray not bought)
            active = { file = "assets/icons/fortify_steady_feet_green_vanilla_110.png", width = 110, height = 110 },
            inactive = { file = "assets/icons/fortify_steady_feet_gray_vanilla_110.png", width = 110, height = 110 },
        },
        name = { En_Us = "Steady Footing" },
        description = { En_Us = "Enemy hits no longer <b>interrupt your Dodges</b> or <b>drawing your Bow</b>. You still take "
            .. "the damage.\n\nDoes not protect against boss attacks, long stuns or being thrown." },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = { { "unused", "bool" } },
                code = { "idle:", { "rvm" }, { "br", "idle" }, { "halt" } },
                shutdown = { { "halt" } },
            },
        },
    },
}
