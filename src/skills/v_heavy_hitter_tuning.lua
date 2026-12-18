-- Heavy Hitter tuning (VANILLA skill change). PARKED: not loaded (commented out in skills/_list.lua) until the balancing
-- pass (docs/PRE-RELEASE.md release to-do 5); vanilla Heavy Hitter ships unchanged.
-- Idea: two-handed melee weapons are slightly underpowered; raise the vanilla node's attack speed bonus. No node of our
-- own; build/attack_speed.lua scans the attack sequences.
-- Docs: docs/mechanics/attack-speed-and-animation.md
--
-- Vanilla: Heavy Hitter (3377542145, GUID 568efd0b-…) shortens the gated combo follow-up, e.g. greatsword
-- 0.816 s -> 0.716 s (+14 % attack speed; the tooltip says 10 %). Ours: followUpTime = ungated / (1 + BONUS).
--
-- The change is made LIVE in game (ingame/seq_mods.lua, write_loaded_field) from `windows` below; the pregame step only
-- scans (MODE "scan"; editing in pregame made the startup save panic).
-- Rule: followUp = min(vanilla gated, ungated / (1 + BONUS)), never before the window opens.
local HEAVY_HITTER = 3377542145
local BONUS = 0.50   -- eye-test value (obvious in game); final value about 0.20
local MODE = "scan"  -- "one" made the startup save PANIC (every mod's changes rolled back). Data edits of attack sequences are refused by ShroudForge; the edit moves to the DLL. Never set "one"/"all" again.

return {
    slug = "heavy_hitter_tuning",
    ops = {   -- tooltip %k: 10% -> 20%
        { op = "set_config", node = HEAVY_HITTER, config_id = 1674724000, value = BONUS, expect = 0.1 },
    },
    attack_speed = {
        node_guid = "568efd0b-0282-43ca-95f8-7f3b7ec45a08",
        bonus = BONUS,
        mode = MODE,
        -- From the scan log: { sequence, event (1-based), opens s, gated s, ungated s }.
        windows = {
            { "9121c278-846e-41da-abab-fada409f1bb4", 11, 0.250, 0.716, 0.816 },   -- Primary
            { "9121c278-846e-41da-abab-fada409f1bb4", 14, 0.250, 0.716, 0.816 },   -- Heavy
            { "e4c3cdcc-d53c-4438-8da6-9351199000f8", 12, 0.267, 0.600, 0.700 },   -- Primary
            { "e4c3cdcc-d53c-4438-8da6-9351199000f8", 14, 0.267, 0.700, 0.900 },   -- Heavy
            { "50813e0e-188f-434c-8e9c-7ca1ae2f08e3", 13, 0.400, 0.833, 0.900 },   -- Heavy
            { "50813e0e-188f-434c-8e9c-7ca1ae2f08e3", 16, 0.400, 0.816, 0.900 },   -- Primary
            { "dd58b7e4-6520-483a-86fb-4974e9048021", 9, 0.267, 0.900, 1.000 },    -- Heavy
            { "dd58b7e4-6520-483a-86fb-4974e9048021", 10, 0.267, 0.900, 1.000 },   -- Primary
            { "de7803e7-3438-49c3-a977-a814d573e9ca", 10, 0.217, 0.950, 1.050 },   -- Heavy
            { "de7803e7-3438-49c3-a977-a814d573e9ca", 11, 0.217, 0.950, 1.050 },   -- Primary
            { "cbbdbb13-db08-4887-a131-09a5a49e0eb0", 13, 0.517, 0.900, 1.000 },   -- Primary
            { "cbbdbb13-db08-4887-a131-09a5a49e0eb0", 14, 0.517, 0.900, 1.000 },   -- Heavy
            { "cdbf252e-08d3-4354-8387-09ecbb0b75df", 25, 0.683, 1.116, 1.316 },   -- Heavy
            { "cdbf252e-08d3-4354-8387-09ecbb0b75df", 26, 0.683, 1.116, 1.316 },   -- Primary
            { "a4ee9b67-373e-48ce-bfbd-53430b7e6c23", 14, 0.517, 1.000, 1.300 },   -- Primary (vanilla already +30%: kept)
            { "0427db88-8c66-443b-bb07-92f79e116aa0", 15, 0.333, 1.033, 1.150 },   -- Heavy
            { "0427db88-8c66-443b-bb07-92f79e116aa0", 19, 0.333, 1.033, 1.150 },   -- Primary
            { "9cc96e26-5bd8-4441-9da2-df942638262f", 13, 0.750, 1.000, 1.100 },   -- Primary
            { "9cc96e26-5bd8-4441-9da2-df942638262f", 14, 0.750, 1.000, 1.100 },   -- Heavy
        },
        -- Seeds: one normal and one epic weapon per two-handed melee category (their sequences and follow-ups).
        seeds = {
            "73f2d21c-fe76-41e4-b7d0-d4d3a7790fc7",   -- Weapon_T1_2H_GreatSword_01
            "be7819b9-c65d-43ed-aeb7-ae39f7af4575",   -- Weapon_T1_2H_GreatSwordEpic_01
            "e630f86b-a17e-4b29-8f40-3c17b5bb6c29",   -- Weapon_T1_2H_GreatAxe_01
            "5c5765d8-1117-45d7-8e69-0063241c08e3",   -- Weapon_T1_2H_GreatAxeEpic_01
            "69026f88-cb79-4622-8bb4-56ccceaf173f",   -- Weapon_T1_2H_Hammer_01
            "d29b565e-d9ea-4dad-9e02-5234f34f8826",   -- Weapon_T1_2H_HammerEpic_01
            "43b092a6-f4c7-4f45-bb18-fe66edd3f90a",   -- Weapon_T3_2H_Hammer_01 (second hammer category)
            "6b14353a-6f18-43b8-9dd0-ea907c89f76b",   -- Weapon_T3_2H_HammerEpic_01
        },
    },
}
