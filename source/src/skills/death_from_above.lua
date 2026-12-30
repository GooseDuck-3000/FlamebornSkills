-- Crash Down: Impact (Warrior node; slug death_from_above)
-- Crash Down with a two-handed weapon or daggers hits in a 4 m blast instead of 2.4 m. One node, one level: no level gate
-- exists in item entries or windows (docs/flameborn-skills/skills/death-from-above.md).
--
-- How (as Evasion Lunge, docs/flameborn-skills/skills/evasion-lunge.md), per Crash Down sequence: a copy whose three SpawnImpacts (the blast, hit
-- program 83b65cf4; Crash Down: Force's gates inside stay as they are) get a 4 m sphere collider (build/sequences.lua
-- `sphere_radius` + `jolt_hash`; docs/mechanics/area-hits.md#facts, "Crash Down's blast"). Three paths lead into Crash Down, all twinned:
--   * the airborne jump-attack Ability_* ItemInfo selected by WeaponCategoryType in sub_1402C7C80 (
--     docs/mechanics/skill-gating.md, "Jump attacks"): Ability_JumpAttack_CrashDown_2H_Greatsword (c41723c7) and
--     Ability_JumpAttack_CrashDown_2H_Hammer (a19c5087, shared by 2H hammers, great axes and 2H maces) and
--     Ability_JumpAttack_CrashDown_2H_Daggers (6b10c857);
--   * the slash-up's Primary window (gated by Crash Down Attack): a twin window gated by this node; the vanilla window forbids it;
--   * the weapon's own ItemInfo.sequences fallback entry (IsAboveTarget + IsAirborne_Falling, gated by Crash Down Attack): twinned and
--     vanilla forbids this node.
-- Two-handed (sequences.jsonl, OBSERVED): Greatsword e15e4cf9; Great Axe and Hammer share the Hammer's 52e9156c; Daggers 41e77e47.
-- The node belongs behind Crash Down Attack (the weapon fallback entry holds one requiredSkill, so owning this node alone would grant
-- it there; airborne sub_1402C7C80 checks Crash Down Attack in C++ first).
-- A flag node: no program. id_guid: the gates name the node by its GUID.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): data only.
local REBOUND = 2166505620
local CRASH_DOWN_ATTACK_GUID = "74fa6589-344f-41a6-a86d-edfced6487e0"    -- its GUID in the item entries and windows
local ABILITY_CRASHDOWN_GREATSWORD = "c41723c7-6ed9-4421-af50-6eb3136a3e9d"   -- Ability_JumpAttack_CrashDown_2H_Greatsword (wcType 10)
local ABILITY_CRASHDOWN_HAMMER     = "a19c5087-1ae0-4f48-88d0-c054bfa63b48"   -- Ability_JumpAttack_CrashDown_2H_Hammer (wcType 7,8,9)
local ABILITY_CRASHDOWN_DAGGERS    = "6b10c857-778a-4a61-8524-ef0204a2870e"   -- Ability_JumpAttack_CrashDown_2H_Daggers (wcType 13)
-- The blast reuses a vanilla sphere collider: a radius alone may be ignored if the shape comes from the collider's
-- `joltObjects` hash (build/sequences.lua sphere_radius + jolt_hash; docs/mechanics/area-hits.md#pitfalls). Each entry: a vanilla Combat
-- sphere whose other fields match Crash Down's (OBSERVED, exports), its hash, and the fields where it differs.
local COLLIDERS = {
    -- Explosion_Player_Tool_CritterCrawler_T5 (chase.jsonl): identical to Crash Down's but radius and hash
    [3.5] = { hash = 3663100562 },
    -- Explosion_Player_WeaponGem_MeteoricDescent (gems.jsonl): identical to Crash Down's but radius and hash
    [4] = { hash = 1117129202 },
    -- ammo 12f3cda4-c44d-4a09-bc76-749e40f1c60f (ammo.jsonl): also continuous (sphere and resolveMask)
    [7] = { hash = 1744623269, sphere_set = { continuous = true }, collider_set = { resolveMask = { "Continuous" } } },
}
local RADIUS = 4    -- vanilla 2.4; a 7 m eye test proved the bigger collider works (VERIFIED)
local C = COLLIDERS[RADIUS]

-- One Crash Down: copy with the bigger blast + gated twins. `name` is part of the copy's GUID: never change it.
local function variant(name, source, expect_name, ability_item, items, slash_up, slash_up_name)
    return {
        name = name, source = source, expect_name = expect_name,
        ability_items = { ability_item },
        items = items,
        source_skill = CRASH_DOWN_ATTACK_GUID,
        forbid_vanilla = true,
        set_events = { { event_type = "keen::actor::SpawnImpact", sphere_radius = RADIUS, jolt_hash = C.hash,
            sphere_set = C.sphere_set, collider_set = C.collider_set } },
        gated_windows = { { sequence = slash_up, expect_name = slash_up_name, trigger = "Primary", gate = CRASH_DOWN_ATTACK_GUID } },
    }
end

return {
    slug = "death_from_above",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        id_guid = true,
        cost = 3, max_level = 0,
        -- Planned place behind Crash Down Attack (2473, 3593): its link is in tuning/layout.lua.
        name = { En_Us = "Crash Down: Impact" },
        description = { En_Us = "Your <b>Crash Down</b> with a <b>two-handed weapon</b> or <b>daggers</b> hits enemies within " .. RADIUS .. " m instead of 2.4 m." },
        gated_sequences = {
            variant("greatsword", "e15e4cf9-4bd5-46c6-b79d-3778e108b218", "Attack_Player_Melee_Special_JumpAttack_CrashDown_Greatsword",
                ABILITY_CRASHDOWN_GREATSWORD, "build.greatsword_items",
                "22850529-ae7e-4c83-86b7-c14ac13b62b7", "Attack_Player_Melee_Special_JumpAttack_SlashUp_GreatSword"),
            variant("hammer_axe", "52e9156c-937e-4e7a-b21b-5a90a8788ceb", "Attack_Player_Melee_Special_JumpAttack_CrashDown_Hammer",
                ABILITY_CRASHDOWN_HAMMER, "build.two_handed_items",
                "95957675-8825-40b4-83b9-5b6b350630ad", "Attack_Player_Melee_Special_JumpAttack_SlashUp_Hammer"),
            -- daggers too
            variant("daggers", "41e77e47-dbf4-4e3c-b7e7-a731ece45cd7", "Attack_Player_Melee_Special_JumpAttack_CrashDown_Daggers",
                ABILITY_CRASHDOWN_DAGGERS, "build.dagger_items",
                "8b4fff26-4ec6-412d-8330-05a27d24620d", "Attack_Player_Melee_Special_JumpAttack_SlashUp_Daggers_new"),
        },
    },
}
