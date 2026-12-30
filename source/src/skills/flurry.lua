-- Flurry (Ranger node, 3 levels): every dagger swing that lands on a living enemy gives +1 Dexterity for
-- 1 / 2 / 3 s (level 1 / 2 / 3); each stack runs out on its own, so the bonus counts the swings of the last seconds (a rolling
-- hit counter, not a refreshed pool). Cap 10, meant never to be reached in normal play. +1 Dexterity = +5 % bow and dagger damage (the
-- vanilla Dexterity node's text). The lights of a combo raise the bonus, the heavy finisher cashes it in (a hit event
-- arrives after the hit: a stack helps the NEXT hits, docs/mechanics/hits-and-reactions.md).
--
-- How (docs/flameborn-skills/skills/flurry.md), all in the node program (no Lua at runtime, no DLL), per frame:
--   * forEachHitEvent: a hit by the player (rootEntity = root) with a dagger (WeaponCategoryType bit 13, mask 0x2000) on
--     an enemy (hasFaction Faction_AllEnemies, so no props / objects) that is still alive (fetchAttribute(Health) of the
--     target root > 0) or kills it (wasKillingBlow, slot 6: a killing blow fails the Health test) -> one stack
--     for the frame (a swing hitting three enemies = one stack);
--   * Sidestep (skills/sidestep.lua): src/Sidestep.cs puts the hidden marker buff "sidestep" (0.3 s) on the player at each dodge roll;
--     each time it appears counts like a hit;
--   * a stack = one of ten end times `t1`..`t10` in the program: the first one that has passed is set to now + the stack time
--     (none passed = at the cap: nothing). The node's level arrives with its config 168593383 (1.0 / 2.0 / 3.0);
--   * stacks = how many end times are still ahead; on a change: revert, apply Dexterity_Base + stacks (Add, sint32: the vanilla
--     +Dexterity node program 937e39f4 writes the same attribute the same way), swap the visible tier buff.
-- Shutdown (respec, death, world exit) reverts and removes the buffs.
-- Built to the performance best practice (`docs/mechanics/core-architecture.md#performance-design`, 2026-11-24): an
-- event-driven node program, nothing in Lua, no cost when not owned.
local hitcat = require("lib.hit_category")
local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local DEXTERITY_BASE = "4be83310-d59c-4f6d-89dd-1e61e033db86"   -- what the vanilla +1 Dexterity nodes add to
local HEALTH = "61f22138-a061-4b3f-a15e-35953e731112"
local DAGGER_MASK = "0020"      -- WeaponCategoryTypeMask 0x2000: Dagger (bit 13; keen::WeaponCategoryType), raw bytes
local ENEMY_MASK = "7ce6"       -- Faction_AllEnemies, raw bytes as in vanilla 4abf7534 (Maim, Sunder)
local MAX_STACKS = 10           -- meant never to be reached in normal play
local SECOND_NS = 1000000000    -- each stack's own time: 1 s per level
local LEVEL_CONFIG = { config_id = 168593383, scale_factor = 1.0 }   -- = the node's level
local FLOAT_1_5, FLOAT_2_5 = 0x3FC00000, 0x40200000   -- level 2 / level 3 are above these (float bits order like integers)
local SIDESTEP_NS = 300000000    -- the dodge marker: shorter than the time between two chained rolls (0.64 s, VERIFIED)
local TIER_NS = 10 * 1000000000 -- the visible tier: renewed on every counted hit and every change; removed by the program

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
    local slots = { [6] = "$kill", [12] = "$wcat", [14] = "$hroot", [16] = "$troot", [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end
-- `fn(k)` for k = the value of variable `var` (unique label prefix `tag`); nothing when it is 0 or above the cap.
local function on_value(tag, var, fn)
    local out = {}
    for k = 1, MAX_STACKS do
        local nxt = tag .. "_" .. (k + 1)
        out[#out + 1] = tag .. "_" .. k .. ":"
        out[#out + 1] = { "gload", var }
        out[#out + 1] = { "iconst", k }; out[#out + 1] = { "ieq" }
        out[#out + 1] = { "brf", k < MAX_STACKS and nxt or (tag .. "_end") }
        for _, ins in ipairs(fn(k)) do out[#out + 1] = ins end
        out[#out + 1] = { "br", tag .. "_end" }
    end
    out[#out + 1] = tag .. "_end:"
    return out
end
local function apply_tier(k) return { { "ecall", "applyBuff", "$tier" .. k, "$root", "_", "_", "$tierlife" }, { "pop" } } end
local function remove_tier(k) return { { "ecall", "removeBuff", "_", "$tier" .. k, "$root" }, { "pop" } } end
local function each(fn)
    local out = {}
    for k = 1, MAX_STACKS do for _, ins in ipairs(fn(k)) do out[#out + 1] = ins end end
    return out
end
-- a new stack: the first end time that has passed (none = at the cap)
local function take_slot()
    local out = {
        -- $stacklife = 1 s per level
        { "gload", "$second" }, { "gstore", "$stacklife" },
        { "gload", "$lvl" }, { "iconst", FLOAT_1_5 }, { "ilt" }, { "brt", "timed" },
        { "gload", "$stacklife" }, { "gload", "$second" }, { "iadd" }, { "gstore", "$stacklife" },
        { "gload", "$lvl" }, { "iconst", FLOAT_2_5 }, { "ilt" }, { "brt", "timed" },
        { "gload", "$stacklife" }, { "gload", "$second" }, { "iadd" }, { "gstore", "$stacklife" },
        "timed:",
    }
    for k = 1, MAX_STACKS do
        out[#out + 1] = { "gload", "$t" .. k }; out[#out + 1] = { "ltime" }; out[#out + 1] = { "ileq" }   -- t <= now: free
        out[#out + 1] = { "brf", k < MAX_STACKS and ("take_" .. (k + 1)) or "counted" }
        out[#out + 1] = { "ltime" }; out[#out + 1] = { "gload", "$stacklife" }; out[#out + 1] = { "iadd" }
        out[#out + 1] = { "gstore", "$t" .. k }
        out[#out + 1] = { "br", "counted" }
        if k < MAX_STACKS then out[#out + 1] = "take_" .. (k + 1) .. ":" end
    end
    out[#out + 1] = "counted:"
    return out
end
-- $now = how many end times are still ahead
local function count_slots()
    local out = { { "iconst0" }, { "gstore", "$now" } }
    for k = 1, MAX_STACKS do
        out[#out + 1] = { "ltime" }; out[#out + 1] = { "gload", "$t" .. k }; out[#out + 1] = { "ilt" }   -- now < t
        out[#out + 1] = { "brf", "cnt_" .. k }
        out[#out + 1] = { "gload", "$now" }; out[#out + 1] = { "iconst1" }; out[#out + 1] = { "iadd" }
        out[#out + 1] = { "gstore", "$now" }
        out[#out + 1] = "cnt_" .. k .. ":"
    end
    return out
end
local function revert_dex()
    return { { "ecall", "revertApplyAttributeValue", "$dexattr", "$op", "$store", "$sign", "$root", "_", "$shown", site = "dex" },
        { "pop" } }
end
local function apply_dex()
    return { { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },
        { "ecall", "applyAttributeValue", "$dexattr", "$op", "$store", "$sign", "$root", "_", "$shown", site = "dex" },
        { "pop" } }
end

-- Buffs: ten visible tiers ("Flurry I" .. "Flurry X"); indicator records as Momentum's
-- (docs/mechanics/buffs-and-attributes.md#stacks-shown-as-tier-buffs-momentum-0471-0474).
local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" }
local function indicator_configs()   -- a fresh table per buff (as Momentum)
    return {
        { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
        { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
        { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
        { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
    }
end
local extra = {}
for k = 1, MAX_STACKS do
    extra[#extra + 1] = {
        name = "tier" .. k, name_text = "Flurry " .. ROMAN[k],
        description = string.format("Your recent dagger hits grant +%d Dexterity (+%d%%%% bow and dagger damage).",
            k, 5 * k),   -- game text: "%%" = a literal %
        base_id = 3819962759, slot = "Buff", hidden = false, saved = false,
        hide_duration = true,   -- each stack has its own time; one countdown would mislead
        lifetime_ns = TIER_NS, apply_type = "ResetTime",
        impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",
        configs = indicator_configs(),
    }
end
extra[#extra + 1] = {
    name = "sidestep", name_text = "Sidestep",
    description = "A dodge just began (hidden marker).",
    base_id = 3284170290, slot = "Buff", hidden = true, saved = false,   -- Blood Magic's cooldown record, as lib/level_markers.lua
    lifetime_ns = SIDESTEP_NS, apply_type = "ResetTime",
    impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",
    configs = indicator_configs(),
}

local vars = {
    { "root", "ecs.EntityId" },
    { "hroot", "ecs.EntityId" }, { "troot", "ecs.EntityId" },
    { "wcat", "WeaponCategoryReference" }, hitcat.var("wcat"),
    { "hidx", "uint32" }, { "htick", "uint32" },
    { "mask", "WeaponCategoryTypeMask", hex = DAGGER_MASK },
    { "enemy", "FactionMask", hex = ENEMY_MASK },
    { "hpattr", "AttributeReference", guid = HEALTH },
    { "thp", "sint32" },
    { "kill", "bool" },       -- wasKillingBlow (hit event slot 6)
    { "dexattr", "AttributeReference", guid = DEXTERITY_BASE },
    { "op", "impact_nodes.ValuesMathOperator" },                 -- 0 = Add
    { "store", "sint32" }, { "sign", "bool" },
    { "lvl", "float32", config = 168593383 },
    { "second", "Time", ns = SECOND_NS },
    { "stacklife", "Time" },
    { "tierlife", "Time", ns = TIER_NS },
    { "scored", "bool" },
    { "side", "BuffTypeReference", guid = "buff:sidestep" },
    { "dodged", "bool" },    -- the dodge marker was there on the previous frame
    { "now", "sint32" },     -- stacks running, this frame
    { "shown", "sint32" },   -- the stacks applied to Dexterity_Base and shown as the tier
}
for k = 1, MAX_STACKS do vars[#vars + 1] = { "t" .. k, "Time" } end
for k = 1, MAX_STACKS do vars[#vars + 1] = { "tier" .. k, "BuffTypeReference", guid = "buff:tier" .. k } end

return {
    slug = "flurry",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 1, max_level = 3,
        name = { En_Us = "Flurry" },
        description = { En_Us = "Each <b>dagger</b> swing that hits a living enemy grants <b>+1 Dexterity</b> for "
            .. "<b>%k s</b>. Each stack fades on its own, up to <b>+10 Dexterity</b>.\n\n"
            .. "Dexterity increases bow and dagger damage by 5%% per point." },
        per_level = { En_Us = "<b>+1 second</b> per stack" },
        tooltip_values = { 1 },   -- SECOND_NS per level
        configs = { LEVEL_CONFIG },
        extra_buffs = extra,
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = vars,
                code = code(
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    -- this frame's dagger hits on living enemies: at most one stack per frame (one per swing)
                    { "iconst0" }, { "gstore", "$scored" },
                    { "iconst0" }, { "gstore", "$hidx" },
                    "hnext:",
                    hitcat.clear[1], hitcat.clear[2],   -- a hit without a weapon is no weapon hit
                    hit_event(), { "brf", "decide" },
                    { "gload", "$scored" }, { "brt", "hnext" },   -- already one this frame
                    { "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "hnext" },
                    { "ecall", "hasWeaponCategoryType", "$mask", "$wcat" }, { "brf", "hnext" },
                    { "ecall", "hasFaction", "$enemy", "$troot", "_" }, { "brf", "hnext" },
                    -- the event comes after the damage, so a killing blow fails the Health test; it counts by
                    -- its wasKillingBlow flag (docs/mechanics/hits-and-reactions.md, as Arcane Charge)
                    { "gload", "$kill" }, { "brt", "scoreit" },
                    { "ecall", "fetchAttribute", "$thp", "$hpattr", "$troot" }, { "pop" },
                    { "iconst0" }, { "gload", "$thp" }, { "ilt" }, { "brf", "hnext" },   -- 0 < Health: alive (no corpses)
                    "scoreit:",
                    { "iconst1" }, { "gstore", "$scored" },
                    { "br", "hnext" },
                    "decide:",
                    -- Sidestep: a new dodge marker is worth a stack
                    { "ecall", "hasBuff", "$side", "$root" }, { "brf", "side_calm" },
                    { "gload", "$dodged" }, { "brt", "side_end" },
                    { "iconst1" }, { "gstore", "$dodged" },
                    { "iconst1" }, { "gstore", "$scored" },
                    { "br", "side_end" },
                    "side_calm:",
                    { "iconst0" }, { "gstore", "$dodged" },
                    "side_end:",
                    { "gload", "$scored" }, { "brf", "recount" },
                    take_slot(),
                    "recount:",
                    -- idle (nothing applied, nothing scored): no counting
                    { "gload", "$scored" }, { "brt", "count" },
                    { "gload", "$shown" }, { "iconst0" }, { "ieq" }, { "brt", "idle" },
                    "count:",
                    count_slots(),
                    { "gload", "$now" }, { "gload", "$shown" }, { "ieq" }, { "brf", "change" },
                    -- unchanged: a counted hit renews the shown tier (it must outlive the stacks)
                    { "gload", "$scored" }, { "brf", "idle" },
                    on_value("rn", "$shown", apply_tier),
                    { "br", "idle" },
                    "change:",
                    { "gload", "$shown" }, { "iconst0" }, { "ieq" }, { "brt", "fresh" },
                    revert_dex(),
                    on_value("rm", "$shown", remove_tier),
                    "fresh:",
                    { "gload", "$now" }, { "gstore", "$shown" },
                    { "gload", "$shown" }, { "iconst0" }, { "ieq" }, { "brt", "idle" },
                    apply_dex(),
                    on_value("ap", "$shown", apply_tier),
                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" }
                ),
                shutdown = code(
                    { "gload", "$shown" }, { "iconst0" }, { "ieq" }, { "brt", "done" },
                    revert_dex(),
                    "done:",
                    each(remove_tier),
                    { "halt" }
                ),
            },
        },
    },
}
