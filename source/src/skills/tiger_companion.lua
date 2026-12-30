-- Tiger Companion (Neutral node; a Sabertooth): the DPS companion of the pet trio (Boar = Tank, Wolf = Balanced,
-- Tiger = DPS; docs/data/enemy-stats.md "Current values"). VERIFIED.
--
-- Summoned like the Wolf and Boar (Skill key, bow in hand, out of combat). Tiger Companion overrides both Boar and Wolf
-- when owned (Wolf and Boar stand down in lib/pets.lua).
-- Built from Enemy_Wildbeast_Sabertooth (50b96064) with Hollow Wretch AI and the Wolf/Boar movement baseline (CLING_FIX,
-- pet_turn.cpp movement/turning, maxVerticalRange 3.4 m, ASSIST_SET) and DPS role scaling:
--   * healthScaleFactor = 0.60, staminaScaleFactor = 0.30, Health_Max_Base * (1 + 0.01*L) + (270 + 72*L)
--   * DamageMod_Base = 1.00 (1-hit Cut attacks -> 1,000 at L50), smoothstep S-curve 0.35 -> 1.00 over L1..L50
--   * Susceptibilities: Physical 1.0, Elemental 1.0, Fire 0.5 (wild sabertooth trait), Fog 0.25, Poison 1.0
--   * EnemyTargetSelectionBonus: -0.25 in total (enemies prefer the player over the Tiger)
-- Docs: docs/flameborn-skills/skills/tiger-companion.md
-- Built to the performance best practice (`docs/mechanics/core-architecture.md#performance-design`, 2026-11-24).
local ids = require("lib.ids")
local pets = require("lib.pets")

local VENOMOUS_BLADES = 1985702775
local TOTEM_FIRE = "a5035522-fa03-4b5c-874a-24ea87a0e405"       -- Base_Prop_Player_Ally_Totem_Projectile_Fire
local SPAWN_VFX = "9852b802-6210-4122-82f6-d2bf5e0c277a"        -- VFX_Player_Companion_Skeleton_GemOfNecromancy_Spawn
local WRETCH = "d6d858ec-8df0-40e1-9aac-250558ff304e"           -- Hollow Wretch (EnemyTargetSelectionBonus source)
local WOLF_HEAVY = "f6a96b72-6da4-4e04-ab62-40e8d0feeac7"       -- Enemy_Wildbeast_Wolf_Heavy (ScaleComponent source)
local TIGER_TEMPLATE, TIGER_NAME = "50b96064-3ffc-47a2-8c7d-1d592a3c459c", "Enemy_Wildbeast_Sabertooth"
local TIGER_ARSENAL = "40a7a246-1c1c-4361-8ec6-7e87e981c562"
local TIGER_ATTACK_FAR = "fb261076-1426-4ad2-82a1-eaf792a5bcd0"    -- 3-6.5 m pounce (e22bf248, 1x Cut)
local TIGER_ATTACK_CLOSE = "a1826776-1ae7-448d-9f25-1348caf5d404"  -- 0-3.5 m close (fc2b25f8, 1x Cut)
local ARSENAL = ids.guid_for("tiger_companion:tiger:arsenal")
local TIGER_AI = ids.guid_for("tiger_companion:tiger_ai")
local BEHAVIOR = "keen::ecs::Enemy01BehaviorState"
local LOCO = "keen::ecs::Locomotion"
local ZERO_GUID = "00000000-0000-0000-0000-000000000000"
local SEC = pets.SEC
local concat = pets.concat

local function b(path, value) return { component = BEHAVIOR, path = path, value = value, optional = true } end

