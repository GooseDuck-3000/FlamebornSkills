-- Focus Gain node program: every hit of the node's owner that matches the node's filter
-- adds focus (the attribute SpecialAbility) directly (not through item values: the game no longer honours them, and
-- they are shared item data, wrong in multiplayer). Per player, no shared data, no
-- DLL. Case file: docs/flameborn-skills/skills/focus-gain.md.
--
-- Per frame: amount = per_level x node level (the level arrives through the node config 168593383 with scale_factor
-- 1.0, as Rapid Recovery); then over this frame's hits (forEachHitEvent, Momentum / Maim): the owner's own hit, not
-- parried / blocked / immune, then the node's filter, then changeAttributeValue(SpecialAbility, Add, amount).
--
-- spec = {
--   per_level = 1,
--   levels = 1,   -- a node without levels: always per_level, the node's level is not read (default: up to 3 levels)
--   groups = { { mask = "<WeaponCategoryTypeMask hex, little-endian>", skill = "<Specialization node GUID>" | nil } },
--            -- weapon nodes: the hit's weapon category type must be in a group's mask; that group's Specialization
--            -- must be owned (the vanilla rule: no focus before the Weapon Skill); the target must be an enemy
--   tools = { felling = "<GUID>", pickaxe = "<GUID>" },  -- tool node instead: a Tool-category hit on an
--            -- entity needs Felling Axe Specialization; a terrain hit (no target entity, no weapon category type)
--            -- needs Pickaxe Specialization (the hit does not tell the tools apart; see program())
-- }
local hitcat = require("lib.hit_category")

local M = {}

local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"    -- struct template only (Rebound's / Silent Stride's)
local SPECIAL_ABILITY = "b9525929-3b61-4deb-9ac7-78f6f264918c"   -- focus, int32 (attributes.md, hash 74391476)
local ENEMY_MASK = "7ce6"                                        -- Faction_AllEnemies 0xE67C (bytes 7c e6)
local TOOL_MASK = "08"                                           -- AttackCategory Tool
local FLOAT_1_5, FLOAT_2_5 = 0x3FC00000, 0x40200000              -- level >= 2 / level 3 above these

-- Specialization node GUIDs. A node reference is resolved by FNV-1a of the GUID = the node id (skill-gating.md); the
-- tree stores only ids. Real GUIDs where vanilla data holds them; the others are GUIDs SOLVED to hash to the node id
-- (checked by hashing back; the tree has no GUIDs to copy).
M.ONE_HANDED = "844b279b-5c4b-4c33-ab52-919766a085f5"    -- One-Handed Specialization 2903868533 (vanilla data)
M.TWO_HANDED = "be8a3890-a03b-4bc9-b813-7833e7c74276"    -- Two-Handed Specialization 4264247508 (vanilla data)
M.DAGGER     = "bac875cd-ad51-492e-a03b-d416109f7fe0"    -- Dagger Specialization 3055155591 (vanilla data)
M.BOW        = "6f6e5342-6564-4000-8000-0200c948bcd3"    -- Bow Specialization 1573526808 (solved)
M.FELLING    = "6f6e5342-6564-4000-8000-00000b809200"    -- Felling Axe Specialization 2791798199 (solved)
M.PICKAXE    = "6f6e5342-6564-4000-8000-01004e30f483"    -- Pickaxe Specialization 4195583476 (solved)

-- keen::WeaponCategoryType bits (enum export): 0 OneHandAxe, 1 OneHandClub, 2 OneHandSword, 3 OneHandWeapon,
-- 4 RangedBow, 5 RangedStaff, 6 RangedWand, 7 TwoHandAxe, 8 TwoHandClub, 9 TwoHandHammer, 10 GreatSword,
-- 11 UnarmedFists, 12 Throwable, 13 Dagger, 14 Skill, 15 Gem. Masks as 2 little-endian bytes.
M.MASK_ONE_HANDED = "0f00"   -- bits 0-3
M.MASK_TWO_HANDED = "8007"   -- bits 7-10
M.MASK_DAGGER     = "0020"   -- bit 13
M.MASK_BOW        = "1000"   -- bit 4
M.MASK_STAFF      = "2000"   -- bit 5 (no Specialization node: no gate)

