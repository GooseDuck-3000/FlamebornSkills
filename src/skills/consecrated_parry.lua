-- Consecrated Ground (Warrior node, Guardian group)
-- A parry with a shield or ward drops a lingering burning ground (10 s cooldown). Its damage follows the parry itself: the
-- stamina damage the game dealt with THIS parry (ParryEvent.staminaDrain, i.e. the parry power of the equipped
-- shield/ward at its level, with its modifiers), times the magic fire damage mod. Balancing target: the ground deals
-- (parry x fire mod) per second to every enemy inside, as two ticks of (parry / 2 x fire mod). VERIFIED (burns, follows
-- the parry, Arsonist applies).
-- Docs: docs/skills/consecrated-ground.md
--
-- How (docs/skills/consecrated-ground.md, "Parry-scaled variant"):
--   * node program, every frame: loops the parry events (forEachParryEvent: out blocker, out attacker, out
--     staminaDrain sint32, index, tick; as the vanilla Shockwave 48531bb8). On a parry by the player:
--       - shield or ward? ParryProficiency_Base >= 0.75 (shields 0.8-1.2 and wards 1.0 from their item config
--         1935654120; weapons 0.55-0.7). No Lua, no DLL.
--       - not on cooldown: applies the hidden 10 s cooldown buff itself;
--       - publishes staminaDrain on the PLAYER as attribute Movement_Patrol (an enemy-only movement speed, 0 on the
--         player, no formula or code uses it; constructed GUID): revert the previous value, apply the new one at the
--         same call site (as Quick Roll / Veil of Night do with Movement_Mod). Our program -> our zone: the zone
--         cannot be given a number otherwise (spawnEntity's `level` needs a Level component the zone lacks);
--       - spawns the burning ground at the player.
--   * the ground: a copy of Zone_Player_Grenade_Fire (5 m, 6 s; VFX and sound set below), whose patched
--     program computes every cycle Magical_Fire = Movement_Patrol(player) x MagicDamageMod_Magical_Fire(player), and
--     applies OUR burn copy (template config 1125128021 -> buff "burn") to enemies inside (FilterFriends: never the
--     player, other players or allies).
--   * buff "burn": a copy of the grenade's burning debuff d935a5ca with its own program unchanged (c89da6d4) but
--     tick 500 ms (cfg 3793439602; vanilla 333 ms), attack mod 0.5 (cfg 2236524794; vanilla 0.3) and lifetime 0.6 s
--     (vanilla 3 s; renewed by the zone every 0.48 s, so it ends shortly after an enemy leaves the ground).
--     Each tick: applyDamage(DamageSetup x 0.5), attack category 0 (so Arsonist only counts through our own
--     multiplication). A Soaked target puts it out (vanilla).
-- VERIFIED: staminaDrain = the tooltip parry (negative: x -1), the Movement_Patrol slot, the burn copy. Open: other
-- shields, a ward, enemy-type damage mods (docs/PRE-RELEASE.md release to-do 8).
local ids = require("lib.ids")

local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local BLOOD_MAGIC_COOLDOWN_BUFF = 3284170290
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local FIRE_ZONE = "db90c8c5-d23a-499f-873f-bac1db5ebbe6"           -- Zone_Player_Grenade_Fire
local BURN_BUFF = 635603050                                           -- d935a5ca…, the grenade's burning debuff
local BURN_PROGRAM = "c89da6d4-182a-4f49-9d4e-c1184f9d7017"          -- its program (kept)
local PARRY_BASE = "1d05303a-24d0-4bc1-b7f2-d81e599de00a"            -- ParryProficiency_Base (real GUID)
local PARRY_SLOT = "612d5342-7474-2d72-666e-76114a022b47"            -- Movement_Patrol (constructed GUID)
local FIRE_DAMAGE_MOD = "2c6e590c-c3e2-4c90-b7a2-d8d81855ade4"       -- MagicDamageMod_Magical_Fire (real GUID)
local SHIELD_MIN = "0000403f"        -- 0.75f: ParryProficiency_Base of shields/wards >= this, weapons below
local COOLDOWN_NS = 10 * 1000000000
local RADIUS = 5.0
local VFX_RADIUS_WORD = 0x40A00000   -- 5.0f
local LIFETIME_NS = 6 * 1000000000
local SOUND = "4cbd41dd-6569-4e6d-8b0b-4f2894b31185"   -- fire totem's sound container
local BURN_GUID = ids.guid_for("consecrated_parry:burn:buff")   -- = buffs.guid_for("consecrated_parry:burn")

-- applyAttributeValue / its revert at one call site (they share the modifier), as in Quick Roll.
local function change(native)
    return { "ecall", native, "$slot", "$op", "$store", "$sign", "$root", "_", "$val", site = "publish" }
end

return {
    slug = "consecrated_parry",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 3, max_level = 0,
        name = { En_Us = "Consecrated Ground" },
        description = { En_Us = "Parrying with a <b>Shield</b> or <b>Ward</b> sets the ground beneath you ablaze. "
            .. "Enemies inside burn twice per second; the fire's strength follows your <b>Parry</b>.\n\n"
            .. "<b>Cooldown:</b> 10 seconds" },
        -- the cooldown: hidden, Nemesis's program at value 0 (indicator only, as the Shout's cooldown)
        buff = {
            base_id = BLOOD_MAGIC_COOLDOWN_BUFF, slot = "Debuff", hidden = true, saved = false,
            despawn_on_death = false,
            name = "Cooldown: Consecrated Ground",
            description = "The ground needs time before it burns again.",
            lifetime_ns = COOLDOWN_NS,
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        },
        extra_buffs = {
            {
                name = "burn",   -- GUID ids.guid_for("consecrated_parry:burn:buff") = BURN_GUID
                base_id = BURN_BUFF, slot = "Debuff", hidden = false, saved = false,
                name_text = "Consecrated Flames",
                description = "Burning on consecrated ground.",
                lifetime_ns = 600000000,             -- vanilla 3 s; the zone renews it every 0.48 s
                apply_type = "ResetTime",
                impact = BURN_PROGRAM,               -- the vanilla burn program, unchanged
                configs = {
                    { from_buff = BURN_BUFF, same = true, config_id = 2236524794, value = 0.5 },        -- attack mod (0.3)
                    { from_buff = BURN_BUFF, same = true, config_id = 4151193096 },                     -- 50 ms (kept)
                    { from_buff = BURN_BUFF, same = true, config_id = 3793439602, time_ns = 500000000 }, -- tick (333 ms)
                    { from_buff = BURN_BUFF, same = true, config_id = 1183047874 },                     -- buff 11ba3313 (kept)
                },
            },
        },
        -- The zone's program 47746ed5: every cycle Magical_Fire ($#6) = parry slot x fire mod (both on the player).
        patches = { {
            name = "zone",
            source = "47746ed5-c7ab-4835-850b-0dc02b1665b7", expect_id = 1498937540, expect_words = 85,
            checks = {
                { word = 60, value = 11 }, { word = 61, value = 0xFFFF0002 },
                { word = 66, value = 19 }, { word = 67, value = 2447116080 },
                { word = 72, value = 11 }, { word = 73, value = 0xFFFF0002 },
                { word = 78, value = 19 }, { word = 79, value = 1278898576 },
                { word = 55, value = 8 }, { word = 56, value = 0 },
            },
            vars = {
                { "root", "ecs.EntityId" },
                { "slotattr", "AttributeReference", guid = PARRY_SLOT },
                { "parry", "float32" },
                { "fmattr", "AttributeReference", guid = FIRE_DAMAGE_MOD },
                { "fm", "float32" },
                { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
            },
            insert = { at = 0, code = {
                { "ecall", "getRoot", "$root" }, { "pop" },
                { "ecall", "fetchAttribute", "$parry", "$slotattr", "$root" }, { "pop" },
                { "ecall", "fetchAttribute", "$fm", "$fmattr", "$root" }, { "pop" },
                { "ecall", "mul", "$#6", "$mulop", "$parry", "$fm" }, { "pop" },   -- Magical_Fire = parry x fire mod
            } },
        } },
        templates = {
            { name = "fire", source = FIRE_ZONE, expect_name = "Zone_Player_Grenade_Fire", program_patch = "zone",
                set = {
                    { component = "keen::ecs::ColliderResourceComponent",
                        path = "colliders[1].dataArray[1].value.shape.radius", value = RADIUS },
                    { component = "keen::ecs::VfxParametersTemplateComponent", path = "parameters.data[16]",
                        value = VFX_RADIUS_WORD },
                    { component = "keen::ecs::LifeTime", path = "lifeTime.value", value = LIFETIME_NS },
                    { component = "keen::ecs::AudioResourceComponent", field = "soundContainer", value = SOUND },
                    -- Debuff2 (cfg 1125128021, the first simple config) -> our burn copy
                    { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[1].value.value",
                        value = BURN_GUID },
                } },
        },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "blocker", "ecs.EntityId" },
                    { "drain", "sint32" },                                   -- ParryEvent.staminaDrain (sint32)
                    { "pidx", "uint32" },
                    { "ptick", "uint32" },
                    { "ppbattr", "AttributeReference", guid = PARRY_BASE },
                    { "ppb", "float32" },
                    { "shieldmin", "float32", hex = SHIELD_MIN },
                    { "cd", "BuffTypeReference", guid = "buff" },
                    { "life", "Time", ns = COOLDOWN_NS },
                    { "slot", "AttributeReference", guid = PARRY_SLOT },
                    { "op", "impact_nodes.ValuesMathOperator" },             -- 0 = Add
                    { "store", "float32" },
                    { "sign", "bool" },
                    { "val", "float32" },
                    -- -1.0f: staminaDrain is the parry value as a NEGATIVE stamina change (tested: -17 with a
                    -- shield whose tooltip parry is 17), so val = drain x -1 = the parry value
                    { "one", "float32", hex = "000080bf" },
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },  -- 2 = Mul
                    { "applied", "bool" },                                   -- a parry value is published
                    { "tr", "WorldTransform" },
                    { "tpl", "ecs.TemplateReference", guid = "template:fire" },
                    { "fac", "bool", u8 = 1 },    -- copyParentFaction (the zone filters the player's friends)
                    { "lvl", "bool", u8 = 1 },    -- copyParentLevel
                    { "desp", "bool", u8 = 0 },
                    { "brk", "bool", u8 = 0 },    -- hierarchy kept: the ground (and its burn) is rooted in the player
                },
                code = {
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    { "iconst0" }, { "gstore", "$pidx" },
                    "next:",
                    { "ecall", "forEachParryEvent", "$blocker", "_", "$drain", "$pidx", "$ptick" }, { "brf", "idle" },
                    { "ecall", "isSameEntity", "$blocker", "$root" }, { "brf", "next" },
                    -- shield or ward: ParryProficiency_Base >= 0.75 (positive floats compare like their bit patterns)
                    { "ecall", "fetchAttribute", "$ppb", "$ppbattr", "$root" }, { "pop" },
                    { "gload", "$shieldmin" }, { "gload", "$ppb" }, { "ileq" }, { "brf", "next" },
                    { "ecall", "hasBuff", "$cd", "$root" }, { "brt", "next" },
                    { "ecall", "applyBuff", "$cd", "$root", "_", "_", "$life" }, { "pop" },
                    -- publish this parry's staminaDrain on the player (Movement_Patrol)
                    { "gload", "$applied" }, { "brf", "fresh" },
                    change("revertApplyAttributeValue"), { "pop" },
                    "fresh:",
                    { "ecall", "mul", "$val", "$mulop", "$drain", "$one" }, { "pop" },   -- sint32 -> float, sign flipped
                    { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },
                    change("applyAttributeValue"), { "pop" },
                    { "iconst1" }, { "gstore", "$applied" },
                    -- the burning ground at the player
                    { "ecall", "getTransform", "$tr", "_", "$root" }, { "pop" },
                    { "ecall", "spawnEntity", "_", "$brk", "$desp", "$lvl", "$fac", "$tpl", "$tr",
                        "_", "_", "_", "_", "_", "_" }, { "pop" },
                    { "br", "next" },
                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" },
                },
                shutdown = {
                    { "gload", "$applied" }, { "brf", "done" },
                    change("revertApplyAttributeValue"), { "pop" },
                    "done:",
                    { "halt" },
                },
            },
        },
    },
}
