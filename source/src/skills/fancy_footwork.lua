-- Fancy Footwork (Neutral node, 3 levels, 1 point each)
-- +15 % movement speed per level while aiming, charging or firing a ranged weapon (bow, staff or wand): +45 % at level 3.
-- VERIFIED.
--
-- How: pure data (the Quick Roll / Flame, protect me pattern; no DLL, no runtime Lua, no visible buff):
--   * node: Rebound clone, config 168593383 with scale_factor = 0.15 -> 0.15 / 0.3 / 0.45.
--   * program: every frame (`rvm`) checks isInState(InRangeCombat = actor StateFlag 25, player). While active, adds $val
--     (+0.15 / +0.3 / +0.45) to Movement_Mod (applied by locomotion_update_velocity onto Movement_Combat 2.3 m/s via the
--     smoothed effectiveMovementMod); reverts at once when InRangeCombat clears, and on shutdown (respec, death, world
--     exit).
-- Game text: "%%" is a literal %.
-- Docs: docs/flameborn-skills/skills/fancy-footwork.md
local REBOUND = 2166505620
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"

local function change(native)
    return { "ecall", native, "$attr", "$op", "$store", "$sign", "$root", "_", "$val", site = "change" }
end

return {
    slug = "fancy_footwork",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 1, max_level = 3,   -- 1 point per level
        name = { En_Us = "Fancy Footwork" },
        description = { En_Us = "You move <b>%k</b> faster while aiming, charging, or firing a <b>bow</b>, <b>staff</b>, or "
            .. "<b>wand</b>." },
        per_level = { En_Us = "<b>+%k</b> movement speed while aiming or firing ranged weapons" },
        configs = {
            { config_id = 168593383, scale_factor = 0.15 },   -- 0.15 / 0.3 / 0.45 for levels 1 / 2 / 3
        },
        program = {
            template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Silent Stride's / Rebound's)
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "ranged", "actor.StateFlag", u8 = 25 },          -- InRangeCombat (Aim, AimAndCharge, Fire, FireEaseOut)
                    { "active", "bool" },                               -- 1 while the boost is applied
                    { "attr", "AttributeReference", guid = MOVEMENT_MOD },
                    { "val", "float32", config = 168593383 },           -- +0.15 / +0.3 / +0.45
                    { "op", "impact_nodes.ValuesMathOperator" },        -- 0 = Add
                    { "store", "float32" },
                    { "sign", "bool" },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    { "ecall", "isInState", "$ranged", "$root" }, { "brf", "off" },
                    { "gload", "$active" }, { "brt", "frame" },
                    { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },
                    change("applyAttributeValue"), { "pop" },
                    { "iconst1" }, { "gstore", "$active" },
                    { "br", "frame" },
                    "off:",
                    { "gload", "$active" }, { "brf", "frame" },
                    change("revertApplyAttributeValue"), { "pop" },
                    { "iconst0" }, { "gstore", "$active" },
                    "frame:",
                    { "rvm" },
                    { "br", "loop" },
                    { "halt" },
                },
                shutdown = {
                    { "gload", "$active" }, { "brf", "done" },
                    change("revertApplyAttributeValue"), { "pop" },
                    "done:",
                    { "halt" },
                },
            },
        },
    },
}
