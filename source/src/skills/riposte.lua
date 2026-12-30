-- Riposte (Warrior node, Guardian group): landing a parry (any: shield, ward or weapon) grants "Riposte":
-- +100 % critical chance for melee, ranged and magic, consumed by the first attack or spell hit. Every playstyle counts.
-- There is no generic crit attribute, so the three per-type adders are raised.
--
-- How (docs/flameborn-skills/skills/riposte.md), all in the node program (no Lua, no DLL):
--   * every frame, parry events (forEachParryEvent, as Consecrated Ground): a parry by the player -> (re)apply the
--     visible buff (10 s safety timeout) and, if not active yet, +1.0 to CritChance_Adder_Melee / _Ranged / _Magic and
--     +0.25 to CritChance_Max (CritChance = clamp(Base x Mult + Adder, .., Max), Max 0.75: lifted to 1.0 so the
--     bonus cannot be capped; whether the per-type adders are clamped is unknown);
--   * while active, hit events (forEachHitEvent): the first hit whose root is the player and whose weapon category
--     type is an attack (mask 0x2FFF: melee weapons, bow, staff, wand, fists, dagger; NOT throwable/burn ticks, skill
--     procs like Shockwave/Bash, gems) consumes it: revert the four changes, remove the buff. The crit roll of that
--     hit already happened with the bonus (the event arrives after the hit). All hits of the same swing/spell in that
--     frame share it.
--   * the buff ending without a hit (10 s) also reverts; shutdown (respec, death, world exit) reverts.
-- VERIFIED in game: the buff appears on a parry and goes away on the next hit. Balancing open (docs/flameborn-skills/balance.md): strength, and whether all weapon types should count.
local hitcat = require("lib.hit_category")
local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local CRIT_MELEE = "1b61182f-9392-4e20-be07-91ee1914158e"    -- CritChance_Adder_Melee (real GUID)
local CRIT_RANGED = "99af483d-9e5a-4352-af68-b3eac5c7ed70"   -- CritChance_Adder_Ranged (real GUID)
local CRIT_MAGIC = "633c6a47-afaf-48c8-a0ba-f078c776de07"    -- CritChance_Adder_Magic (real GUID)
local CRIT_MAX = "612d5342-7474-2d72-666e-76bd5500d0ab"      -- CritChance_Max (constructed GUID; 0.75 on the player)
local BONUS = "0000803f"       -- +1.0 (100 %) to each crit adder
local MAX_LIFT = "0000803e"    -- +0.25 to CritChance_Max (0.75 -> 1.0)
local ATTACK_MASK = "ff2f"     -- WeaponCategoryTypeMask 0x2FFF: types 0-11 and 13 (docs/data/enums.md)
local LIFETIME_NS = 10 * 1000000000   -- safety timeout when no hit follows the parry

-- One attribute change: apply or revert at its own call site (they share the modifier), own scratch variables.
local function change(native, n)
    return { "ecall", native, "$attr" .. n, "$op", "$store" .. n, "$sign" .. n, "$root", "_", "$val" .. n,
        site = "crit" .. n }
