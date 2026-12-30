-- Artillery (Ranger node)
-- An arrow that hits an enemy beyond 15 m of the shooter deals +25 % damage, within 10 m -25 %. The mirror of Point
-- Blank (skills/point_blank.lua); with both, Artillery wins. Bows only.
-- How: a flag node, no program. The distance check sits in the arrow programs that Splinter Shot and Arrow Burst
-- already patch (lib/arrow_range_code.lua); id_guid because that code names the node by its GUID.
-- Docs: docs/flameborn-skills/skills/point-blank-artillery.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): data only.
local ECHOING_EXPLOSIVES = 530860338

return {
    slug = "artillery",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = ECHOING_EXPLOSIVES, clone_expect = "Echoing Explosives",
        id_guid = true,
        cost = 4, max_level = 0,
        name = { En_Us = "Artillery" },
        description = { En_Us = "Your <b>arrows</b> deal <b>+25%%</b> damage to enemies beyond <b>15 m</b>, but <b>-25%%</b> within "
            .. "<b>10 m</b>. Replaces <b>Point Blank</b> if you have both." },
    },
}
