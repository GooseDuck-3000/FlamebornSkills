-- Pocket Bombs (Ranger node, 3 levels; slug echoing_throwables): the vanilla Echoing Explosives effect for explosive
-- throwables. Every enemy hit by the blast of a powder ball (TNT T1/T3/T4) has a 17 % chance per level to trigger a secondary
-- explosion (the vanilla echo) for 20 % damage per level: 17 / 34 / 51 % for 20 / 40 / 60 %.
-- Built as data (docs/flameborn-skills/skills/echoing-throwables.md):
--   * node: a clone of Counterstrike (a 3-level passive whose texts show two values) with the level markers of lib/level_markers.lua: the blast cannot read
--     the node's level, so it checks which hidden marker is on the player. id_guid so the patched program can check the node with
--     IsSkillUnlocked.
--   * patch: a copy of the generic explosion program 80a2448f (the echo's own program, and the blast of the
--     powder balls). After a landed hit (word 223, where `brt -> @223` lands) the vanilla echo steps of the explosive
--     arrow's explosion bddf8631 (@245-@296): hasFaction(target, Faction_AllEnemies) -> IsSkillUnlocked(this node, root) -> the level's
--     marker -> randomBranchNode(its chance) -> spawnEntity(its echo: our copy of the ChainReaction template at the collision
--     position, copyParentFaction/Level 1, breakImpactHierarchy 0). Without the node the copy runs as vanilla.
--   * echo damage: three copies of the ChainReaction template, its AttackMod config (2236524794, vanilla 0.5) set per level.
--   * retarget_templates: the three powder ball blast templates run the copy (each refused unless it runs 80a2448f). The
--     echo does not run this copy, so an echo cannot echo again (as vanilla).
--   * Dexterity (vanilla bug V1, docs/data/vanilla-bugs.md): 80a2448f scales with its default attribute, Strength, when nothing in
--     the hierarchy sets DamageScaleAttribute, and the powder balls do not. The three blast copies default to Dexterity, for every
--     player, node or not. The echoes have their own copy for the same reason; the explosive arrow keeps the vanilla echo.
--   * one copy per tier, so each copy knows its tier's crater copies; Sapper's splice replaces word 54-55 (`iconst $SpawnTemplate_Pre`, the crater) in each
--     (lib/powder_blast.lua, skills/sapper.lua). The echo part is unchanged.
-- VERIFIED with the T1 powder ball (one level, 50 % for 50 %: blast 37, echo 20). The incendiary ball and the critter crawler are left out by
-- design.
local COUNTERSTRIKE = 3242233909
local CHANCE_CONFIG = 3726022082   -- Counterstrike's chance; only for the tooltip's first %k (the blast patch rolls CHANCE x level)
local LEVELS = 3
local CHANCE = 0.17       -- per level (vanilla arrow: 0.4)
local DAMAGE = 0.2        -- AttackMod per level (vanilla 0.5)
local ATTACK_MOD = 2236524794   -- 80a2448f's AttackMod config, set by the echo template
local EXPLOSION_PROGRAM = "80a2448f-945c-45f6-8fce-9b09ed61620c"
local ECHO_TEMPLATE = "a1954727-5a20-470b-894f-77fee5bf32f2"   -- Explosion_Player_Arrow_Explosive_SKILL_Secondary_ChainReaction
local ENEMY_MASK = "7ce6"                                      -- Faction_AllEnemies, raw bytes as in vanilla bddf8631
local HANDLE = 4294901760
-- DamageScaleAttribute's default in the program's data: Strength (memory order), ours Dexterity
local SCALE_DEX = { offset = 784, expect = "9c31456e2db8b34584d8119e61f4c46b", guid = "bd5f7882-499c-48c7-8494-603c38940d21" }
local powder = require("lib.powder_blast")                     -- the tiers, and Sapper's crater swap
local markers = require("lib.level_markers")

local function float_bits(x) return (string.unpack("<I4", string.pack("<f", x))) end

