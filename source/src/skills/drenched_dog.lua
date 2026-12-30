-- Drenched Dog (Warrior node): third step of vanilla Wet Dog / Soaked Dog. Wet and Soaked reduce Stamina
-- and Stamina Regeneration by 5 % instead of 10 %, and Wet lasts 3 minutes shorter. docs/flameborn-skills/skills/drenched-dog.md.
--
-- Built as data, the way the precursors work (docs/flameborn-skills/skills/drenched-dog.md "Built from"):
--   * node: Wet Dog clone (flag node, no program of its own in vanilla), id_guid so programs can check it with
--     IsSkillUnlocked. Wet Dog / Soaked Dog are only flags: the Wet and Soaked buff programs check them and swap
--     their -0.3 configs for constants -0.2 (Wet Dog) / -0.1 (both) (OBSERVED, dumper gem_programs.jsonl).
--   * patches: copies of the Wet program d4ec4125 (buff 2886977219) and the Soaked program bbd47026 (buff 3276539872),
--     both buffs retargeted to the copies. Inserted where the target is known: if this node is unlocked, set the
--     "both owned" constants (StaminaMod2, regmod2: -0.1) to -0.05 and jump to that branch. So it works with or
--     without Wet Dog / Soaked Dog. The shutdown reverts through the
--     same variables, so the values stay consistent.
--   * node program: WetDurationReduction (sint32, seconds) +180 while owned. The buff apply (sub_1403B3540, OBSERVED
--     in IDA on an older build) subtracts that many seconds from Wet's lifetime when Wet is applied
--     (clamped at 0): only new Wet applications are shorter, not one already running.
-- VERIFIED.
local WET_DOG = 1003909512
local WET_DURATION_REDUCTION = "0a52c4b7-777c-4022-a258-ccdab4d15848"   -- sint32, docs/data/attributes.md

-- Code inserted into both copies: if Drenched Dog is unlocked on the target ($#0), the "-0.1" pair becomes -0.05,
-- then jump to the branch that applies that pair. `mod` / `reg` = the original StaminaMod2 / regmod2 variables.
local function drench(mod, reg, branch)
    return {
        { "ecall", "IsSkillUnlocked", "$node", "$#0" }, { "brf", "skip" },
        { "gload", "$half" }, { "gstore", mod },
        { "gload", "$half" }, { "gstore", reg },
        { "br", branch },
        "skip:",
    }
end

local function change(native)
    return { "ecall", native, "$attr", "$op", "$store", "$sign", "$root", "_", "$val", site = "wet_duration" }
end

-- A fresh table per patch: build/apply.lua resolves guid = "node" in place.
local function patch_vars()
    return {
        { "node", "skilltree_nodes.NodeReference", guid = "node" },
        { "half", "float32", u32 = 0xBD4CCCCD },   -- -0.05
    }
end

return {
    slug = "drenched_dog",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = WET_DOG, clone_expect = "Wet Dog",
        id_guid = true,
        cost = 2, max_level = 0,
        name = { En_Us = "Drenched Dog" },
        description = { En_Us = "Weakens the effect of the <b>Wet</b> and <b>Soaked</b> debuffs.\n\n"
            .. "Stamina and Stamina Regeneration is reduced by <b>5%%</b> instead of <b>10%%</b>.\n"
            .. "<b>Wet</b> lasts <b>3</b> minutes shorter.\n\n"
            .. "<b>Wet</b> \nReduces Stamina and Stamina Regeneration by <b>30%%</b> for <b>15</b> minutes. "
            .. "Warmth reduces the remaining duration.\n\n"
            .. "<b>Soaked</b> \nReduces Stamina and Stamina Regeneration by <b>30%%</b> for <b>30</b> seconds. "
            .. "Also reduces <b>Ice and Shock Resistances</b> by <b>30%%</b> but increases <b>Fire Resistance</b> by "
            .. "<b>30%%</b>.\n<b>Soaked</b> can be applied to enemies.\n<b>Soaked</b> duration can not be reduced by "
            .. "warmth, and transitions into the <b>Wet</b> debuff once it ends." },
        patches = {
            {
                name = "wet",
                source = "d4ec4125-9a19-4626-9de5-ea746821ef06", expect_id = 3272318990, expect_words = 206,
                checks = {
                    { word = 6, value = 11 },              -- iconst $#0 (start of the Wet Dog check)
                    { word = 7, value = 4294901760 },      -- $#0 GetBuffTarget::entityId
                    { word = 11, value = 1255899894 },     -- IsSkillUnlocked site (Wet Dog)
                    { word = 26, value = 31 },             -- brt -> @31, the "both owned" branch
                    { word = 31, value = 11 },             -- iconst (that branch's first word)
                },
                vars = patch_vars(),
                insert = { at = 6, code = drench("$#1", "$#4", "@31") },   -- v1 StaminaMod2, v4 regmod2
                retarget_buffs = { 2886977219 },
            },
            {
                name = "soaked",
                source = "bbd47026-b95a-4328-ad85-129398321299", expect_id = 1421566832, expect_words = 279,
                checks = {
                    { word = 76, value = 78 },             -- brt -> @78 (after the player faction check)
                    { word = 78, value = 11 },             -- iconst $#0 (start of the Wet Dog check)
                    { word = 79, value = 4294901760 },     -- $#0 GetDefaultTarget::targetId
                    { word = 99, value = 104 },            -- brt -> @104, the "both owned" branch
                    { word = 104, value = 11 },            -- iconst (that branch's first word)
                },
                vars = patch_vars(),
                insert = { at = 78, code = drench("$#3", "$#6", "@104") },   -- v3 StaminaMod2, v6 regmod2
                retarget_buffs = { 3276539872 },
            },
        },
        program = {
            template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Silent Stride's / Rebound's)
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "attr", "AttributeReference", guid = WET_DURATION_REDUCTION },
                    { "val", "sint32", u32 = 180 },                -- seconds off every new Wet
                    { "op", "impact_nodes.ValuesMathOperator" },   -- 0 = Add
                    { "store", "sint32" },
                    { "sign", "bool" },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    change("applyAttributeValue"), { "pop" },
                    "loop:",
                    { "rvm" },
                    { "br", "loop" },
                    { "halt" },
                },
                shutdown = {
                    change("revertApplyAttributeValue"), { "pop" },
                    { "halt" },
                },
            },
        },
    },
}
