-- Cryomancy (Ranger node; elemental school, Ice). Hits with an eternal ice arrow (any tier) or any Ice Bolt put the
-- debuff "Encrusted in Frost" on the enemy: movement speed -50 % for 8 s (elemental.ICE_NS); a new hit renews it. An
-- Arrow Burst triggered by an eternal ice arrow carries it to every enemy the burst hits (the struck one included). With
-- this node owned it replaces the Ice Bolt's vanilla slow, also on the bolt's frozen ground (so the two never stack).
-- Two elements' debuffs on one enemy mix (lib/elemental_effects.lua).
-- Docs: docs/flameborn-skills/skills/elemental-effects.md
-- All data, no DLL or Lua at runtime:
--   * node: a clone of Echoing Explosives (530860338) used as a flag (as Arrow Burst); id_guid so the programs can check it.
--   * the checks and the applyBuff sit in the programs at the hit (lib/elemental_effects.lua M.code): the ice arrows' own copy
--     of c0a8231a ("shot_ice", built by skills/arrow_burst.lua), the ice row of the burst grid (lib/arrow_burst_code.lua,
--     templates and patches owned by skills/arrow_burst_simple.lua) and the three Ice Bolt patches below.
--   * the debuff: a copy of the vanilla Frost slow (buff 1599942492, program 7273aee2, as Maimed), its config MovementMod
--     (1708414365) set to SLOW, with the vanilla frost look on the enemy.
-- Icon: assets/icons/frost_blue.png (the user's, 64x64).
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local elemental = require("lib.elemental_effects")

local ECHOING_EXPLOSIVES = 530860338
local FROST_SLOW_BUFF = 1599942492                              -- the debuff of the vanilla node Frost
local FROST_SLOW_PROGRAM = "7273aee2-4f34-4993-a90f-b3179f1ce26b"
local FLOAT_CONFIG_BUFF = 2886977219                            -- a buff whose first config is a float (typed template)
local MOVEMENT_MOD_CONFIG = 1708414365                          -- 7273aee2's MovementMod (Add on Movement_Mod)
local SLOW = -0.5                                               -- 50 %
-- Ice Bolt as a source (patches "icebolt", "icebolt_t1", "icebolt_ground")
local EXPLOSION_PROGRAM = "80a2448f-945c-45f6-8fce-9b09ed61620c"   -- the generic explosion (Ice Bolt T1-T7's explosions)
local ICE_BOLT_T1_PROGRAM = "d8f3b9a5-f90a-490a-9712-91811cfd52f2" -- the plain T1 bolt's own hit (also the poison arrows')
local ICE_GROUND_PROGRAM = "36a8c144-b820-4826-8162-58a29a109ce5"  -- the Ice Bolt explosions' frozen ground (zone)
local HANDLE = 4294901760
local ICE = assert(elemental.by_name("ice"), "elemental_ice: no ice element")

local function concat(...)
    local out = {}
    for _, t in ipairs({ ... }) do for _, x in ipairs(t) do out[#out + 1] = x end end
    return out
end

return {
    slug = "elemental_ice",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = ECHOING_EXPLOSIVES, clone_expect = "Echoing Explosives",
        id_guid = true,
        cost = 2, max_level = 0,
        name = { En_Us = "Cryomancy" },
        description = { En_Us = "Cryomancy makes your <b>Eternal Ice Arrows</b> and the <b>Ice Bolt</b> spell (and its "
            .. "frozen ground) apply <b>Encrusted in Frost</b> for 8 seconds: the enemy moves <b>50%%</b> slower. It replaces "
            .. "Ice Bolt's own slow. An <b>Arrow Burst</b> from an Eternal Ice Arrow encrusts every enemy it hits.\n\n"
            .. "With the matching skill, Encrusted in Frost combines with the other elemental debuffs:\n\n"
            .. "<b>Vile Poison</b> (Venomancy): <b>Frozen Poison</b> for 10 seconds: <b>70%%</b> slower, <b>25%%</b> more "
            .. "physical damage taken, and the poison ticks <b>twice as fast</b>.\n\n"
            .. "<b>Scorched</b> (Pyromancy): <b>Thermal Shock</b>: the enemy is <b>50%%</b> slower, and after <b>3 seconds</b> "
            .. "a frost blast deals <b>100%%</b> of the hit's damage to every enemy within <b>3 m</b> and encrusts them in "
            .. "frost.\n\n"
            .. "<b>Electrified</b> (Electromancy): you gain <b>Static Shell</b>: the next hit you take deals no physical or "
            .. "magical damage." },
        extra_buffs = {
            {
                name = "encrusted",   -- GUID ids.guid_for("elemental_ice:encrusted:buff") = lib/elemental_effects.lua `debuff`
                base_id = FROST_SLOW_BUFF,
                effects_from = "base",        -- the vanilla frost look on the enemy, as Frozen Poison
                slot = "Debuff",
                name_text = "Encrusted in Frost",
                description = "Movement speed reduced by 50 percent.",
                lifetime_ns = elemental.ICE_NS,
                hide_duration = false,
                saved = false,
                impact = FROST_SLOW_PROGRAM,
                configs = {
                    { from_buff = FLOAT_CONFIG_BUFF, config_id = MOVEMENT_MOD_CONFIG, value = SLOW },
                },
                -- the user's frost_blue.png (64x64, clean)
                icon_file = "assets/icons/frost_blue.png", icon_width = 64, icon_height = 64,
                color = 4294967295,   -- white: the icon's own colours
            },
        },
        -- every Ice Bolt (all tiers, eternal ones included) is a Cryomancy source, as the ice arrows. The family
        -- (docs/mechanics/ammunition.md, "Spells: families and programs"; dumper ammo.jsonl / template_names.jsonl): the plain T1 item
        -- places Projectile_Player_Staff_IceBolt_1_NoExplosion (its own hit, d8f3b9a5); the other seven (T1 Eternal, T2, T3 Eternal,
        -- T5, T6 Eternal, T7, T7 Eternal) place Projectile_Player_Staff_IceBolt_1..7 (bae6dc9c, no damage), which spawn
        -- Explosion_Player_Spell_IceBolt_1..7 (80a2448f). The vanilla ice bolt debuff (config 1524311620) and frozen ground stay.
        patches = {
            {
                -- the explosions, as Fire Ball (skills/elemental_fire.lua "fireball"): per enemy a landed hit reaches, after the
                -- vanilla debuff, word 229 on every path (docs/mechanics/area-hits.md "Per enemy, word by word")
                name = "icebolt",
                source = EXPLOSION_PROGRAM, expect_id = 2048003816, expect_words = 291,
                checks = {
                    { word = 212, value = 11 }, { word = 213, value = HANDLE + 29 },   -- iconst $#29 GetRoot (the caster)
                    { word = 216, value = 19 }, { word = 218, value = 2957839994 },    -- ecall applyDamage
                    { word = 219, value = 9 }, { word = 220, value = 223 },            -- brt L223 (the hit landed)
                    { word = 229, value = 8 }, { word = 230, value = 221 },            -- br L221 (next collision): our code goes before
                    -- the vanilla slow, DebuffType ($#6, config 1524311620), on both debuff paths
                    { word = 237, value = 11 }, { word = 238, value = HANDLE + 7 },    -- iconst $#7 DebuffDuration (blockable path) ...
                    { word = 245, value = HANDLE + 6 },                                -- ... $#6 DebuffType ...
                    { word = 248, value = 2448624422 },                                -- ... applyBuff
                    { word = 250, value = 11 }, { word = 251, value = HANDLE + 28 },   -- then DebuffType1 (none on the ice bolt)
                    { word = 264, value = 11 }, { word = 265, value = HANDLE + 7 },    -- iconst $#7 (unblockable path) ...
                    { word = 271, value = HANDLE + 6 },                                -- ... $#6 DebuffType ...
                    { word = 274, value = 2448624422 },                                -- ... applyBuff
                    { word = 276, value = 11 }, { word = 277, value = HANDLE + 28 },   -- then DebuffType1
                },
                vars = elemental.vars(ICE),
                -- the frozen ground is spawned (SpawnEntity_Pre, words 46-68) with breakImpactHierarchy = 1 (variable $54, data
                -- offset 864): as its own root, its Cryomancy check would never pass. Kept: the ground's root is the caster (as the
                -- explosion's $#29), so "icebolt_ground" sees the node. (The ground deals no damage: only its applyBuff.)
                set_data = { { offset = 864, expect = "01", hex = "00" } },
                splices = {
                    -- Encrusted in Frost replaces the vanilla slow, only with Cryomancy owned: owned -> the vanilla slow is skipped
                    -- on either path (as Acid Bite's vanilla poison, skills/elemental_poison.lua "acid")
                    { at = 237, code = { { "ecall", "IsSkillUnlocked", "$el_node", "$#29" }, { "brt", "@250" } } },
                    { at = 264, code = { { "ecall", "IsSkillUnlocked", "$el_node", "$#29" }, { "brt", "@276" } } },
                    { at = 229, code = elemental.code(ICE, { target = "$#8", root = "$#29", done = "el_done" }) },
                },
                retarget_templates = {
                    { guid = "82ccf3e0-1a97-45bb-ac0c-c8ee8ffc59dd", name = "Explosion_Player_Spell_IceBolt_1" },
                    { guid = "d5e7ed54-0945-42c8-b718-51a452b0b936", name = "Explosion_Player_Spell_IceBolt_2" },
                    { guid = "e0f858c3-51cd-4f00-8e70-32fc2d9a6ebd", name = "Explosion_Player_Spell_IceBolt_3" },
                    { guid = "3062582a-70c5-4d4f-bc77-132d0c0a9029", name = "Explosion_Player_Spell_IceBolt_4" },
                    { guid = "1acca091-43f0-4518-8ac2-e82b44d34eed", name = "Explosion_Player_Spell_IceBolt_5" },
                    { guid = "ef74b905-fc28-4335-9fc1-8a2f7924a435", name = "Explosion_Player_Spell_IceBolt_6" },
                    { guid = "49a34afa-2c18-4441-899c-b8586628b167", name = "Explosion_Player_Spell_IceBolt_7" },
                },
            },
            {
                -- the plain T1 bolt's own hit, as the poison arrows' copy (skills/arrow_burst.lua "poison"): at word 195 (reached
                -- only when the hit landed), Encrusted or the mix, then on to the vanilla debuff call as before
                name = "icebolt_t1",
                source = ICE_BOLT_T1_PROGRAM, expect_id = 3031270292, expect_words = 236,
                checks = {
                    { word = 188, value = 19 }, { word = 190, value = 2957839994 },    -- ecall applyDamage
                    { word = 191, value = 9 }, { word = 192, value = 195 },            -- brt @195 (the hit landed)
                    { word = 195, value = 11 },                                        -- iconst (the debuff's arguments)
                    { word = 201, value = HANDLE + 6 },                                -- $#6 ForEach::otherRootEntity (the enemy)
                    { word = 204, value = 19 }, { word = 206, value = 2448624422 },    -- ecall applyBuff (the vanilla debuff)
                    { word = 208, value = 29 },                                        -- dself: past it
                },
                vars = concat({ { "root", "ecs.EntityId" } }, elemental.vars(ICE)),
                -- owned -> past the vanilla debuff call (@208, as the poison arrows); not owned -> vanilla as before
                insert = { at = 195, code = concat(
                    { { "ecall", "getRoot", "$root" }, { "pop" } },
                    elemental.code(ICE, { target = "$#6", root = "$root", done = "el_done", unowned = "el_vanilla" }),
                    { { "br", "@208" }, "el_vanilla:" }) },
                retarget_templates = {
                    { guid = "698354a1-e390-4574-8b84-686ba60be8f6", name = "Projectile_Player_Staff_IceBolt_1_NoExplosion" },
                },
            },
            {
                -- the frozen ground applies Encrusted in Frost too (no stacking with the vanilla slow; docs/flameborn-skills/skills/elemental-effects.md,
                -- Design). Every Ice Bolt explosion spawns its frozen ground (config 4138173901: Zone_Player_Spell_IceBolt_1..7,
                -- program 36a8c144), which puts the vanilla slow (DebuffType, config 2168808984: 00cbbe56 / b5bacef9, the
                -- explosion's own) on every enemy standing in it, 10-14 s. Owned: the ground runs the ice element code on each
                -- enemy in it (Encrusted in Frost, or a mix: the ground is a Cryomancy source, renewed every collision pass) in
                -- place of the vanilla slow; not owned: vanilla. Its root is the caster
                -- (the explosion keeps the hierarchy, patch "icebolt" set_data).
                -- 36a8c144: words 22-57 the per-collision loop (brt @58 when one was returned), 58-68 applyBuff(DebuffType,
                -- otherRoot), 69 br L22.
                name = "icebolt_ground",
                source = ICE_GROUND_PROGRAM, expect_id = 1270035038, expect_words = 72,
                checks = {
                    { word = 39, value = 9 }, { word = 40, value = 58 },               -- brt @58 (a collision)
                    { word = 58, value = 12 },                                         -- iconst0: applyBuff's arguments
                    { word = 61, value = 11 }, { word = 62, value = HANDLE + 0 },      -- iconst $#0 otherRootEntity
                    { word = 63, value = 11 }, { word = 64, value = HANDLE + 3 },      -- iconst $#3 DebuffType
                    { word = 65, value = 19 }, { word = 67, value = 2448624422 },      -- ecall applyBuff
                    { word = 69, value = 8 }, { word = 70, value = 22 },               -- br L22 (next collision)
                },
                vars = concat({ { "root", "ecs.EntityId" } }, elemental.vars(ICE)),
                insert = { at = 58, code = concat(
                    { { "ecall", "getRoot", "$root" }, { "pop" } },
                    elemental.code(ICE, { target = "$#0", root = "$root", done = "el_done", unowned = "el_vanilla" }),
                    { { "br", "@69" }, "el_vanilla:" }) },
                retarget_templates = {
                    { guid = "dcf84e9d-6e89-4aa5-ac38-4c90483ed905", name = "Zone_Player_Spell_IceBolt_1" },
                    { guid = "759e0dfa-4e11-4a4f-8b46-3ab559191c46", name = "Zone_Player_Spell_IceBolt_2" },
                    { guid = "f3091df6-2fb3-41fb-9bac-901134e51df5", name = "Zone_Player_Spell_IceBolt_3" },
                    { guid = "c2d89221-86ff-4201-94f5-24f78bb19d38", name = "Zone_Player_Spell_IceBolt_4" },
                    { guid = "c20939da-8334-44a8-ba9e-4df3c3031b62", name = "Zone_Player_Spell_IceBolt_5" },
                    { guid = "d1c00ea3-52fd-4fcf-afe1-902a364b2a2e", name = "Zone_Player_Spell_IceBolt_6" },
                    { guid = "f2f3d3c3-7f05-4a28-bec2-7d4a816814f8", name = "Zone_Player_Spell_IceBolt_7" },
                },
            },
        },
    },
}
