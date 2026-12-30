-- Heater (Ranger node, 3 levels; slug long_throw)
-- Explosive Powder Balls of all tiers (T1 Explosive Powder Ball, T3 Explosive Powderball Net, T4 Explosive Powder
-- Grenade) fly faster and farther: +15 % launch velocity per level, +45 % at level 3.
-- How: a flag node with levels. The DLL does the work (native/src/far_shot.cpp, sharing Far Shot's spawn request hook);
-- Lua reports the level as a velocity multiplier, the player id and the log switch (ingame/long_throw.lua).
-- Docs: docs/flameborn-skills/skills/long-throw.md
return {
    slug = "long_throw",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = 2166505620, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 1, max_level = 3,   -- cost in the balancing pass
        name = { En_Us = "Heater" },
        description = { En_Us = "You throw <b>Explosive Powder Balls</b> of all tiers <b>%k</b> faster, so they "
            .. "fly farther." },
        per_level = { En_Us = "<b>+%k</b> explosive powder ball velocity" },
        configs = { { config_id = 168593383, scale_factor = 0.15 } },   -- only for the tooltip's %k; the effect: ingame/long_throw.lua PER_LEVEL
    },
}
