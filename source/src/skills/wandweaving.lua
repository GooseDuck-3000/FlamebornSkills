-- Wandweaving (Mage node, 3 levels)
-- The wand primary fires faster: +8 % fire rate per level, +24 % at level 3. The whole shot plays faster, the casting
-- motion included (a shot 0.666 s -> 0.537 s at level 3).
-- How: a flag node with levels. The Kiln mod's C# part does the work (src/Speed.cs): Kiln's ActionSpeed for the wand,
-- 1 + 0.08 x level per owner, server and host only, sent when the level changes. Kiln scales the action's own clock, so
-- the animation runs faster with the rate.
-- A wand shot = AimAndCharge 0.250 s + Fire 0.416 s = 0.666 s (ASSUMED values).
-- Docs: docs/flameborn-skills/skills/wandweaving.md
return {
    slug = "wandweaving",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = 2166505620, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 2, max_level = 3,
        name = { En_Us = "Wandweaving" },
        description = { En_Us = "Your <b>wands</b> fire faster: the whole shot plays faster, casting motion included. "
            .. "<b>%k</b> more shots per second." },
        per_level = { En_Us = "<b>+%k</b> wand fire rate" },
        configs = { { config_id = 168593383, scale_factor = 0.08 } },   -- only for the tooltip's %k; the effect: src/Speed.cs WandPerLevel
    },
}
