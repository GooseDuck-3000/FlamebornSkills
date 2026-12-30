-- Boar Companion (Neutral node): the Tank pet of the trio (Boar = Tank, Wolf = Balanced, Tiger = DPS;
-- docs/data/enemy-stats.md "Current values"). VERIFIED.
-- Docs: docs/flameborn-skills/skills/boar-companion.md
--
-- Summoned like the wolf (Skill key, bow in hand, out of combat), and on its own: no Wolf Companion needed. With both nodes
-- owned only the boar comes (Wolf Companion's node program stands down while this node is owned, lib/pets.lua).
-- Shared with the wolf (lib/pets.lua): the node program (summon, one pet, cooldown, attack marks), the buffs, the pet program
-- (recall, the dead-pet check, the enemy attention bonus; Mend Pet when owned) and ingame/wolf.lua; the boar's own copy
-- of the pet program (boar_ai) carries its health and attention.
--
-- The boar: a copy of Enemy_Wildbeast_Boar (body, animations, both attacks) with
-- the Hollow Wretch's behaviour values (field diff: docs/mechanics/templates-and-summons.md, "The Hollow Wretch against the wild
-- boar"): every plain Enemy01BehaviorState value, ActorRotation (constant-speed turning) and Locomotion (spring acceleration
-- off). Kept the boar's: animation GUIDs, bounding box, death cleanup. Faster (run, sprint +40 %), follows closer. Arsenal: both attacks, its
-- behaviours (flee, pack logic) dropped.
-- Built to the performance best practice (`docs/mechanics/core-architecture.md#performance-design`, 2026-11-24): data and
-- event-driven programs; Lua only on the key press and in the shared 250 ms pet module, nothing when no pet node is owned.
local ids = require("lib.ids")
local pets = require("lib.pets")

local VENOMOUS_BLADES = 1985702775
local TOTEM_FIRE = "a5035522-fa03-4b5c-874a-24ea87a0e405"       -- Base_Prop_Player_Ally_Totem_Projectile_Fire
local SPAWN_VFX = "9852b802-6210-4122-82f6-d2bf5e0c277a"        -- VFX_Player_Companion_Skeleton_GemOfNecromancy_Spawn
local WRETCH = "d6d858ec-8df0-40e1-9aac-250558ff304e"           -- Hollow Wretch (Player_Companion_Lesser_Skeleton_Weakling_Necromancy_Spell_4)
local BOAR_TEMPLATE, BOAR_NAME = "255fd8d9-4447-445d-8ffc-4d9dc0afdd16", "Enemy_Wildbeast_Boar"
local BOAR_ARSENAL = "4446add4-219f-4cee-8ba4-9ea2e9a3db49"
local BOAR_ATTACK_CLOSE = "f92a77db-b8ee-459a-88aa-ba4fd5a98c83"   -- 0-2 m, Initiate / Retaliate
local BOAR_ATTACK_REACH = "09ec3167-f34d-4352-939e-e44426a66f62"   -- 0-4 m
local ARSENAL = ids.guid_for("boar_companion:boar:arsenal")      -- build/arsenals.lua guid_for("<slug>:<name>")
local BOAR_AI = ids.guid_for("boar_companion:boar_ai")           -- Boar's own role-scaled AI program
local TIGER_NODE = ids.node_guid("tiger_companion")              -- Tiger overrides Boar
-- The charge and ledges: the boar's lunge has no hole check; the player's dagger heavy has keen::actor::AvoidHolesEvent
-- (holeCheckLength 0.5, minHoleDepth 0.75, abortWithMovementInput). Our lunge = the boar's plus that event over the whole
-- lunge; the charge attack plays it. With the dagger's 0.75 m the charge looped its first 0.2 s on slopes: the boar's Locomotion.avoidHolesConfig already avoids drops > 1.5 m everywhere; the event with
-- the dagger's 0.75 m made it stricter (slopes read as holes, ASSUMED). So the event OVERRIDES the entity's config
-- (overrideHolesConfig) with a depth no drop reaches: no hole check during the lunge (VERIFIED better around ledges).
local BOAR_LUNGE = "c4aa690e-1ce3-4c45-802e-0c5437eceffd"         -- Enemy_Wildlife_Boar_Attack_Lunge, 1.3 s
local DAGGER_HEAVY = "c1f2877e-5e00-4544-8fdf-50bc843ed34a"       -- Attack_Player_Melee_Heavy_Daggers_1_HitFlee (has the event)
local LUNGE = ids.guid_for("boar_companion:lunge:sequence")      -- build/sequences.lua copy: guid_for("<key>:sequence")
local BEHAVIOR = "keen::ecs::Enemy01BehaviorState"
local LOCO = "keen::ecs::Locomotion"
local ZERO_GUID = "00000000-0000-0000-0000-000000000000"
local SEC = pets.SEC
local concat = pets.concat

local function b(path, value) return { component = BEHAVIOR, path = path, value = value, optional = true } end

