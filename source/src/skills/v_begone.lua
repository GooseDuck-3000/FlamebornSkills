-- Begone! (VANILLA skill changed; Mage node)
-- Begone! stays its vanilla self (a magic punch on unarmed attacks that pushes back and stuns), with two changes:
--   * it costs 50 Mana (vanilla 30);
--   * with a wand or staff in hand, the Skill key (G) throws that punch, and when it connects its force echoes to every
--     enemy within 3 m of the target (push and Begone! stun, no damage).
-- The knockback-and-launch punch this node once carried lives in Kick now (skills/v_kick.lua).
-- Docs: docs/flameborn-skills/skills/v-begone.md
--
-- How:
--   * G: ingame/begone_g.lua; the DLL plays our sequence `punch` in place of one emote (native/src/emote_swap.cpp). It is a
--     copy of the first fists jab (06cb777d) cut to PUNCH_LENGTH_NS: the vanilla jab runs 1.68 s for a hit at 0.3 s, and the
--     game takes no new emote (no next G punch) until it ends. Everything up to the cut is vanilla (animation, the
--     Begone-gated magic effects and hit, Mana); only the tail goes (combat stance at 0.97 s, the window clears at
--     1.38 / 1.58 s).
--   * Plain unarmed attacks (no G) play `fists1` / `fists2`: the vanilla combo steps with the 50 Mana checks, no echo; the
--     DLL plays them in place of the vanilla ones while Begone! is owned.
--   * Mana: the node config only feeds the tooltip; the node program f06b65d8 checks AND takes its own data value (30, no
--     config) per fists hit, so its copy `mana` takes 50. The punch's hit program and Begone!'s effect program check their
--     own constants (30 and 55, vanilla bug V8): both copies check 50.
--   * punch_hit: a copy of the fists' hit program 0fb0db44. In its Begone! branch (enough Mana: HitReaction_SKILL
--     ShortStun_BeGoneSkill, push Big), after applyDamage (word 247) a landed hit spawns the echo blast at the collision
--     position (spawnEntity, as Echoing Throwables). Game data at the hit, not the DLL: the Lua enemy list is up to
--     250 ms old, and the echo's targets felt off with it.
--   * echo: a copy of the vanilla echo blast template (Explosion_Player_Arrow_Explosive_SKILL_Secondary_ChainReaction,
--     generic explosion 80a2448f): sphere 3 m (radius and shape hash of the vanilla explosive arrow's 3 m blast), push Big
--     (vanilla None), AttackMod 0 (vanilla 0.5: no damage, as Begone's punch), no 0.114 s wait; Begone!'s Force visual in
--     place of the fire burst (read from VFX_Skill_Be_Gone_Force at startup; optional: the fire burst stays if it fails).
--   * echo_blast: a copy of 80a2448f with the reaction ShortStun_BeGoneSkill (8; vanilla Light 2) and StaminaMod 0
--     (vanilla 1; Begone deals no Stamina damage), data defaults the echo template does not set.
local BEGONE = 3408936759
local BEGONE_GUID = "3960d358-32a3-437b-94b1-0b2dd54061a0"
local PUNCH_LENGTH_NS = 750000000   -- 0.75 s: the hit (0.3 s + 0.117 s) and the first ability windows (0.417, 0.5, 0.7 s) kept
local MANA_CONFIG = 168593383
local MANA_COST = 50
local NODE_PROGRAM = "f06b65d8-4b69-4fdb-904f-435fe9adae34"   -- Begone!'s node program: takes the Mana per fists hit
local PUNCH_HIT = "0fb0db44-a6dc-4a72-b0a3-b079d6bbcabc"
local BEGONE_FX = "54afb1f0-df40-45ec-ad29-dd3c466d6dba"      -- Begone!'s effect program (hand glow, trail, Force)
local FISTS_1 = "06cb777d-8ee2-4e2c-bb2b-c5626cc01b9e"         -- Attack_Player_Unarmed_Fists_LightChain01
local FISTS_2 = "ff6e0695-da01-4d82-80e9-fecbdf7c22f2"         -- Attack_Player_Unarmed_Fists_LightChain02
local EXPLOSION = "80a2448f-945c-45f6-8fce-9b09ed61620c"
local ECHO_SOURCE = "a1954727-5a20-470b-894f-77fee5bf32f2"   -- Explosion_Player_Arrow_Explosive_SKILL_Secondary_ChainReaction
local FORCE_VFX_TEMPLATE = "64035eb6-f397-480a-a1dd-0d8be2e301ac"   -- VFX_Skill_Be_Gone_Force
local ECHO_RADIUS = 3
local ECHO_JOLT_HASH = 4253028658   -- Explosion_Player_Arrow_Explosive's 3 m sphere (same collider fields otherwise; area-hits.md)
local CFG = "keen::ecs::ImpactConfiguration"

return {
    slug = "v_begone",
    ops = {
        { op = "detach_text", node = BEGONE, field = "description", texts = { En_Us =
            "A magic-powered punch that pushes back and stuns enemies.\n\n"
            .. "Replaces your unarmed attacks as long as you have the necessary Mana available.\n"
            .. "With a wand or staff in hand, press the Skill key to throw it: when that punch connects, its force echoes "
            .. "to every enemy within 3 m of the target.\n\n<b>Cost:</b> %k Mana" } },
        { op = "set_config", node = BEGONE, config_id = MANA_CONFIG, value = MANA_COST, expect = 30 },
        { op = "vanilla_build", slug = "v_begone", node = BEGONE, node_guid = BEGONE_GUID,
            -- the node program checks and takes its own ManaLimit (data 30, no config); its copy `mana` takes 50
            node_program_patch = "mana",
            patches = {
                { name = "mana", source = NODE_PROGRAM, expect_id = 206038568, expect_words = 123,
                    checks = { { word = 92, value = 11 }, { word = 105, value = 11 }, { word = 116, value = 19 } },
                    set_data = { { offset = 0, expect = "1e000000", u32 = MANA_COST } } },
                { name = "punch_hit", source = PUNCH_HIT, expect_id = 526392744, expect_words = 302,
                    checks = {
                        { word = 205, value = 12 },                            -- the Begone! branch's applyDamage args start
                        { word = 222, value = 11 }, { word = 223, value = 4294901795 },   -- iconst $HitReaction_SKILL (v35)
                        { word = 247, value = 19 }, { word = 249, value = 2957839994 },   -- ecall applyDamage
                        { word = 250, value = 27 },                            -- pop (its result)
                        { word = 251, value = 8 }, { word = 252, value = 159 },   -- br -> @159
                    },
                    -- the punch's own "enough Mana for Begone" check (ManaCost v36, data 432, no config) at 50 as well
                    set_data = { { offset = 432, expect = "1e000000", u32 = MANA_COST } },
                    vars = {
                        { "echo", "ecs.TemplateReference", guid = "template:echo" },
                        { "fac", "bool", u8 = 1 },     -- copyParentFaction
                        { "lvl", "bool", u8 = 1 },     -- copyParentLevel
                        { "desp", "bool", u8 = 0 },    -- addDespawnLink
                        -- breakImpactHierarchy 1: the blast's hits are not the player's, so no on-hit effects
                        -- (with 0, Mana on hit per echoed enemy refunded the cost)
                        { "brk", "bool", u8 = 1 },
                    },
                    -- applyDamage's result is on the stack at 250: landed -> spawn the echo at the collision position ($#2);
                    -- the dummy push keeps the original pop balanced on both paths
                    insert = { at = 250, code = {
                        { "brf", "skip" },
                        { "ecall", "spawnEntity", "_", "$brk", "$desp", "$lvl", "$fac", "$echo", "_", "$#2",
                            "_", "_", "_", "_", "_" }, { "pop" },
                        "skip:",
                        { "iconst0" },
                    } } },
                { name = "echo_blast", source = EXPLOSION, expect_id = 2048003816, expect_words = 291,
                    set_data = {
                        { offset = 688, expect = "0200", hex = "0800" },            -- hitReactionType: ShortStun_BeGoneSkill
                        { offset = 512, expect = "0000803f", hex = "00000000" },    -- StaminaMod 0
                    } },
                -- the unarmed punches' hit with the 50 check, no echo
                { name = "punch_check", source = PUNCH_HIT, expect_id = 526392744, expect_words = 302,
                    checks = { { word = 146, value = 11 }, { word = 147, value = 4294901796 } },   -- iconst $ManaCost (v36)
                    set_data = { { offset = 432, expect = "1e000000", u32 = MANA_COST } } },
                -- Begone!'s effect program checks 55 (vanilla bug V8)
                -- Mana; our fists copies run it with the cost
                { name = "fx", source = BEGONE_FX, expect_id = 1529787714, expect_words = 146,
                    checks = { { word = 16, value = 11 }, { word = 17, value = 4294901761 } },   -- iconst $ManaCost (v1)
                    set_data = { { offset = 16, expect = "37000000", u32 = MANA_COST } } },
            },
            templates = {
                { name = "echo", source = ECHO_SOURCE,
                    expect_name = "Explosion_Player_Arrow_Explosive_SKILL_Secondary_ChainReaction", program_patch = "echo_blast",
                    set = {
                        { component = "keen::ecs::ColliderResourceComponent",
                            path = "colliders[1].dataArray[1].value.shape.radius", value = ECHO_RADIUS },
                        { component = "keen::ecs::ColliderResourceComponent",
                            path = "colliders[1].joltObjects[1].hash.value", value = ECHO_JOLT_HASH },
                        { component = CFG, path = "configValues.simple[1].value.value", expect = "None", value = "Big" },
                        { component = CFG, path = "configValues.simple[2].value.value.value", value = 0 },
                        { component = CFG, path = "configValues.simple[3].value.value", value = 0 },
                        { component = "keen::ecs::VfxComponentResource", path = "vfx",
                            value_from = { template = FORCE_VFX_TEMPLATE, path = "vfx" }, optional = true },
                    } },
            },
            sequences = {
                { name = "punch", source = "06cb777d-8ee2-4e2c-bb2b-c5626cc01b9e",
                    expect_name = "Attack_Player_Unarmed_Fists_LightChain01", length_ns = PUNCH_LENGTH_NS,
                    set_events = {
                        { event_type = "keen::actor::SpawnImpact", match = { impact = PUNCH_HIT },
                            set = { impact = "patch:punch_hit" } },
                        { event_type = "keen::actor::SpawnImpact", match = { impact = BEGONE_FX }, set = { impact = "patch:fx" } },
                    } },
                -- the vanilla unarmed combo steps with the 50 checks (no echo); the DLL plays them in place of the vanilla
                -- ones while Begone! is owned (emote_swap.redirect, ingame/begone_g.lua). Full length; step 1's window still leads to
                -- the vanilla step 2, which the redirect turns into ours.
                { name = "fists1", source = FISTS_1, expect_name = "Attack_Player_Unarmed_Fists_LightChain01",
                    set_events = {
                        { event_type = "keen::actor::SpawnImpact", match = { impact = PUNCH_HIT }, set = { impact = "patch:punch_check" } },
                        { event_type = "keen::actor::SpawnImpact", match = { impact = BEGONE_FX }, set = { impact = "patch:fx" } },
                    } },
                { name = "fists2", source = FISTS_2, expect_name = "Attack_Player_Unarmed_Fists_LightChain02",
                    set_events = {
                        { event_type = "keen::actor::SpawnImpact", match = { impact = PUNCH_HIT }, set = { impact = "patch:punch_check" } },
                        { event_type = "keen::actor::SpawnImpact", match = { impact = BEGONE_FX }, set = { impact = "patch:fx" } },
                    } },
            } },
    },
}
