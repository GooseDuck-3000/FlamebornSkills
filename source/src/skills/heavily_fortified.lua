-- Heavily Fortified (Warrior node)
-- Light attacks cannot be staggered, tool swings included (they run as light attacks, trigger 1; VERIFIED mining and
-- swinging a pickaxe at enemies). Hits of reaction VeryLight..Heavy no longer interrupt them; their flinch overlay,
-- push-back and damage stay. Boss hits, long/trap stuns and throws still interrupt.
-- How: the Kiln part (native/kiln/stagger.cpp) + ingame/fortify.lua; this node is a flag (its own program idles).
-- Docs: docs/flameborn-skills/skills/fortified.md, docs/mechanics/hits-and-reactions.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"

return {
    slug = "heavily_fortified",
    node = {
        class = "Warrior",
        -- ActiveSkill: only ActiveSkill nodes draw an icon (docs/mechanics/icons.md); the program is the same.
        type = "ActiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 3, max_level = 0,
        icon_files = {
            -- the vanilla-emulation pair of tile461 (docs/flameborn-skills/icons/tile461.md)
            active = { file = "assets/icons/tile461_red_vanilla_110_v2.png", width = 110, height = 110 },
            inactive = { file = "assets/icons/tile461_gray_vanilla_110.png", width = 110, height = 110 },
        },
        name = { En_Us = "Heavily Fortified" },
        description = { En_Us = "Enemy hits no longer <b>interrupt your Light Attacks</b> or <b>Tool swings</b>. You still take the damage.\n\nDoes not protect against boss attacks, long stuns or being thrown." },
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
