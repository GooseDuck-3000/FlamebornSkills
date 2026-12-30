-- Murder of Crows (Neutral node, Beastmaster group, 3 levels): when the player enters combat, 1 / 2 / 3 crows
-- (one per level) appear above them and fight for them until the fight is over or they are killed. The next fight brings a new flock.
-- How: a flag node (no program). src/MurderOfCrows.cs sees the player's InCombat state start and spawns the crows at the player's
-- level, sends them at the enemies who are after the player, keeps them guarding the player (Kiln's guard order) and removes them
-- when the fight is over (no LifeTime here).
--   * hits: both attacks are copies whose hit box is a 2 m cube right in front of the crow (vanilla: a 1 m cube from 0.5 m ahead), the
--     dive's hits during its whole flight, and
--     the crow fights 0.5-1 m up (vanilla 2-4 m: dives and pecks passed over the enemy's head, VERIFIED in the log). It pecks only at
--     an enemy within 2.5 m and dives at any other (vanilla 4 m).
--   * crow: a copy of the wild raven (Enemy_Wildbeast_Raven_Neutral_Hover) on the players' side: it keeps its own flight, sounds and
--     attacks (a dive from 4-20 m, a peck below 4 m); no loot, no corpse; an effect when it leaves or dies. It is its
--     own root, like Rat King's rats, so its hits do not set off the player's on-hit skills; the player sees its damage numbers.
-- Docs: docs/flameborn-skills/skills/murder-of-crows.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): works only when an
-- owner enters combat.
local ids = require("lib.ids")

local REBOUND = 2166505620
local RAVEN = "1d3b6264-14c9-401a-8954-24fd605b8c80"             -- Enemy_Wildbeast_Raven_Neutral_Hover
local TOTEM_FIRE = "a5035522-fa03-4b5c-874a-24ea87a0e405"        -- donor of SpawnEntityOnDestroy
local SUMMON_VFX = "9852b802-6210-4122-82f6-d2bf5e0c277a"        -- VFX_Player_Companion_Skeleton_GemOfNecromancy_Spawn
local RAVEN_ARSENAL = "b4320010-373e-4693-b498-9e8fa26ba9bf"
local PECK, DIVE = "a75cb02c-6e62-43cd-8804-0a639c059c50", "de098f0f-8bfc-4b33-8589-2aaa01f2eb11"   -- its attacks: 0-4 m, 4-20 m
local FLY_ON = "e2c80ee8-1895-4a14-8884-584f29c72145"            -- the follow-up: flies 8-10 m on
local ARSENAL = ids.guid_for("murder_of_crows:crow:arsenal")     -- build/arsenals.lua guid_for("<slug>:<name>")
-- The hit box of Enemy_Wildlife_Plague_Attack, a 2 m cube: size, offset and physics shape hash belong together, every other collider
-- field equals the raven's (docs/mechanics/area-hits.md#facts). From the crow: 0-2 m ahead, 0.1 m below to 1.9 m above.
local BOX = { half = { x = 1, y = 1, z = 1 }, offset = { x = 0, y = 0.9, z = -1 } }
local PECK_HIT = { { event_type = "keen::actor::SpawnImpact", box = BOX, jolt_hash = 2733445743 } }
-- The dive hits on nearly the whole flight, 0.2-0.95 s (vanilla 0.67-0.93 s): it starts 2-4 m from the target and flies at 6 m/s, so by
-- 0.67 s the crow may already be there or past it (ASSUMED). The same program hits for 2.1 s in the heavy wolf's dash.
local DIVE_HIT = { { event_type = "keen::actor::SpawnImpact", box = BOX, jolt_hash = 2733445743,
    set = { time = 0.2, duration = 0.75 } } }   -- Kiln: seconds, and it keeps the events in time order
local BEHAVIOR = "keen::ecs::Enemy01BehaviorState"
local ZERO_GUID = "00000000-0000-0000-0000-000000000000"
local SEC = 1000000000

return {
    slug = "murder_of_crows",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 2, max_level = 3,
        name = { En_Us = "Murder of Crows" },
        description = { En_Us = "When you enter combat, <b>Crows</b> swoop in and fight for you until combat ends. Number of crows: <b>%k</b>." },
        per_level = { En_Us = "<b>+1</b> crow" },
        tooltip_values = { 1 },
        sequence_copies = {
            { name = "peck", source = "41fc6af2-4e0a-4f32-bc63-291ee4867f93", expect_name = "Enemy_Raven_Attack_Bite", set_events = PECK_HIT },
            { name = "dive", source = "84d06152-e5e3-4309-bdc8-23ab47da321a", expect_name = "Enemy_Raven_Attack_FlyIn", set_events = DIVE_HIT },
        },
        arsenals = {
            -- all of the raven's, with our copies of the two attacks
            { name = "crow", source = RAVEN_ARSENAL, keep = { PECK, DIVE, FLY_ON },
                set = {
                    { attack = PECK, path = "selectionConstrain[2].value.max", value = 2.5 },   -- its reach is 1.5 m
                    { attack = DIVE, path = "selectionConstrain[2].value.min", value = 2.5 },
                    { attack = DIVE, path = "description.minRange", value = 2.0 },   -- vanilla 3: no backing off first
                    { attack = PECK, path = "description.actionSequence", value = ids.guid_for("murder_of_crows:peck:sequence") },
                    { attack = DIVE, path = "description.actionSequence", value = ids.guid_for("murder_of_crows:dive:sequence") },
                } },
        },
        templates = {
            {
                name = "crow", source = RAVEN, expect_name = "Enemy_Wildbeast_Raven_Neutral_Hover",
                -- an ally is no target for the grappling hook (docs/mechanics/hookshot.md Fact 19)
                remove = { "keen::ecs::HookShotAnchorSubEntity" },
                set = {
                    { component = "keen::ecs::Faction", field = "faction", value = "PlayerAlly" },
                    { component = "keen::ecs::Flying", field = "flyAfterSpawn", value = true },   -- it appears in the air
                    { component = BEHAVIOR, path = "combatSetup.cooldownGroups[1].cooldown.value", value = 3 * SEC // 2 },   -- both attacks share it; vanilla 6 s
                    { component = BEHAVIOR, path = "combatSetup.maxNonPlayerTargetDistance", value = 30 },   -- vanilla 20: the player's ranged targets
                    { component = BEHAVIOR, path = "tauntSetup.tauntChance", value = 0 },   -- vanilla 0.4: a taunt costs it an attack
                    { component = "keen::ecs::EnemyArsenalReference", field = "arsenal", value = ARSENAL },
                    -- fighting height, low enough for the hit box to reach a wolf (it starts 0.1 m below the crow)
                    { component = "keen::ecs::FlyingEnemy", field = "minFlyHeight", value = 0.5 },   -- vanilla 2: every state but roaming
                    { component = "keen::ecs::FlyingEnemy", field = "maxFlyHeight", value = 1 },   -- vanilla 4
                    { component = "keen::ecs::FlyingEnemy", field = "attackHeightOffset", value = 0.3 },   -- over the target; vanilla 1.25
                    { component = "keen::ecs::FlyingEnemy", field = "combatIdleHeightOffset", value = 0.3 },   -- between attacks; vanilla 1.5
                    { component = "keen::ecs::FlyingEnemy", field = "combatIdleMoveHeightThreshold", value = 0.2 },   -- vanilla 0.5
                    { component = "keen::ecs::FlyingEnemy", field = "attackWhileGrounded", value = true },   -- this low it may touch down
                    { component = "keen::ecs::EnemyAiming", field = "hitChance", value = 1 },   -- vanilla 0.6: misses on purpose beyond 10 m (ASSUMED)
                    -- out of combat it stays closer to the player: vanilla roams 8-12 m up
                    { component = "keen::ecs::FlyingEnemy", field = "minRoamingHeight", value = 3 },
                    { component = "keen::ecs::FlyingEnemy", field = "maxRoamingHeight", value = 5 },
                    -- four times 0.3, the first value; vanilla 0.1: one hit kills it at any level
                    { component = "keen::ecs::EnemyScaling", path = "enemyLevelScaling.healthScaleFactor", value = 1.2 },
                    -- its damage: DamageMod computed, _Base, _Multiplier, _Adder; vanilla _Base 0.3
                    { component = "keen::ecs::DamageMod", path = "dataStorage", value = { 0, 0.15, 1, 0 } },
                    -- no loot and no corpse, as Rat King's rat: the wild death sequence brings the drop, so none (Fade dissolves it)
                    { component = "keen::ecs::RandomLoot", field = "disableRandomLoot", value = true, optional = true },
                    { component = "keen::ecs::RandomLoot", field = "defaultLabels", value = ZERO_GUID, optional = true },
                    { component = "keen::ecs::RandomLootSlotCount", field = "slotsMin", value = 0, optional = true },
                    { component = "keen::ecs::RandomLootSlotCount", field = "slotsMax", value = 0, optional = true },
                    { component = "keen::ecs::Actor", field = "deathSequence", value = ZERO_GUID },
                    { component = "keen::ecs::Actor", path = "deathSequenceId.value", value = 0 },
                    { component = "keen::ecs::Actor", field = "deathSequenceWaitsForGroundedState", value = false },
                },
                add = {
                    { from = TOTEM_FIRE, component = "keen::ecs::SpawnEntityOnDestroy", set = { spawnEntity = SUMMON_VFX } },
                },
            },
        },
    },
}
