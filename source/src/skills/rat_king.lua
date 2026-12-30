-- Rat King (Neutral node, Beastmaster group; 3 levels): every hit with a melee weapon, a bow or a throwable has a
-- chance (2 % + 3 % per level: 5 / 8 / 11 %) to summon a rat that fights for you for 20 s. RAT_BASE rat at a time; each level of Rat
-- Mischief (skills/rat_mischief.lua) allows one more (up to RAT_MAX). Spawn effect: the necromancy gem's summon VFX at the hit
-- enemy's feet. On hit, not on kill: fits the Beastmaster (and boss fights) better. VERIFIED.
-- Docs: docs/flameborn-skills/skills/rat-king.md
--
-- Built after the vanilla Necromancer (node 2500131673, program bfcd8d16, docs/flameborn-skills/skills/rat-king.md):
--   * node: Necromancer clone; its chance config 3726022082 scaled to CHANCE_PER_LEVEL; a config only multiplies, so the
--     program adds CHANCE_BASE before the roll;
--   * program: patched copy of bfcd8d16 (the node runs it): hit stream -> my hit (the killing-blow check reads $always) -> target is a root entity
--     -> enemy -> weapon category in RAT_WEAPONS (vanilla 0x0060 staff + wand) -> chance -> NEW: a free summon slot ->
--     spawnEntity(our rat, at the hit, faction PlayerAlly, the player's level, owner = player);
--   * summon slots: RAT_MAX timestamps; a slot is free when its last spawn is older than the rat's lifetime, so at
--     most RAT_MAX rats live at once (a rat killed early frees its slot only when its lifetime would end);
--   * rat: copy of a vanilla rat template with Faction PlayerAlly, plus LifeTime (RAT_LIFE_NS) and DoNotSave taken
--     from the Skull Companion (Player_Companion_FlyingSkull_NecromancerSkill: Faction PlayerAlly, LifeTime 60 s,
--     DoNotSave, CopyParentLevel), random loot off (docs/mechanics/templates-and-summons.md#how-to);
--   * health: the wild rat's for its level + a flat 2000, given at the spawn (src/Pets.cs, Kiln's Combat.RaiseMaxHealth).
local NECROMANCER = 2500131673
local NECRO_PROGRAM = "bfcd8d16-dc8a-40b6-92c2-d925a4b965c9"
local SKULL_COMPANION = "bcdbe0d5-8d17-442b-9c45-9d0971923d7b"
local TOTEM_FIRE = "a5035522-fa03-4b5c-874a-24ea87a0e405"   -- Base_Prop_Player_Ally_Totem_Projectile_Fire
-- The wild rat (devscan; also: _Coldheights_Variation_hook da70c435…, _huge_test_hook f6cac964…)
local RAT_TEMPLATE, RAT_NAME = "927e63d6-a53e-4eda-af44-c7a229ac22a1", "Enemy_Wildbeast_Rat_hook"
local BEHAVIOR = "keen::ecs::Enemy01BehaviorState"
local ZERO_GUID = "00000000-0000-0000-0000-000000000000"
local CHANCE_BASE = 0x3CA3D70A   -- float 0.02
local CHANCE_PER_LEVEL = 0.03
local RAT_BASE = 1   -- rats without Rat Mischief
local RAT_MAX = 4    -- with Rat Mischief level 3
local RAT_LIFE_NS = 20 * 1000000000
-- keen::WeaponCategoryType bits: 0-3 one-handed (axe, club, sword, weapon), 4 bow, 7-10 two-handed (axe, club,
-- hammer, greatsword), 12 throwable, 13 dagger. Not: 5 staff, 6 wand, 11 fists, 14 skill, 15 gem.
local RAT_WEAPONS = 0x379F
local HANDLE = 4294901760
local ids = require("lib.ids")
local hitcat = require("lib.hit_category")
-- Rat Mischief's hidden level buffs (skills/rat_mischief.lua extra_buffs "level1" .. "level3"): slot RAT_BASE + i needs
-- buff i. GUID rule of build/buffs.lua: guid_for("<slug>:<name>:buff").
local MISCHIEF = {}
for i = 1, RAT_MAX - RAT_BASE do MISCHIEF[i] = ids.guid_for("rat_mischief:level" .. i .. ":buff") end
-- The necromancy gem's summon effect (devscan), spawned where the rat appears.
local SPAWN_VFX = "9852b802-6210-4122-82f6-d2bf5e0c277a"   -- VFX_Player_Companion_Skeleton_GemOfNecromancy_Spawn
-- The rat's lifetime: the LifeTime component (RAT_LIFE_NS), VERIFIED (gone when it is up) once the rat may die again
-- (Actor.allowDeathSequence true); no timer buff needed.
-- Attacks (charge only, no scratch): the rat arsenal 374bcb56 (research arsenals.jsonl) has the bite
-- 9e74e442 (1 m, selected at 0-5 m) and the leap fd0c8823 (3 m, selected at 5-10 m with a clear path), one cooldown
-- group. Our rat gets a copy of the arsenal with the leap only, selectable from 0 m (it paces at 3 m).
local RAT_ARSENAL = "374bcb56-a7c3-4736-b325-bedac19bca22"
local RAT_LEAP = "fd0c8823-fad1-4fb0-a9e4-46f58e1a6b5b"
local ARSENAL = ids.guid_for("rat_king:rat:arsenal")   -- build/arsenals.lua guid_for("<slug>:<name>")

local function slot_code()
    -- Allies' hits must not proc Rat King (a balancing concern): the hit counts because its ROOT is the
    -- player (the wolf runs in the player's hierarchy). Skip it when the attacker itself is a PlayerAlly. The player
    -- (faction Player) and the player's arrows/throwables are not.
    local c = {
        { "ecall", "hasFaction", "$ally", "$src", "_" }, { "brt", "@109" },
    }
    for i = 1, RAT_MAX do   -- free if t_i + life <= now (ms)
        if i > RAT_BASE then   -- slot i exists only with Rat Mischief level i - RAT_BASE (its hidden buff; $#1 = root)
            c[#c + 1] = { "ecall", "hasBuff", "$m" .. (i - RAT_BASE), "$#1" }; c[#c + 1] = { "brf", "@109" }
        end
        c[#c + 1] = { "gload", "$t" .. i }; c[#c + 1] = { "gload", "$life" }; c[#c + 1] = { "iadd" }
        c[#c + 1] = { "ltime" }; c[#c + 1] = { "ileq" }; c[#c + 1] = { "brt", "use" .. i }
    end
    c[#c + 1] = { "br", "@109" }   -- all slots busy: no rat (L109 = next hit)
    for i = 1, RAT_MAX do
        c[#c + 1] = "use" .. i .. ":"
        c[#c + 1] = { "ltime" }; c[#c + 1] = { "gstore", "$t" .. i }
        if i < RAT_MAX then c[#c + 1] = { "br", "spawn" } end
    end
    c[#c + 1] = "spawn:"   -- falls through to the original L111 (fetch level, spawnEntity)
    return c
end

local function slot_vars()
    local v = {
        { "mask", "WeaponCategoryTypeMask", u32 = RAT_WEAPONS },
        { "rat", "ecs.TemplateReference", guid = "template:rat" },
        { "life", "Time", ns = RAT_LIFE_NS },
    }
    for i = 1, RAT_MAX do v[#v + 1] = { "t" .. i, "Time", ns = -100 * 1000000000 } end   -- free from the start
    for i = 1, RAT_MAX - RAT_BASE do v[#v + 1] = { "m" .. i, "BuffTypeReference", guid = MISCHIEF[i] } end
    v[#v + 1] = { "vfx", "ecs.TemplateReference", guid = SPAWN_VFX }
    v[#v + 1] = { "always", "bool", u8 = 1 }   -- replaces the killing-blow flag: every hit counts
    -- the effect at the hit enemy's feet: its transform, lifted a little (the gem effect is made for a ground spawn)
    v[#v + 1] = { "etr", "WorldTransform" }
    v[#v + 1] = { "vfxtr", "WorldTransform" }
    v[#v + 1] = { "lift", "float3", hex = "00000000cdcccc3d00000000" }   -- (0, 0.1, 0)
    -- the hit's own attacker (forEachHitEvent argument 15, sourceEntity) and the PlayerAlly
    -- faction mask (bit 11 = 0x0800, bytes 00 08): hits by allies (the wolf, the rats) do not proc Rat King
    v[#v + 1] = { "src", "ecs.EntityId" }
    v[#v + 1] = hitcat.var(2)
    v[#v + 1] = { "ally", "FactionMask", hex = "0008" }
    v[#v + 1] = { "cbase", "float32", u32 = CHANCE_BASE }
    v[#v + 1] = { "chance", "float32" }                        -- the chance rolled: base + the node's config
    v[#v + 1] = { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 }   -- Add
    return v
end

return {
    slug = "rat_king",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = NECROMANCER, clone_expect = "Necromancer",
        cost = 2, max_level = 3,
        name = { En_Us = "Rat King" },
        -- %k = the config at the current level; the 2 is CHANCE_BASE, which the config does not hold
        description = { En_Us = "Every hit with a melee weapon, a bow or a throwable has a <b>(2 + %k)</b> chance to summon a <b>Rat</b> that "
            .. "fights for you for 20 seconds. One rat at a time; <b>Rat Mischief</b> allows more." },
        per_level = { En_Us = "<b>%k</b> chance per level" },
        configs = { { config_id = 3726022082, scale_factor = CHANCE_PER_LEVEL } },
        program = { patch = "hits" },
        patches = {
            {
                name = "hits",
                source = NECRO_PROGRAM, expect_id = 1473755543, expect_words = 150,
                checks = {
                    { word = 3, value = 11 },                                        -- L3: loop head (next hit)
                    { word = 21, value = 11 }, { word = 22, value = HANDLE + 2 },    -- arg 12: $#2 weaponCategory
                    { word = 17, value = 12 },                                       -- arg 15 (sourceEntity) unused
                    { word = 51, value = 22 }, { word = 52, value = HANDLE + 5 },    -- gload $wasKillingBlow
                    { word = 53, value = 9 }, { word = 54, value = 57 },             -- brt L57
                    { word = 93, value = 11 }, { word = 94, value = HANDLE + 11 },   -- iconst $allowedCategories
                    { word = 95, value = 19 },                                       -- ecall hasWeaponCategoryType
                    { word = 102, value = 11 }, { word = 103, value = HANDLE + 10 }, -- iconst $ChanceValue
                    { word = 104, value = 19 },                                      -- ecall randomBranchNode
                    { word = 107, value = 9 }, { word = 108, value = 111 },          -- brt L111 (chance passed)
                    { word = 111, value = 11 },                                      -- L111: iconst $GetRoot
                    { word = 132, value = 11 }, { word = 133, value = HANDLE + 9 },  -- iconst $SpawnTemplate
                    { word = 143, value = 19 },                                      -- ecall spawnEntity
                    { word = 142, value = 12 },                                      -- iconst0 (spawnEntity out entity)
                    { word = 146, value = 27 }, { word = 147, value = 8 }, { word = 148, value = 109 },  -- pop; br L109
                },
                vars = slot_vars(),
                replace = {
                    { word = 52, value = "$always" }, -- on hit: the killing-blow check reads "true"
                    { word = 94, value = "$mask" },   -- melee + bow + throwable instead of staff + wand
                    { word = 133, value = "$rat" },   -- our rat instead of the Skull Companion
                },
                splices = {
                    -- the loop's head: a hit without a weapon (a poison tick) is no weapon hit (lib/hit_category.lua)
                    { at = 3, code = hitcat.clear },
                    -- wire forEachHitEvent's argument 15 (sourceEntity, the hit's own attacker) to $src
                    { at = 17, remove = 1, code = { { "iconst", "$src" } } },
                    -- the chance: the config's value + the base
                    { at = 102, remove = 2, code = { { "ecall", "add", "$chance", "$addop", "$cbase", "$#10" }, { "pop" },
                        { "iconst", "$chance" } } },
                    { at = 111, code = slot_code() },
                    -- after the rat's spawnEntity (and its pop): the summon effect at the same place, same arguments
                    -- at the hit enemy's feet ($#4 targetRootEntity), lifted by $lift (not the hit position)
                    { at = 147, code = {
                        { "ecall", "getTransform", "$etr", "_", "$#4" }, { "pop" },
                        { "ecall", "applyOffset", "$vfxtr", "$etr", "$lift", "_", "_" }, { "pop" },
                        { "ecall", "spawnEntity", "_", "$#19", "$#18", "$#17", "$#16", "$vfx", "$vfxtr", "_", "_",
                            "$#1", "_", "$#6", "$#7" }, { "pop" },
                    } },
                },
            },
        },
        arsenals = {
            { name = "rat", source = RAT_ARSENAL, keep = { RAT_LEAP },
                set = { { attack = RAT_LEAP, path = "selectionConstrain[1].value.min", value = 0 } } },   -- was 5 m
        },
        templates = {
            {
                name = "rat", source = RAT_TEMPLATE, expect_name = RAT_NAME,
                -- an ally is no target for the grappling hook (docs/mechanics/hookshot.md Fact 19)
                remove = { "keen::ecs::HookShotAnchorSubEntity" },
                set = {
                    { component = "keen::ecs::Faction", field = "faction", value = "PlayerAlly" },
                    { component = "keen::ecs::RandomLoot", field = "disableRandomLoot", value = true, optional = true },
                    -- charge only (our arsenal copy above)
                    { component = "keen::ecs::EnemyArsenalReference", field = "arsenal", value = ARSENAL },
                    -- Fighting like a summon, not a wild rat (a wild rat waits long before attacking and screeches first).
                    -- Values compared with the attacking skeleton companion (docs/flameborn-skills/skills/rat-king.md):
                    -- Attack rhythm (rats clung to the enemy's feet with 1 s / 1.5 m; the wild rat paces
                    -- at 3 m and strikes every 3 s): pace at about 2.25 m (more variation), strike every 1.5 s.
                    { component = BEHAVIOR, path = "combatSetup.cooldownGroups[1].cooldown.value", value = 1500000000 },
                    --   ^ group 2615c541 (both rat attacks): 3 s -> 1.5 s
                    -- Still clinging at 2.25 m (wild rats pace against players, who hand out attack turns,
                    -- Fogger targets apparently do not): the rat's own distance again, plus movement of its own:
                    -- dodge away from attacks, flank to the side/back with short cooldowns.
                    { component = BEHAVIOR, path = "combatSetup.preferedDistanceEngagedVariation", value = 0.3 },   -- 0.1
                    { component = BEHAVIOR, path = "dodgingSetup.isEnabled", value = true },
                    { component = BEHAVIOR, path = "flankingSetup.isEnabled", value = true },
                    { component = BEHAVIOR, path = "flankingSetup.minCooldown.value", value = 3000000000 },   -- 60 s
                    { component = BEHAVIOR, path = "flankingSetup.maxCooldown.value", value = 6000000000 },   -- 1200 s
                    { component = BEHAVIOR, path = "callForHelpSequence", value = ZERO_GUID },   -- the screech on engage
                    { component = BEHAVIOR, path = "tauntSetup.tauntChance", value = 0 },        -- 15 % taunt screech
                    -- (it ran to the enemy, stayed glued to its feet, did not attack) like the skeleton
                    -- companion: take part in the threat system (attack turns), guard the summoner, no call for help.
                    -- no "UseTaunt" (the rat still screeched with taunt chance 0: the taunt on engaging)
                    { component = BEHAVIOR, path = "enabledFeatures", value = { "UseThreatSystem", "Move",
                        "Prowl", "Rotate", "RotateWhileStanding", "Roaming", "ReturnHome", "Combat", "Run", "IdleTurn",
                        "MoveToMarker", "Investigate" } },
                    { component = BEHAVIOR, path = "guardSetup.canGuardPlayer", value = false },
                    { component = BEHAVIOR, path = "guardSetup.guardParent", value = true },
                    { component = BEHAVIOR, path = "tauntSetup.tauntSequence", value = ZERO_GUID },   -- the screech
                    -- no loot (the rats still dropped loot with disableRandomLoot alone): no loot table, 0 slots
                    { component = "keen::ecs::RandomLoot", field = "defaultLabels", value = ZERO_GUID, optional = true },
                    { component = "keen::ecs::RandomLootSlotCount", field = "slotsMin", value = 0, optional = true },
                    { component = "keen::ecs::RandomLootSlotCount", field = "slotsMax", value = 0, optional = true },
                    -- still dropped loot with loot table and slots cleared: the drop comes from the wild rat's
                    -- death sequence (75d66eff…). allowDeathSequence = false removes the loot, but then the rat never expires (every
                    -- vanilla summon keeps it true). So, like the player's totem (Base_Prop_Player_Ally_Totem_Projectile_Fire): death
                    -- allowed, NO death sequence (no loot, no corpse; Fade dissolves it), destroyed right after.
                    { component = "keen::ecs::Actor", field = "deathSequence", value = ZERO_GUID },
                    { component = "keen::ecs::Actor", path = "deathSequenceId.value", value = 0 },
                    { component = "keen::ecs::Actor", field = "deathSequenceWaitsForGroundedState", value = false },
                },
                add = {
                    { from = SKULL_COMPANION, component = "keen::ecs::LifeTime",
                        set = { ["lifeTime.value"] = RAT_LIFE_NS } },   -- paths on the added component
                    { from = SKULL_COMPANION, component = "keen::ecs::DoNotSave" },
                    -- despawn effect (rats vanished without one): the fire totem's SpawnEntityOnDestroy
                    -- (it spawns its explosion when removed), pointed at the summon effect the rat arrives with.
                    -- Fires on every removal: expiry and death in combat.
                    { from = TOTEM_FIRE, component = "keen::ecs::SpawnEntityOnDestroy",
                        set = { spawnEntity = SPAWN_VFX } },
                },
            },
        },
    },
}
