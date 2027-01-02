-- Grabbing Hook (Neutral node)
-- Upgrades Grounding Hook: thrown while the player blocks, the grappling hook pulls ANY enemy to you, large ones included, not only
-- flying ones. Without blocking the hook is vanilla's or Hook Dash's (skills/hook_dash.lua), so both can be owned.
-- The game offers no hook in the held block: its two block loops switch CanInteract off. Owners play copies of them (`gated_sequences`
-- below) with the parry's own event that switches it on again. Other interactions work while blocking too, then, as in a parry.
-- How: a flag node. The hook code of the Kiln mod (aa-better-skills-kiln/src/HookDash.cs) changes the hook type for the
-- owner at the game's skill gate (PullTarget, gated as for a flying enemy: needs Grounding Hook) and again at the hook
-- attach, where the pull direction is decided. Nothing vanilla is written. Enemies without a hook anchor cannot be
-- targeted (adding anchors to their templates at start crashed the game: docs/mechanics/hookshot.md).
-- The throw plays a copy of the vanilla sequence that grabs 0.1 s earlier (`throw` below), and the enemy flies in 1.5 times as fast on
-- the same path (aa-better-skills-kiln/src/HookPull.cs).
-- On arrival the enemy is rooted for 2 s: `rooted` below, a copy of the debuff of the spell Entangle with its vines and sound, applied by
-- HookPull.cs. It runs the vanilla program 1f1d9752, whose default MovementMod is -1.0 on Movement_Mod (OBSERVED). The program skips
-- enemies with the tag ccbb2b7a (the Fog Dragon), as Entangle does. A rooted enemy can still attack.
-- Docs: docs/flameborn-skills/skills/grabbing-hook.md, docs/mechanics/hookshot.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620
local PARRY = "2b856cb6-c2d2-4e93-88d4-d07ee44c613d"   -- Ability_Player_Parry_AllWeapons
local ENTANGLE_DEBUFF = 2202972840   -- 89eed9d4-b36f-4f43-84bc-e414b207b42c, vanilla 6 s

-- a block loop with CanInteract, CanChangeVisceralTarget and CanChangeInteractionTarget on from 0.05 s, as in the parry (its 2nd event)
local function block(name, source, expect_name)
    return { name = name, source = source, expect_name = expect_name,
        add_events = { { from = PARRY, event_type = "keen::actor::EnableAbilityEvent", nth = 2, time_ns = 50000000 } } }
end

return {
    slug = "grabbing_hook",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 2, max_level = 0,   -- no levels (Rebound has 3 and a per-level text)
        name = { En_Us = "Grabbing Hook" },
        description = { En_Us = "While you <b>block</b>, <b>Grounding Hook</b> pulls <b>any</b> enemy towards you, not only flying ones, and faster. "
            .. "Pulled enemies are <b>rooted</b> in place for <b>2</b> seconds." },
        gated_sequences = {
            block("block", "b9cb2fed-4c44-426e-902d-57b5c54b402d", "Ability_Block"),
            block("block_daggers", "b4dcfbd0-3d1d-436b-a9ac-30977fb81036", "Ability_Block_Double_Daggers"),
        },
        -- Only the grab moves (times in seconds; the events must stay in time order). The length stays vanilla: the player's hook
        -- animation lasts as long as the throw and breaks on the ground when it is shorter.
        sequence_copies = { {
            name = "throw",
            source = "fda15b51-7ad1-4657-b14c-a5fbd91926a8", expect_name = "Movement_Tool_HookPull_Target",
            set_events = {
                { event_type = "keen::actor::ImpulseEvent", set = { time = 0.1 } },                      -- vanilla 0.2
                { event_type = "keen::VfxNotifierEvent", index = 1, set = { time = 0.1 } },              -- vanilla 0.2
                { event_type = "keen::actor::EnableAbilityEvent", index = 1, set = { time = 0.1 } },     -- vanilla 0.2
                { event_type = "keen::actor::HookEvent", set = { time = 0.1 } },                         -- vanilla 0.2: the grab
            },
        } },
        extra_buffs = { {
            name = "rooted",
            base_id = ENTANGLE_DEBUFF,
            effects_from = "base",        -- the vines and the sound
            slot = "Debuff",
            apply_type = "ResetTime",
            name_text = "Rooted",
            description = "Rooted in place: cannot move.",
            lifetime_ns = 2 * 1000000000,
            hide_duration = false,
            saved = false,
            impact = "1f1d9752-429e-472a-905f-cd35c5de8b13",
            configs = {},                 -- the program's default MovementMod is -1.0
        } },
    },
}