end
local function all(native)
    local out = {}
    for n = 1, 4 do
        if native == "applyAttributeValue" then
            out[#out + 1] = { "iconst0" }; out[#out + 1] = { "gstore", "$store" .. n }
            out[#out + 1] = { "iconst0" }; out[#out + 1] = { "gstore", "$sign" .. n }
        end
        out[#out + 1] = change(native, n); out[#out + 1] = { "pop" }
    end
    return out
end
local function code(...)
    local out = {}
    for _, part in ipairs({ ... }) do
        if type(part[1]) == "table" then for _, ins in ipairs(part) do out[#out + 1] = ins end
        else out[#out + 1] = part end
    end
    return out
end
-- forEachHitEvent with the slots we read (25 arguments; the rest unconnected)
local function hit_event()
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do
        local a = "_"
        if i == 12 then a = "$wcat" elseif i == 14 then a = "$hroot" elseif i == 23 then a = "$hidx"
        elseif i == 24 then a = "$htick" end
        args[#args + 1] = a
    end
    return args
end

return {
    slug = "riposte",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 3, max_level = 0,
        name = { En_Us = "Riposte" },
        description = { En_Us = "Landing a <b>Parry</b> makes your next <b>attack or spell</b> within 10 seconds a guaranteed "
            .. "<b>critical hit</b> (+100%% critical chance for melee, ranged and magic)." },
        buff = {
            base_id = 3819962759,   -- plain visible "Buff" slot record (as Fresh Air / Veil of Night)
            name = "Riposte",
            description = "Your next attack or spell is a critical hit.",
            lifetime_ns = LIFETIME_NS,
            hide_duration = false,   -- show the 10 s countdown
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "blocker", "ecs.EntityId" },
                    { "pidx", "uint32" }, { "ptick", "uint32" },
                    { "hroot", "ecs.EntityId" },
                    { "wcat", "WeaponCategoryReference" }, hitcat.var("wcat"),
                    { "hidx", "uint32" }, { "htick", "uint32" },
                    { "mask", "WeaponCategoryTypeMask", hex = ATTACK_MASK },
                    { "buff", "BuffTypeReference", guid = "buff" },
                    { "life", "Time", ns = LIFETIME_NS },
                    { "active", "bool" },
                    { "op", "impact_nodes.ValuesMathOperator" },   -- 0 = Add
                    { "attr1", "AttributeReference", guid = CRIT_MELEE },
                    { "attr2", "AttributeReference", guid = CRIT_RANGED },
                    { "attr3", "AttributeReference", guid = CRIT_MAGIC },
                    { "attr4", "AttributeReference", guid = CRIT_MAX },
                    { "val1", "float32", hex = BONUS }, { "val2", "float32", hex = BONUS },
                    { "val3", "float32", hex = BONUS }, { "val4", "float32", hex = MAX_LIFT },
                    { "store1", "float32" }, { "store2", "float32" }, { "store3", "float32" }, { "store4", "float32" },
                    { "sign1", "bool" }, { "sign2", "bool" }, { "sign3", "bool" }, { "sign4", "bool" },
                },
                code = code(
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    { "gload", "$active" }, { "brf", "parries" },
                    -- active: the buff ran out without a hit -> revert
                    { "ecall", "hasBuff", "$buff", "$root" }, { "brt", "hits" },
                    all("revertApplyAttributeValue"),
                    { "iconst0" }, { "gstore", "$active" },
                    { "br", "parries" },
                    -- active: the first attack/spell hit of the player consumes it
                    "hits:",
                    { "iconst0" }, { "gstore", "$hidx" },
                    "hnext:",
                    hitcat.clear[1], hitcat.clear[2],   -- a hit without a weapon is no weapon hit
                    hit_event(), { "brf", "parries" },
                    { "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "hnext" },
                    { "ecall", "hasWeaponCategoryType", "$mask", "$wcat" }, { "brf", "hnext" },
                    all("revertApplyAttributeValue"),
                    { "ecall", "removeBuff", "_", "$buff", "$root" }, { "pop" },
                    { "iconst0" }, { "gstore", "$active" },
                    -- parries: (re)arm
                    "parries:",
                    { "iconst0" }, { "gstore", "$pidx" },
                    "pnext:",
                    { "ecall", "forEachParryEvent", "$blocker", "_", "_", "$pidx", "$ptick" }, { "brf", "idle" },
                    { "ecall", "isSameEntity", "$blocker", "$root" }, { "brf", "pnext" },
                    { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$life" }, { "pop" },
                    { "gload", "$active" }, { "brt", "pnext" },
                    all("applyAttributeValue"),
                    { "iconst1" }, { "gstore", "$active" },
                    { "br", "pnext" },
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
