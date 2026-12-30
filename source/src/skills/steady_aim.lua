-- Steady Aim (Ranger node)
-- Holding a bow at full draw raises the shot's damage by 20 % at full draw and 20 % more per full second held, up to
-- +100 %. VERIFIED.
-- Docs: docs/flameborn-skills/skills/steady-aim.md
--
-- How (two layers, Flurry's pattern for the attribute and the visible tiers):
--   * Lua (ingame/steady_aim.lua) reads the bow's RangedWeapon state machine each update while the node is owned and a bow
--     is in hand; at full draw (state AimAndCharge, charge complete) it counts the seconds held and applies the tier buff
--     "Steady Aim I".."V" (skills.apply_buff), renewed every update. The tiers are indicators (Nemesis's program at 0).
--   * this node program, per frame: the highest tier buff on the player = the bonus; on a change it reverts and re-applies
--     WeaponCategoryDamageMod_Bow + 0.2 x tier (Add; the attribute Momentum raises for bows) and removes the lower tiers.
--     The tier lives TIER_NS after Lua's last renewal, so it is still on when the arrow spawns after the release; the arrow
--     takes the player's combat attributes then (the shot's SpawnEntityEvent copyCombatAttributes; VERIFIED: 42 -> 50 -> 83).
-- Shutdown (respec, death, world exit) reverts and removes the tiers.
-- Built to the performance best practice (`docs/mechanics/core-architecture.md#performance-design`, 2026-11-24): Lua reads only
-- while owned with a bow in hand; the program idles on five hasBuff checks per frame.
local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local BOW_DAMAGE = "081943e0-7cd5-4080-945e-71fe2c008413"   -- WeaponCategoryDamageMod_Bow (base 1)
local PER_TIER = "cdcc4c3e"     -- 0.2f (little endian)
local MAX_TIER = 5              -- cap at 5 s
local TIER_NS = 800000000       -- 0.8 s after Lua's last renewal (updates every 0.25 s; the arrow spawns after the release)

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
-- `fn(k)` for k = the value of variable `var` (unique label prefix `tag`); nothing when it is 0 or above the cap.
local function on_value(tag, var, fn)
    local out = {}
    for k = 1, MAX_TIER do
        local nxt = tag .. "_" .. (k + 1)
        out[#out + 1] = tag .. "_" .. k .. ":"
        out[#out + 1] = { "gload", var }
        out[#out + 1] = { "iconst", k }; out[#out + 1] = { "ieq" }
        out[#out + 1] = { "brf", k < MAX_TIER and nxt or (tag .. "_end") }
        for _, ins in ipairs(fn(k)) do out[#out + 1] = ins end
        out[#out + 1] = { "br", tag .. "_end" }
    end
    out[#out + 1] = tag .. "_end:"
    return out
end
local function remove_tier(k) return { { "ecall", "removeBuff", "_", "$tier" .. k, "$root" }, { "pop" } } end
-- every tier below k (k itself stays: Lua renews it)
local function remove_below(k)
    local out = {}
    for j = 1, k - 1 do for _, ins in ipairs(remove_tier(j)) do out[#out + 1] = ins end end
    return out
end
-- $now = the highest tier buff on the player (0 = none)
local function highest()
    local out = { { "iconst0" }, { "gstore", "$now" } }
    for k = MAX_TIER, 1, -1 do
        out[#out + 1] = { "ecall", "hasBuff", "$tier" .. k, "$root" }
        out[#out + 1] = { "brf", "hi_" .. k }
        out[#out + 1] = { "iconst", k }; out[#out + 1] = { "gstore", "$now" }
        out[#out + 1] = { "br", "hi_end" }
        out[#out + 1] = "hi_" .. k .. ":"
    end
    out[#out + 1] = "hi_end:"
    return out
end
local function revert_bonus()
    return { { "ecall", "revertApplyAttributeValue", "$attr", "$op", "$store", "$sign", "$root", "_", "$bonus", site = "bow" },
        { "pop" } }
end
local function apply_bonus()
    return { { "ecall", "mul", "$bonus", "$mulop", "$shown", "$per" }, { "pop" },   -- tier x 0.2
        { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },
        { "ecall", "applyAttributeValue", "$attr", "$op", "$store", "$sign", "$root", "_", "$bonus", site = "bow" },
        { "pop" } }
end

-- Tier buffs "Steady Aim I".."V": indicator records as Momentum's / Flurry's
-- (docs/mechanics/buffs-and-attributes.md#stacks-shown-as-tier-buffs-momentum-0471-0474).
local ROMAN = { "I", "II", "III", "IV", "V" }
local extra = {}
for k = 1, MAX_TIER do
    extra[#extra + 1] = {
        name = "tier" .. k, name_text = "Steady Aim " .. ROMAN[k],
        description = string.format("Your held aim makes your next arrow deal %d%%%% more damage.", 20 * k),   -- "%%" = a literal %
        base_id = 3819962759, slot = "Buff", hidden = false, saved = false,
        hide_duration = true,   -- renewed while you hold; a countdown would mislead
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
    { "attr", "AttributeReference", guid = BOW_DAMAGE },
    { "op", "impact_nodes.ValuesMathOperator" },                 -- 0 = Add
    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },      -- Mul
    { "per", "float32", hex = PER_TIER },
    { "bonus", "float32" },
    { "store", "float32" }, { "sign", "bool" },
    { "now", "sint32" },     -- highest tier buff on, this frame
    { "shown", "sint32" },   -- the tier applied to the attribute
}
for k = 1, MAX_TIER do vars[#vars + 1] = { "tier" .. k, "BuffTypeReference", guid = "buff:tier" .. k } end

return {
    slug = "steady_aim",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 0,
        name = { En_Us = "Steady Aim" },
        description = { En_Us = "Holding your <b>Bow</b> at full draw increases the damage of your shot by <b>20%%</b>, "
            .. "and by another <b>20%%</b> for every second you hold your aim, up to <b>100%%</b>." },
        extra_buffs = extra,
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = vars,
                code = code(
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    highest(),
                    { "gload", "$now" }, { "gload", "$shown" }, { "ieq" }, { "brt", "idle" },
                    -- changed: revert the old bonus, apply the new one, drop the lower tier icons
                    { "gload", "$shown" }, { "iconst0" }, { "ieq" }, { "brt", "fresh" },
                    revert_bonus(),
                    "fresh:",
                    { "gload", "$now" }, { "gstore", "$shown" },
                    { "gload", "$shown" }, { "iconst0" }, { "ieq" }, { "brt", "idle" },
                    apply_bonus(),
                    on_value("rb", "$shown", remove_below),
                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" }
                ),
                shutdown = code(
                    { "gload", "$shown" }, { "iconst0" }, { "ieq" }, { "brt", "done" },
                    revert_bonus(),
                    "done:",
                    (function()
                        local out = {}
                        for k = 1, MAX_TIER do for _, ins in ipairs(remove_tier(k)) do out[#out + 1] = ins end end
                        return out
                    end)(),
                    { "halt" }
                ),
            },
        },
    },
}
