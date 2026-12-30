-- Scavenger Bane (Ranger node, 3 levels)
-- Damage against Scavengers +5 % per level. VERIFIED (3/3: a hit on a Scavenger 12 -> 14).
-- How: a clone of Cull the Herd (2584030793) with its attribute config retargeted to the Scavenger damage attribute; the
-- cloned game program applies the bonus, no runtime code of ours.
-- Docs: docs/flameborn-skills/skills/scavenger-bane.md
return {
    slug = "vs_scavenger",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = 2584030793, clone_expect = "Cull the Herd",
        cost = 1, max_level = 3,
        name = { En_Us = "Scavenger Bane" },
        description = { En_Us = "Damage against Scavengers is increased by <b>%k</b>." },
        per_level = { En_Us = "<b>+%k</b> damage against Scavengers" },
        configs = {
            { config_id = 921759303, attribute = "a45d1d3c-f20c-4652-a4ce-b21128c6b56a" },  -- Scavenger damage
            -- +5 % per level, as Cull the Herd
            { config_id = 168593383, scale_factor = 0.05 },
        },
    },
}
