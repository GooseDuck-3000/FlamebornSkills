-- Wolf Companion (Neutral node, Beastmaster capstone): ONE permanent wolf ally of the player's level, the Balanced pet
-- of the trio (Boar = Tank, Wolf = Balanced, Tiger = DPS; docs/data/enemy-stats.md "Current values"). VERIFIED.
-- Skill key (default G) with a bow in hand: out of combat and no companion -> summon; companion alive and out of combat ->
-- recall (put in front of the player); a second recall within 5 s dismisses it.
-- Docs: docs/flameborn-skills/skills/wolf-companion.md
--
-- Shared companion machinery: node_program, shared_buffs, pet_program (wolf_ai), whistle_sound,
-- call_fx_template (howl_fx), and ASSIST_SET live in lib/pets.lua and are hosted here so every shared GUID keeps the
-- "wolf_companion" slug. Wolf stands down when Boar or Tiger Companion is owned.
local ids = require("lib.ids")
local pets = require("lib.pets")

local SLUG = pets.SLUG
local VENOMOUS_BLADES = 1985702775
local TOTEM_FIRE = "a5035522-fa03-4b5c-874a-24ea87a0e405"        -- Base_Prop_Player_Ally_Totem_Projectile_Fire
local SPAWN_VFX = "9852b802-6210-4122-82f6-d2bf5e0c277a"         -- VFX_Player_Companion_Skeleton_GemOfNecromancy_Spawn
local SKELETON_SPELL_1 = "3fce9d9b-fc72-4400-afbe-d966a062b27d"  -- Player_Companion_Lesser_Skeleton_Weakling_Necromancy_Spell_1
-- The wild wolf (devscan; docs/flameborn-skills/skills/wolf-companion.md)
local WOLF_TEMPLATE, WOLF_NAME = "54c99a9f-d6d1-4cd9-84bb-dd001915ca98", "Enemy_Wildbeast_Wolf_hook_AG2"
local BEHAVIOR = "keen::ecs::Enemy01BehaviorState"
local LOCO = "keen::ecs::Locomotion"
local WOLF_ARSENAL = "3455f88c-a026-41f3-823e-c63c7a7112a4"
local WOLF_BITE = "1768f0a1-e567-4e0e-9e33-39fd7ec68972"
local WOLF_LUNGE = "30feadfa-7153-4db2-a996-aee4a766a236"
local ARSENAL = ids.guid_for(SLUG .. ":wolf:arsenal")   -- build/arsenals.lua guid_for("<slug>:<name>")
local TS = "targetSelectionSetup.parameters."

-- vanilla permanent companion AI values (Hollow Wretch); false = wild wolf values.
local COMPANION_AI = true
local function by_ai(companion, before) if COMPANION_AI then return companion end return before end
-- stop clinging at enemy feet (engaged 3 m, dead zone 1.2 m, flanking 3-6 s).
local CLING_FIX = true
local function by_cling(fixed, before) if CLING_FIX then return fixed end return before end
-- attack what the player attacks (damageTaken target-selection weight).
local ASSIST_TARGET = true
local TARGET_SWITCHING = false
local TARGET_SWITCH_SET = {
    { component = BEHAVIOR, path = TS .. "angle.fadeOutSpeed", value = 1 },
    { component = BEHAVIOR, path = TS .. "closestDistance.fadeOutSpeed", value = 1 },
    { component = BEHAVIOR, path = TS .. "damageDealtToMe.fadeOutSpeed", value = 1 },
    { component = BEHAVIOR, path = TS .. "freeAttackSlots.fadeOutSpeed", value = 1 },
    { component = BEHAVIOR, path = TS .. "healing.fadeOutSpeed", value = 1 },
    { component = BEHAVIOR, path = TS .. "isInSight.fadeOutSpeed", value = 1 },
    { component = BEHAVIOR, path = TS .. "isPlayer.fadeOutSpeed", value = 1 },
    { component = BEHAVIOR, path = TS .. "targetsMe.fadeOutSpeed", value = 1 },
    { component = BEHAVIOR, path = TS .. "damageDealtToMe.weight", value = 1 },
    { component = BEHAVIOR, path = TS .. "closestDistance.weight", value = 3 },
    { component = BEHAVIOR, path = "aggroSetup.preferTargetsWithLessAttackers", value = true },
    { component = BEHAVIOR, path = "combatSetup.minAttackDuration.value", value = 3000000000 },   -- 3 s
}
local ZERO_GUID = "00000000-0000-0000-0000-000000000000"
local SEC, TESTING = pets.SEC, pets.TESTING
local BOAR_NODE = ids.node_guid("boar_companion")   -- Boar Companion overrides the wolf (id_guid node)
local TIGER_NODE = ids.node_guid("tiger_companion") -- Tiger Companion overrides Wolf & Boar
local concat = pets.concat