return {
    slug = "boar_companion",
    node = {
        class = "Neutral",
        type = "ActiveSkill",       -- big node with its own icon (passives draw none; vanilla e.g. Begone!)
        clone_of = VENOMOUS_BLADES, clone_expect = "Venomous Blades",   -- as Wolf Companion
        icon_files = {
            -- the user's styled _small pair (100x110 each)
            active = { file = "assets/icons/Companion_boar_icon_styled_small.png", width = 100, height = 110 },
            inactive = { file = "assets/icons/Companion_boar_icon_styled_small_inactive.png", width = 100, height = 110 },
        },
        id_guid = true,             -- Wolf Companion's node program checks it (stand down)
        cost = 4, max_level = 0,
        name = { En_Us = "Boar Companion" },
        description = { En_Us = "With a <b>Bow</b> in hand, press the <b>Skill key</b> (default G) out of combat to summon a "
            .. "<b>Boar</b> of your level that fights at your side and draws enemies to itself. Press it again out of combat "
            .. "to call your boar to you. Call it twice within 5 seconds to send it away. You can only have one companion.\n\n"
            .. "<b>Cooldown:</b> 60 seconds after each summon, shared by all companions. The boar leaves when you leave the world." },
        -- the shared summon effect with the whistle (SPAWN_VFX has no sound)
        -- attention -0.2 on top of the 1.0 the copied component starts at: total 0.8, above the player (0) and the Wolf (0),
        -- so enemies lean towards the boar (the tank) without ignoring the player
        programs = { pets.pet_program({ name = "boar_ai", hp_flat = 560, hp_per_lvl = 140, taunt_hex = "cdcc4cbe" }) },
        program = pets.node_program({ template = "template:boar", vfx = pets.CALL_FX, stand_down = TIGER_NODE }),
        sequence_copies = {
            { name = "lunge", source = BOAR_LUNGE, expect_name = "Enemy_Wildlife_Boar_Attack_Lunge",
                add_events = { {
                    from = DAGGER_HEAVY, event_type = "keen::actor::AvoidHolesEvent", time_ns = 0,
                    set = { duration = { value = 1300000000 }, abortWithMovementInput = false,
                        overrideHolesConfig = true, minHoleDepth = 1000,   -- ignore ledges during the charge
                        requiredEntityTag = "00000000-0000-0000-0000-000000000000" },
                } } },
        },
        arsenals = {
            -- both attacks; no behaviours (vanilla: flee below 14 % Health, pack logic, the flee idles); the charge
            -- plays our lunge (with AvoidHolesEvent); maxVerticalRange 3.4 m on both attacks (Wolf parity, issue 15)
            { name = "boar", source = BOAR_ARSENAL, keep = { BOAR_ATTACK_CLOSE, BOAR_ATTACK_REACH }, keep_behaviors = {},
                set = {
                    { attack = BOAR_ATTACK_REACH, path = "description.actionSequence", value = LUNGE },
                    { attack = BOAR_ATTACK_CLOSE, path = "description.maxVerticalRange", value = 3.4 },
                    { attack = BOAR_ATTACK_REACH, path = "description.maxVerticalRange", value = 3.4 },
                } },
        },
        templates = {
            {
                name = "boar", source = BOAR_TEMPLATE, expect_name = BOAR_NAME,
                -- an ally is no target for the grappling hook (docs/mechanics/hookshot.md Fact 19)
                remove = { "keen::ecs::HookShotAnchorSubEntity" },
                set = concat(pets.ASSIST_SET, pets.role_stats({
                    health_scale = 1.30,
                    stamina_scale = 1.00,
                    damage_base = 0.45,
                    -- Tank: Phys 0.5 (Blunt 0.6, Pierce 1.0), Elem 0.6, Fog 0.25, Poison 0.6
                    susceptibilities = { 0, 0.5, 1, 1, 0.6, 0, 0, 0, 0.6, 1, 1, 0, 0.6, 0, 1, 1, 0.25, 1, 1 },
                }), {
                    -- a pet: an ally, no loot, its own attacks (the rat and wolf lessons: loot table, slot counts and the
                    -- death sequence all drop loot)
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
                    -- the Hollow Wretch's behaviour (its values; boar's in comments) + Wolf parity (CLING_FIX,
                    -- movement/turning baseline for pet_turn.cpp, guardSetup, defensive sequence clears)
                    b("enabledFeatures", { "UseThreatSystem", "Move", "Prowl", "Rotate", "Roaming", "ReturnHome", "Combat",
                        "Run", "IdleTurn", "SearchForCover", "MoveToMarker", "Investigate" }),   -- Wretch's, without UseTaunt and
                                                                                                 -- CallForHelp (skeleton animations)
                    b("aggroSetup.aggroRangeWhileMoving", 0),            -- 4
                    b("aggroSetup.viewRange", 20),                       -- 25
                    b("combatCommitmentSetup.view.range", 20),           -- 25
                    b("callForHelpSetup.radius", 20),                    -- 35
                    b("callForHelpSequence", ZERO_GUID),
                    b("combatSetup.combatRotationSpeedFactor", 1),       -- 1.25
                    b("combatSetup.maxNonPlayerTargetDistance", 20),     -- 50
                    b("combatSetup.preferedDistance", 4),                -- 7.5
                    b("combatSetup.preferedDistanceVariation", 1.5),     -- 1.6
                    b("combatSetup.preferedDistanceEngaged", 3.0),       -- CLING_FIX (boar 1.75)
                    b("combatSetup.preferedDistanceEngagedVariation", 0.5),
                    b("combatSetup.walkStartDistance", 1.2),             -- CLING_FIX (boar 0.25)
                    -- two-gear hysteresis (guardStart 4.5 enters Walk 4.8 for normal Run; runStart 6.5 / runEnd 3.5 shifts to Run 8.4 for Sprint)
                    b("combatSetup.runStartDistance", 6.5),              -- 4 (Wretch 6)
                    b("combatSetup.runEndDistance", 3.5),                -- 2
                    b("dodgingSetup.isEnabled", false),
                    b("flankingSetup.isEnabled", true),                  -- CLING_FIX (3-6 s)
                    b("flankingSetup.minCooldown.value", 3 * SEC),
                    b("flankingSetup.maxCooldown.value", 6 * SEC),
                    b("guardSetup.canGuardPlayer", false),               -- true
                    b("guardSetup.guardParent", true),                   -- false
                    b("guardSetup.useTargetOffsetsWhileTargetIsMoving", false),   -- follow the player directly
                    b("movementSetup.defaultMoveTypes", { "Move", "MoveOnWaterGround" }),   -- Move
                    -- maxMovementAngleDefault/Roaming 5 -> 12 deg (~67 -> ~160 deg/s smooth turn rate at 30 accel)
                    b("movementSetup.maxMovementAngleDefault", 12),      -- 5
                    b("movementSetup.maxMovementAngleRoaming", 12),      -- 10 (Wretch 5)
                    b("openDoorSetup.canOpenDoors", true),               -- false
                    b("patrolSetup.patrolPauseMin.value", 10 * SEC),     -- 5 s
                    b("patrolSetup.patrolPauseMax.value", 15 * SEC),     -- 8 s
                    b("prowlSetup.minProwlDistance", 0),                 -- 10
                    b("prowlSetup.maxProwlDistance", 0),                 -- 18
                    b("prowlSetup.minProwlDuration.value", 2 * SEC),     -- 5 s
                    b("prowlSetup.maxProwlDuration.value", 8 * SEC),     -- 20 s
                    b("roamingSetup.minStartDuration.value", 3 * SEC),   -- 2 s
                    b("roamingSetup.maxStartDuration.value", 10 * SEC),  -- 4 s
                    b("tauntSetup.tauntChance", 0),                      -- 1 (Wretch 0.4 with its own taunt; the boar has none)
                    b("tauntSetup.tauntSequence", ZERO_GUID),
                    b("turnSetup.minIdleTurnAngle", 40),                 -- 60
                    b("turnSetup.minSmallTurnAngle", 20),                -- 60
                    -- no Hollow Wretch ActorRotation (160/320/220) or springAccelerationConfig.enabled=false:
                    -- pet_turn.cpp handles out-of-combat turning, matching Wolf's 30 / 40 / 30 accelerations and Sprint 16.8.
                    b("guardSetup.startDistance", 4.5),
                    b("guardSetup.targetDistance", 2),
                    b("guardSetup.maxArriveDistance", 1.5),
                    -- two-gear follow (guardSetup uses Patrol[9]/Walk[4] + Run[5] only, never Sprint[6]):
                    -- Walk[4]/Patrol[9] 4.8 (matches player normal Run), Run[5] 8.4 (matches player Sprint), Sprint[6] 16.8
                    { component = "keen::ecs::Movement", path = "dataStorage", value = { 0, 1, 0.5, 4.8, 8.4, 16.8, 1.8, 0,
                        4.8, 3.6, 1, 1, 2, 3.5, 2, 3.5, 1, 1 }, optional = true },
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
                    -- DoNotSave: the boar already has it (pets.jsonl)
                    { from = TOTEM_FIRE, component = "keen::ecs::SpawnEntityOnDestroy", set = { spawnEntity = SPAWN_VFX } },
                    -- Boar's role-scaled pet program
                    { from = TOTEM_FIRE, component = "keen::ecs::Impact",
                        set = { program = BOAR_AI, ["programId.value"] = tonumber(ids.guid_hash(BOAR_AI)) } },
                    -- enemies' attention (the Wretch's component; the pet program raises the bonus)
                    { from = WRETCH, component = "keen::ecs::EnemyTargetSelectionBonus" },
                },
            },
        },
    },
}
