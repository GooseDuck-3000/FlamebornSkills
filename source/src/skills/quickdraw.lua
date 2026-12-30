-- Quickdraw (Ranger node, 3 levels, 1 point each)
-- For 2 s + 1 s per level after a dodge (3 / 4 / 5 s, counted from its end) the bow draws faster: draw SPEED +15 % per level (not draw
-- time: -15 % time per level reached +82 % speed at level 3, too fast).
-- Docs: docs/flameborn-skills/skills/quickdraw.md
--
-- Built as data (no Lua at run time, no DLL), Quick Roll's per-frame dodge trigger (skills/quick_roll.lua) with Fresh Air's level-scaled
-- value (skills/catch_breath.lua):
--   * node: a clone of vanilla Quick Charge (2150218293, "Charge Time of spells is reduced by %k", -0.1 per level on
--     RangedCombat_Spell_ChargeDurationMod), retargeted to RangedCombat_Arrow_ChargeDurationMod, value +0.15 per level (the tooltip's
--     %k), our own program. The program turns the speed bonus s into the time mod: Add (1 / (1 + s) - 1), i.e. time x 0.870 / 0.769 /
--     0.690.
--   * program, every frame (`rvm`): isInState(Dodging = actor StateFlag 3). While dodging: deadline = now + $window and, if not yet
--     active, applyAttributeValue(attribute, Add, 1 / (1 + level value) - 1), so the roll uses up nothing of the window. On the frame the dodge ends: the
--     buff with the same time (applyBuff's lifetime argument replaces the buff's own; countdown shown). Dodging stays on through chained
--     rolls: the window follows the last one.
--   * $window = 2 s + 1 s per level, read from the level's speed bonus ($val) while dodging, so a level bought in between counts.
--     At the deadline: revert. Shutdown (respec, death, world exit): revert, buff off.
--   * The bow reads the attribute when its charge parameters refresh (leaving Holster, a cancel, after a shot; not on Aim ->
--     AimAndCharge: docs/mechanics/attack-speed-and-animation.md, ranged state machine). A draw begun inside the window keeps the
--     faster time to its end. A draw cancelled by the dodge comes back fast (VERIFIED).
--   * The glider landing roll sets Dodging too (see Quick Roll): it triggers Quickdraw as well (harmless, not excluded).
--     Blink does not set Dodging: no trigger.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): data only; one
-- native call per frame for an owner, nothing for anyone else.
local QUICK_CHARGE = 2150218293
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219   -- a vanilla buff whose first simple config is a FloatImpactConfig
local ARROW_CHARGE_DURATION_MOD = "cef2661a-eba1-47bb-839a-ac1588ad67d8"   -- RangedCombat_Arrow_ChargeDurationMod (player value 1)
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"                -- only for the indicator buff's zero configs
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local SECOND_NS = 1000000000
local BASE_NS = 3 * SECOND_NS   -- level 1; one second more for each further level
local PER_LEVEL = 0.15          -- draw speed
local function float_bits(x) return (string.unpack("<I4", string.pack("<f", x))) end
local LEVEL_2, LEVEL_3 = float_bits(1.5 * PER_LEVEL), float_bits(2.5 * PER_LEVEL)   -- between two levels' $val; positive floats compare as integers

local function change(native)
    return { "ecall", native, "$attr", "$op", "$store", "$sign", "$root", "_", "$chg", site = "change" }   -- $chg: computed at apply
end