return {
    slug = SLUG,
    node = {
        class = "Neutral",
        type = "ActiveSkill",      -- big node with its own icon (passives draw none), as Boar Companion
        clone_of = VENOMOUS_BLADES, clone_expect = "Venomous Blades",
        cost = 4, max_level = 0,
        icon_files = {
            -- styled _small pair (100x110 each)
            active = { file = "assets/icons/Companion_wolf_icon_styled_small.png", width = 100, height = 110 },
            inactive = { file = "assets/icons/Companion_wolf_icon_styled_small_inactive.png", width = 100, height = 110 },
        },
        name = { En_Us = "Wolf Companion" },
        description = { En_Us = "With a <b>Bow</b> in hand, press the <b>Skill key</b> (default G) out of combat "
            .. "to summon a <b>Wolf</b> of your level that fights at your side. Press it again out of combat to "
            .. "call your wolf to you. Call it twice within 5 seconds to send it away. You can only have one companion.\n\n<b>Cooldown:</b> "
            .. (TESTING and "20 seconds (test value)" or "60 seconds") .. " after each summon, shared by all companions. "
            .. "The wolf leaves when you leave the world." },
        -- shared companion buffs, pet AI program, whistle sound, and call FX live in lib/pets.lua
        -- (hosted under wolf_companion so all GUIDs remain unchanged).
        extra_buffs = pets.shared_buffs(),
        -- attention -1.0 on top of the 1.0 the copied component starts at: total 0, level with the player (whose own is 0)
        -- (the Boar draws attention at 0.8, the Tiger avoids it at -0.25)
        programs = { pets.pet_program({ name = "wolf_ai", hp_flat = 380, hp_per_lvl = 96, taunt_hex = "000080bf" }) },
        program = pets.node_program({ template = "template:wolf", vfx = pets.CALL_FX, stand_down = { BOAR_NODE, TIGER_NODE } }),
        arsenals = {
            { name = "wolf", source = WOLF_ARSENAL, keep = { WOLF_BITE, WOLF_LUNGE },
                set = {
                    -- lunge equally preferred to bite (1 vs 1); lunge allowed from 0 m
                    { attack = WOLF_BITE, path = "description.selectionChance", value = 1 },
                    { attack = WOLF_LUNGE, path = "selectionConstrain[1].value.min", value = 0 },
                    { attack = WOLF_LUNGE, path = "description.selectionChance", value = 1 },
                    { attack = WOLF_LUNGE, path = "description.combatTargetChangeMode",
                        value = "SelectClosestCombatTarget" },
                    -- reach raised archers and plants up to 3.4 m above or below (vanilla 1 m)
                    { attack = WOLF_BITE, path = "description.maxVerticalRange", value = 3.4 },
                    { attack = WOLF_LUNGE, path = "description.maxVerticalRange", value = 3.4 },
                } },
        },
        sounds = pets.whistle_sound(),
        templates = {
            pets.call_fx_template(),
            {
                name = "wolf", source = WOLF_TEMPLATE, expect_name = WOLF_NAME,
                -- an ally is no target for the grappling hook (docs/mechanics/hookshot.md Fact 19)
                remove = { "keen::ecs::HookShotAnchorSubEntity" },
                set = concat(TARGET_SWITCHING and TARGET_SWITCH_SET or {}, ASSIST_TARGET and pets.ASSIST_SET or {},
                    pets.role_stats({
                        health_scale = 0.90,
                        stamina_scale = 0.50,
                        damage_base = 0.60,
                        -- Balanced: Phys 0.7, Elem 0.8, Fog 0.25, Poison 0.8
                        susceptibilities = { 0, 0.7, 1, 1, 1, 0, 0, 0, 0.8, 1, 1, 0, 0.8, 0, 1, 1, 0.25, 1, 1 },
                    }), {
                    { component = "keen::ecs::Faction", field = "faction", value = "PlayerAlly" },
                    -- no loot (rat lessons: loot table, slot counts and the death sequence all drop loot)
                    { component = "keen::ecs::RandomLoot", field = "disableRandomLoot", value = true, optional = true },
                    { component = "keen::ecs::RandomLoot", field = "defaultLabels", value = ZERO_GUID, optional = true },
                    { component = "keen::ecs::RandomLootSlotCount", field = "slotsMin", value = 0, optional = true },
                    { component = "keen::ecs::RandomLootSlotCount", field = "slotsMax", value = 0, optional = true },
                    { component = "keen::ecs::Actor", field = "deathSequence", value = ZERO_GUID },
                    { component = "keen::ecs::Actor", path = "deathSequenceId.value", value = 0 },
                    { component = "keen::ecs::Actor", field = "deathSequenceWaitsForGroundedState", value = false,
                        optional = true },
                    { component = BEHAVIOR, path = "enabledFeatures", value = { "UseThreatSystem", "Move",
                        "Prowl", "Rotate", "RotateWhileStanding", "Roaming", "ReturnHome", "Combat", "Run", "IdleTurn",
                        "MoveToMarker", "Investigate" }, optional = true },
                    { component = BEHAVIOR, path = "guardSetup.canGuardPlayer", value = false, optional = true },
                    { component = BEHAVIOR, path = "guardSetup.guardParent", value = true, optional = true },
                    { component = BEHAVIOR, path = "callForHelpSequence", value = ZERO_GUID, optional = true },
                    { component = BEHAVIOR, path = "tauntSetup.tauntChance", value = 0, optional = true },
                    { component = BEHAVIOR, path = "tauntSetup.tauntSequence", value = ZERO_GUID, optional = true },
                    { component = BEHAVIOR, path = "dodgingSetup.isEnabled", value = not COMPANION_AI, optional = true },
                    { component = BEHAVIOR, path = "flankingSetup.isEnabled", value = by_cling(true, not COMPANION_AI),
                        optional = true },
                    { component = BEHAVIOR, path = "flankingSetup.minCooldown.value", value = 3 * SEC, optional = true },
                    { component = BEHAVIOR, path = "flankingSetup.maxCooldown.value", value = 6 * SEC, optional = true },
                    { component = "keen::ecs::EnemyArsenalReference", field = "arsenal", value = ARSENAL },
                    { component = BEHAVIOR, path = "combatSetup.preferedDistanceEngaged",
                        value = by_cling(3.0, by_ai(1.75, 3.5)) },
                    -- CLING_FIX (wild wolf, Wretch and boar 0.25 / 0.5; Sabertooth 1.5 / 0.5)
                    { component = BEHAVIOR, path = "combatSetup.walkStartDistance", value = by_cling(1.2, 0.25) },
                    { component = BEHAVIOR, path = "combatSetup.preferedDistanceEngagedVariation", value = 0.5 },
                    -- COMPANION_AI (vanilla wolf values in by_ai's second place)
                    { component = BEHAVIOR, path = "combatSetup.preferedDistance", value = by_ai(4, 7.5) },
                    { component = BEHAVIOR, path = "combatSetup.preferedDistanceVariation", value = by_ai(1.5, 1.6) },
                    { component = BEHAVIOR, path = "combatSetup.maxNonPlayerTargetDistance", value = by_ai(20, 50) },
                    { component = BEHAVIOR, path = "aggroSetup.viewRange", value = by_ai(20, 25) },
                    { component = BEHAVIOR, path = "aggroSetup.aggroRangeWhileMoving", value = by_ai(0, 4) },
                    { component = BEHAVIOR, path = "combatCommitmentSetup.view.range", value = by_ai(20, 25) },
                    { component = BEHAVIOR, path = "prowlSetup.minProwlDistance", value = by_ai(0, 10) },
                    { component = BEHAVIOR, path = "prowlSetup.maxProwlDistance", value = by_ai(0, 18) },
                    { component = BEHAVIOR, path = "prowlSetup.minProwlDuration.value", value = by_ai(2, 5) * SEC },
                    { component = BEHAVIOR, path = "prowlSetup.maxProwlDuration.value", value = by_ai(8, 20) * SEC },
                    -- two-gear follow (guardSetup uses Patrol[9]/Walk[4] + Run[5] only, never Sprint[6]):
                    -- Walk[4]/Patrol[9] 4.8 (matches player normal Run), Run[5] 8.4 (matches player Sprint), Sprint[6] 16.8
                    { component = "keen::ecs::Movement", path = "dataStorage", value = { 0, 1, 0.5, 4.8, 8.4, 16.8, 2.3, 0,
                        4.8, 3.6, 1, 1, 2, 3.5, 2, 3.5, 1, 1 }, optional = true },
                    -- 30 / 40 / 30: higher acceleration (55 / 80 / 55) sharpened close-range snaps
                    { component = LOCO, path = "springAccelerationConfig.velocityDefault.maxRunAcceleration", value = 30, optional = true },
                    { component = LOCO, path = "springAccelerationConfig.velocityDefault.maxSprintAcceleration", value = 40, optional = true },
                    { component = LOCO, path = "springAccelerationConfig.velocityDefault.maxBrakingDeceleration", value = 30, optional = true },
                    { component = LOCO, path = "accelerationConfig.maxRunAcceleration", value = 30, optional = true },
                    { component = LOCO, path = "accelerationConfig.maxSprintAcceleration", value = 40, optional = true },
                    -- off: pet_turn.cpp aligns yaw to horizontal velocity (avoids braking in sharp turns)
                    { component = "keen::ecs::SteeringLocomotion", path = "slowDownIfMovementAngleIsTooBig", value = false, optional = true },
                    -- SteeringAgent.priority 0 -> 1, so steering_look_ahead/separation skip priority-0 player
                    { component = "keen::ecs::SteeringAgent", field = "priority", value = 1, optional = true },
                    -- maxMovementAngleDefault/Roaming 5 -> 12 deg (~67 -> ~160 deg/s smooth turn rate at 30 accel)
                    { component = BEHAVIOR, path = "movementSetup.maxMovementAngleDefault", value = 12, optional = true },
                    { component = BEHAVIOR, path = "movementSetup.maxMovementAngleRoaming", value = 12, optional = true },
                    -- follow the player directly, not a swinging 45-deg offset point while moving
                    { component = BEHAVIOR, path = "guardSetup.useTargetOffsetsWhileTargetIsMoving", value = false, optional = true },
                    -- two-gear hysteresis (guardStart 4.5 enters Walk 4.8 for normal Run; runStart 6.5 / runEnd 3.5 shifts to Run 8.4 for Sprint)
                    { component = BEHAVIOR, path = "combatSetup.runStartDistance", value = 6.5, optional = true },
                    { component = BEHAVIOR, path = "combatSetup.runEndDistance", value = 3.5, optional = true },
                    { component = BEHAVIOR, path = "guardSetup.startDistance", value = 4.5 },
                    { component = BEHAVIOR, path = "guardSetup.targetDistance", value = 2 },
                    { component = BEHAVIOR, path = "guardSetup.maxArriveDistance", value = 1.5 },
                }),
                add = {
                    { from = SKELETON_SPELL_1, component = "keen::ecs::EnemyTargetSelectionBonus" },
                    { from = TOTEM_FIRE, component = "keen::ecs::SpawnEntityOnDestroy",
                        set = { spawnEntity = SPAWN_VFX } },
                    { from = TOTEM_FIRE, component = "keen::ecs::Impact",
                        set = { program = pets.PET_PROGRAM, ["programId.value"] = tonumber(ids.guid_hash(pets.PET_PROGRAM)) } },
                },
            },
        },
    },
}
