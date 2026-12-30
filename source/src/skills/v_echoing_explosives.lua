-- Echoing Explosives (VANILLA skill changed; Ranger node): an enemy hit by an Explosive Arrow triggers the second explosion
-- with 20 % chance for 40 % damage (vanilla 40 % for 50 %).
-- How: the node is a flag; the arrow's blast program bddf8631 rolls the chance and spawns the echo. Both blast templates run
-- a copy with the new chance that spawns a copy of the echo template with AttackMod 0.4. The vanilla echo stays as it is
-- (other skills copy it). The second vanilla program with this echo, 12313fe2, has no user in the game's data.
-- The same copy holds Shrapnel Blast's cap (+10 % damage per target, at most +50 %), since a template runs one program; the
-- text is in skills/v_shrapnel_blast.lua. The program counts the blast's targets, and only its Shrapnel Blast branch reads the count, so the count is cut to 5 there.
-- Docs: docs/flameborn-skills/skills/v-small-changes.md
local SHRAPNEL_MAX_TARGETS = 5   -- x 10 % each
local ECHOING_EXPLOSIVES = 530860338
local ATTACK_MOD = 2236524794   -- 80a2448f's AttackMod config, set by the echo template

return {
    slug = "v_echoing_explosives",
    ops = {
        { op = "detach_text", node = ECHOING_EXPLOSIVES, field = "description", texts = { En_Us =
            "Every enemy hit with an <b>Explosive Arrow</b> has a <b>20%%</b> chance to trigger a secondary explosion for "
            .. "<b>40%%</b> damage in a small radius." } },
        { op = "vanilla_build", slug = "v_echoing_explosives", node = ECHOING_EXPLOSIVES,
            patches = {
                { name = "blast", source = "bddf8631-6be9-462e-b1d1-f35e03cc18ad", expect_id = 172889249, expect_words = 303,
                    set_data = {
                        { offset = 48, expect = "cdcccc3e", hex = "cdcc4c3e" },   -- ChanceValue 0.4 -> 0.2
                        { offset = 176, expect = "274795a1205a0b47894f77fee5bf32f2", guid = "template:echo" },   -- Template_SKILL
                    },
                    checks = { { word = 126, value = 9 }, { word = 127, value = 167 }, { word = 167, value = 11 } },   -- brt -> 167: count x Beta
                    splices = { { at = 167, code = {   -- $#16 = GetStreamEventCount::count
                        { "gload", "$#16" }, { "iconst", SHRAPNEL_MAX_TARGETS }, { "ileq" }, { "brt", "counted" },
                        { "iconst", SHRAPNEL_MAX_TARGETS }, { "gstore", "$#16" },
                        "counted:",
                    } } } },
            },
            templates = {
                { name = "echo", source = "a1954727-5a20-470b-894f-77fee5bf32f2",
                    expect_name = "Explosion_Player_Arrow_Explosive_SKILL_Secondary_ChainReaction",
                    set = { { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[#" .. ATTACK_MOD .. "].value.value",
                        value = 0.4 } } },
            },
            retarget_templates = {
                { guid = "33c000db-c758-4a33-915d-d11ac9d17f55", name = "Explosion_Player_Arrow_Explosive", program_patch = "blast" },
                { guid = "604df395-1e08-4510-b480-07593ce1ffc3", name = "Explosion_Player_Arrow_Explosive_WaterHit", program_patch = "blast" },
            } },
    },
}
