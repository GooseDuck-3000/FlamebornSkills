-- Indomitable (Warrior node; a duo with Cornered Beast)
-- +1 % melee attack speed per 4 % of Health missing, counted up to 80 % missing: the full +20 % is reached at 20 % Health
-- and does not grow below it (it rewards staying near the threshold, not being as low as possible). VERIFIED.
-- Attack speed = the next combo attack starts sooner (as vanilla Heavy Hitter); the swing animation itself is not faster.
-- How: ingame/attack_speed.lua (Health -> one per-player total with Momentum, sent on change) + the core DLL
-- (native/src/attack_speed.cpp: the player's own follow-up slots). This node is a flag (its own program idles).
-- The values live in ingame/attack_speed.lua (INDOMITABLE_STEP, INDOMITABLE_CAP); keep the tooltip below in step.
-- Docs: docs/skills/cornered-beast-indomitable.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local STEP_PCT = 4                                   -- tooltip only: ingame/attack_speed.lua INDOMITABLE_STEP
local CAP_MISSING = 80                               -- tooltip only: ingame/attack_speed.lua INDOMITABLE_CAP
local MAX_BONUS = math.floor(CAP_MISSING / STEP_PCT) -- 20 (%)
local FULL_AT = 100 - CAP_MISSING                    -- 20 (% Health)

return {
    slug = "indomitable",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 0,
        name = { En_Us = "Indomitable" },
        description = { En_Us = "Attack <b>1%%</b> faster per <b>" .. STEP_PCT .. "%%</b> Health missing: your next "
            .. "melee attack in a combo starts sooner."
            .. "\n\nMaximum: <b>+" .. MAX_BONUS .. "%%</b> attack speed, reached at <b>" .. FULL_AT
            .. "%%</b> of your maximum Health." },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = { { "unused", "bool" } },
                code = { "idle:", { "rvm" }, { "br", "idle" }, { "halt" } },
                shutdown = { { "halt" } },
            },
        },
    },
}
