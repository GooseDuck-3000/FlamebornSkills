-- Rapid Blink (Mage node): after a Blink the player can move, turn, jump, block and attack 0.30 s after its start; vanilla (and
-- without this node) 0.667 s. With a direction held they run on without the landing animation; standing still it plays, from 0.45 s.
-- That end also gives the next Blink back at once, so Blinks chain faster than vanilla's 0.667 s (wanted). Each
-- costs 10 Mana (src/BlinkMana.cs); without the Mana the Blink is vanilla's. Everything else is vanilla: distance, Stamina cost, look and sound. Does nothing without Blink.
-- Docs: docs/flameborn-skills/skills/rapid-blink.md
--
-- How: a flag node (no program); its owners play a copy of the Blink sequence (Ability_Movement_Skill_Blink, c83b2bcd;
-- src/SequenceSwap.cs swaps it in at the sequence start). Only owners of Blink ever start that sequence. Timeline (game data,
-- OBSERVED): invisible 0.02-0.27 s, landing animation from 0.30 s, evading collider until 0.35 s, then at 0.667 s one
-- EnableAbilityEvent gives everything back. The copy:
--   * adds three EnableAbilityEvents at FREE_AT, copied from the dodge roll (01ff63b6), whose masks are what we want: attacks, jump
--     and turning; block; moving. The vanilla event at 0.667 s stays: it brings back CanEvade and CanUseTool;
--   * ends PreserveVelocity (0.05-0.667 s: the body keeps its speed) then too, so it does not hold against the player's input;
--   * starts the landing animation at LAND_AT. The game ends a sequence once CanMove is on and the player holds a direction (its
--     default, SetAbortByMovement turns it off; OBSERVED in the client's code and in game), so that player never gets there;
--   * goes to the idle animation at IDLE_AT, while the player is invisible: the animation graph blends the teleport pose out over
--     0.3 s, and seen in full that looks like a landing. Not before the teleport clip's 0.2 s are over: it moves the player (2.09 m,
--     OBSERVED), and from 0.10 s the Blink itself was cut (VERIFIED);
--   * starts the evasion attacks at ATTACK_AT. The Blink has two Primary windows, one for Evasion Attack (every melee weapon), one for
--     the wands' node; an attack pressed in them waits for followUpTime (vanilla 0.325 s). The end by movement throws a waiting
--     attack away, so it must start before FREE_AT. The windows open at WINDOW_AT, since that end also closes them early.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): data only.
local REBOUND = 2166505620
local BLINK_SEQ = "c83b2bcd-979d-4acc-8199-ef981b0f517d"   -- Ability_Movement_Skill_Blink
local ROLL = "01ff63b6-56f4-483b-bf86-64639a062265"        -- Ability_Movement_Dodge
local LANDING = "37839060-9d8f-4ba2-ac8e-4fed829d8b45"     -- the landing animation (vanilla: from 0.30 s)
local IDLE = "2e701760-3fb1-4e08-b14a-4e012cac15d0"        -- the idle animation state (every body's default)
local PRESERVE_FROM = 0.05                                 -- s: vanilla start of PreserveVelocity

local FREE_AT = 0.30                                       -- s: control back (vanilla 0.667); visible again at 0.267
local LAND_AT = 0.45                                       -- s: landing animation (vanilla 0.30); after FREE_AT, so the end by movement comes first
local IDLE_AT = 0.2333                                     -- s: out of the teleport pose, two frames after its clip ends
local WINDOW_AT = 0.05                                     -- s: an evasion attack can be pressed from here (vanilla 0.20)
-- s: a pressed evasion attack starts (vanilla 0.325). After 0.267 (visible again, gravity back); 0.03 s before FREE_AT, because the game
-- checks for movement before it starts a waiting attack, so one whole simulation step has to fit in between
local ATTACK_AT = 0.27

-- the roll's nth EnableAbilityEvent, at FREE_AT
local function enable(nth)
    return { from = ROLL, event_type = "keen::actor::EnableAbilityEvent", nth = nth, time_ns = math.floor(FREE_AT * 1e9 + 0.5) }
end

return {
    slug = "rapid_blink",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        id_guid = true,
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 3, max_level = 0,
        name = { En_Us = "Rapid Blink" },
        description = { En_Us = "You recover faster from <b>Blink</b>: you can move, jump, block and attack again <b>55%%</b> sooner, and chain Blinks faster while moving."
            .. " Without enough Mana, Blink works as usual."
            .. "\n\n<b>Cost:</b> 10 Mana per Blink\n\nRequires <b>Blink</b>." },
        gated_sequences = { {
            name = "blink", source = BLINK_SEQ, expect_name = "Ability_Movement_Skill_Blink",
            add_events = {
                enable(4),   -- CanTriggerPrimary, Heavy, Secondary, SpecialAbility, CanJump, CanRotate
                enable(6),   -- CanBlock
                enable(7),   -- CanMove
                -- out of the teleport pose while the player is invisible: Blink's first SetAnimationEvent, with the idle state
                { from = BLINK_SEQ, event_type = "keen::actor::SetAnimationEvent", nth = 1, set = { animationName = IDLE },
                  time_ns = math.floor(IDLE_AT * 1e9 + 0.5) },
            },
            set_events = { {
                event_type = "keen::actor::PreserveVelocity",
                set = { duration = FREE_AT - PRESERVE_FROM },   -- a Kiln clone field: seconds
            }, {
                event_type = "keen::actor::SetAnimationEvent",
                match = { animationName = LANDING },
                set = { time = LAND_AT },
            }, {
                event_type = "keen::actor::SetActionOportunity",   -- both windows: melee and wands
                set = { time = WINDOW_AT, followUpTime = ATTACK_AT },
            } },
        } },
    },
}
