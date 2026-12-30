-- Barbarian Shout (Neutral node, big node with its own icon): the shared Skill key (default G), pressed while
-- standing with a two-handed weapon (GreatSword, GreatAxe, Hammer), unleashes the Warrior's Shockwave: every enemy
-- within 4 m loses Stamina (15 + 0.5 x Strength x player level), is stunned when its Stamina hits 0, otherwise is pushed
-- back (Big) with a light hit reaction. The vanilla shockwave's effect with our own stamina formula.
--
-- Structure:
--   * key: ingame/hotkey.lua (sitting -> Smithing, standing + two-handed weapon -> this); ingame/shout.lua checks the node,
--     the weapon and the cooldown, then asks the DLL for this skill's cooldown buff (skills.apply_buff, the game's ApplyBuffEvent);
--   * buff "Cooldown: Shout": a copy of Blood Magic's cooldown buff; its lifetime is the cooldown;
--   * node program (runs on the player, like the vanilla Shockwave skill's program 48531bb8): every frame; when the
--     cooldown buff is on the player and it has not fired for this buff yet, it spawns a copy of the vanilla shockwave
--     template centred on the player. It re-arms when the buff is gone. No buff, no shout;
--   * the copy (visual, sound, 4 m collider) runs the shared blast (lib/shockwave.lua): every living enemy it touches gets the hidden
--     "Shouted" debuff, whose program takes the stamina and deals the hit with the player as the attacker. VERIFIED.
-- Docs: docs/flameborn-skills/skills/barbarian-shout.md
--
-- Stamina loss: STAMINA_BASE + STAMINA_FACTOR x Strength x level, rounded down, because enemy stamina grows faster than linearly with
-- level (docs/data/enemy-stats.md); the vanilla 20 + Strength fades. The base keeps it useful at low level and Strength.
-- The hit's other values are the vanilla shockwave's (lib/shockwave.lua). Balancing: docs/flameborn-skills/balance.md.
local ids = require("lib.ids")
local shockwave = require("lib.shockwave")

local VENOMOUS_BLADES = 1985702775
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local BLOOD_MAGIC_COOLDOWN_BUFF = 3284170290
local LEVEL = "bbf879a8-9af2-4516-830d-e201d7370f02"
local STAMINA_BASE = 15
local STAMINA_FACTOR = 0x3F000000     -- float 0.5
local SHOUTED_NS = 2000000000           -- "Shouted", 2 s
local COOLDOWN_NS = 20 * 1000000000   -- 20 s; the tooltip says it too

return {
    slug = "barbarian_shout",
    node = {
        class = "Neutral",
        -- ActiveSkill: the big node with its own icon (passives draw none; docs/mechanics/icons.md), as Smithing.
        type = "ActiveSkill",
        clone_of = VENOMOUS_BLADES, clone_expect = "Venomous Blades",
        -- docs/flameborn-skills/icons/tile676.md: barb_shout_active = the vanilla emulation (pass 4), barb_shout_inactive = the grey
        icon_files = {
            active = { file = "assets/icons/barb_shout_active.png", width = 110, height = 110 },
            inactive = { file = "assets/icons/barb_shout_inactive.png", width = 110, height = 110 },
        },
        cost = 3, max_level = 0,
        name = { En_Us = "Barbarian Shout" },
        description = { En_Us = "With a <b>Two-Handed</b> weapon, press the <b>Skill key</b> (default G) to unleash a "
            .. "<b>Shockwave</b>: it pushes back nearby enemies and fills their <i>Stun Bar</i>, scaling with your "
            .. "Strength and level.\n\n<b>Cooldown:</b> 20 seconds" },
        buff = {
            base_id = BLOOD_MAGIC_COOLDOWN_BUFF,
            slot = "Debuff",
            name = "Cooldown: Shout",
            description = "Your voice needs a moment before the next Shout.",
            lifetime_ns = COOLDOWN_NS,
            hide_duration = false,
            saved = true,
            despawn_on_death = false,
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        },
        patches = { shockwave.blast("blast", ids.guid_for("barbarian_shout:shouted:buff"), SHOUTED_NS) },
        programs = {
            shockwave.hit_program("shouted", {
                vars = {
                    { "level", "float32" },                                  -- the player's level
                    { "lvlattr", "AttributeReference", guid = LEVEL },
                    { "factor", "float32", u32 = STAMINA_FACTOR },
                    { "base", "sint32", u32 = STAMINA_BASE },
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },  -- Mul
                    { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },  -- Add
                },
                code = {
                    { "ecall", "fetchAttribute", "$level", "$lvlattr", "$root" }, { "pop" },
                    -- whole number first: only the factor rounds (a sint32 result truncates)
                    { "ecall", "mul", "$sum", "$mulop", "$str", "$level" }, { "pop" },
                    { "ecall", "mul", "$sum", "$mulop", "$sum", "$factor" }, { "pop" },
                    { "ecall", "add", "$sum", "$addop", "$base", "$sum" }, { "pop" },
                },
            }),
        },
        extra_buffs = { shockwave.debuff("shouted", "Shouted", "Hit by a Barbarian Shout.", "shouted", SHOUTED_NS) },
        templates = {
            { name = "shockwave", source = shockwave.TEMPLATE, expect_name = shockwave.TEMPLATE_NAME, program_patch = "blast" },
        },
        program = {
            template = shockwave.PROGRAM_STRUCT,
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "buff", "BuffTypeReference", guid = "buff" },
                    { "fired", "bool" },
                    { "tr", "WorldTransform" },
                    { "off", "WorldTransform" },
                    { "vec", "float3", hex = "000000009a99993f00000000" },   -- (0, 1.2, 0): centred on the player (vanilla: 1 m ahead)
                    { "tpl", "ecs.TemplateReference", guid = "template:shockwave" },   -- our copy
                    { "fac", "bool", u8 = 1 },    -- copyParentFaction
                    { "lvl", "bool", u8 = 1 },    -- copyParentLevel
                    { "desp", "bool", u8 = 0 },   -- addDespawnLink
                    { "brk", "bool", u8 = 0 },    -- breakImpactHierarchy: the player stays the root
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    { "ecall", "hasBuff", "$buff", "$root" }, { "brf", "clear" },
                    { "gload", "$fired" }, { "brt", "wait" },
                    { "iconst1" }, { "gstore", "$fired" },
                    { "ecall", "getTransform", "$tr", "_", "$root" }, { "pop" },
                    { "ecall", "applyOffset", "$off", "$tr", "$vec", "_", "_" }, { "pop" },
                    { "ecall", "spawnEntity", "_", "$brk", "$desp", "$lvl", "$fac", "$tpl", "$off",
                        "_", "_", "_", "_", "_", "_" }, { "pop" },
                    { "br", "wait" },
                    "clear:",
                    { "iconst0" }, { "gstore", "$fired" },
                    "wait:",   -- every frame: the shockwave follows the cooldown within a frame
                    { "rvm" },
                    { "br", "loop" },
                    { "halt" },
                },
                shutdown = {
                    { "halt" },
                },
            },
        },
    },
}