return {
    slug = "tiger_companion",
    node = {
        class = "Neutral",
        type = "ActiveSkill",
        clone_of = VENOMOUS_BLADES, clone_expect = "Venomous Blades",
        id_guid = true,             -- Wolf and Boar node programs check it (stand down)
        cost = 4, max_level = 0,
        icon_files = {
            -- docs/flameborn-skills/icons/companion-cat.md: styled dex-green / inactive gray pair (105x110 each)
            active = { file = "assets/icons/Companion_cat_icon_styled.png", width = 105, height = 110 },
            inactive = { file = "assets/icons/Companion_cat_icon_styled_inactive.png", width = 105, height = 110 },
        },
        name = { En_Us = "Tiger Companion" },
        description = { En_Us = "With a <b>Bow</b> in hand, press the <b>Skill key</b> (default G) out of combat to summon a "
            .. "<b>Sabertooth</b> of your level that deals high cutting damage while drawing less enemy attention than you. "
            .. "Press it again out of combat to call your companion to you. Call it twice within 5 seconds to send it away. You can only have one companion.\n\n"
            .. "<b>Cooldown:</b> 60 seconds after each summon, shared by all companions. The sabertooth leaves when you leave the world." },
        programs = { pets.pet_program({ name = "tiger_ai", hp_flat = 270, hp_per_lvl = 72, taunt_hex = "0000a0bf" }) },
        program = pets.node_program({ template = "template:tiger", vfx = pets.CALL_FX }),
        arsenals = {
            { name = "tiger", source = TIGER_ARSENAL, keep = { TIGER_ATTACK_FAR, TIGER_ATTACK_CLOSE }, keep_behaviors = {},
                set = {
                    { attack = TIGER_ATTACK_FAR, path = "description.maxVerticalRange", value = 3.4 },
                    { attack = TIGER_ATTACK_CLOSE, path = "description.maxVerticalRange", value = 3.4 },
                } },
        },
        templates = {
            {
                name = "tiger", source = TIGER_TEMPLATE, expect_name = TIGER_NAME,
                -- an ally is no target for the grappling hook (docs/mechanics/hookshot.md Fact 19)
                remove = { "keen::ecs::HookShotAnchorSubEntity" },
                set = concat(pets.ASSIST_SET, pets.role_stats({
                    health_scale = 0.60,
                    stamina_scale = 0.30,
                    damage_base = 1.00,
                    -- Phys 1.0, Elem 1.0, Fire 0.5 (wild sabertooth trait; fire damage is rare), Fog 0.25, Poison 1.0, Ice 1.0
                    susceptibilities = { 0, 1, 1, 1, 1, 0, 0, 0, 1, 1, 1, 0, 1, 0, 1, 0.5, 0.25, 1, 1 },
                }), {
                    { component = "keen::ecs::Faction", field = "faction", value = "PlayerAlly" },
                    { component = "keen::ecs::RandomLoot", field = "disableRandomLoot", value = true, optional = true },
                    { component = "keen::ecs::RandomLoot", field = "defaultLabels", value = ZERO_GUID, optional = true },
                    { component = "keen::ecs::RandomLootSlotCount", field = "slotsMin", value = 0, optional = true },
                    { component = "keen::ecs::RandomLootSlotCount", field = "slotsMax", value = 0, optional = true },
                    { component = "keen::ecs::Actor", field = "deathSequence", value = ZERO_GUID },
                    { component = "keen::ecs::Actor", path = "deathSequenceId.value", value = 0 },
                    { component = "keen::ecs::Actor", field = "deathSequenceWaitsForGroundedState", value = false,
                        optional = true },
                    { component = "keen::ecs::EnemyArsenalReference", field = "arsenal", value = ARSENAL },
                    b("enabledFeatures", { "UseThreatSystem", "Move", "Prowl", "Rotate", "Roaming", "ReturnHome", "Combat",
                        "Run", "IdleTurn", "SearchForCover", "MoveToMarker", "Investigate" }),
                    b("aggroSetup.aggroRangeWhileMoving", 0),
                    b("aggroSetup.viewRange", 20),
                    b("combatCommitmentSetup.view.range", 20),
                    b("callForHelpSetup.radius", 20),
                    b("callForHelpSequence", ZERO_GUID),
                    b("combatSetup.combatRotationSpeedFactor", 1),
                    b("combatSetup.maxNonPlayerTargetDistance", 20),
                    b("combatSetup.preferedDistance", 4),
                    b("combatSetup.preferedDistanceVariation", 1.5),
                    b("combatSetup.preferedDistanceEngaged", 3.0),
                    b("combatSetup.preferedDistanceEngagedVariation", 0.5),
                    b("combatSetup.walkStartDistance", 1.2),
                    -- two-gear hysteresis (guardStart 4.5 enters Walk 4.8 for normal Run; runStart 6.5 / runEnd 3.5 shifts to Run 8.4 for Sprint)
                    b("combatSetup.runStartDistance", 6.5),
                    b("combatSetup.runEndDistance", 3.5),
                    b("dodgingSetup.isEnabled", false),
                    b("flankingSetup.isEnabled", true),
                    b("flankingSetup.minCooldown.value", 3 * SEC),
                    b("flankingSetup.maxCooldown.value", 6 * SEC),
                    b("guardSetup.canGuardPlayer", false),
                    b("guardSetup.guardParent", true),
                    b("guardSetup.useTargetOffsetsWhileTargetIsMoving", false),
                    b("movementSetup.defaultMoveTypes", { "Move", "MoveOnWaterGround" }),
                    -- maxMovementAngleDefault/Roaming 5 -> 12 deg (~67 -> ~160 deg/s smooth turn rate at 30 accel)
                    b("movementSetup.maxMovementAngleDefault", 12),
                    b("movementSetup.maxMovementAngleRoaming", 12),
                    b("openDoorSetup.canOpenDoors", true),
                    b("patrolSetup.patrolPauseMin.value", 10 * SEC),
                    b("patrolSetup.patrolPauseMax.value", 15 * SEC),
                    b("prowlSetup.minProwlDistance", 0),
                    b("prowlSetup.maxProwlDistance", 0),
                    b("prowlSetup.minProwlDuration.value", 2 * SEC),
                    b("prowlSetup.maxProwlDuration.value", 8 * SEC),
                    b("roamingSetup.minStartDuration.value", 3 * SEC),
                    b("roamingSetup.maxStartDuration.value", 10 * SEC),
                    b("tauntSetup.tauntChance", 0),
                    b("tauntSetup.tauntSequence", ZERO_GUID),
                    b("turnSetup.minIdleTurnAngle", 40),
                    b("turnSetup.minSmallTurnAngle", 20),
                    b("guardSetup.startDistance", 4.5),
                    b("guardSetup.targetDistance", 2),
                    b("guardSetup.maxArriveDistance", 1.5),
                    -- two-gear follow (guardSetup uses Patrol[9]/Walk[4] + Run[5] only, never Sprint[6]):
                    -- Walk[4]/Patrol[9] 4.8 (matches player normal Run), Run[5] 8.4 (matches player Sprint), Sprint[6] 16.8; friction = 1.
                    { component = "keen::ecs::Movement", path = "dataStorage", value = { 0, 1, 0.5, 4.8, 8.4, 16.8, 2.3, 0,
                        4.8, 3.6, 1, 1, 2, 3.5, 2, 3.5, 1, 1 }, optional = true },
                    { component = LOCO, path = "accelerationConfig.groundFrictionSusceptibility", value = 1, optional = true },
                    { component = LOCO, path = "springAccelerationConfig.velocityDefault.maxRunAcceleration", value = 30, optional = true },
                    { component = LOCO, path = "springAccelerationConfig.velocityDefault.maxSprintAcceleration", value = 40, optional = true },
                    { component = LOCO, path = "springAccelerationConfig.velocityDefault.maxBrakingDeceleration", value = 30, optional = true },
                    { component = LOCO, path = "accelerationConfig.maxRunAcceleration", value = 30, optional = true },
                    { component = LOCO, path = "accelerationConfig.maxSprintAcceleration", value = 40, optional = true },
                    { component = "keen::ecs::SteeringLocomotion", path = "slowDownIfMovementAngleIsTooBig", value = false, optional = true },
                    -- SteeringAgent.priority 0 -> 1, so steering_look_ahead/separation skip priority-0 player
                    { component = "keen::ecs::SteeringAgent", field = "priority", value = 1, optional = true },
                }),
                add = {
                    { from = TOTEM_FIRE, component = "keen::ecs::SpawnEntityOnDestroy", set = { spawnEntity = SPAWN_VFX } },
                    { from = TOTEM_FIRE, component = "keen::ecs::Impact",
                        set = { program = TIGER_AI, ["programId.value"] = tonumber(ids.guid_hash(TIGER_AI)) } },
                    { from = WRETCH, component = "keen::ecs::EnemyTargetSelectionBonus" },
                    -- shrink the Sabertooth ~28% to Wolf size via ScaleComponent.uniformScale
                    { from = WOLF_HEAVY, component = "keen::ecs::ScaleComponent", set = { uniformScale = 0.72 } },
                },
            },
        },
    },
}
