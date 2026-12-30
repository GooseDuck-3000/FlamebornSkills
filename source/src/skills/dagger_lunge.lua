-- Dagger Lunge (Ranger node)
-- The dagger heavy attack lunges three times as far forward. VERIFIED (no hitbox jank).
--
-- How (docs/mechanics/skill-gating.md): the movement event has no skill gate, so the node gates the whole attack. A copy
-- of the vanilla dagger heavy (Attack_Player_Melee_Heavy_Daggers_1_HitFlee, c1f2877e) gets a RootMotionScaleModifierEvent
-- (copied from the dagger dodge attack fb000073) over the lunge window, forward (z) x3. Owners reach the copy by every
-- path into the vanilla heavy:
--   * item entry: each dagger weapon (build/dagger_items.lua) gets a twin of its heavy entry, requiredSkill = this node;
--   * the first light attack's Heavy window (Attack_Player_Double_Daggers01, 8a3ff9c3): twinned (vanilla forbids the
--     node, the twin requires it);
--   * heavy -> heavy: the copy's own Heavy window leads to the copy.
-- A flag node: no program. id_guid: the gates name the node by its GUID.
-- Docs: docs/flameborn-skills/skills/dagger-lunge.md
local REBOUND = 2166505620
local HEAVY = "c1f2877e-5e00-4544-8fdf-50bc843ed34a"         -- Attack_Player_Melee_Heavy_Daggers_1_HitFlee
local LIGHT_1 = "8a3ff9c3-df1c-4627-8dac-7e4296b59fd1"       -- Attack_Player_Double_Daggers01
local DODGE_ATTACK = "fb000073-9651-4733-a182-5bede739d3a8"  -- Attack_Player_Melee_Special_DodgeAttack_Daggers
local FORWARD = 3                                            -- test value (balancing pass)

return {
    slug = "dagger_lunge",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        id_guid = true,
        cost = 2, max_level = 0,
        name = { En_Us = "Dagger Lunge" },
        description = { En_Us = "Your <b>dagger heavy attack</b> lunges <b>three times</b> as far forward." },
        gated_sequence = {
            name = "lunge",
            source = HEAVY,
            expect_name = "Attack_Player_Melee_Heavy_Daggers_1_HitFlee",
            add_events = { {
                from = DODGE_ATTACK,
                event_type = "keen::actor::RootMotionScaleModifierEvent",
                time_ns = 633333334,                            -- the lunge window (the target warp's)
                set = {
                    duration = { value = 100000000 },           -- 0.1 s
                    scaleMod = { x = 1, y = 1, z = FORWARD },
                    requiredEntityTag = "00000000-0000-0000-0000-000000000000",
                },
            } },
            self_trigger = "Heavy",
            windows = { { sequence = LIGHT_1, expect_name = "Attack_Player_Double_Daggers01", trigger = "Heavy" } },
            items = "build.dagger_items",
        },
    },
}