-- The highest level marker on the player rolls its chance and spawns its echo.
-- $#8 = ForEachCollisionInStream::otherRootEntity, $#29 = GetRoot::entityId, $#39 = ...::position
local function echo_code()
    local c = {
        { "ecall", "hasFaction", "$enemy", "$#8", "_" }, { "brf", "skip" },
        { "ecall", "IsSkillUnlocked", "$node", "$#29" }, { "brf", "skip" },
    }
    for l = LEVELS, 1, -1 do
        c[#c + 1] = { "ecall", "hasBuff", "$pb_m" .. l, "$#29" }; c[#c + 1] = { "brf", "pb_" .. l }
        c[#c + 1] = { "ecall", "randomBranchNode", "$chance" .. l }; c[#c + 1] = { "brf", "skip" }
        c[#c + 1] = { "ecall", "spawnEntity", "_", "$brk", "$desp", "$lvl", "$fac", "$echo" .. l, "_", "$#39",
            "_", "_", "_", "_", "_" }
        c[#c + 1] = { "pop" }
        c[#c + 1] = { "br", "skip" }
        c[#c + 1] = "pb_" .. l .. ":"
    end
    c[#c + 1] = "skip:"
    return c
end

local function blast_patch(t)
    local vars = {
        { "enemy", "FactionMask", hex = ENEMY_MASK },
        { "node", "skilltree_nodes.NodeReference", guid = "node" },
        { "fac", "bool", u8 = 1 },     -- copyParentFaction
        { "lvl", "bool", u8 = 1 },     -- copyParentLevel
        { "desp", "bool", u8 = 0 },    -- addDespawnLink
        { "brk", "bool", u8 = 0 },     -- breakImpactHierarchy (0: the echo stays in the player's hierarchy)
    }
    for l = 1, LEVELS do
        vars[#vars + 1] = { "pb_m" .. l, "BuffTypeReference", guid = markers.guid("echoing_throwables", l) }
        vars[#vars + 1] = { "chance" .. l, "float32", u32 = float_bits(CHANCE * l) }
        vars[#vars + 1] = { "echo" .. l, "ecs.TemplateReference", guid = "template:echo" .. l }
    end
    for _, v in ipairs(powder.sapper_vars(t)) do vars[#vars + 1] = v end
    return {
        name = "blast_" .. t.tier,
        source = EXPLOSION_PROGRAM, expect_id = 2048003816, expect_words = 291,
        checks = {
            { word = 54, value = 11 }, { word = 55, value = HANDLE + 37 },   -- iconst $SpawnTemplate_Pre (the crater; Sapper)
            { word = 65, value = 19 },             -- ecall spawnEntity (SpawnEntity_Pre)
            { word = 216, value = 19 },            -- ecall
            { word = 218, value = 2957839994 },    -- applyDamage
            { word = 219, value = 9 },             -- brt (the hit landed) ...
            { word = 220, value = 223 },           -- ... -> @223
            { word = 223, value = 22 },            -- gload (the debuff branch starts here)
            { word = 224, value = 4294901770 },    -- $#10 BoolValueNode_DebuffCanBeBlocked
        },
        set_data = { SCALE_DEX },
        vars = vars,
        -- Sapper: the crater for the player's Sapper level (the vanilla one without a level marker)
        splices = { { at = 54, remove = 2, code = powder.sapper_splice() } },
        insert = { at = 223, code = echo_code() },
        retarget_templates = { { guid = t.blast, name = t.blast_name } },
    }
end

local function echoes()
    local list = {}
    for l = 1, LEVELS do
        list[l] = { name = "echo" .. l, source = ECHO_TEMPLATE,
            expect_name = "Explosion_Player_Arrow_Explosive_SKILL_Secondary_ChainReaction", program_patch = "echo_dex",
            set = { { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[#" .. ATTACK_MOD .. "].value.value",
                value = DAMAGE * l } } }
    end
    return list
end

return {
    slug = "echoing_throwables",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = COUNTERSTRIKE, clone_expect = "Counterstrike",   -- its texts show two values: 3726022082, then 168593383
        id_guid = true,
        cost = 2, max_level = 3,
        name = { En_Us = "Pocket Bombs" },
        description = { En_Us = "Every enemy hit by the blast of an <b>explosive powder ball</b> has a <b>%k</b> chance to trigger a "
            .. "secondary explosion in a small radius for <b>%k</b> damage." },
        per_level = { En_Us = "<b>+%k</b> chance and <b>+%k</b> damage" },
        configs = { { config_id = CHANCE_CONFIG, scale_factor = CHANCE }, markers.config(DAMAGE) },
        program = markers.program(DAMAGE),
        extra_buffs = markers.buffs("Pocket Bombs"),
        patches = { blast_patch(powder.TIERS[1]), blast_patch(powder.TIERS[2]), blast_patch(powder.TIERS[3]),
            { name = "echo_dex", source = EXPLOSION_PROGRAM, expect_id = 2048003816, expect_words = 291, set_data = { SCALE_DEX } } },
        templates = echoes(),
    },
}
