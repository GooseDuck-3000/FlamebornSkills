-- Venom Bane (Neutral node, behind Venom Mastery; 1 level)
-- Poison ticks from the Venomous Blades dagger perk deal +15 % damage to bosses; personal and poison-only. VERIFIED
-- (boss ticks 44 -> 51; normal enemies unchanged).
-- How (docs/mechanics/impact-programs.md#how-to):
--   * node: Venom Mastery clone (flag node, no program). id_guid: its id is the hash of a GUID, so programs can check it
--     with IsSkillUnlocked (a NodeReference is a GUID whose FNV-1a = node id).
--   * boss tag: build/tags.lua tags every template with a Boss component (no common vanilla boss tag exists).
--   * patch: copy of the poison tick program f10ff30e (buff 1598185391). In the Venom Mastery branch (L103:
--     attacker = the poisoner, attackMod = AttackMod_Skill 2.0) we insert:
--       am = AttackMod_Skill x 1; if hasEntityTag(target, boss tag) and IsSkillUnlocked(this node, poisoner):
--       am = am x 1.15   -- and applyDamage uses $am instead of $#19 (word 128).
--     The buff is retargeted to the copy. Disassembly: the dumper's programs.jsonl.
-- Docs: docs/skills/venom-bane.md
local VENOM_MASTERY = 2561298721
return {
    slug = "venom_boss_bane",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = VENOM_MASTERY, clone_expect = "Venom Mastery",
        id_guid = true,
        cost = 1, max_level = 0,
        name = { En_Us = "Venom Bane" },
        description = { En_Us = "Poison from the <b>Venomous Blades</b> Dagger perk deals <b>15%%</b> more damage to bosses." },
        patches = {
            {
                name = "poison_tick",
                source = "f10ff30e-bfb3-42e6-96b6-7ec1784421f0", expect_id = 492488320, expect_words = 196,
                checks = {
                    { word = 103, value = 12 },            -- iconst0 (start of the Venom Mastery branch, L103)
                    { word = 127, value = 11 },            -- iconst
                    { word = 128, value = 4294901779 },    -- $#19 AttackMod_Skill
                    { word = 140, value = 19 },            -- ecall
                    { word = 142, value = 2957839994 },    -- applyDamage
                },
                vars = {
                    { "am", "float32" },
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },   -- Mul
                    { "one", "float32", u32 = 0x3F800000 },                    -- 1.0
                    { "bossmod", "float32", u32 = 0x3F933333 },                -- 1.15
                    { "bosstag", "ecs.EntityTagReference", guid = "boss_tag" },
                    { "node", "skilltree_nodes.NodeReference", guid = "node" },
                },
                replace = { { word = 128, value = "$am" } },
                insert = { at = 103, code = {
                    { "ecall", "mul", "$am", "$mulop", "$#19", "$one" }, { "pop" },
                    { "ecall", "hasEntityTag", "$#0", "$bosstag" }, { "brf", "skip" },
                    { "ecall", "IsSkillUnlocked", "$node", "$#2" }, { "brf", "skip" },
                    { "ecall", "mul", "$am", "$mulop", "$am", "$bossmod" }, { "pop" },
                    "skip:",
                } },
                retarget_buffs = { 1598185391 },
            },
        },
    },
}
