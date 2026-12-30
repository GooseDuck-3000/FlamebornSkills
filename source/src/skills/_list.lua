-- Skill files to load, in order. Add a new skill by creating skills/<name>.lua (or .toml: data only, lib/toml_skill.lua) and listing it here.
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
    -- "v_heavy_hitter_tuning",   -- parked: vanilla Heavy Hitter until the balancing pass (docs/flameborn-skills/balance.md)
    "full_belly",
    "catch_breath",          -- Fresh Air
    "spellblade",
    "quick_roll",
    "consecrated_parry",     -- Consecrated Ground
    "riposte",
    "spiked_shell",          -- blocked hits strike back
    "thrown_traps",          -- unlocks the Throwing Snap Trap (experimental)
    "murder_of_crows",       -- crows join the fight
    "conjuration_totems",    -- totems: more damage, longer life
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
    "grabbing_hook",         -- Grounding Hook (in testing)
    "feather_fall",          -- Levitation: Bee Sting for staves (in testing)
    "hook_dash",             -- Giant Slayer Hook
    "v_begone",
    "v_kick",
    "v_sneak_attack",
    "v_shockwave",
    "rapid_blink",           -- shorter Blink recovery
    "v_power_parry",
    "v_wet_dog", "v_soaked_dog", "v_wanderlust",   -- cost only
    "v_terror", "v_ranger", "v_fishermans_resolve", "v_swiftshot_sustenance", "v_echoing_explosives", "v_shrapnel_blast",
    "v_barbarians_path", "v_titan_edge", "v_heavy_hitter",   -- the two-handed weapon nodes
    -- "v_venomous_blades",  -- parked: research placeholder (docs/flameborn-skills/skills/v-venomous-blades.md)
    "flurry",
    "sidestep",              -- a dodge gives a Flurry stack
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
    -- "fire_evocation",        -- Fire Ball empowers and burns the caster, Fire Bolt can fire extra bolts (test build only)
    "breathing_technique",   -- stamina regeneration builds up faster
    "gust",                  -- A second Updraft in one flight, at half its strength
    "zealous_reserves",      -- Zealotry: maximum Mana raised by 10 % per level of the equipped ward's parry value (half with a shield), also with a staff in hand
    -- "frost_evocation",       -- every second Ice Bolt that hits the same enemy shatters for extra damage (test build only)
    -- "standing_melody",       -- Prototype: play instruments while standing (test build only)
    -- "moving_fireball",       -- You keep walking while you cast Fire Ball (test build only); parked
    -- "moving_fireball_full",  -- You keep moving while you cast Fire Ball, with its full body animation (test build only); parked
    -- "moving_fireball_early", -- Fire Ball as in the normal game, but you can move again once the shot is out (test build only); parked
}
