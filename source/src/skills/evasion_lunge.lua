-- Evasive Strike (Warrior node; slug evasion_lunge)
-- The evasion attack of every melee weapon dashes further (five sequences).
--
-- How (as Dagger Lunge), per sequence: a copy of the evasion attack, e.g. sword (Attack_Player_Melee_Special_DodgeAttack_Sword,
-- 68a2a847), whose own RootMotionScaleModifierEvent (0-0.75 s, vanilla z 1.5) gets a larger forward scale. Each weapon
-- (build/*_items.lua) gets a twin of its evasion attack entry, gated by this node, before the vanilla entry (which is
-- gated by Evasion Attack; build/sequences.lua source_skill).
-- The node sits behind Evasion Attack: an entry holds one requiredSkill, so owning this node alone would grant the
-- attack. No combo window leads into an evasion attack, so the item entry is the only path.
-- A flag node: no program. id_guid: the gate names the node by its GUID.
-- Docs: docs/flameborn-skills/skills/evasion-lunge.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): data only.
local REBOUND = 2166505620
local EVASION_ATTACK_GUID = "9ac92905-a279-49c0-bf3b-71d7073f4d9b"  -- its GUID in the item entries
local FORWARD = 2.5                                                 -- vanilla 1.5; 3 and more is too much with the vanilla pull
local WARP_MAX_SCALE = 1.5                                          -- vanilla 2.5

-- One evasion attack: copy + gated twin on the weapons that use it. `name` is part of the copy's GUID: never change it.
local function variant(name, source, expect_name, items)
    return {
        name = name, source = source, expect_name = expect_name, items = items,
        source_skill = EVASION_ATTACK_GUID,
        set_events = { {
            event_type = "keen::actor::RootMotionScaleModifierEvent",
            set = {
                scaleMod = { x = 1, y = 1, z = FORWARD },
                requiredEntityTag = "00000000-0000-0000-0000-000000000000",   -- vanilla value, as text (as Dagger Lunge)
            },
        }, {
            -- the pull towards the target (aim assist): weaker stretch (without it: hard to aim)
            event_type = "keen::actor::RootMotionWarpEvent",
            set = {
                maxScale = WARP_MAX_SCALE,
                requiredEntityTag = "00000000-0000-0000-0000-000000000000",
            },
        } },
    }
end

return {
    slug = "evasion_lunge",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        id_guid = true,
        cost = 2, max_level = 0,
        name = { En_Us = "Evasive Strike" },
        description = { En_Us = "Your <b>Evasion Attack</b> with a <b>melee weapon</b> dashes further forward." },
        gated_sequences = {
            variant("sword", "68a2a847-e512-4f0f-9419-0178aa6f9eaa", "Attack_Player_Melee_Special_DodgeAttack_Sword", "build.sword_items"),
            variant("axe_mace", "5fd35fdb-e852-4745-8c15-7c3353240730", "Attack_Player_Melee_Special_DodgeAttack_Mace", "build.axe_mace_items"),
            variant("daggers", "fb000073-9651-4733-a182-5bede739d3a8", "Attack_Player_Melee_Special_DodgeAttack_Daggers", "build.dagger_items"),
            variant("greatsword", "ffde435c-5ad0-4634-b0fd-59452e8b3c6a", "Attack_Player_Melee_Special_DodgeAttack_Greatsword", "build.greatsword_items"),
            variant("two_handed", "d3bb886b-62a4-489d-9370-176893cd4ab1", "Attack_Player_Melee_Special_DodgeAttack_Hammer", "build.two_handed_items"),
        },
    },
}
