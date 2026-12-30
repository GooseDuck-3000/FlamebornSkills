-- Rat Mischief (Neutral node, 3 levels)
-- Each level allows one more rat from Rat King (skills/rat_king.lua). VERIFIED with Rat King.
--
-- How (docs/flameborn-skills/skills/rat-king.md, "Cap"): Rat King's program cannot read another node's level, so this node announces it:
-- its own program keeps hidden buffs on the player, "level<i>" at level >= i (3 s, renewed every
-- second; removed at shutdown = respec). Rat King's summon slot 1 + i needs "level<i>".
-- The node is a clone of Advanced Necromancy (1781808122): its config 168593383 is a ScaledSint32 with factor 1 per
-- level, so a program variable bound to it holds the node's level. Its own program (e8781d07, raising
-- MaxSkeletonSpellCount) is replaced by ours.
-- Docs: docs/flameborn-skills/skills/rat-king.md
local ADVANCED_NECROMANCY = 1781808122
local LEVEL_CONFIG = 168593383
local BLOOD_MAGIC_COOLDOWN_BUFF = 3284170290
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"   -- struct template only (Silent Stride's program)
local ids = require("lib.ids")
local LEVELS = 3

-- A hidden marker buff (indicator program with values 0, as the Shout cooldown).
local function marker(name)
    return {
        name = name, name_text = "Rat Mischief", description = "More rats.",
        base_id = BLOOD_MAGIC_COOLDOWN_BUFF, slot = "Buff",
        lifetime_ns = 3000000000, hidden = true, saved = false,
        impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
        configs = {
            { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
            { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
        },
    }
end

local buffs, vars, renew, shutdown = {}, {
    { "root", "ecs.EntityId" },
    { "lvl", "sint32", config = LEVEL_CONFIG },
    { "life", "Time", ns = 3000000000 },
    { "wait", "Time", ns = 1000000000 },
}, { { "ecall", "getRoot", "$root" }, { "pop" }, "loop:" }, {}
for i = 1, LEVELS do
    buffs[i] = marker("level" .. i)
    vars[#vars + 1] = { "b" .. i, "BuffTypeReference", guid = ids.guid_for("rat_mischief:level" .. i .. ":buff") }
    for _, ins in ipairs({
        { "iconst", i }, { "gload", "$lvl" }, { "ileq" }, { "brf", "wait" },   -- i <= level
        { "ecall", "applyBuff", "$b" .. i, "$root", "_", "_", "$life" }, { "pop" },
    }) do renew[#renew + 1] = ins end
    -- respec / node removed: the extra rats stop at once
    shutdown[#shutdown + 1] = { "ecall", "removeBuff", "_", "$b" .. i, "$root" }; shutdown[#shutdown + 1] = { "pop" }
end
shutdown[#shutdown + 1] = { "halt" }
for _, ins in ipairs({
    "wait:",
    { "gload", "$wait" }, { "ltime" }, { "iadd" },
    "tick:",
    { "dup" }, { "ltime" }, { "ileq" }, { "brt", "go" }, { "rvm" }, { "br", "tick" },
    "go:",
    { "pop" },
    { "br", "loop" },
    { "halt" },
}) do renew[#renew + 1] = ins end

return {
    slug = "rat_mischief",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = ADVANCED_NECROMANCY, clone_expect = "Advanced Necromancy",
        cost = 1, max_level = 3,
        name = { En_Us = "Rat Mischief" },
        description = { En_Us = "<b>Rat King</b> can have <b>%k</b> more rats at a time." },
        per_level = { En_Us = "<b>%k</b> rat per level" },
        configs = { { config_id = LEVEL_CONFIG, scale_factor = 1 } },   -- = the node's level
        extra_buffs = buffs,
        program = {
            template = PROGRAM_STRUCT,
            source = { vars = vars, code = renew, shutdown = shutdown },
        },
    },
}