-- forEachHitEvent with the slots read here (25 arguments; docs/flameborn-skills/skills/momentum.md has the table).
-- with_dmg (Tools only): also read slot 13 damageTypeMask into $dmg; the weapon programs stay as verified.
local function hit_event(with_dmg)
    local slots = { [0] = "$parried", [1] = "$blocked", [5] = "$immune", [11] = "$acat", [12] = "$wcat",
        [14] = "$hroot", [16] = "$troot", [23] = "$hidx", [24] = "$htick" }
    if with_dmg then slots[13] = "$dmg" end
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end

function M.program(spec)
    local per = math.floor(tonumber(spec.per_level) or 1)
    local vars = {
        { "root", "ecs.EntityId" }, { "hroot", "ecs.EntityId" }, { "troot", "ecs.EntityId" },
        { "parried", "bool" }, { "blocked", "bool" }, { "immune", "bool" },
        { "acat", "impact.AttackCategoryMask" }, { "wcat", "WeaponCategoryReference" }, hitcat.var("wcat"),
        { "hidx", "uint32" }, { "htick", "uint32" },
        { "lvl", "float32", config = 168593383 },                 -- the node level (1.0 / 2.0 / 3.0)
        { "amt", "sint32" }, { "scr", "sint32" },
        { "attr", "AttributeReference", guid = SPECIAL_ABILITY },
        { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },    -- Add
        { "enemy", "FactionMask", hex = ENEMY_MASK },
    }
    local code = {
        "frame:",
        { "ecall", "getRoot", "$root" }, { "pop" },
        { "iconst", per }, { "gstore", "$amt" },
    }
    local function add(...) for _, ins in ipairs({ ... }) do code[#code + 1] = ins end end
    if spec.levels ~= 1 then
        add({ "gload", "$lvl" }, { "iconst", FLOAT_1_5 }, { "ilt" }, { "brt", "start" },
            { "iconst", 2 * per }, { "gstore", "$amt" },
            { "gload", "$lvl" }, { "iconst", FLOAT_2_5 }, { "ilt" }, { "brt", "start" },
            { "iconst", 3 * per }, { "gstore", "$amt" },
            "start:")
    end
    add({ "iconst0" }, { "gstore", "$hidx" },
        "next:",
        hitcat.clear[1], hitcat.clear[2],   -- a hit without a weapon is no weapon hit
        hit_event(spec.tools ~= nil or spec.debug), { "brf", "idle" })
    if spec.tools or spec.debug then
        vars[#vars + 1] = { "toolmask", "impact.AttackCategoryMask", hex = TOOL_MASK }
        vars[#vars + 1] = { "all", "bool" }
        vars[#vars + 1] = { "dmg", "DamageTypeMask" }
        vars[#vars + 1] = { "anymask", "WeaponCategoryTypeMask", hex = "ffff" }   -- any weapon category type
        vars[#vars + 1] = { "none", "ecs.EntityId" }                              -- 0 = no entity
    end
    -- spec.debug (DEBUG ONLY; Tools diagnosis): one visible 1 s buff per check a hit passes, from M.debug_buffs (the
    -- skill file adds them as extra_buffs). Checks: A any hit, B own hit, C Wood damage,
    -- D Stone damage, E attack category Tool, F has a weapon category type, G any damage type, H no target entity
    -- (terrain), I bonus given. Seen: pickaxe on terrain (soil or stone voxels) = A B H; felling axe or pickaxe on a
    -- tree = A B C E G I (Wood is the target's material, not the tool's).
    local function mark(letter) return { "ecall", "applyBuff", "$dbg" .. letter, "$root", "_", "_", "$dbglife" }, { "pop" } end
    if spec.debug then
        for _, l in ipairs(M.DEBUG_LETTERS) do
            vars[#vars + 1] = { "dbg" .. l, "BuffTypeReference", guid = "buff:dbg" .. l }
        end
        vars[#vars + 1] = { "dbglife", "Time", ns = 1000000000 }
        vars[#vars + 1] = { "wood", "DamageTypeMask", hex = "0002" }     -- bit 9
        vars[#vars + 1] = { "stone", "DamageTypeMask", hex = "0004" }    -- bit 10
        vars[#vars + 1] = { "anydmg", "DamageTypeMask", hex = "ff1f" }   -- bits 0-12
        local function check(letter, ...)
            local skip = "dbg_" .. letter
            add(...) add({ "brf", skip }) add(mark(letter)) add(skip .. ":")
        end
        add(mark("A"))
        add({ "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "next" })
        add(mark("B"))
        check("C", { "ecall", "hasDamageType", "$wood", "$all", "$dmg" })
        check("D", { "ecall", "hasDamageType", "$stone", "$all", "$dmg" })
        check("E", { "ecall", "hasAttackCategory", "$toolmask", "$all", "$acat" })
        check("F", { "ecall", "hasWeaponCategoryType", "$anymask", "$wcat" })
        check("G", { "ecall", "hasDamageType", "$anydmg", "$all", "$dmg" })
        check("H", { "ecall", "isSameEntity", "$troot", "$none" })
    else
        add({ "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "next" })
    end
    add({ "gload", "$parried" }, { "brt", "next" },
        { "gload", "$blocked" }, { "brt", "next" },
        { "gload", "$immune" }, { "brt", "next" })
    if spec.tools then
        -- the hit cannot tell a felling axe from a pickaxe (neither tool has a weapon category; the damage type
        -- is the target's material). So by what was hit: a Tool hit on an entity (a tree) = felling -> Felling Axe
        -- Specialization; a hit on no entity without any weapon category type (terrain, by a tool: swords, bows, fists
        -- have a type) = mining -> Pickaxe Specialization. A pickaxe on a tree therefore counts as felling.
        vars[#vars + 1] = { "tfell", "skilltree_nodes.NodeReference", guid = spec.tools.felling }
        vars[#vars + 1] = { "tpick", "skilltree_nodes.NodeReference", guid = spec.tools.pickaxe }
        add({ "ecall", "hasAttackCategory", "$toolmask", "$all", "$acat" }, { "brf", "terrain" },
            { "ecall", "IsSkillUnlocked", "$tfell", "$root" }, { "brt", "give" },
            { "br", "next" },
            "terrain:",
            { "ecall", "isSameEntity", "$troot", "$none" }, { "brf", "next" },
            { "ecall", "hasWeaponCategoryType", "$anymask", "$wcat" }, { "brt", "next" },
            { "ecall", "IsSkillUnlocked", "$tpick", "$root" }, { "brt", "give" },
            { "br", "next" })
    else
        for i, g in ipairs(spec.groups or {}) do
            vars[#vars + 1] = { "mask" .. i, "WeaponCategoryTypeMask", hex = g.mask }
            add({ "ecall", "hasWeaponCategoryType", "$mask" .. i, "$wcat" }, { "brf", "g" .. (i + 1) })
            if g.skill then
                vars[#vars + 1] = { "skill" .. i, "skilltree_nodes.NodeReference", guid = g.skill }
                add({ "ecall", "IsSkillUnlocked", "$skill" .. i, "$root" }, { "brf", "next" })
            end
            add({ "br", "target" }, "g" .. (i + 1) .. ":")
        end
        add({ "br", "next" },
            "target:",
            { "ecall", "hasFaction", "$enemy", "$troot", "_" }, { "brf", "next" })
    end
    add("give:",
        { "ecall", "changeAttributeValue", "$attr", "$addop", "$scr", "$root", "_", "$amt" }, { "pop" })
    if spec.debug then add(mark("I")) end
    add({ "br", "next" },
        "idle:",
        { "rvm" },
        { "br", "frame" },
        { "halt" })
    return { template = PROGRAM_STRUCT, source = { vars = vars, code = code, shutdown = { { "halt" } } } }
end

-- The diagnostic buffs for spec.debug (DEBUG ONLY): visible indicator buffs, Nemesis's program with values 0 (as
-- Second Wind's and Momentum's), "<prefix> check A: ..." .. "G: ...", 1 s each. Add them as the node's extra_buffs.
local PLAIN_BUFF, NEMESIS_NODE, FLOAT_CONFIG_BUFF = 3819962759, 2346031477, 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
M.DEBUG_LETTERS = { "A", "B", "C", "D", "E", "F", "G", "H", "I" }
function M.debug_buffs(prefix)
    local texts = { A = "any hit", B = "own hit", C = "Wood damage", D = "Stone damage", E = "Tool category",
        F = "has weapon category type", G = "any damage type", H = "no target entity", I = "bonus given" }
    local out = {}
    for _, l in ipairs(M.DEBUG_LETTERS) do
        out[#out + 1] = {
            name = "dbg" .. l, name_text = prefix .. " check " .. l .. ": " .. texts[l],
            description = "Focus Gain diagnosis (debug).", base_id = PLAIN_BUFF, slot = "Buff",
            lifetime_ns = 1000000000, apply_type = "ResetTime", hidden = false, hide_duration = true, saved = false,
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        }
    end
    return out
end

return M
