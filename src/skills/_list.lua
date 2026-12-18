-- Skill files to load, in order. Add a new skill by creating skills/<name>.lua and listing it here.
-- A file that changes a VANILLA skill is named v_<name>.lua (docs/mechanics/skill-tree.md#change-a-vanilla-skill).
-- Commented-out entries are not loaded: parked ones stay in skills/, retired ones are deleted (git keeps them).
return {
    "focus_all_weapons",
    "focus_tools",
    "focus_daggers",
    "focus_two_handed",
    "veil_of_night",
    "venom_boss_bane",       -- Venom Bane
    "venom_plunge",          -- Poisoned Talons
    "smithing",
    "barbarian_shout",
    "rat_king",
    "rat_mischief",
    "wolf_companion",        -- hosts the shared pet buffs and programs (lib/pets.lua): before the other pets
    -- "wolf_vigor",          -- retired: role-based HP scaling and susceptibilities are in the companion templates
    "mend_pet",
    "boar_companion",
    "tiger_companion",
    -- "v_heavy_hitter_tuning",   -- parked: vanilla Heavy Hitter until the balancing pass (docs/PRE-RELEASE.md release to-do 5)
    "full_belly",
    "catch_breath",          -- Fresh Air
    "spellblade",
    "quick_roll",
    "consecrated_parry",     -- Consecrated Ground
    "riposte",
    "momentum",
    "cleave",
    "maim",
    "sunder",
    -- Fortified chain: no stagger during heavy attacks / light attacks / dodges + tools
    "lightly_fortified",
    "heavily_fortified",
    "steady_footing",
    "second_wind",
    -- Barbarian duo: melee damage / attack speed per missing Health
    "cornered_beast",
    "indomitable",
    -- Recovery + Rapid Recovery: Constitution regeneration, the melee Water Aura
    "recovery",
    "rapid_recovery",
    "dagger_lunge",
    "scavenger_bane",        -- slug vs_scavenger
    "arrow_burst_simple",    -- Splinter Shot: owns the burst templates, so before arrow_burst
    "arrow_burst",
    "evasion_lunge",
    "persistent_caster",     -- Concentration
    "echoing_throwables",
    "marshwalker",
    "far_shot",
    "snowwalker",
    "glider_turn",           -- Aerobatics
    -- "grabbing_hook",         -- parked: startup crash with the enemy anchors (file deleted; git 520fc7b)
    "hook_dash",             -- Giant Slayer Hook
    "v_begone",
    "v_kick",
    "v_sneak_attack",
    "v_shockwave",
    "v_power_parry",
    -- "v_venomous_blades",  -- parked: research placeholder (docs/skills/v-venomous-blades.md)
    "flurry",
    "dice_and_slice",
    "steady_aim",
    "arcane_charge",
    "combat_medicine",
    "death_from_above",
    "point_blank",
    "artillery",             -- the mirror of Point Blank; wins over it
    "quickdraw",
    "versatile_combatant",
    -- the elemental school (lib/elemental_effects.lua)
    "elemental_ice",         -- Cryomancy
    "elemental_poison",      -- Venomancy
    "elemental_fire",        -- Pyromancy
    "elemental_lightning",   -- Electromancy
    "flame_protect_me",
    "sapper",                -- its crater swap sits in echoing_throwables' blast copies
    "bards_melody",
    "night_song",
    "wandweaving",
    "long_throw",
    "fancy_footwork",
    "drenched_dog",          -- after vanilla Wet Dog / Soaked Dog
}
