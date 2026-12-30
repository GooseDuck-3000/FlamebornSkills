-- Kick rework (VANILLA skill changed): Kick pushes hard (double push-back) and launches grounded enemies, with Begone!'s
-- glow, trail and Force burst. Free (no Mana); Kick's Dexterity stun scaling and its animation kept. VERIFIED.
-- Docs: docs/flameborn-skills/skills/v-kick.md
--
-- Built from vanilla data (dumper, OBSERVED), all pieces taken over from the earlier Begone! rework (VERIFIED
-- there; docs/flameborn-skills/skills/v-begone.md History):
--   * kick: copy of the Kick ca276aa2 (animation ed8ab6ea, sound, root motion, camera shake kept). Its SpawnImpact runs
--     our hit (below) instead of 7874874d; its reaction config (2178607591: vanilla Light) takes the greatsword Uppercut's
--     ThrowIntoAir_OnlyWhenGrounded; the Uppercut's SetStateEvent (HeavyAttack, StateFlag 29) comes in at 0 s (the launch
--     needs it, VERIFIED). Kick's own StaminaMod 1, AttackMod 0.6 and push config stay.
--   * windows: the block loops' Primary windows gated on Kick (b9cb2fed Ability_Block, b4dcfbd0 Ability_Block_Double_Daggers)
--     get a twin gated on Kick that leads to our copy; the vanilla window then forbids Kick, so it never applies.
--   * kick_hit: the Kick program 7874874d copied; Dexterity scaling untouched. The four applyDamage push operands read
--     our Big instead of the config value, and every enemy it hits gets the hidden push buff.
--   * push buff: copy of the Frost slow program 7273aee2 aimed at Movement_PushbackMod, +1 (double push) for 0.5 s.
--   * launch: copy of the enemies' launch reaction 13c924a6 with up 13 / back -9 (Begone's final values); the DLL
--     (native/src/launch.cpp) hands it to an enemy only after kick_hit hit it (ingame/kick_launch.lua tells it the ids).
local KICK = 3830325263
local KICK_GUID = "8b79298e-404d-4da6-9326-a93efbb1fd54"
local PUSHBACK_MOD = "0b5202ab-9aa4-4b67-b28f-69d961caf0bf"   -- Movement_PushbackMod (docs/data/attributes.md)
local MOVEMENT_MOD_HEX = "d422f275b98c4b4ebb9973f692d78f07"    -- Movement_Mod as stored in 7273aee2's data
local FROST_SLOW_BUFF = 1599942492                             -- base record (as Maim's Maimed)
local PUSH_ADD_HEX = "0000803f"                                -- +1.0: double push
local PUSH_LIFE_NS = 500000000                                 -- 0.5 s
local LAUNCH_UP = 13                                           -- tuned in game
local LAUNCH_BACK = -9
local KICK_SEQ = "ca276aa2-335c-4593-8cd4-a85bd9ef9467"
local KICK_HIT = "7874874d-15f6-4151-90e3-6003732774e2"
local UPPERCUT = "d8952f71-29a9-4932-874f-b229baeed9d6"         -- Attack_Player_Melee_Heavy_2H_GreatSword_Uppercut
local BEGONE_JAB = "06cb777d-8ee2-4e2c-bb2b-c5626cc01b9e"       -- Attack_Player_Unarmed_Fists_LightChain01 (Begone!'s effects)
local BEGONE_FX = "54afb1f0-df40-45ec-ad29-dd3c466d6dba"        -- Begone!'s effect program (VFX_Skill_Be_Gone_*)
local BEGONE_FORCE = "64035eb6-f397-480a-a1dd-0d8be2e301ac"     -- VFX_Skill_Be_Gone_Force (the burst on the target)
local FORCE_SCALE = 0.3                                         -- Kick's Force burst size (0.6 still looked too big)

return {
    slug = "v_kick",
    ops = {
        { op = "detach_text", node = KICK, field = "description", texts = { En_Us =
            "When equipped with a Melee weapon, you can perform a Kick by attacking while blocking.\n\n"
            .. "Kicking deals little damage, but hits the target with massive force, hurls it back and up into the air "
            .. "and fills its <i>Stun Bar</i>.\n\n<i>Stun Bar</i> increase scales with Dexterity.\n"
            .. "Stun time depends on the enemy's size.\nThis counts as a heavy attack.\n\n<b>Overpower</b> \n"
            .. "Attacking blocking enemies or parrying their attacks fills their <i>Stun Bar</i> until they become "
            .. "<b>overpowered</b>.\n<b>Overpowered</b> enemies are open for Merciless Attacks." } },
        { op = "vanilla_build", slug = "v_kick", node = KICK, node_guid = KICK_GUID,
            patches = {
                -- the push buff's program: 7273aee2's three Movement_Mod references on
                -- Movement_PushbackMod, the config-bound MovementMod operand (word 64) on our plain value
                { name = "push_mod", source = "7273aee2-4f34-4993-a90f-b3179f1ce26b", expect_id = 586062571,
                    expect_words = 129,
                    checks = { { word = 63, value = 11 }, { word = 64, value = 4294901762 } },
                    set_data = {
                        { offset = 192, expect = MOVEMENT_MOD_HEX, guid = PUSHBACK_MOD },
                        { offset = 272, expect = MOVEMENT_MOD_HEX, guid = PUSHBACK_MOD },
                        { offset = 288, expect = MOVEMENT_MOD_HEX, guid = PUSHBACK_MOD },
                    },
                    vars = { { "add", "float32", hex = PUSH_ADD_HEX } },
                    replace = { { word = 64, value = "$add" } } },
                { name = "kick_hit", source = KICK_HIT, expect_id = 3705089538, expect_words = 467,
                    -- word 136 `brt 140` enters the enemy path at 140; the four `iconst $PushBackStrength`
                    -- operands (v1 = handle 0xFFFF0001), one per applyDamage
                    checks = {
                        { word = 136, value = 9 }, { word = 137, value = 140 },
                        { word = 138, value = 8 }, { word = 139, value = 127 }, { word = 140, value = 11 },
                        { word = 190, value = 4294901761 }, { word = 331, value = 4294901761 },
                        { word = 383, value = 4294901761 }, { word = 435, value = 4294901761 },
                    },
                    vars = {
                        -- PushBackForce 3 = Big (VeryBig 4 gave no push at all)
                        { "push", "impact.PushBackForce", u8 = 3 },
                        { "pbuff", "BuffTypeReference", guid = "buff:push" },
                        { "plife", "Time", ns = PUSH_LIFE_NS },
                    },
                    replace = {
                        { word = 190, value = "$push" }, { word = 331, value = "$push" },
                        { word = 383, value = "$push" }, { word = 435, value = "$push" },
                    },
                    -- every enemy the kick hits (`$#30` = the collision's root, the target of applyDamage)
                    insert = { at = 140, code = {
                        { "ecall", "applyBuff", "$pbuff", "$#30", "_", "_", "$plife" }, { "pop" },
                    } } },
                -- Begone!'s effect program (spawns the trail, the hand glow and, with a locked target, the Force
                -- burst) without its Mana check: ManaCost 55 -> 0 (`fetchAttribute(Mana) < ManaCost` halts it)
                { name = "begone_fx", source = BEGONE_FX, expect_id = 1529787714, expect_words = 146,
                    checks = { { word = 70, value = 19 }, { word = 95, value = 19 }, { word = 139, value = 19 } },
                    set_data = {
                        { offset = 16, expect = "37000000", u32 = 0 },
                        -- the Force burst (VfxTemplate, config
                        -- 4138173901; the third event sets no config, so this default is used) is our smaller copy
                        { offset = 112, expect = "b65e036497f30a48a1dd0d8be2e301ac", guid = "template:force" },
                    } },
            },
            -- VFX_Skill_Be_Gone_Force at FORCE_SCALE (its transform scale; ASSUMED the effect follows it; each write
            -- optional, so a template without that field keeps the vanilla size)
            templates = {
                { name = "force", source = BEGONE_FORCE, expect_name = "VFX_Skill_Be_Gone_Force", set = {
                    { component = "keen::ecs::CurrentTransform", path = "transform.scale.x", value = FORCE_SCALE, optional = true },
                    { component = "keen::ecs::CurrentTransform", path = "transform.scale.y", value = FORCE_SCALE, optional = true },
                    { component = "keen::ecs::CurrentTransform", path = "transform.scale.z", value = FORCE_SCALE, optional = true },
                } },
            },
            extra_buffs = {
                { name = "push", base_id = FROST_SLOW_BUFF, slot = "Debuff", name_text = "Kick push",
                    description = "Pushed harder by Kick.", lifetime_ns = PUSH_LIFE_NS, hidden = true, saved = false,
                    program_patch = "push_mod", configs = {} },
            },
            sequences = {
                { name = "kick", source = KICK_SEQ, expect_name = "Attack_Player_Melee_Special_SkillAttack_ALL_Kick",
                    set_events = {
                        { event_type = "keen::actor::SpawnImpact", match = { impact = KICK_HIT },
                            set = { impact = "patch:kick_hit" },
                            -- the list REPLACES the SpawnImpact's configs (sequences.pick_impact_values): Kick's own four
                            -- (StaminaMod 1, push-back Normal, material id, AttackMod 0.6), then the Uppercut's reaction
                            impact_values = {
                                { from = KICK_SEQ, match = { impact = KICK_HIT },
                                    configs = { 2668549969, 3844426053, 3205040191, 2236524794 } },
                                -- the Uppercut's reaction: ThrowIntoAir_OnlyWhenGrounded (Kick: Light)
                                { from = UPPERCUT, match = { impact = KICK_HIT }, configs = { 2178607591 } },
                            } },
                    },
                    add_events = {
                        { from = UPPERCUT, event_type = "keen::actor::SetStateEvent", time_ns = 0 },
                        -- Begone!'s three effect spawns from the fists' jab
                        -- (06cb777d: hand glow at 0.017 s, trail at 0.1 s, Force at 0.267 s; its hit at 0.3 s), at the same
                        -- distance before Kick's hit (0.417 s). Gated on Kick (vanilla: Begone), running our copy of 54afb1f0
                        -- without its 55 Mana check. The Force burst spawns only with a locked target (54afb1f0 getLockedTarget).
                        { from = BEGONE_JAB, event_type = "keen::actor::SpawnImpact", match = { impact = BEGONE_FX }, nth = 1,
                            time_ns = 133333333, set = { impact = "patch:begone_fx", requiredSkill = KICK_GUID } },
                        { from = BEGONE_JAB, event_type = "keen::actor::SpawnImpact", match = { impact = BEGONE_FX }, nth = 2,
                            time_ns = 216666668, set = { impact = "patch:begone_fx", requiredSkill = KICK_GUID } },
                        { from = BEGONE_JAB, event_type = "keen::actor::SpawnImpact", match = { impact = BEGONE_FX }, nth = 3,
                            time_ns = 383333338, set = { impact = "patch:begone_fx", requiredSkill = KICK_GUID } },
                    },
                    windows = {
                        { sequence = "b9cb2fed-4c44-426e-902d-57b5c54b402d", expect_name = "Ability_Block",
                            trigger = "Primary", gate = KICK_GUID },
                        { sequence = "b4dcfbd0-3d1d-436b-a9ac-30977fb81036", expect_name = "Ability_Block_Double_Daggers",
                            trigger = "Primary", gate = KICK_GUID },
                    } },
                { name = "launch", source = "13c924a6-09cf-47d7-8816-2497fdb5a696",
                    set_events = {
                        { event_type = "keen::actor::ApplyImpulseEvent",
                            set = { uprightImpulse = { x = 0, y = LAUNCH_UP, z = 0 },
                                orientedImpulse = { x = 0, y = 0, z = LAUNCH_BACK } } },
                    } },
            } },
    },
}
