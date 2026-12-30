-- PREGAME helper: the burst Splinter Shot (skills/arrow_burst_simple.lua) and Arrow Burst (skills/arrow_burst.lua) share.
-- Docs: docs/flameborn-skills/skills/arrow-burst.md
--
-- 1. M.code / M.vars: the trigger code inserted into the arrow programs. After a landed hit, the node owned
--    (IsSkillUnlocked(node, root)) ->
--    * a weak spot: SkillShot susceptibility of the struck part (1.5 helmets, 2 bare heads, 3 the fog dragon's head;
--      docs/mechanics/ammunition.md, weak spots) -> the burst of that tier (>= 2.5 -> x3, >= 1.75 -> x2, >= 1.25 -> x1.5), or
--    * a backstab: the game's rule (docs/mechanics/hits-and-reactions.md#backstab-on-a-hit-2026-12-04-for-a-splinter-shot-backstab-trigger),
--      on the ground plane: the forward f of the struck entity's OWNER (its root; the game measures from the owner of a
--      struck part, not the part's own forward) and the direction d from the attacker to it, both flattened and
--      normalized; |f - d| <= 2 sin 40 deg (1.2856) <=> angle <= 80 deg -> the backstab burst. `attacker` must be the entity
--      the program passes to applyDamage as attacker (the shooter's root, or GetParent in the poison program), so the burst
--      follows the game's backstab flag (VERIFIED 3 of 3 / 0 of 7). canBeBackstabbed is not readable here.
-- 2. M.patches / M.templates: the burst grid (docs/flameborn-skills/skills/arrow-burst.md, "levers").
--    One row per element ("plain" and the element rows of lib/elemental_effects.lua, which apply their debuff when the
--    shooter owns the element's node),
--    one column per tier. Each cell is a template copy of the vanilla echo a1954727 (4 m sphere, no visual) running its own
--    patched copy of 80a2448f, which
--      * hits the enemy's ROOT (word 211: $#26 otherEntity -> $#8 otherRootEntity), so the burst never skill shots,
--      * hits as Ranged + AoE (word 186 -> $cat 0x22), so it never backstabs,
--      * deals AttackMod (0.5, the echo template's) x the primary hit's multiplier (word 203 -> $am), computed once after
--        getRoot (insert at word 19) with the bonus read from the burst's root (= the shooter: the burst keeps the arrow's
--        hierarchy): skill-shot tiers x (tier + DamageModSkillShot - 1), because the game ADDS the skill-shot bonus to the
--        weak spot's multiplier (fits the log: Skill Shot 3/3 = +60 % gave x2.6 on a bare head,
--        and 0.5 x tier x bonus made splinters 0.62 of the arrow); the backstab tier x DamageModBackstab. A splinter is
--        half of what the primary hit's multiplier made of it, without double dipping.
--    The tier factor sits in the program, not the template: the echo's AttackMod is an impact config our template copy
--    cannot set.
--    Then Point Blank / Artillery's distance factor on $am (lib/arrow_range_code.lua M.burst_code: the burst's own
--    position vs the shooter's), so the splinters carry the arrow's bonus or malus.
-- Natives: float3 Sub / Mul via add / mul, fromTransform, normalize (3 arguments!), getLength, fetchAttribute
-- (docs/mechanics/impact-programs.md).
local M = {}

local SKILLSHOT_SUSC = "612d5342-7474-2d72-666e-76192500537b"   -- DamageSusceptibility_SkillShot (constructed GUID)
local MOD_SKILLSHOT = "612d5342-7474-2d72-666e-76dcb200b769"    -- DamageModSkillShot (constructed; docs/data/attributes.md)
local MOD_BACKSTAB = "612d5342-7474-2d72-666e-7626e1013bd3"     -- DamageModBackstab (constructed; docs/data/attributes.md)
local WEAK_MIN = 0x3FA00000      -- 1.25
local WEAK_2 = 0x3FE00000        -- 1.75
local WEAK_3 = 0x40200000        -- 2.5
local BACK_MAX = 0x3FA48DBB      -- 1.285575 = 2 sin 40 deg

local ECHO_PROGRAM = "80a2448f-945c-45f6-8fce-9b09ed61620c"
local ECHO_TEMPLATE = "a1954727-5a20-470b-894f-77fee5bf32f2"
M.RADIUS = 4.0                   -- TEST VALUE (vanilla echo 2)

-- The columns: name, tier factor (float bits), the shooter's attribute that scales it; `additive`: the multiplier is
-- tier + bonus - 1 (skill shots, as the game), otherwise tier x bonus.
M.TIERS = {
    { name = "ss15", factor = 0x3FC00000, bonus = MOD_SKILLSHOT, additive = true },   -- 1.5: helmets, fog dragon spores
    { name = "ss2",  factor = 0x40000000, bonus = MOD_SKILLSHOT, additive = true },   -- 2: bare heads
    { name = "ss3",  factor = 0x40400000, bonus = MOD_SKILLSHOT, additive = true },   -- 3: fog dragon head
    { name = "bs",   factor = 0x3F800000, bonus = MOD_BACKSTAB },                     -- backstab
}
-- The rows: "plain" (no debuff), then one per element of lib/elemental_effects.lua (the element table lives there, not here:
-- spells and melee use it too). An element row's programs apply its debuff (entry_code).
local elemental = require("lib.elemental_effects")
M.ROWS = { { name = "plain" } }
-- an element with `no_burst` gets no row (none at present)
for _, e in ipairs(elemental.LIST) do if not e.no_burst then M.ROWS[#M.ROWS + 1] = e end end

-- Name of a grid cell (patch and template): "burst_<row>_<tier>".
function M.cell(row, tier) return "burst_" .. row .. "_" .. tier end

-- `other` = the struck entity (weak spot test), `owner` = its root, the enemy (backstab angle), `pos` = the collision
-- position, `root` = the shooter's root (node check), `attacker` = applyDamage's attacker argument. Labels unique per insert.
function M.code(other, owner, pos, root, attacker)
    local function spawn(var)
        return { "ecall", "spawnEntity", "_", "$brk", "$desp", "$lvl", "$fac", var, "_", pos, "_", "_", "_", "_", "_" }
    end
    return {
        { "ecall", "IsSkillUnlocked", "$node", root }, { "brf", "skip" },
        -- weak spot tiers (positive floats compare like their bit patterns)
        { "iconst0" }, { "gstore", "$ss" },
        { "ecall", "fetchAttribute", "$ss", "$ssattr", other }, { "pop" },
        { "gload", "$weak3" }, { "gload", "$ss" }, { "ileq" }, { "brt", "w3" },
        { "gload", "$weak2" }, { "gload", "$ss" }, { "ileq" }, { "brt", "w2" },
        { "gload", "$weakmin" }, { "gload", "$ss" }, { "ileq" }, { "brt", "w15" },
        -- backstab
        { "ecall", "getTransform", "$ttr", "$tpos", owner }, { "pop" },
        { "ecall", "getTransform", "_", "$apos", attacker }, { "pop" },
        { "ecall", "fromTransform", "_", "_", "$fwd", "_", "$ttr", "_" }, { "pop" },
        { "ecall", "add", "$d", "$subop", "$tpos", "$apos" }, { "pop" },      -- d = target - attacker
        { "ecall", "mul", "$dflat", "$mulop", "$d", "$flat" }, { "pop" },
        { "ecall", "normalize", "$dn", "$dflat", "_" }, { "pop" },
        { "ecall", "mul", "$fflat", "$mulop", "$fwd", "$flat" }, { "pop" },
        { "ecall", "normalize", "$fn", "$fflat", "_" }, { "pop" },
        { "ecall", "add", "$diff", "$subop", "$fn", "$dn" }, { "pop" },
        { "ecall", "getLength", "$len", "$diff" }, { "pop" },
        { "gload", "$len" }, { "gload", "$backmax" }, { "ileq" }, { "brf", "skip" },
        { "br", "wbs" },
        "w15:", spawn("$b_ss15"), { "pop" }, { "br", "mark" },
        "w2:", spawn("$b_ss2"), { "pop" }, { "br", "mark" },
        "w3:", spawn("$b_ss3"), { "pop" }, { "br", "mark" },
        "wbs:", spawn("$b_bs"), { "pop" },
        -- mark the struck enemy, so the burst deals it no damage (it still gets the burst's debuffs).
        -- Applied right after the spawn: the burst collects its targets only after its WaitTime.
        "mark:", { "ecall", "applyBuff", "$mark", owner, "_", "_", "$mlife" }, { "pop" },
        "skip:",
    }
end

-- The primary-target marker (the main target takes no splinter damage but still gets the burst's debuffs): a hidden 0.5 s buff the arrow puts on the
-- struck enemy; the burst skips the damage on an enemy that has it and goes straight to its debuffs. Owned by Splinter
-- Shot (`extra_buffs`, "buff:primary"); the usual hidden marker: the Blood Magic cooldown buff as base, Nemesis's program
-- at value 0. Another burst within 0.5 s also spares that enemy (accepted).
local BLOOD_MAGIC_COOLDOWN_BUFF = 3284170290
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
M.MARK_NS = 500000000
-- The marker's GUID (build/buffs.lua guid_for("<slug>:<name>")). Not "buff:primary": that shortcut is not resolved in
-- node patches (every Splinter Shot patch would fail with "bad GUID buff:primary").
M.MARK_GUID = require("lib.ids").guid_for("arrow_burst_simple:primary:buff")
function M.marker_buff()
    return {
        name = "primary", name_text = "Splinter target", description = "Struck by the arrow; the splinters spare it.",
        base_id = BLOOD_MAGIC_COOLDOWN_BUFF, slot = "Debuff",
        lifetime_ns = M.MARK_NS, hidden = true, saved = false,
        impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
        configs = {
            { from_node = NEMESIS_NODE, config_id = 921759303, attribute = "75f222d4-8cb9-4e4b-bb99-73f692d78f07" },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
            { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = "57069383-e483-461b-bd7f-8f44c18e6391" },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
        },
    }
end

-- The variables M.code uses. `burst(tier_name)` returns the template GUID of that tier for the arrow's row (in the skill
-- that owns the templates: "template:<cell>"); `mark` = the marker buff's GUID (M.MARK_GUID);
-- `extra` = more variables appended.
function M.vars(burst, mark, extra)
    local v = {
        { "mark", "BuffTypeReference", guid = mark },
        { "mlife", "Time", ns = M.MARK_NS },
        { "ssattr", "AttributeReference", guid = SKILLSHOT_SUSC },
        { "ss", "float32" },
        { "weakmin", "float32", u32 = WEAK_MIN },
        { "weak2", "float32", u32 = WEAK_2 },
        { "weak3", "float32", u32 = WEAK_3 },
        { "backmax", "float32", u32 = BACK_MAX },
        { "node", "skilltree_nodes.NodeReference", guid = "node" },
        { "fac", "bool", u8 = 1 },     -- copyParentFaction
        { "lvl", "bool", u8 = 1 },     -- copyParentLevel
        { "desp", "bool", u8 = 0 },    -- addDespawnLink
        { "brk", "bool", u8 = 0 },     -- breakImpactHierarchy (0: the burst inherits the arrow's damage and root)
        { "ttr", "WorldTransform" },
        { "tpos", "float3" }, { "apos", "float3" }, { "fwd", "float3" },
        { "d", "float3" }, { "dflat", "float3" }, { "dn", "float3" },
        { "fflat", "float3" }, { "fn", "float3" }, { "diff", "float3" },
        { "len", "float32" },
        { "flat", "float3", hex = "0000803f000000000000803f" },   -- (1, 0, 1): drop the height (y up)
        { "subop", "impact_nodes.ValuesMathOperator", u8 = 1 },     -- Sub
        { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },     -- Mul
    }
    for _, t in ipairs(M.TIERS) do v[#v + 1] = { "b_" .. t.name, "ecs.TemplateReference", guid = burst(t.name) } end
    for _, e in ipairs(extra or {}) do v[#v + 1] = e end
    return v
end

-- $am = $#45 (AttackMod) x the tier's multiplier; the bonus is read from $#29 (GetRoot: the shooter).
local function scale_code(t)
    local c = { { "ecall", "fetchAttribute", "$bonus", "$bonusattr", "$#29" }, { "pop" } }
    local function op(...) c[#c + 1] = { "ecall", ... }; c[#c + 1] = { "pop" } end
    if t.additive then
        op("add", "$sum", "$addop", "$tier", "$bonus")   -- tier + bonus
        op("add", "$sum", "$subop", "$sum", "$one")      -- - 1
        op("mul", "$am", "$mulop", "$#45", "$sum")
    else
        op("mul", "$am", "$mulop", "$#45", "$tier")
        op("mul", "$am", "$mulop", "$am", "$bonus")
    end
    -- Point Blank / Artillery's distance factor on the splinter too (lib/arrow_range_code.lua)
    for _, x in ipairs(require("lib.arrow_range_code").burst_code()) do c[#c + 1] = x end
    return c
end

-- The grid's program patches (for the `patches` list of the skill that owns the templates).
-- Code at word 172 (each living target, before applyDamage): dead -> next collision; marked -> debuffs.
-- An element row applies its debuff between the two, the place a test proved (every living target,
-- the spared primary included, before the damage: blocked splinters still carry it). $#29 = GetRoot, the shooter.
-- With mixing (lib/elemental_effects.lua); $#12 Damage1 = the arrow's damage setup the burst inherited (VERIFIED
-- reaching a debuff tick), for damage-over-time buffs (Vile Poison).
local function entry_code(row)
    local c = { { "ecall", "isInState", "$dead", "$#8" }, { "brt", "@221" } }
    if row.debuff then
        local code = elemental.code(row, { target = "$#8", root = "$#29", damage = "$#12", done = "el_done" })
        for _, x in ipairs(code) do c[#c + 1] = x end
    end
    c[#c + 1] = { "ecall", "hasBuff", "$mark", "$#8" }; c[#c + 1] = { "brt", "@237" }
    return c
end

function M.patches()
    local out = {}
    for _, row in ipairs(M.ROWS) do
        for _, t in ipairs(M.TIERS) do
            out[#out + 1] = {
                name = M.cell(row.name, t.name),
                source = ECHO_PROGRAM, expect_id = 2048003816, expect_words = 291,
                checks = {
                    { word = 13, value = 11 },             -- iconst ...
                    { word = 14, value = 4294901789 },     -- ... $#29 GetRoot::entityId
                    { word = 18, value = 27 },             -- pop (getRoot's result); the insert goes after it
                    { word = 185, value = 11 },            -- iconst ...
                    { word = 186, value = 4294901810 },    -- ... $#50 AttackCategory (inherited from the arrow: Ranged)
                    { word = 202, value = 11 },            -- iconst ...
                    { word = 203, value = 4294901805 },    -- ... $#45 AttackMod (the echo template's 0.5)
                    { word = 210, value = 11 },            -- iconst ...
                    { word = 211, value = 4294901786 },    -- ... $#26 ForEachCollisionInStream::otherEntity
                    { word = 216, value = 19 },            -- ecall
                    { word = 218, value = 2957839994 },    -- applyDamage
                    { word = 132, value = 9 },             -- brt (combat target found) ...
                    { word = 133, value = 172 },           -- ... -> @172, the applyDamage arguments
                    { word = 172, value = 12 },            -- iconst0 (first argument)
                    { word = 237, value = 11 },            -- iconst $DebuffDuration (the debuffs, after the blocked checks)
                    { word = 221, value = 8 },             -- br ...
                    { word = 222, value = 112 },           -- ... -> @112: the next collision
                },
                vars = {
                    { "cat", "impact.AttackCategoryMask", u8 = 0x22 },   -- Ranged + AoE
                    { "am", "float32" },
                    { "tier", "float32", u32 = t.factor },
                    { "bonus", "float32", u32 = 0x3F800000 },             -- 1.0 if the read fails
                    { "bonusattr", "AttributeReference", guid = t.bonus },
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },   -- Mul
                    { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },   -- Add
                    { "subop", "impact_nodes.ValuesMathOperator", u8 = 1 },   -- Sub
                    { "sum", "float32" },
                    { "one", "float32", u32 = 0x3F800000 },
                    { "mark", "BuffTypeReference", guid = M.MARK_GUID },
                    { "dead", "actor.StateFlag", u8 = 7 },   -- Dead (the vanilla poison tick tests the same)
                },
                -- $#8 otherRootEntity (no skill shot), $cat (no backstab), $am (the scaled AttackMod)
                replace = { { word = 211, value = "$#8" }, { word = 186, value = "$cat" }, { word = 203, value = "$am" } },
                insert = { at = 19, code = scale_code(t) },
                -- a dead enemy is skipped altogether (@221: the next collision): a killing arrow removes the
                -- marker with the enemy (the buff despawns on death), so the corpse would take a splinter. The enemy the arrow struck (marked) takes no splinter damage; straight to the debuffs
                -- (@237, which return to the next collision)
                splices = { { at = 172, code = entry_code(row) } },
            }
            -- the variables of Point Blank / Artillery's factor (scale_code)
            for _, v in ipairs(require("lib.arrow_range_code").vars()) do out[#out].vars[#out[#out].vars + 1] = v end
            -- an element row's debuff variables (entry_code)
            if row.debuff then
                for _, v in ipairs(elemental.vars(row)) do out[#out].vars[#out[#out].vars + 1] = v end
            end
        end
    end
    return out
end

-- The grid's template copies (for the `templates` list of the same skill).
function M.templates()
    local out = {}
    for _, row in ipairs(M.ROWS) do
        for _, t in ipairs(M.TIERS) do
            local cell = M.cell(row.name, t.name)
            out[#out + 1] = {
                name = cell, source = ECHO_TEMPLATE,
                expect_name = "Explosion_Player_Arrow_Explosive_SKILL_Secondary_ChainReaction",
                program_patch = cell,
                set = {
                    { component = "keen::ecs::ColliderResourceComponent",
                        path = "colliders[1].dataArray[1].value.shape.radius", value = M.RADIUS },
                    -- no explosive-arrow visual; optional: a failed write keeps it
                    { component = "keen::ecs::VfxComponentResource", path = "vfx",
                        value = "00000000-0000-0000-0000-000000000000", optional = true },
                    -- the arrow's own hit effect: the echo's
                    -- own hit material (config 3205040191 = 1386548180, the explosive chain blast's) is switched off (its
                    -- configId 0), so the hit looks the material up the hierarchy: the arrow's (eternal magic 3070964961, copper
                    -- 43001418, ...), as its weapon category already comes from the bow (damage log: 526639CF on burst hits).
                    -- ASSUMED: the material picks the hit effect; that an unfound config falls through to the hierarchy.
                    { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[6].value.configId.value",
                        expect = 3205040191, value = 0, optional = true },
                },
            }
        end
    end
    return out
end

return M
