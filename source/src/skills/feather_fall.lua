-- Levitation (Mage node; slug feather_fall: the node id is derived from it, so it never changes)
-- Bee Sting for staves: charging or firing a staff spell while airborne slows the fall (gravity x0.025 for 1.5 s, fading back
-- to normal over 4 s, until you land) and costs 10 Mana per second. Aiming alone does nothing.
-- How: a flag node. Vanilla's Bee Sting is the engine's own system (airwolf_skill), which only accepts a bow; the C# part
-- (aa-better-skills-kiln/src/FeatherFall.cs) runs the same formula after it for an owner with a staff, takes the Mana and shows Bee Sting's effect. Nothing vanilla is written.
-- Docs: docs/flameborn-skills/skills/feather-fall.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620

return {
    slug = "feather_fall",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 3, max_level = 0,   -- Bee Sting's cost
        name = { En_Us = "Levitation" },
        description = { En_Us = "Casting a <b>staff</b> spell while airborne slows down your fall briefly. Every spell lifts you slightly and resets fall damage, and you keep moving while you cast.\n\n"
            .. "<b>Cost:</b> 10 Mana per second" },
    },
}
