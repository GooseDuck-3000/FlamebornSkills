-- Cornered Beast (Warrior node; a duo with Indomitable)
-- +1 % melee damage per STEP_PCT (2) % of Health missing, counted up to CAP_MISSING (80) % missing: the full +40 % is
-- reached at 20 % Health and does not grow below it (it rewards staying near the threshold, not being as low as
-- possible). VERIFIED.
-- Melee = WeaponCategoryDamageMod_ Single, TwoHand, GreatSword, Dagger, Unarmed (all melee; not Bow, Staff, Wand,
-- Throwable).
-- -- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): node program only
-- (no Lua, no DLL); every frame the cheapest exit first (a 250 ms time gate: healing has no event to react to); on the
-- check Health and Health_Max are fetched and the attributes change only when the whole-step value changed (revert,
-- apply; Momentum's route: own stored values per call site, zeroed before each apply). Shutdown reverts.
-- Docs: docs/flameborn-skills/skills/cornered-beast-indomitable.md
local REBOUND = 2166505620
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local HEALTH = "61f22138-a061-4b3f-a15e-35953e731112"
local HEALTH_MAX = "f774bdd4-13a8-4f62-a33e-9630f601b285"
-- WeaponCategoryDamageMod_* of the melee attack types (real GUIDs, docs/data/attributes.md)
local DAMAGE_MODS = {
    "57cffa3d-61d1-4fca-a403-e7522f2465df",   -- _Single (one-handed)
    "9dc579ef-427c-4fe2-a1b2-9b511e3946d7",   -- _TwoHand
    "d593b4af-abee-44d6-85c6-402f44a784f1",   -- _GreatSword
    "dec5450a-bf9c-43d3-a5cb-77e2ed342043",   -- _Dagger
    "39eb8f7f-1888-41c8-b11f-574603d64c53",   -- _Unarmed
}
local STEP_PCT = 2                -- +1 % per 2 % missing
local CAP_MISSING = 80            -- missing Health counted up to 80 % = full bonus at 20 % Health
local MAX_BONUS = math.floor(CAP_MISSING / STEP_PCT)   -- 40 (%), tooltip
local FULL_AT = 100 - CAP_MISSING                      -- 20 (% Health), tooltip
local PER_STEP = "0ad7233c"       -- 0.01f (little endian)
local CHECK_NS = 250000000        -- 4 checks per second

local N = #DAMAGE_MODS
-- One attribute change per call site (apply/revert share the modifier), own scratch variables (Momentum's route).
local function all(native)
    local out = {}
    for n = 1, N do
        if native == "applyAttributeValue" then
            out[#out + 1] = { "iconst0" }; out[#out + 1] = { "gstore", "$store" .. n }
            out[#out + 1] = { "iconst0" }; out[#out + 1] = { "gstore", "$sign" .. n }
        end
        out[#out + 1] = { "ecall", native, "$attr" .. n, "$op", "$store" .. n, "$sign" .. n, "$root", "_", "$bonus",
            site = "dmg" .. n }
        out[#out + 1] = { "pop" }
    end
    return out
end
local function code(...)
    local out = {}
    for _, part in ipairs({ ... }) do
        local list = type(part) == "table" and (type(part[1]) == "table"
            or (type(part[1]) == "string" and part[1]:sub(-1) == ":"))
        if list then for _, ins in ipairs(part) do out[#out + 1] = ins end
        else out[#out + 1] = part end
    end
    return out
end

local vars = {
    { "root", "ecs.EntityId" },
    { "next", "Time" },
    { "period", "Time", ns = CHECK_NS },
    { "hattr", "AttributeReference", guid = HEALTH },
    { "hmaxattr", "AttributeReference", guid = HEALTH_MAX },
    { "h", "sint32" }, { "hmax", "sint32" },
    { "step", "sint32" }, { "last", "sint32" },
    { "active", "bool" },
    { "per", "float32", hex = PER_STEP },
    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },    -- Mul
    { "op", "impact_nodes.ValuesMathOperator" },                 -- 0 = Add
    { "bonus", "float32" },
}
for n, guid in ipairs(DAMAGE_MODS) do
    vars[#vars + 1] = { "attr" .. n, "AttributeReference", guid = guid }
    vars[#vars + 1] = { "store" .. n, "float32" }
    vars[#vars + 1] = { "sign" .. n, "bool" }
end

return {
    slug = "cornered_beast",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 0,
        name = { En_Us = "Cornered Beast" },
        description = { En_Us = "Deal <b>1%%</b> more melee damage per <b>" .. STEP_PCT .. "%%</b> Health missing."
            .. "\n\nMaximum: <b>+" .. MAX_BONUS .. "%%</b> damage, reached at <b>" .. FULL_AT
            .. "%%</b> of your maximum Health." },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = vars,
                code = code(
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    -- time gate: 4 checks per second
                    { "ltime" }, { "gload", "$next" }, { "ilt" }, { "brt", "idle" },          -- now < next
                    { "ltime" }, { "gload", "$period" }, { "iadd" }, { "gstore", "$next" },
                    { "ecall", "fetchAttribute", "$h", "$hattr", "$root" }, { "pop" },
                    { "ecall", "fetchAttribute", "$hmax", "$hmaxattr", "$root" }, { "pop" },
                    { "gload", "$hmax" }, { "iconst0" }, { "ileq" }, { "brt", "idle" },
                    -- missing % = (max - health) x 100 / max, clamped to 0..CAP_MISSING; step = that / STEP_PCT
                    { "gload", "$hmax" }, { "gload", "$h" }, { "isub" }, { "iconst", 100 }, { "imul" },
                    { "gload", "$hmax" }, { "idiv" }, { "gstore", "$step" },
                    { "gload", "$step" }, { "iconst0" }, { "ilt" }, { "brf", "notneg" },
                    { "iconst0" }, { "gstore", "$step" },
                    "notneg:",
                    { "gload", "$step" }, { "iconst", CAP_MISSING }, { "ileq" }, { "brt", "capped" },
                    { "iconst", CAP_MISSING }, { "gstore", "$step" },                       -- below 20 % Health: full
                    "capped:",
                    { "gload", "$step" }, { "iconst", STEP_PCT }, { "idiv" }, { "gstore", "$step" },
                    -- unchanged: nothing to do
                    { "gload", "$active" }, { "brf", "fresh" },
                    { "gload", "$step" }, { "gload", "$last" }, { "ieq" }, { "brt", "idle" },
                    all("revertApplyAttributeValue"),
                    { "iconst0" }, { "gstore", "$active" },
                    "fresh:",
                    { "gload", "$step" }, { "gstore", "$last" },
                    { "gload", "$step" }, { "iconst0" }, { "ieq" }, { "brt", "idle" },      -- full health: no bonus
                    { "ecall", "mul", "$bonus", "$mulop", "$step", "$per" }, { "pop" },     -- step x 0.01
                    all("applyAttributeValue"),
                    { "iconst1" }, { "gstore", "$active" },
                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" }
                ),
                shutdown = code(
                    { "gload", "$active" }, { "brf", "done" },
                    all("revertApplyAttributeValue"),
                    "done:",
                    { "halt" }
                ),
            },
        },
    },
}
