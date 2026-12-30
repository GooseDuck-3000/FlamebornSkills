-- Arcane Charge (Mage node, 3 levels): every melee hit on an enemy (killing blows included) adds a stack of -1 % charge time per level for
-- your next staff spell (RangedCombat_Spell_ChargeDurationMod, the vanilla Quick Charge stat); the first staff spell that
-- hits an enemy uses all stacks up. Cap 20 stacks (-20 / -40 / -60 % at level 1 / 2 / 3), no expiry, kept through death. Shown as the buff
-- "Arcane Charge 1".."20". VERIFIED.
-- Docs: docs/flameborn-skills/skills/arcane-charge.md
--
-- How (all in the node program, per frame; no Lua at runtime, no DLL):
--   * forEachHitEvent: a hit by the player (rootEntity = root) with a melee weapon (WeaponCategoryTypeMask 0x2F8F, every
--     melee type, fists included: Dice and Slice's mask) on a living enemy or as the killing blow -> +1 stack for
--     the frame, up to the cap;
--   * the cast: a hit by the player with a staff (mask 0x0020, bit 5) on an enemy -> stacks = 0 (by mask, so a
--     bow shot keeps them; the state InRangeCombatShooting would not: bows set it too). A spell that misses keeps the
--     stacks; a second cast started before the first one lands may still get them (accepted);
--   * no expiry: stacks stay until a staff spell hits, also through death (easy to manage; the program keeps running
--     through death, the tiers survive it). Respec and world exit stop the program (shutdown); the tiers are not saved (a
--     relog starts at 0);
--   * on a change: revert, then applyAttributeValue(RangedCombat_Spell_ChargeDurationMod, Add, stacks x -0.01 x level), swap the tier.
--     The level comes with the node config 168593383 (0.01 per level; the program makes it negative).
-- Performance: an idle frame is one native call (forEachHitEvent) and a few ops (getRoot once,
-- before the loop); natives per hit event only for the player's own hits; attribute and buffs change only with the count.
-- Timing (docs/mechanics/attack-speed-and-animation.md, "Ranged charge and fire"): the game reads the charge time when the
-- weapon leaves Holster, on a cancel and when it drops back after a shot, not when a charge starts. Melee happens with
-- another weapon, so switching to the staff (leaving Holster) reads the stacks (VERIFIED). Wands have no charge
-- time in the game (weaponType 2: no spell charge mods), so this is for staves.
-- Built to the performance best practice (`docs/mechanics/core-architecture.md#performance-design`, 2026-11-24): an
-- event-driven node program, nothing in Lua, no cost when not owned.
local hitcat = require("lib.hit_category")
local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local CHARGE_MOD = "2745ffa9-0c8d-4c09-a7ac-d2eebd059ee1"   -- RangedCombat_Spell_ChargeDurationMod (base 1; Quick Charge: -0.1 per level)
local HEALTH = "61f22138-a061-4b3f-a15e-35953e731112"
local MELEE_MASK = "8f2f"       -- WeaponCategoryTypeMask 0x2F8F: every melee type (Dice and Slice, VERIFIED), raw bytes
local STAFF_MASK = "2000"       -- WeaponCategoryTypeMask 0x0020: RangedStaff (bit 5), raw bytes
local ENEMY_MASK = "7ce6"       -- Faction_AllEnemies, raw bytes as in vanilla 4abf7534
local PER_STACK = 0.01          -- 1 % less charge time per stack and level (positive for the tooltip's %k; `minus` turns it)
local MAX_STACKS = 20           -- up to -60 % at level 3
-- no expiry. A buff needs a lifetime: 24 h, countdown hidden; the program removes it when the stacks change
local TIER_NS = 24 * 3600 * 1000000000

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
-- forEachHitEvent with the slots we read (25 arguments; the rest unconnected), as Flurry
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
local function revert_charge()
    return { { "ecall", "revertApplyAttributeValue", "$attr", "$op", "$store", "$sign", "$root", "_", "$bonus", site = "charge" },
        { "pop" } }
end
local function apply_charge()
    return { { "ecall", "mul", "$gain", "$mulop", "$shown", "$per" }, { "pop" },   -- stacks x 0.01 x level
        { "ecall", "mul", "$bonus", "$mulop", "$gain", "$minus" }, { "pop" },
        { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },
        { "ecall", "applyAttributeValue", "$attr", "$op", "$store", "$sign", "$root", "_", "$bonus", site = "charge" },
        { "pop" } }
end

-- Visible tiers "Arcane Charge 1".."20" (plain numbers, not I / II / III): indicator records as
-- Momentum's / Flurry's
-- (docs/mechanics/buffs-and-attributes.md#stacks-shown-as-tier-buffs-momentum-0471-0474).
local extra = {}
for k = 1, MAX_STACKS do
    extra[#extra + 1] = {
        name = "tier" .. k, name_text = "Arcane Charge " .. k,
        -- one text for all levels; game text: "%%" = a literal %
        description = string.format("Your next staff spell charges %d%%%% faster per level of Arcane Charge.", k),
        base_id = 3819962759, slot = "Buff", hidden = false, saved = false,
        hide_duration = true,    -- no expiry, no countdown
        despawn_on_death = false,   -- the stacks persist through death, so the shown tier does too
        lifetime_ns = TIER_NS, apply_type = "ResetTime",
        impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
        configs = {
            { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
            { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
        },
    }
end

local vars = {
    { "root", "ecs.EntityId" },
    { "hroot", "ecs.EntityId" }, { "troot", "ecs.EntityId" },
    { "wcat", "WeaponCategoryReference" }, hitcat.var("wcat"),
    { "hidx", "uint32" }, { "htick", "uint32" },
    { "mask", "WeaponCategoryTypeMask", hex = MELEE_MASK },
    { "enemy", "FactionMask", hex = ENEMY_MASK },
    { "hpattr", "AttributeReference", guid = HEALTH },
    { "thp", "sint32" },
    { "kill", "bool" },       -- wasKillingBlow (hit event slot 6)
    { "staffmask", "WeaponCategoryTypeMask", hex = STAFF_MASK },
    { "spent", "bool" },                                          -- a staff spell hit an enemy this frame
    { "attr", "AttributeReference", guid = CHARGE_MOD },
    { "op", "impact_nodes.ValuesMathOperator" },                 -- 0 = Add
    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },      -- Mul
    { "per", "float32", config = 168593383 },                    -- PER_STACK x level
    { "gain", "float32" },
    { "minus", "float32", hex = "000080bf" },                   -- -1.0f (little endian)
    { "bonus", "float32" },
    { "store", "float32" }, { "sign", "bool" },
    { "tierlife", "Time", ns = TIER_NS },
    { "scored", "bool" },
    { "stacks", "sint32" },   -- the stacks held
    { "cap", "sint32", u32 = MAX_STACKS },
    { "shown", "sint32" },    -- the stacks applied to the attribute and shown as the tier
}
for k = 1, MAX_STACKS do vars[#vars + 1] = { "tier" .. k, "BuffTypeReference", guid = "buff:tier" .. k } end

return {
    slug = "arcane_charge",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 3,
        name = { En_Us = "Arcane Charge" },
        description = { En_Us = "Each <b>melee</b> hit on an enemy reduces the <b>Charge Time</b> of your next <b>staff</b> spell by "
            .. "<b>%k</b>, stacking up to <b>20</b> times. The stacks last until a staff spell hits." },
        per_level = { En_Us = "<b>-%k</b> Charge Time per stack" },
        configs = { { config_id = 168593383, scale_factor = PER_STACK } },
        extra_buffs = extra,
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = vars,
                code = code(
                    -- the root (the player) is fixed for the program's life: read once, as Quick Roll
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "frame:",
                    -- this frame's hits by the player: a staff spell on an enemy uses the stacks up; a melee hit
                    -- on a living enemy adds one (at most one per frame)
                    { "iconst0" }, { "gstore", "$scored" },
                    { "iconst0" }, { "gstore", "$spent" },
                    { "iconst0" }, { "gstore", "$hidx" },
                    "hnext:",
                    hitcat.clear[1], hitcat.clear[2],   -- a hit without a weapon is no weapon hit
                    hit_event(), { "brf", "cast" },
                    { "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "hnext" },
                    { "ecall", "hasWeaponCategoryType", "$staffmask", "$wcat" }, { "brf", "melee" },
                    { "ecall", "hasFaction", "$enemy", "$troot", "_" }, { "brf", "hnext" },
                    { "iconst1" }, { "gstore", "$spent" },
                    { "br", "hnext" },
                    "melee:",
                    { "gload", "$scored" }, { "brt", "hnext" },   -- already one this frame
                    { "ecall", "hasWeaponCategoryType", "$mask", "$wcat" }, { "brf", "hnext" },
                    { "ecall", "hasFaction", "$enemy", "$troot", "_" }, { "brf", "hnext" },
                    -- the event comes after the damage, so a
                    -- killing blow fails the Health test; it counts by its wasKillingBlow flag (docs/mechanics/hits-and-reactions.md)
                    { "gload", "$kill" }, { "brt", "count" },
                    { "ecall", "fetchAttribute", "$thp", "$hpattr", "$troot" }, { "pop" },
                    { "iconst0" }, { "gload", "$thp" }, { "ilt" }, { "brf", "hnext" },   -- 0 < Health: alive (no corpses)
                    "count:",
                    { "iconst1" }, { "gstore", "$scored" },
                    { "br", "hnext" },
                    -- the cast: a staff spell hit this frame -> the stacks are used up (before this frame's melee stack)
                    "cast:",
                    { "gload", "$spent" }, { "brf", "gain" },
                    { "iconst0" }, { "gstore", "$stacks" },
                    -- a counted hit: +1 up to the cap (no expiry, so no deadline and no renewal at the cap)
                    "gain:",
                    { "gload", "$scored" }, { "brf", "compare" },
                    { "gload", "$stacks" }, { "gload", "$cap" }, { "ilt" }, { "brf", "compare" },
                    { "gload", "$stacks" }, { "iconst1" }, { "iadd" }, { "gstore", "$stacks" },
                    "compare:",
                    { "gload", "$stacks" }, { "gload", "$shown" }, { "ieq" }, { "brt", "idle" },
                    "change:",
                    { "gload", "$shown" }, { "iconst0" }, { "ieq" }, { "brt", "fresh" },
                    revert_charge(),
                    on_value("rm", "$shown", remove_tier),
                    "fresh:",
                    { "gload", "$stacks" }, { "gstore", "$shown" },
                    { "gload", "$shown" }, { "iconst0" }, { "ieq" }, { "brt", "idle" },
                    apply_charge(),
                    on_value("ap", "$shown", apply_tier),                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" }
                ),
                shutdown = code(
                    { "gload", "$shown" }, { "iconst0" }, { "ieq" }, { "brt", "done" },
                    revert_charge(),
                    "done:",
                    each(remove_tier),                    { "halt" }
                ),
            },
        },
    },
}