return {
    slug = "quickdraw",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = QUICK_CHARGE, clone_expect = "Quick Charge",
        cost = 2, max_level = 3,
        name = { En_Us = "Quickdraw" },
        description = { En_Us = "For <b>(2 + %k)</b> seconds after a <b>dodge</b>, your <b>bow</b> draws <b>%k</b> faster." },
        per_level = { En_Us = "<b>+%k</b> second, <b>+%k</b> bow draw speed" },
        tooltip_values = { 1, PER_LEVEL },   -- the seconds are the program's, so no config names them
        configs = {
            { config_id = 921759303, attribute = ARROW_CHARGE_DURATION_MOD },   -- Attribute (Quick Charge's own config)
            -- Value: +15 % draw speed per level (the program turns it into time)
            { config_id = 168593383, scale_factor = PER_LEVEL },
        },
        buff = {
            base_id = 3819962759,   -- plain visible "Buff" slot record (as Fresh Air)
            name = "Quickdraw",
            description = "After a dodge: your bow draws faster.",
            lifetime_ns = BASE_NS,
            hide_duration = false,   -- show the countdown (restarts with every dodge, ResetTime)
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        },
        program = {
            template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Silent Stride's / Rebound's)
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "dodging", "actor.StateFlag", u8 = 3 },        -- Dodging
                    { "was", "bool" },                               -- dodging on the previous frame
                    { "active", "bool" },                            -- 1 while the change is applied
                    { "until", "Time" },                             -- deadline (ms on the stack)
                    { "window", "Time" },                            -- 3 / 4 / 5 s by level
                    { "base", "Time", ns = BASE_NS },
                    { "second", "Time", ns = SECOND_NS },
                    { "buff", "BuffTypeReference", guid = "buff" },
                    { "gone", "bool" },                              -- removeBuff's result (unused)
                    { "attr", "AttributeReference", config = 921759303 },
                    { "val", "float32", config = 168593383 },        -- the level's speed bonus (0.15 / 0.30 / 0.45)
                    { "chg", "float32" },                            -- the change on the time mod (-0.130 / -0.231 / -0.310)
                    { "one", "float32", u32 = 0x3F800000 },          -- 1.0
                    { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },   -- Add
                    { "subop", "impact_nodes.ValuesMathOperator", u8 = 1 },   -- Sub
                    { "divop", "impact_nodes.ValuesMathOperator", u8 = 3 },   -- Div (IDA: the op decides, docs/mechanics/impact-programs.md)
                    { "op", "impact_nodes.ValuesMathOperator" },     -- 0 = Add
                    { "store", "float32" },
                    { "sign", "bool" },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    { "ecall", "isInState", "$dodging", "$root" }, { "brf", "calm" },
                    { "iconst1" }, { "gstore", "$was" },
                    -- the window for the current level
                    { "gload", "$base" }, { "gstore", "$window" },
                    { "gload", "$val" }, { "iconst", LEVEL_2 }, { "ilt" }, { "brt", "sized" },
                    { "gload", "$window" }, { "gload", "$second" }, { "iadd" }, { "gstore", "$window" },
                    { "gload", "$val" }, { "iconst", LEVEL_3 }, { "ilt" }, { "brt", "sized" },
                    { "gload", "$window" }, { "gload", "$second" }, { "iadd" }, { "gstore", "$window" },
                    "sized:",
                    -- dodging: the window stays full
                    { "gload", "$window" }, { "ltime" }, { "iadd" }, { "gstore", "$until" },
                    { "gload", "$active" }, { "brt", "check" },
                    -- draw SPEED +15 % per level: time x 1 / (1 + 0.15 x level); $chg = that - 1 (negative)
                    { "ecall", "add", "$chg", "$addop", "$one", "$val" }, { "pop" },   -- 1 + 0.15 x level
                    { "ecall", "add", "$chg", "$divop", "$one", "$chg" }, { "pop" },   -- 1 / (...)
                    { "ecall", "add", "$chg", "$subop", "$chg", "$one" }, { "pop" },   -- - 1
                    { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },   -- fresh scratch
                    change("applyAttributeValue"), { "pop" },
                    { "iconst1" }, { "gstore", "$active" },
                    { "br", "check" },
                    "calm:",
                    { "gload", "$was" }, { "brf", "check" },
                    { "iconst0" }, { "gstore", "$was" },
                    -- the dodge is over: the countdown starts
                    { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$window" }, { "pop" },
                    "check:",
                    { "gload", "$active" }, { "brf", "frame" },
                    { "gload", "$until" }, { "ltime" }, { "ileq" }, { "brf", "frame" },   -- until <= now: expired
                    change("revertApplyAttributeValue"), { "pop" },
                    { "iconst0" }, { "gstore", "$active" },
                    "frame:",
                    { "rvm" },
                    { "br", "loop" },
                    { "halt" },
                },
                shutdown = {
                    { "ecall", "removeBuff", "$gone", "$buff", "$root" }, { "pop" },
                    { "gload", "$active" }, { "brf", "done" },
                    change("revertApplyAttributeValue"), { "pop" },
                    "done:",
                    { "halt" },
                },
            },
        },
    },
}
