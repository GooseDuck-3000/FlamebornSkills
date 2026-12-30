-- Sidestep (Ranger node): each dodge gives one stack of Flurry, lasting as long as the stacks of the player's Flurry level
-- (1 / 2 / 3 s). Does nothing without Flurry.
-- How: a flag node (no program). src/Sidestep.cs sees each roll start and puts a hidden marker on the player; Flurry's own
-- program (skills/flurry.lua), which holds the stacks, counts each new marker like a dagger hit. id_guid: keeps the node's id.
-- Works with Strategic Maneuver (its roll is watched too), not with Blink (not a roll).
-- Docs: docs/flameborn-skills/skills/sidestep.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): one check per frame
-- for owners of Flurry; the C# part works only when a roll starts.
local REBOUND = 2166505620

return {
    slug = "sidestep",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        id_guid = true,
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 2, max_level = 0,
        name = { En_Us = "Sidestep" },
        description = { En_Us = "Each <b>dodge</b> grants <b>1</b> stack of <b>Flurry</b>, which lasts as long as the stacks of "
            .. "your current Flurry level.\n\nRequires <b>Flurry</b>. Works with <b>Strategic Maneuver</b>, not with <b>Blink</b>." },
    },
}
