-- Momentum (Warrior node)
-- Each consecutive hit on an enemy adds a stack, up to 10: +2 % damage per stack (this file) and +3 % melee attack
-- speed per stack (ingame/attack_speed.lua reads the highest tier buff and reports it to the DLL's per-player
-- follow-up slots). Taking damage resets the stacks; they also end 8 s after the last hit.
-- Docs: docs/flameborn-skills/skills/momentum.md
--
-- How: the damage part is the node's own Impact program (no Lua, no DLL), run every frame over forEachHitEvent:
--   * hit taken: a hit on the player (targetRootEntity = root) that cost health (healthChange ~= 0). Blocked and
--     parried hits cost none and do not reset.
--   * hit dealt: a hit by the player (rootEntity = root) with an attack weapon type (mask 0x2FFF, as Riposte: no
--     throwables, burn ticks, skill procs or gems) on an enemy that is alive or that this hit killed (as Flurry and
--     Arcane Charge). One stack per frame: a swing hitting three enemies is one stack.
--   * a hit taken wins over a hit dealt in the same frame: revert the bonus, remove the buffs, stacks 0.
--   * a hit dealt: stacks + 1 (up to 10); bonus = stacks x 0.02, re-applied (revert, apply) to the eight
--     WeaponCategoryDamageMod_* attributes of the attack types (plain stored attributes, Add; Spellblade's route);
--     the hidden 8 s timer buff is refreshed and the visible tier buff moves up.
--   * the timer buff ran out (8 s without a hit): revert, stacks 0.
-- Shutdown (respec, world exit) reverts. Death does not run the shutdown; the lethal hit costs health, which resets
-- the stacks anyway (docs/mechanics/impact-programs.md).
-- forEachHitEvent slots follow keen.impact_nodes.ForEachHitEvent's field order (types.lua); healthChange is slot 21
-- (VERIFIED: a hit taken resets the stacks in game).
local hitcat = require("lib.hit_category")
local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
-- WeaponCategoryDamageMod_* of the attack types (real GUIDs, docs/data/attributes.md); no Throwable
local DAMAGE_MODS = {
    "57cffa3d-61d1-4fca-a403-e7522f2465df",   -- _Single (one-handed)
    "9dc579ef-427c-4fe2-a1b2-9b511e3946d7",   -- _TwoHand
    "d593b4af-abee-44d6-85c6-402f44a784f1",   -- _GreatSword
    "dec5450a-bf9c-43d3-a5cb-77e2ed342043",   -- _Dagger
    "39eb8f7f-1888-41c8-b11f-574603d64c53",   -- _Unarmed
    "081943e0-7cd5-4080-945e-71fe2c008413",   -- _Bow
    "f634dda0-ed83-46f2-83ff-0a3fa516af51",   -- _Staff
    "f8ca74ed-89ab-4f8b-bbb9-b15a46492ee2",   -- _Wand
}
local PER_STACK = "0ad7a33c"    -- 0.02f (little endian)
local MAX_STACKS = 10
local ATTACK_MASK = "ff2f"      -- WeaponCategoryTypeMask 0x2FFF: types 0-11 and 13 (docs/data/enums.md)
local LIFETIME_NS = 8 * 1000000000
-- only hits on enemies that are alive, or that the hit killed, score (as Flurry and Arcane Charge)
local HEALTH = "61f22138-a061-4b3f-a15e-35953e731112"
local ENEMY_MASK = "7ce6"       -- Faction_AllEnemies, raw bytes as in vanilla 4abf7534 (Maim, Sunder, Flurry)

local N = #DAMAGE_MODS
-- One attribute change at its own call site (apply/revert share the modifier), own scratch variables.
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
        -- a list of instructions (first item an instruction or a "label:"), else one instruction / label
        local list = type(part) == "table" and (type(part[1]) == "table"
            or (type(part[1]) == "string" and part[1]:sub(-1) == ":"))
        if list then for _, ins in ipairs(part) do out[#out + 1] = ins end
        else out[#out + 1] = part end
    end
    return out
end
-- forEachHitEvent with the slots we read (25 arguments; the rest unconnected)
local function hit_event()
    local slots = { [6] = "$kill", [12] = "$wcat", [14] = "$hroot", [16] = "$troot", [17] = "$tent", [21] = "$hp", [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end

-- Tier buffs: one visible buff per stack, "Momentum I" .. "Momentum X"; the node's own
-- buff is the hidden 8 s timer. `$tier<k>` = extra buff "tier<k>".
local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" }
-- `fn(k)` for the tier k = stacks + delta (unique label prefix `tag`); nothing when no tier matches.
local function on_tier(tag, delta, fn)
    local out = {}
    for k = 1, MAX_STACKS do
        local nxt = tag .. "_" .. (k + 1)
        out[#out + 1] = tag .. "_" .. k .. ":"
        out[#out + 1] = { "gload", "$stacks" }
        if delta ~= 0 then out[#out + 1] = { "iconst", delta }; out[#out + 1] = { "iadd" } end
        out[#out + 1] = { "iconst", k }; out[#out + 1] = { "ieq" }
        out[#out + 1] = { "brf", k < MAX_STACKS and nxt or (tag .. "_end") }
        for _, ins in ipairs(fn(k)) do out[#out + 1] = ins end
        out[#out + 1] = { "br", tag .. "_end" }
    end
    out[#out + 1] = tag .. "_end:"
    return out
end
local function apply_tier(k) return { { "ecall", "applyBuff", "$tier" .. k, "$root", "_", "_", "$life" }, { "pop" } } end
local function remove_tier(k) return { { "ecall", "removeBuff", "_", "$tier" .. k, "$root" }, { "pop" } } end
local function remove_all_tiers()
    local out = {}
    for k = 1, MAX_STACKS do for _, ins in ipairs(remove_tier(k)) do out[#out + 1] = ins end end
    return out
end
local tier_buffs = {}
for k = 1, MAX_STACKS do
    tier_buffs[k] = {
        name = "tier" .. k,
        base_id = 3819962759, slot = "Buff", hidden = false, saved = false,
        hide_duration = false,   -- show the 8 s countdown; it restarts with every hit (ResetTime)
        name_text = "Momentum " .. ROMAN[k],
        description = string.format("Your consecutive hits deal %d%%%% more damage, and your melee attacks are %d%%%% "
            .. "faster. Taking damage resets it.", 2 * k, 3 * k),   -- game text: "%%" = a literal %
        lifetime_ns = LIFETIME_NS,
        apply_type = "ResetTime",
        impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
        configs = {
            { from_node = 2346031477, config_id = 921759303, attribute = "75f222d4-8cb9-4e4b-bb99-73f692d78f07" },
            { from_buff = 2886977219, config_id = 168593383, value = 0 },
            { from_node = 2346031477, config_id = 4261284165, attribute = "57069383-e483-461b-bd7f-8f44c18e6391" },
            { from_buff = 2886977219, config_id = 1106870070, value = 0 },
        },
    }
end

local vars = {
    { "root", "ecs.EntityId" },
    { "hroot", "ecs.EntityId" }, { "troot", "ecs.EntityId" }, { "tent", "ecs.EntityId" },
    { "wcat", "WeaponCategoryReference" }, hitcat.var("wcat"),
    { "hp", "sint32" },
    { "hidx", "uint32" }, { "htick", "uint32" },
    { "mask", "WeaponCategoryTypeMask", hex = ATTACK_MASK },
    { "buff", "BuffTypeReference", guid = "buff" },
    { "life", "Time", ns = LIFETIME_NS },
    { "active", "bool" }, { "hurt", "bool" }, { "scored", "bool" },
    { "stacks", "sint32" },
    { "maxstacks", "sint32", u32 = MAX_STACKS },
    { "per", "float32", hex = PER_STACK },
    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },    -- Mul
    { "op", "impact_nodes.ValuesMathOperator" },                 -- 0 = Add
    { "bonus", "float32" },
    -- enemies only, alive or the killing blow
    { "enemy", "FactionMask", hex = ENEMY_MASK },
    { "hpattr", "AttributeReference", guid = HEALTH },
    { "thp", "sint32" },
    { "kill", "bool" },       -- wasKillingBlow (hit event slot 6)
}
for k = 1, MAX_STACKS do vars[#vars + 1] = { "tier" .. k, "BuffTypeReference", guid = "buff:tier" .. k } end
for n, guid in ipairs(DAMAGE_MODS) do
    vars[#vars + 1] = { "attr" .. n, "AttributeReference", guid = guid }
    vars[#vars + 1] = { "store" .. n, "float32" }
    vars[#vars + 1] = { "sign" .. n, "bool" }
end

return {
    slug = "momentum",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 0,
        name = { En_Us = "Momentum" },
        description = { En_Us = "Each consecutive <b>hit</b> increases your damage by <b>2%%</b> and your melee attack speed by <b>3%%</b>, up to "
            .. "<b>20%%</b> damage and <b>30%%</b> attack speed. "
            .. "Taking damage resets the bonus; it also fades 8 seconds after your last hit." },
        -- the hidden 8 s timer; the visible tiers are `extra_buffs` tier1..tier10
        buff = {
            base_id = 3819962759,   -- plain "Buff" slot record (as Fresh Air / Riposte)
            name = "Momentum",
            description = "Your consecutive hits deal increased damage. Taking damage resets it.",
            hidden = true,
            lifetime_ns = LIFETIME_NS,
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        },
        extra_buffs = tier_buffs,
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = vars,
                code = code(
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    -- the buff ran out (8 s without a hit) -> reset
                    { "gload", "$active" }, { "brf", "scan" },
                    { "ecall", "hasBuff", "$buff", "$root" }, { "brt", "scan" },
                    all("revertApplyAttributeValue"),
                    remove_all_tiers(),   -- they expire with it; removed in case one was applied a frame later
                    { "iconst0" }, { "gstore", "$active" },
                    { "iconst0" }, { "gstore", "$stacks" },
                    -- this frame's hits: taken (with health lost) / dealt (attack types)
                    "scan:",
                    { "iconst0" }, { "gstore", "$hurt" },
                    { "iconst0" }, { "gstore", "$scored" },
                    { "iconst0" }, { "gstore", "$hidx" },
                    "hnext:",
                    hitcat.clear[1], hitcat.clear[2],   -- a hit without a weapon is no weapon hit
                    hit_event(), { "brf", "decide" },
                    { "ecall", "isSameEntity", "$troot", "$root" }, { "brf", "dealt" },
                    { "ecall", "isSameEntity", "$tent", "$root" }, { "brf", "hnext" },   -- the companion was hit, not the player
                    { "gload", "$hp" }, { "iconst0" }, { "ieq" }, { "brt", "hnext" },   -- no health lost: ignore
                    { "iconst1" }, { "gstore", "$hurt" },
                    { "br", "hnext" },
                    "dealt:",
                    { "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "hnext" },
                    { "ecall", "hasWeaponCategoryType", "$mask", "$wcat" }, { "brf", "hnext" },
                    -- on an enemy (no props, crates), alive or killed by this hit (the event comes after the
                    -- damage, so the killing blow counts by its flag; corpses do not; docs/mechanics/hits-and-reactions.md)
                    { "ecall", "hasFaction", "$enemy", "$troot", "_" }, { "brf", "hnext" },
                    { "gload", "$kill" }, { "brt", "scoreit" },
                    { "ecall", "fetchAttribute", "$thp", "$hpattr", "$troot" }, { "pop" },
                    { "iconst0" }, { "gload", "$thp" }, { "ilt" }, { "brf", "hnext" },   -- 0 < Health: alive
                    "scoreit:",
                    { "iconst1" }, { "gstore", "$scored" },
                    { "br", "hnext" },
                    "decide:",
                    { "gload", "$hurt" }, { "brf", "score" },
                    { "gload", "$active" }, { "brf", "idle" },
                    all("revertApplyAttributeValue"),
                    { "ecall", "removeBuff", "_", "$buff", "$root" }, { "pop" },
                    remove_all_tiers(),
                    { "iconst0" }, { "gstore", "$active" },
                    { "iconst0" }, { "gstore", "$stacks" },
                    { "br", "idle" },
                    "score:",
                    { "gload", "$scored" }, { "brf", "idle" },
                    { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$life" }, { "pop" },   -- refresh 8 s
                    { "gload", "$stacks" }, { "gload", "$maxstacks" }, { "ilt" }, { "brf", "cap" },   -- at the cap
                    on_tier("rm", 0, remove_tier),   -- the old tier (stacks before + 1; none at 0)
                    { "gload", "$stacks" }, { "iconst1" }, { "iadd" }, { "gstore", "$stacks" },
                    { "gload", "$active" }, { "brf", "apply" },
                    all("revertApplyAttributeValue"),
                    "apply:",
                    { "ecall", "mul", "$bonus", "$mulop", "$stacks", "$per" }, { "pop" },   -- stacks x 0.02
                    all("applyAttributeValue"),
                    { "iconst1" }, { "gstore", "$active" },
                    on_tier("ap", 0, apply_tier),    -- the new tier
                    { "br", "idle" },
                    "cap:",
                    apply_tier(MAX_STACKS),          -- refresh Momentum X (ResetTime)
                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" }
                ),
                shutdown = code(
                    { "gload", "$active" }, { "brf", "done" },
                    all("revertApplyAttributeValue"),
                    remove_all_tiers(),
                    "done:",
                    { "halt" }
                ),
            },
        },
    },
}
