-- Sneak Attack rework (VANILLA skill changed; Ranger node). VERIFIED.
-- Docs: docs/flameborn-skills/skills/v-sneak-attack.md
-- Vanilla Sneak Attack (Ranger, 606477139, cost 3, no program) stays as it is (+900 % damage on a sneak attack). Added: when
-- you enter combat, +100 % dagger damage and +50 % movement speed for 5 seconds, shown as the buff "Ambush",
-- at most once every 45 seconds.
--
-- How (Quick Roll's pattern: a state flag edge in a per-frame node program; docs/mechanics/player-and-world-state.md, "Actor
-- states in a node program"):
--   * the vanilla node gets a program of its own (vanilla_build `program`; the node had none);
--   * every frame isInState(InCombat = actor StateFlag 24, player). On the frame it switches on: deadline = now + 5 s, the
--     visible indicator buff (re)applied for 5 s, and, if not active yet, WeaponCategoryDamageMod_Dagger +1.0 and Movement_Mod
--     +0.5 (Add; one call site each). A new combat start inside the window only moves the deadline. At the deadline: revert.
--   * a combat start while the hidden 45 s cooldown debuff is on does nothing; otherwise it applies the cooldown too.
--   * shutdown (respec, world exit): revert, remove the indicator (the cooldown stays: kept through death and saves). Death
--     does not stop the program (docs/mechanics/impact-programs.md); it removes the indicator, and the bonus
--     still reverts at its deadline.
--   VERIFIED: isInState reads InCombat in a program; the vanilla ActiveSkill node runs our program.
-- Built to the performance best practice (`docs/mechanics/core-architecture.md#performance-design`, 2026-11-24): an
-- event-driven node program (one isInState per frame), nothing in Lua, no cost when not owned.
local SNEAK_ATTACK = 606477139
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"   -- struct template only (Silent Stride's / Rebound's)
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"     -- Movement_Mod (Quick Roll, Veil of Night: VERIFIED speed)
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local DAGGER_MOD = "dec5450a-bf9c-43d3-a5cb-77e2ed342043"       -- WeaponCategoryDamageMod_Dagger (base 1; docs/data/attributes.md)
local DAGGER_HEX = "0000803f"   -- 1.0f (little endian): +100 % dagger damage
local SPEED_HEX = "0000003f"    -- 0.5f: +50 % movement speed (balancing pass)
local WINDOW_NS = 5 * 1000000000 -- 5 s from the start of combat
local COOLDOWN_NS = 45 * 1000000000 -- at most once every 45 s (a hidden debuff)

local function change(native, n)
    return { "ecall", native, "$attr" .. n, "$op", "$store" .. n, "$sign" .. n, "$root", "_", "$val" .. n, site = "bonus" .. n }
end

return {
    slug = "v_sneak_attack",
    ops = {
        { op = "detach_text", node = SNEAK_ATTACK, field = "description", texts = { En_Us =
            "Perform a <b>Sneak Attack</b> by sneaking up to an unaware enemy and pressing <b>%k</b>.\n\n"
            .. "<b>Sneak Attack</b> deals <b>+900%%</b> increased damage.\n\n"
            .. "When you enter combat, your <b>dagger</b> damage is increased by <b>100%%</b> and your movement speed by "
            .. "<b>50%%</b> for <b>5</b> seconds, no more than once every <b>45</b> seconds.\n\n"
            .. "Wands, Staves and Bows cannot perform Sneak Attacks." } },
        { op = "vanilla_build", slug = "v_sneak_attack", node = SNEAK_ATTACK,
            extra_buffs = {
                { name = "ambush", name_text = "Ambush",
                    description = "Entering combat: +100%% dagger damage and +50%% movement speed for 5 seconds.",   -- "%%" = a literal %
                    base_id = 3819962759, slot = "Buff", hidden = false, saved = false,
                    hide_duration = false,   -- show the 5 s countdown
                    lifetime_ns = WINDOW_NS, apply_type = "ResetTime",
                    impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
                    configs = {
                        { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                        { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                        { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                        { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
                    } },
                -- the cooldown: a hidden 45 s debuff, as the Shout cooldown: kept
                -- through death and saves, so neither resets it
                { name = "cooldown", name_text = "Cooldown: Ambush",
                    description = "Ambush cannot trigger again yet.",
                    base_id = 3819962759, slot = "Debuff", hidden = true, saved = true, despawn_on_death = false,
                    lifetime_ns = COOLDOWN_NS, apply_type = "ResetTime",
                    impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
                    configs = {
                        { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                        { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                        { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                        { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
                    } },
            },
            program = {
                template = PROGRAM_STRUCT,
                source = {
                    vars = {
                        { "root", "ecs.EntityId" },
                        { "combat", "actor.StateFlag", u8 = 24 },      -- InCombat
                        { "was", "bool" },                             -- in combat on the previous frame
                        { "active", "bool" },                          -- 1 while the bonus is applied
                        { "until", "Time" },                           -- deadline (ms on the stack)
                        { "window", "Time", ns = WINDOW_NS },
                        { "buff", "BuffTypeReference", guid = "buff:ambush" },
                        { "cd", "BuffTypeReference", guid = "buff:cooldown" },
                        { "cdlife", "Time", ns = COOLDOWN_NS },
                        { "op", "impact_nodes.ValuesMathOperator" },   -- 0 = Add
                        { "attr1", "AttributeReference", guid = DAGGER_MOD },
                        { "val1", "float32", hex = DAGGER_HEX },
                        { "store1", "float32" }, { "sign1", "bool" },
                        { "attr2", "AttributeReference", guid = MOVEMENT_MOD },
                        { "val2", "float32", hex = SPEED_HEX },
                        { "store2", "float32" }, { "sign2", "bool" },
                    },
                    code = {
                        { "ecall", "getRoot", "$root" }, { "pop" },
                        "loop:",
                        { "ecall", "isInState", "$combat", "$root" }, { "brf", "calm" },
                        { "gload", "$was" }, { "brt", "check" },          -- still the same combat
                        { "iconst1" }, { "gstore", "$was" },
                        -- on cooldown -> nothing (this combat start is used up); else start the cooldown
                        { "ecall", "hasBuff", "$cd", "$root" }, { "brt", "check" },
                        { "ecall", "applyBuff", "$cd", "$root", "_", "_", "$cdlife" }, { "pop" },
                        -- combat starts: (re)start the window and the indicator
                        { "gload", "$window" }, { "ltime" }, { "iadd" }, { "gstore", "$until" },
                        { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$window" }, { "pop" },
                        { "gload", "$active" }, { "brt", "check" },
                        { "iconst0" }, { "gstore", "$store1" }, { "iconst0" }, { "gstore", "$sign1" },   -- fresh scratch
                        { "iconst0" }, { "gstore", "$store2" }, { "iconst0" }, { "gstore", "$sign2" },
                        change("applyAttributeValue", 1), { "pop" },
                        change("applyAttributeValue", 2), { "pop" },
                        { "iconst1" }, { "gstore", "$active" },
                        { "br", "check" },
                        "calm:",
                        { "iconst0" }, { "gstore", "$was" },
                        "check:",
                        { "gload", "$active" }, { "brf", "frame" },
                        { "gload", "$until" }, { "ltime" }, { "ileq" }, { "brf", "frame" },   -- until <= now: expired
                        change("revertApplyAttributeValue", 1), { "pop" },
                        change("revertApplyAttributeValue", 2), { "pop" },
                        { "iconst0" }, { "gstore", "$active" },
                        "frame:",
                        { "rvm" },
                        { "br", "loop" },
                        { "halt" },
                    },
                    shutdown = {
                        { "ecall", "removeBuff", "_", "$buff", "$root" }, { "pop" },
                        { "gload", "$active" }, { "brf", "done" },
                        change("revertApplyAttributeValue", 1), { "pop" },
                        change("revertApplyAttributeValue", 2), { "pop" },
                        "done:",
                        { "halt" },
                    },
                },
            } },
    },
}
