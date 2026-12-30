-- Standing Melody (Neutral node, test build only): a prototype: the owner plays every instrument (Common, Rare, Epic) standing up.
--
-- How: owners play a copy of the instrument's sequence (src/SequenceSwap.cs) that never sits down: the Sitting state is not set, and the
-- three full-body animations (sit down, seated loop, get up) are the idle state. The arms play the game's own seated clips in the wand
-- casts' upper body layer, through states of ours in the player's animation graph (src/StandingMelody.cs, Kiln's PlayerAnimStates).
-- The loop state plays its clip once, 0.5 s longer than the sequence's own loop, and is started again inside that loop.
-- The copy `rest` is what src/StandingMelody.cs plays when the music stopped early (walking off, a weapon switch): the quick dismantle
-- sequence cut before its Dismantle event, moving allowed, with the overlay event naming our `rest` state, which leaves the arms at once.
-- The state GUIDs are UUIDv5 of the mod and the state's name; src/StandingMelody.cs compares them at load.
-- Docs: docs/flameborn-skills/skills/standing-melody.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): data only while playing.
local OVERLAY, ANIM, STATE = "keen::actor::SetAnimationOverlayEvent", "keen::actor::SetAnimationEvent", "keen::actor::SetStateEvent"
local IDLE = "2e701760-3fb1-4e08-b14a-4e012cac15d0"
local DONOR = "9075360d-d37d-45f4-bd4b-998c800ee20d"      -- a staff channel; each added event needs a source event of its own
local NO_TAG = "00000000-0000-0000-0000-000000000000"
local REST = "6dd4100a-6920-570f-9cc1-adeb7bcadda4"
local ENABLE = "keen::actor::EnableAbilityEvent"

-- first: the arms start as the instrument appears; again: inside the loop (1.18 s to `stop`); stop: where vanilla gets up
local INSTRUMENTS = {
    { key = "lute", name = "Lute", first = 0.45, again = 5.7, stop = 6.62,
        loop = "7ba401e4-e5e6-5f92-8147-dae136b69019", rest = "485d8a0f-4cb3-599e-9e4a-7e40035d196f",
        anims = { "fea6026e-8247-4554-b073-e8766e85979d", "248cef3a-4ed4-475d-a4bd-5b4366af2613", "46bae78a-8a9d-4e28-a07d-2ed29024af78" },
        guids = { "92317a71-fadf-489b-bb34-e7c506234753", "db26c76f-b810-4586-8032-487c92cd4bae", "8c6fa053-b711-4519-9540-00d30e176553" } },
    { key = "flute", name = "Flute", first = 0.62, again = 5.9, stop = 6.89,
        loop = "49e15202-c449-51de-8085-3e9285e0a52c", rest = "9f7977f3-8b0c-5237-8615-4e4a76a9cf83",
        anims = { "5a3a2529-9828-4258-8593-2274d770d974", "1ed006d2-38a4-40b5-9999-b22675daf01c", "f5f9d518-f617-4534-bd1f-fb6d470aa1a0" },
        guids = { "e3e895ea-72c9-4006-901e-8c380dd25d99", "5c85f2e5-4434-4fdc-87ae-657fa8f6015c", "884bc0c1-7657-40a7-b736-067bbbbcfe91" } },
    { key = "drum", name = "Drum", first = 0.77, again = 5.9, stop = 6.89,
        loop = "f8437eb5-14e8-5078-a755-7d6da46c6496", rest = "730eb5e9-80a2-5de2-b25e-13570350df06",
        anims = { "69a81c75-ab34-46cb-b64c-348e30c374b8", "b49ced65-1495-4593-9d33-1773ffb7287e", "bc000167-05b3-48e9-934b-10a67493bcb7" },
        guids = { "b8435691-4f46-44d5-859d-47dd6d7b924c", "52aae5c4-13c2-43e8-9694-b85cdbcccad3", "16d3f82a-79c1-4d21-a73b-f0998494a858" } },
    { key = "hangdrum", name = "HangDrum", first = 0.77, again = 5.9, stop = 6.89,
        loop = "c66bf59e-7152-5fa5-8d13-23a7e15e7ca4", rest = "8105e28b-25da-5989-811b-a52df34e64c2",
        anims = { "c657e2c0-7e27-4395-bd98-d0b7a2b04218", "ec2d1635-520e-4e82-8b7e-2d19a3edefbd", "e1c7f637-f1c3-40a1-a844-c8eb57a95498" },
        guids = { "2c1385cd-8d76-47af-893a-c1b116ac4fc7", "86083d9a-33d4-4071-84fb-adf7a15790b7", "166eb4e5-c5b0-4140-a614-39e5c2714216" } },
    { key = "harp", name = "Harp", first = 0.74, again = 5.95, stop = 6.96,
        loop = "34b47d06-1f81-5275-a552-31677f481678", rest = "052c4c89-bbe5-5e99-a606-d297a7c65197",
        anims = { "47379981-dfdb-4fd6-9e95-f54330740460", "3f832694-15f4-46c6-b698-62320164ffe0", "c17a188e-9fe3-4930-865f-c6894fd36b0b" },
        guids = { "f7b37367-e53d-4151-9f51-6e5a27ee7b78", "f8b1a9b3-1d40-4e76-abce-ea45b3b075a0", "ffd97a3e-d907-4f42-bd4c-5789d84fde2e" } },
}

