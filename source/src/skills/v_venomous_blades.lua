-- Venomous Blades (VANILLA skill): research placeholder, NOT loaded (commented out in skills/_list.lua).
-- Docs: docs/flameborn-skills/skills/v-venomous-blades.md
--
-- Vanilla nodes:
--   * Venomous Blades (Ranger PassiveSkill, id = 1985702775, cost 2, raw text "Poison Blades"):
--       "Increases the chance to poison enemies to 30% when using Daggers with the Venomous Blades perk."
--   * Venom Mastery (Ranger PassiveSkill, id = 2561298721, cost 3, linked behind Venomous Blades, raw text "Poison Mastery"):
--       "Increases the damage dealt with the Venomous Blades Dagger perk by 100%."
--
-- Vanilla weapon perks (all 7 share Impact program 4abf7534-ad1c-45f3-9ba7-adbe812ea3bf, config 1524311620 = buff 52db2488):
--   * Perk_OnDamage_Dealt_Debuff_Poisoned_T1 (f2c7c6ff-3a01-489a-a9a5-3a85a396dd9a): base chance 0.04 (4%)
--   * Perk_OnDamage_Dealt_Debuff_Poisoned_T2 (10b7b337-1c62-407e-9ea7-3c8c56078d9c): base chance 0.05 (5%)
--   * Perk_OnDamage_Dealt_Debuff_Poisoned_T3 (e6a05fa9-ee3f-4ee3-a993-21089a3ad22f): base chance 0.06 (6%)
--   * Perk_OnDamage_Dealt_Debuff_Poisoned_T4 (b8472dec-beac-431f-9454-e6802d7baab6): base chance 0.07 (7%)
--   * Perk_OnDamage_Dealt_Debuff_Poisoned_T5 (cd229204-5569-4f0b-ac6a-a43a54e7b19f): base chance 0.08 (8%)
--   * Perk_OnDamage_Dealt_Debuff_Poisoned_T6 (63cf67dd-256e-4236-988d-27eab33c4dae): base chance 0.09 (9%)
--   * Perk_OnDamage_Dealt_Debuff_Poisoned_T7 (a6f9436e-9b11-4787-835e-ed6f9e2cf0cb): base chance 0.10 (10%)
-- Note: skills/venom_plunge.lua (Poisoned Talons) already patches a copy of 4abf7534 and retargets all 7 perks;
--       skills/venom_boss_bane.lua (Venom Bane) already patches a copy of f10ff30e and retargets debuff 1598185391.
--       Any future rework here must coordinate with those two patches so they don't overwrite each other.
--       Plan (not built yet): docs/flameborn-skills/skills/v-venomous-blades.md, Design: the 4abf7534 copy gets one
--       owner and both changes splice into it; the 30 % branch becomes perk chance + 0.10; the poison counts as Vile Poison for
--       the element mixes through an alias in lib/elemental_effects.lua.
--
-- How vanilla damage works (OBSERVED, impact_programs.jsonl / programs.jsonl / buffs.jsonl):
--   * Dynamic, not fixed per tier: 4abf7534 reads the triggering dagger hit's concluded healthChange (post-crit,
--     post-backstab, post-Dexterity, post-mitigation) into DamageSetup.Poison and passes it to applyBuff(52db2488).
--   * Debuff 52db2488 (id 1598185391, slot Debuff, ResetTime, 5.0 s) runs f10ff30e: waits 1.0 s first, then ticks
--     every 1.0 s (4-5 ticks), pure Damage.Poison, canCrit=false, canBeBlocked=false, attackCategory=0, scaleAttr=0.
--   * Without Venom Mastery: attacker = poisoned enemy, AttackMod = 1.0.
--   * With Venom Mastery:    attacker = player,         AttackMod = 2.0 (+ player attacker mods).
--   * Target DamageSusceptibility_Poison applies on every tick (double-dip on mitigation; mean 0.81 across enemies).
--   * Bytecode quirk in 4abf7534 (@133..@163): the 30% Venomous Blades branch passes DamageSetup1 (all iconst0 args)
--     instead of DamageSetup; in-game tests still ticked 15 -> 44 (51 on bosses with Venom Bane). Verify before patching.
local VENOMOUS_BLADES = 1985702775
local VENOM_MASTERY   = 2561298721
local POISON_DEBUFF   = 1598185391   -- 52db2488-61a6-4ed4-81be-0b06878f1fb5

return {
    slug = "v_venomous_blades",
    -- Research placeholder: no ops applied yet (commented out in skills/_list.lua).
    ops = {},
}
