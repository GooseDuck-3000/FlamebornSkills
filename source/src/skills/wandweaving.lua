-- Wandweaving (Mage node, 3 levels)
-- The wand primary fires faster without touching its animation: +8 % fire rate per level, +24 % at level 3 (a shot
-- 0.666 s -> 0.537 s).
-- How: a flag node with levels. The DLL does the work (native/src/persistent_caster.cpp, the ranged state update hook it
-- shares with Concentration); Lua reports the level as a fire scale, the player id and the log switch
-- (ingame/wandweaving.lua, the shot times there).
-- A wand shot = AimAndCharge 0.250 s + Fire 0.416 s = 0.666 s (ASSUMED values; the cut works, VERIFIED). The DLL
-- shortens only Fire, the dead hold after the bolt has left.
-- Docs: docs/skills/wandweaving.md
return {
    slug = "wandweaving",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = 2166505620, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 2, max_level = 3,
        name = { En_Us = "Wandweaving" },
        description = { En_Us = "Your <b>wands</b> fire faster: the recovery after each shot is shortened, the casting "
            .. "motion is unchanged. <b>%k</b> more shots per second." },
        per_level = { En_Us = "<b>+%k</b> wand fire rate" },
        configs = { { config_id = 168593383, scale_factor = 0.08 } },   -- only for the tooltip's %k; the effect: ingame/wandweaving.lua RATE_PER_LEVEL
    },
}
