-- Cleave (Warrior node; sword specialization)
-- Every real sword or greatsword hit has a chance to strike again: 15 % the closest other living enemy within 5 m, 10 %
-- the two closest; they take the same damage and a light stagger. With nobody near, nothing happens (doubling the main
-- hit instead was too strong; that code is parked in native/src/hits.cpp).
-- How: the effect is in native/src/hits.cpp and ingame/cleave.lua; the node program only shows the visual: it walks the
-- frame's hit events, finds the DLL's second hit by its mark (weapon category type Skill + attack category Other, set on
-- the copied hit record) and spawns a one-shot vanilla effect on the struck enemy. With Versatile Combatant owned it also
-- handles the weapon primers (below).
-- Chances: ingame/cleave.lua CHANCE, CHANCE_TWO and the text below.
-- Docs: docs/flameborn-skills/skills/cleave.md
local hitcat = require("lib.hit_category")
local REBOUND = 2166505620
local ids = require("lib.ids")   -- Versatile Combatant's node and primer GUIDs
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local VFX = "4fa24d06-1b1e-48f7-8edd-51aac26a30b4"   -- VFX_WeaponGem_GemOfRetaliation_OnHit
local SKILL_MASK = "0040"      -- WeaponCategoryTypeMask 0x4000: Skill (bit 14)
local LIFT = "000000000000803f00000000"   -- (0, 1, 0): from the feet to the body
-- Versatile Combatant (skills/versatile_combatant.lua): on a landed sword hit, with that node owned, this program
-- removes the axe / mace primers (the DLL's roll was made certain by ingame/cleave.lua) and gives the sword primer.
local SWORD_MASK = "0404"      -- WeaponCategoryTypeMask 0x0404: OneHandSword (bit 2), GreatSword (bit 10)
local ENEMY_MASK = "7ce6"      -- Faction_AllEnemies, raw bytes as in vanilla 4abf7534

-- forEachHitEvent with the slots we read (25 arguments; docs/mechanics/hits-and-reactions.md has the table).
local function hit_event()
    local slots = { [0] = "$parried", [1] = "$blocked", [5] = "$immune", [11] = "$acat", [12] = "$wcat", [14] = "$hroot",
        [16] = "$troot", [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end

return {
    slug = "cleave",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 0,
        name = { En_Us = "Cleave" },
        description = { En_Us = "Your <b>Sword</b> and <b>Greatsword</b> hits have a <b>15%%</b> chance to cleave the closest "
            .. "other enemy within <b>5 m</b> and a <b>10%%</b> chance to cleave the two closest: they take the same damage "
            .. "and stagger." },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "hroot", "ecs.EntityId" },
                    { "troot", "ecs.EntityId" },
                    { "wcat", "WeaponCategoryReference" }, hitcat.var("wcat"),
                    { "acat", "impact.AttackCategoryMask" },
                    { "hidx", "uint32" }, { "htick", "uint32" },
                    { "skill", "WeaponCategoryTypeMask", hex = SKILL_MASK },
                    { "other", "impact.AttackCategoryMask", u8 = 0x10 },   -- Other: the DLL's mark
                    { "all", "bool" },
                    { "etr", "WorldTransform" },
                    { "vfxtr", "WorldTransform" },
                    { "lift", "float3", hex = LIFT },
                    { "vfx", "ecs.TemplateReference", guid = VFX },
                    { "fac", "bool", u8 = 1 },     -- copyParentFaction (these four as Consecrated Ground, VERIFIED)
                    { "lvl", "bool", u8 = 1 },     -- copyParentLevel
                    { "desp", "bool", u8 = 0 },    -- addDespawnLink
                    { "brk", "bool", u8 = 0 },     -- breakImpactHierarchy
                    -- Versatile Combatant (node, the axe + mace primers a sword hit consumes, the sword primer it gives)
                    { "parried", "bool" }, { "blocked", "bool" }, { "immune", "bool" },
                    { "sword", "WeaponCategoryTypeMask", hex = SWORD_MASK },
                    { "enemy", "FactionMask", hex = ENEMY_MASK },
                    { "vc", "skilltree_nodes.NodeReference", guid = ids.node_guid("versatile_combatant") },
                    { "prim1", "BuffTypeReference", guid = ids.guid_for("versatile_combatant:primer_axe:buff") },
                    { "prim2", "BuffTypeReference", guid = ids.guid_for("versatile_combatant:primer_mace:buff") },
                    { "primown", "BuffTypeReference", guid = ids.guid_for("versatile_combatant:primer_sword:buff") },
                    { "plife", "Time", ns = 5000000000 },   -- 5 s (skills/versatile_combatant.lua PRIMER_NS)
                    { "gone", "bool" },
                },
                code = {
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    { "iconst0" }, { "gstore", "$hidx" },
                    "next:",
                    hitcat.clear[1], hitcat.clear[2],   -- a hit without a weapon is no weapon hit
                    hit_event(), { "brf", "idle" },
                    { "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "next" },
                    { "ecall", "hasWeaponCategoryType", "$skill", "$wcat" }, { "brt", "mark" },
                    -- Versatile Combatant: a landed sword hit on an enemy consumes the axe / mace primers (the DLL
                    -- already rolled it for sure: ingame/cleave.lua armed it) and gives the sword primer
                    { "ecall", "IsSkillUnlocked", "$vc", "$root" }, { "brf", "next" },
                    { "ecall", "hasWeaponCategoryType", "$sword", "$wcat" }, { "brf", "next" },
                    { "gload", "$parried" }, { "brt", "next" },
                    { "gload", "$blocked" }, { "brt", "next" },
                    { "gload", "$immune" }, { "brt", "next" },
                    { "ecall", "hasFaction", "$enemy", "$troot", "_" }, { "brf", "next" },
                    { "ecall", "removeBuff", "$gone", "$prim1", "$root" }, { "pop" },
                    { "ecall", "removeBuff", "$gone", "$prim2", "$root" }, { "pop" },
                    { "ecall", "applyBuff", "$primown", "$root", "_", "_", "$plife" }, { "pop" },
                    { "br", "next" },
                    -- the DLL's second hit: the visual
                    "mark:",
                    { "ecall", "hasAttackCategory", "$other", "$all", "$acat" }, { "brf", "next" },
                    { "ecall", "getTransform", "$etr", "_", "$troot" }, { "pop" },
                    { "ecall", "applyOffset", "$vfxtr", "$etr", "$lift", "_", "_" }, { "pop" },
                    { "ecall", "spawnEntity", "_", "$brk", "$desp", "$lvl", "$fac", "$vfx", "$vfxtr",
                        "_", "_", "_", "_", "_", "_" }, { "pop" },
                    { "br", "next" },
                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" },
                },
                shutdown = { { "halt" } },
            },
        },
    },
}
