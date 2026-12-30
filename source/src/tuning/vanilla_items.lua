-- Changes to vanilla items (spells, ammunition), for every player, no node needed. Plain data: tools/export.lua reads it and
-- tools/build.py writes it as content/items.json (Kiln's "items" data pack section: item name -> path -> value).
--
-- Lightning Wisp (all four tiers): it stays 60 s instead of 12 / 14 / 16 / 18 s and its damage modifier is 10 % lower.
-- Vanilla asks a 2.5 s cast for that short time. 0x63d242a0 (1674724000) is the item's time config, the summon's lifetime
-- (OBSERVED; the same config is the totems' and the skeleton's lifetime). dmgMod is 0.36 on every tier (OBSERVED).
-- Mana cost, charge time and the wisp's own template are vanilla.
--
-- test_only = true: only the test build (build.py --test) carries the entry.
-- Docs: docs/flameborn-skills/skills/v-lightning-wisp.md
local WISP = {
    ["impactValues.0x63d242a0"] = 60,
    ["damageSetup.dmgMod"] = { mul = 0.9 },
}

return {
    { test_only = true, item = "Ammo_T2_Spell_Lightning_Wisp_lvl12", fields = WISP },
    { test_only = true, item = "Ammo_T4_Spell_Lightning_Wisp_lvl20_Eternal", fields = WISP },
    { test_only = true, item = "Ammo_T6_Spell_Lightning_Wisp_lvl38", fields = WISP },
    { test_only = true, item = "Ammo_T7_Spell_Lightning_Wisp_lvl45_Eternal", fields = WISP },
}