local function arms(nth, time, state)
    return { from = DONOR, event_type = OVERLAY, nth = nth, time_ns = math.floor(time * 1e9 + 0.5),
        set = { requiredEntityTag = NO_TAG, overlayName = state, retriggerAnimation = true } }
end

local gated = {}
for _, i in ipairs(INSTRUMENTS) do
    for n, tier in ipairs({ "", "_Rare", "_Epic" }) do
        gated[#gated + 1] = { name = i.key .. tier:lower(), source = i.guids[n], expect_name = i.name .. tier,
            add_events = { arms(1, i.first, i.loop), arms(2, i.again, i.loop), arms(3, i.stop, i.rest) },
            set_events = {
                { event_type = STATE, index = 0, set = { mask = { "PlayingInstrument" } } },            -- vanilla: Sitting
                { event_type = ANIM, match = { animationName = i.anims[1] }, set = { animationName = IDLE } },
                { event_type = ANIM, match = { animationName = i.anims[2] }, set = { animationName = IDLE, retriggerAnimation = false } },
                { event_type = ANIM, match = { animationName = i.anims[3] }, set = { animationName = IDLE, retriggerAnimation = false } },
            } }
    end
end

return {
    slug = "standing_melody",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = 2166505620, clone_expect = "Rebound",
        id_guid = true,
        flag = true,                 -- no program: Rebound's would add Stamina Regeneration
        cost = 1, max_level = 0,
        name = { En_Us = "Standing Melody" },
        description = { En_Us = "Prototype: you play <b>Instruments</b> while standing." },
        gated_sequences = gated,
        sequence_copies = {
            { name = "rest", source = "864be35e-bf34-48c2-89bf-eb2620f135c4", expect_name = "Building_Dismantle_Quick",
                length_ns = 200000000,       -- before Dismantle (0.233 s)
                set_events = {
                    { event_type = ENABLE, index = 0, set = { mask = { "CanTriggerPrimary", "CanTriggerHeavy", "CanTriggerSecondary",
                        "CanTriggerSpecialAbility", "CanEvade", "CanBlock", "CanJump", "CanSprint", "CanSneak", "CanShowHitReaction",
                        "CanRecharge", "CanInteract", "CanMove", "CanRotate" } } },
                    { event_type = ENABLE, index = 1, set = { time = 0 } },
                    { event_type = OVERLAY, index = 0, set = { time = 0, overlayName = REST, retriggerAnimation = true } },
                } },
        },
    },
}
