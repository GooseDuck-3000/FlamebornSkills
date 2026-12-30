-- Pets (Boar: tank, Wolf: balanced, Tiger: DPS): the summon machinery and shared definitions the pet nodes share.
-- Docs: docs/flameborn-skills/skills/boar-companion.md, wolf-companion.md, tiger-companion.md
-- Every pet node runs the same node program (summon on the trigger buff, one pet via generation buffs, the
-- cooldown, the attack marks); they share the buffs (hosted by Wolf Companion, so their GUIDs keep the "wolf_companion" slug),
-- the pet program (wolf_ai, run by every pet template's Impact component), the call effect (howl_fx / whistle), and
-- ingame/wolf.lua. A node whose spec names `stand_down` does nothing while that node is owned (only one pet: Wolf Companion
-- stands down for Boar and Tiger, Boar for Tiger).
local ids = require("lib.ids")
local M = {}

local SLUG = "wolf_companion"   -- the shared buffs and the pet program live under this slug (GUIDs unchanged)
-- All companion skill slugs (for ingame/wolf.lua).
M.SLUG = SLUG
M.SLUGS = { "wolf_companion", "boar_companion", "tiger_companion" }

local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"   -- struct template only (Silent Stride's program)
local LEVEL_ATTRIBUTE = "bbf879a8-9af2-4516-830d-e201d7370f02"  -- FetchLevel::attributeRef of bfcd8d16
local BLOOD_MAGIC_COOLDOWN_BUFF = 3284170290
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local TAUNT_HEX = "0000803f"                                    -- +1.0 EnemyTargetSelectionBonus
local SPAWN_VFX = "9852b802-6210-4122-82f6-d2bf5e0c277a"        -- VFX_Player_Companion_Skeleton_GemOfNecromancy_Spawn
local WISP_SHOOT = "53293378-8c9d-4277-ba22-f3c607f1025f"       -- VFX_Player_Companion_Shock_Wisp_Shoot
local HOWL = "8aec283a-01b1-4e0e-abaa-9a720251744c"             -- sound container amb_wolf_howl_01 .. _05
local WHISTLE_FILE = "assets/sfx/FX_Emote_Whistle_01.qoa"
local BEHAVIOR = "keen::ecs::Enemy01BehaviorState"
local TS = "targetSelectionSetup.parameters."

local SEC = 1000000000
local AHEAD = "00000000cdcccc3d00000040"   -- float3 (0, 0.1, 2.0): 2 m in front, lifted a little
-- Testing (setting "Load test skills"): 20 s cooldown, and not kept in the save (cleared on entering a
-- world). Normal: 60 seconds, saved. Read when the tree is built (a change needs a restart, like the setting itself).
local TESTING = false
pcall(function() TESTING = shroudforge.settings.get("load_test_ops", false) == true end)
local SUMMON_COOLDOWN_NS = (TESTING and 20 or 60) * SEC   -- from every summon
local GENS = 8                            -- generation buffs (an old pet survives only if exactly 8k summons pass)

-- The pet program (build/programs.lua: GUID = guid_for("<slug>:<name>")), hosted by skills/wolf_companion.lua
M.PET_PROGRAM = ids.guid_for(SLUG .. ":wolf_ai")
-- the summon and recall effect (spawn effect + the call sound, the whistle), a template copy
-- hosted by skills/wolf_companion.lua ("howl_fx"). Every pet node's summon uses it.
M.CALL_FX = ids.guid_for(SLUG .. ":howl_fx:template")

-- (attack what the player attacks, data only) raises damageTaken weight in target selection (shared by Wolf & Boar).
M.ASSIST_SET = {
    { component = BEHAVIOR, path = TS .. "damageTaken.enabled", value = true },
    { component = BEHAVIOR, path = TS .. "damageTaken.weight", value = 6 },        -- vanilla 1 (highest other: damageDealtToMe 3)
    { component = BEHAVIOR, path = TS .. "damageTaken.fadeOutSpeed", value = 1 },  -- vanilla 0.1
}

-- GUID of one of the shared pet extra buffs (build/buffs.lua rule: guid_for("<slug>:<name>:buff")).
local function buff_guid(name) return ids.guid_for(SLUG .. ":" .. name .. ":buff") end

local function concat(...)
    local out = {}
    for _, list in ipairs({ ... }) do for _, x in ipairs(list) do out[#out + 1] = x end end
    return out
end

-- Generation buff variables g0 .. g(GENS-1).
local function gen_vars()
    local v = {}
    for i = 0, GENS - 1 do v[#v + 1] = { "g" .. i, "BuffTypeReference", guid = buff_guid("gen" .. i) } end
    return v
end

-- Node: apply the generation buff number $gen to the player (3 s). Labels get `p` as prefix.
local function apply_current_gen(p)
    local c = {}
    for i = 0, GENS - 1 do
        c[#c + 1] = { "gload", "$gen" }; c[#c + 1] = { "iconst", i }; c[#c + 1] = { "ieq" }
        c[#c + 1] = { "brf", p .. "_n" .. i }
        c[#c + 1] = { "ecall", "applyBuff", "$g" .. i, "$root", "_", "_", "$short" }; c[#c + 1] = { "pop" }
        c[#c + 1] = { "br", p .. "_done" }
        c[#c + 1] = p .. "_n" .. i .. ":"
    end
    c[#c + 1] = p .. "_done:"
    return c
end

local function remove_all_gens()
    local c = {}
    for i = 0, GENS - 1 do
        c[#c + 1] = { "ecall", "removeBuff", "_", "$g" .. i, "$root" }; c[#c + 1] = { "pop" }
    end
    return c
end

-- (attack what the player attacks) hidden on every enemy the player hits, while a pet is alive; read by
-- ingame/wolf_assist.lua (the newest mark wins). No removeBuff on an earlier target: it may be gone, and an error would
-- kill this program, the summon included.
local MARK_NS = 2500000000
-- The player's hits: forEachHitEvent with the slots we read (as Maim; 25 arguments).
local ENEMY_MASK = "7ce6"   -- Faction_AllEnemies, raw bytes (as Maim)
local function hit_event()
    local slots = { [14] = "$hroot", [15] = "$hsrc", [16] = "$troot", [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end
local function mark_vars()
    return {
        { "hroot", "ecs.EntityId" }, { "hsrc", "ecs.EntityId" }, { "troot", "ecs.EntityId" },
        { "hidx", "uint32" }, { "htick", "uint32" },
        { "enemy", "FactionMask", hex = ENEMY_MASK },
        { "ally", "FactionMask", hex = "0008" },          -- PlayerAlly: the pet's own hits carry the player as root (Rat King)
        { "mark", "BuffTypeReference", guid = buff_guid("mark") },
        { "mlife", "Time", ns = MARK_NS },
    }
end
-- Every frame while the pet is alive: an enemy the player hits carries the mark for MARK_NS. Falls through.
local function mark_tick()
    return {
        { "ecall", "hasBuff", "$alive", "$root" }, { "brf", "mk_end" },
        { "iconst0" }, { "gstore", "$hidx" },
        "mk_next:",
        hit_event(), { "brf", "mk_end" },
        { "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "mk_next" },
        { "ecall", "hasFaction", "$ally", "$hsrc", "_" }, { "brt", "mk_next" },
        { "ecall", "hasFaction", "$enemy", "$troot", "_" }, { "brf", "mk_next" },
        { "ecall", "applyBuff", "$mark", "$troot", "_", "_", "$mlife" }, { "pop" },
        { "br", "mk_next" },
        "mk_end:",
    }
end

-- Role stat template overrides (docs/data/enemy-stats.md): healthScaleFactor, staminaScaleFactor,
-- DamageMod_Base, and fixed DamageSusceptibility (19 floats, Fog = 0.25 baked in).
function M.role_stats(r)
    return {
        { component = "keen::ecs::EnemyScaling", path = "enemyLevelScaling.healthScaleFactor", value = r.health_scale },
        { component = "keen::ecs::EnemyScaling", path = "enemyLevelScaling.staminaScaleFactor", value = r.stamina_scale },
        { component = "keen::ecs::DamageMod", path = "dataStorage", value = { 0, r.damage_base, 1, 0 } },
        { component = "keen::ecs::DamageSusceptibility", path = "dataStorage", value = r.susceptibilities },
    }
end

-- The node program of a pet node. spec = { template = <the pet's template ref: "template:<name>" or a GUID>,
--   vfx = <summon effect template GUID>, stand_down = <NodeReference GUID or list of GUIDs of overriding pet nodes, or nil> }
function M.node_program(spec)
    local overs = type(spec.stand_down) == "table" and spec.stand_down
        or (spec.stand_down and { spec.stand_down } or {})
    local over_vars, over_loop, over_sd = {}, {}, {}
    for i, g in ipairs(overs) do
        over_vars[#over_vars + 1] = { "over" .. i, "skilltree_nodes.NodeReference", guid = g }
        over_loop[#over_loop + 1] = { "ecall", "IsSkillUnlocked", "$over" .. i, "$root" }
        over_loop[#over_loop + 1] = { "brt", "wait" }
        over_sd[#over_sd + 1] = { "ecall", "IsSkillUnlocked", "$over" .. i, "$root" }
        over_sd[#over_sd + 1] = { "brt", "sd_done" }
    end
    return {
        template = PROGRAM_STRUCT,
        source = {
            vars = concat({
                { "root", "ecs.EntityId" },
                { "gen", "sint32" },                    -- current generation 0 .. GENS-1
                { "summon", "BuffTypeReference", guid = buff_guid("summon") },
                { "alive", "BuffTypeReference", guid = buff_guid("alive") },
                { "lock", "BuffTypeReference", guid = buff_guid("lock") },
                { "cd", "BuffTypeReference", guid = buff_guid("cooldown") },   -- summon cooldown
                { "cdlife", "Time", ns = SUMMON_COOLDOWN_NS },
                { "sec", "Time", ns = SEC },
                { "short", "Time", ns = 3 * SEC },
                { "next", "Time" },
                { "fired_s", "bool" },
                { "tr", "WorldTransform" },
                { "dst", "WorldTransform" },
                { "w_tr", "WorldTransform" },
                { "w_dst", "WorldTransform" },
                { "dst_pos", "float3" },
                { "w_pos", "float3" },
                { "w_delta", "float3" },
                { "ahead", "float3", hex = AHEAD },
                { "tpl", "ecs.TemplateReference", guid = spec.template },
                { "vfx", "ecs.TemplateReference", guid = spec.vfx },   -- effect + howl/whistle
                { "lvlattr", "AttributeReference", guid = LEVEL_ATTRIBUTE },
                { "level", "uint32" },
                { "fac", "ecs.Faction", u8 = 11 },      -- PlayerAlly
                { "yes", "bool", u8 = 1 },
                { "no", "bool", u8 = 0 },
            }, over_vars, gen_vars(), mark_vars()),
            code = concat(
                {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                },
                over_loop,
                mark_tick(),
                {
                    -- once a second: renew the current generation on the player
                    { "gload", "$next" }, { "ltime" }, { "ileq" }, { "brf", "summon" },   -- next <= now
                    { "ltime" }, { "gload", "$sec" }, { "iadd" }, { "gstore", "$next" },
                },
                apply_current_gen("tick"),
                {
                    -- summon trigger (once per trigger buff); never while a pet runs or right after a summon
                    "summon:",
                    { "ecall", "hasBuff", "$summon", "$root" }, { "brf", "summon_clear" },
                    { "gload", "$fired_s" }, { "brt", "wait" },
                    { "iconst1" }, { "gstore", "$fired_s" },
                    { "ecall", "hasBuff", "$alive", "$root" }, { "brt", "wait" },
                    { "ecall", "hasBuff", "$lock", "$root" }, { "brt", "wait" },
                    { "ecall", "hasBuff", "$cd", "$root" }, { "brt", "wait" },   -- on cooldown
                },
                remove_all_gens(),   -- every older pet removes itself on its next check
                {
                    -- gen = (gen + 1) % GENS
                    { "gload", "$gen" }, { "iconst", 1 }, { "iadd" },
                    { "dup" }, { "iconst", GENS }, { "ilt" }, { "brt", "gen_store" },
                    { "pop" }, { "iconst0" },
                    "gen_store:",
                    { "gstore", "$gen" },
                },
                apply_current_gen("new"),
                {
                    { "ecall", "applyBuff", "$lock", "$root", "_", "_", "$short" }, { "pop" },
                    -- reward keeping the pet alive, not punish its death: every summon starts
                    -- the summon cooldown
                    { "ecall", "applyBuff", "$cd", "$root", "_", "_", "$cdlife" }, { "pop" },
                    { "ecall", "getTransform", "$tr", "_", "$root" }, { "pop" },
                    { "ecall", "applyOffset", "$dst", "$tr", "$ahead", "_", "_" }, { "pop" },
                    { "ecall", "fetchAttribute", "$level", "$lvlattr", "$root" }, { "pop" },
                    -- (out, breakImpactHierarchy, addDespawnLink, copyParentLevel, copyParentFaction, template,
                    --  transform, position, velocity, owner, target, level, faction)
                    { "ecall", "spawnEntity", "_", "$no", "$no", "$yes", "$no", "$tpl", "$dst", "_", "_",
                        "$root", "_", "$level", "$fac" }, { "pop" },
                    { "ecall", "spawnEntity", "_", "$yes", "$no", "$yes", "$yes", "$vfx", "$dst", "_", "_",
                        "$root", "_", "$level", "$fac" }, { "pop" },
                    { "br", "wait" },
                    "summon_clear:",
                    { "iconst0" }, { "gstore", "$fired_s" },
                    "wait:",
                    { "rvm" },
                    { "br", "loop" },
                    { "halt" },
                }),
            -- respec / node removed: no generation left, the pet removes itself within about a second
            -- not while any overriding pet node is owned
            shutdown = concat(over_sd, remove_all_gens(), {
                { "ecall", "removeBuff", "_", "$alive", "$root" }, { "pop" },
                "sd_done:",
                { "halt" },
            }),
        },
    }
end

-- === Shared companion buffs, AI program, and call FX (hosted under wolf_companion to keep GUIDs stable) ===

-- A hidden indicator buff (Nemesis's program with values 0, as Rat Mischief's level buffs).
local function marker(name, text, lifetime_ns)
    return {
        name = name, name_text = text, description = text,
        base_id = BLOOD_MAGIC_COOLDOWN_BUFF, slot = "Buff",
        lifetime_ns = lifetime_ns, hidden = true, saved = false,
        impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",
        configs = {
            { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
            { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
        },
    }
end

function M.shared_buffs()
    local mark = marker("mark", "Companion: target", MARK_NS)
    mark.slot = "Debuff"

    local list = {
        marker("summon", "Companion: summon", SEC),       -- trigger on the player (DLL, ingame/wolf.lua)
        marker("recall", "Companion: recall", SEC),       -- trigger on the player (DLL, ingame/wolf.lua)
        marker("alive", "Companion", 3 * SEC),            -- on the player while the pet runs (Lua reads it)
        marker("lock", "Companion: summoning", 3 * SEC),  -- on the player right after a summon (no second summon)
        marker("wolf", "Companion", 86400 * SEC),         -- on the pet itself (Lua finds the pet by it; key kept for GUID)
        mark,
    }
    for i = 0, GENS - 1 do list[#list + 1] = marker("gen" .. i, "Companion: generation", 3 * SEC) end

    -- Mend Pet bandage VFX on the pet for 10 s (effects_from 2418652641; visible so looping VFX plays).
    local mend_fx = marker("mend_fx", "Mend Pet", 10 * SEC)
    mend_fx.effects_from = 2418652641
    mend_fx.hidden = false
    mend_fx.description = "Your companion is being mended."
    mend_fx.apply_type = "ResetTime"
    list[#list + 1] = mend_fx

    -- summon cooldown (60 s, or 20 s with Load test skills), kept in save and through death.
    local cd = marker("cooldown", "Cooldown: Companion", SUMMON_COOLDOWN_NS)
    cd.slot, cd.hidden, cd.hide_duration, cd.saved, cd.despawn_on_death = "Debuff", false, false, not TESTING, false
    cd.description = "You can summon a companion again when this ends."
    list[#list + 1] = cd

    return list
end

-- Pet: find the generation on the player, store its number in $mine (jumps to "found").
local function find_gen()
    local c = {}
    for i = 0, GENS - 1 do
        c[#c + 1] = { "ecall", "hasBuff", "$g" .. i, "$p" }; c[#c + 1] = { "brf", "f_n" .. i }
        c[#c + 1] = { "iconst", i }; c[#c + 1] = { "gstore", "$mine" }; c[#c + 1] = { "br", "found" }
        c[#c + 1] = "f_n" .. i .. ":"
    end
    return c
end

-- Pet: is generation $mine still on the player? -> "gen_ok", else "gone".
local function check_gen()
    local c = {}
    for i = 0, GENS - 1 do
        c[#c + 1] = { "gload", "$mine" }; c[#c + 1] = { "iconst", i }; c[#c + 1] = { "ieq" }
        c[#c + 1] = { "brf", "c_n" .. i }
        c[#c + 1] = { "ecall", "hasBuff", "$g" .. i, "$p" }; c[#c + 1] = { "brt", "gen_ok" }
        c[#c + 1] = { "br", "gone" }
        c[#c + 1] = "c_n" .. i .. ":"
    end
    c[#c + 1] = { "br", "gone" }
    return c
end

-- Companion level scaling (docs/data/enemy-stats.md):
--   1. Health: BaseHP * (1 + 0.01 * clamp(L,1,50)) + (hp_flat + hp_per_lvl * L), applied to Health_Max_Adder once
--      enemy_scaling populates Health_Max_Base (> 0), and healed on first application so the pet spawns at 100% HP.
--      The whole max health (Health_Max_Base + that adder) is then multiplied by HP_MULT (companions
--      died too fast); Mend Pet heals a share of max health, so it scales along.
--   2. Damage: smoothstep S-curve m(L) = 0.35 + 0.65 * t^2 * (3 - 2*t), t = clamp(L-1, 0, 49) / 49, applied to
--      DamageMod_Multiplier via Multiply (preserves world difficulty and co-op scaling).
local HEALTH = "61f22138-a061-4b3f-a15e-35953e731112"
local HEALTH_MAX_BASE = "99d04119-2cee-41c0-b886-c1d69c48963d"
local HEALTH_MAX_ADDER = "e57246cd-ed4f-40ee-81db-0ddf7710be1d"
local DAMAGE_MOD_MULT = "ee7181db-bb23-441d-b54e-a5351245f8fa"
local HP_MULT = 2   -- whole number: the program computes in sint32

local function scale_vars()
    return {
        { "sc_base_attr", "AttributeReference", guid = HEALTH_MAX_BASE },
        { "sc_hpa_attr", "AttributeReference", guid = HEALTH_MAX_ADDER },
        { "sc_dmg_attr", "AttributeReference", guid = DAMAGE_MOD_MULT },
        { "sc_base", "sint32" },
        { "sc_lvl", "sint32" },
        { "sc_clvl", "sint32" },
        { "sc_applied_base", "sint32" },
        { "sc_applied_lvl", "sint32" },
        { "sc_applied", "bool" },
        { "sc_first_heal", "bool" },
        { "sc_hp", "sint32" },
        { "sc_hp_s", "sint32" }, { "sc_hp_g", "bool" },
        { "sc_heal_s", "sint32" },
        { "sc_addop", "impact_nodes.ValuesMathOperator", u8 = 0 },
        { "sc_subop", "impact_nodes.ValuesMathOperator", u8 = 1 },
        { "sc_mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
        { "sc_cnt", "sint32" },
        { "sc_t", "float32" }, { "sc_t2", "float32" }, { "sc_2t", "float32" },
        { "sc_k", "float32" }, { "sc_s", "float32" }, { "sc_d", "float32" }, { "sc_m", "float32" },
        { "sc_inv49", "float32", hex = "052fa73c" },   -- 1 / 49
        { "sc_two",   "float32", hex = "00000040" },   -- 2.0
        { "sc_three", "float32", hex = "00004040" },   -- 3.0
        { "sc_mmin",  "float32", hex = "3333b33e" },   -- 0.35
        { "sc_mspan", "float32", hex = "6666263f" },   -- 0.65
        { "sc_dmg_s", "float32" }, { "sc_dmg_g", "bool" },
    }
end

local function scale_tick(opts)
    local hp_flat = opts.hp_flat or 190
    local hp_per_lvl = opts.hp_per_lvl or 48
    return {
        { "ecall", "fetchAttribute", "$sc_base", "$sc_base_attr", "$w" }, { "pop" },
        { "iconst0" }, { "gload", "$sc_base" }, { "ilt" }, { "brf", "sc_done" },   -- wait for enemy_scaling
        { "ecall", "fetchAttribute", "$sc_lvl", "$v_lvlattr", "$p" }, { "pop" },
        { "gload", "$sc_applied" }, { "brf", "sc_calc" },
        { "gload", "$sc_base" }, { "gload", "$sc_applied_base" }, { "ieq" }, { "brf", "sc_revert" },
        { "gload", "$sc_lvl" }, { "gload", "$sc_applied_lvl" }, { "ieq" }, { "brt", "sc_done" },
        "sc_revert:",
        { "ecall", "revertApplyAttributeValue", "$sc_hpa_attr", "$sc_addop", "$sc_hp_s", "$sc_hp_g", "$w", "_", "$sc_hp",
            site = "scale_hp" }, { "pop" },
        { "ecall", "revertApplyAttributeValue", "$sc_dmg_attr", "$sc_mulop", "$sc_dmg_s", "$sc_dmg_g", "$w", "_", "$sc_m",
            site = "scale_dmg" }, { "pop" },
        { "iconst0" }, { "gstore", "$sc_applied" },
        "sc_calc:",
        -- sc_clvl = clamp(sc_lvl, 1, 50)
        { "gload", "$sc_lvl" }, { "gstore", "$sc_clvl" },
        { "gload", "$sc_clvl" }, { "iconst", 1 }, { "ilt" }, { "brf", "sc_min_ok" },
        { "iconst", 1 }, { "gstore", "$sc_clvl" },
        "sc_min_ok:",
        { "iconst", 50 }, { "gload", "$sc_clvl" }, { "ilt" }, { "brf", "sc_max_ok" },
        { "iconst", 50 }, { "gstore", "$sc_clvl" },
        "sc_max_ok:",
        -- sc_hp = (sc_base * sc_clvl) / 100 + hp_flat + hp_per_lvl * sc_lvl
        { "gload", "$sc_base" }, { "gload", "$sc_clvl" }, { "imul" }, { "iconst", 100 }, { "idiv" },
        { "iconst", hp_flat }, { "iadd" },
        { "gload", "$sc_lvl" }, { "iconst", hp_per_lvl }, { "imul" }, { "iadd" },
        -- x HP_MULT of the whole max health, the game's base included: sc_hp = sc_hp * M + sc_base * (M - 1)
        { "iconst", HP_MULT }, { "imul" },
        { "gload", "$sc_base" }, { "iconst", HP_MULT - 1 }, { "imul" }, { "iadd" },
        { "gstore", "$sc_hp" },
        { "iconst0" }, { "gstore", "$sc_hp_s" }, { "iconst0" }, { "gstore", "$sc_hp_g" },
        { "ecall", "applyAttributeValue", "$sc_hpa_attr", "$sc_addop", "$sc_hp_s", "$sc_hp_g", "$w", "_", "$sc_hp",
            site = "scale_hp" }, { "pop" },
        { "gload", "$sc_first_heal" }, { "brt", "sc_healed" },
        { "ecall", "changeAttributeValue", "$v_healthattr", "$sc_addop", "$sc_heal_s", "$w", "_", "$sc_hp" }, { "pop" },
        { "iconst1" }, { "gstore", "$sc_first_heal" },
        "sc_healed:",
        -- smoothstep S-curve: t = (sc_clvl - 1) / 49; m = 0.35 + 0.65 * t^2 * (3 - 2*t)
        { "iconst0" }, { "gstore", "$sc_t" },
        { "gload", "$sc_clvl" }, { "iconst", 1 }, { "isub" }, { "gstore", "$sc_cnt" },
        "sc_tloop:",
        { "iconst0" }, { "gload", "$sc_cnt" }, { "ilt" }, { "brf", "sc_tdone" },
        { "ecall", "add", "$sc_t", "$sc_addop", "$sc_t", "$sc_inv49" }, { "pop" },
        { "gload", "$sc_cnt" }, { "dec" }, { "gstore", "$sc_cnt" },
        { "br", "sc_tloop" },
        "sc_tdone:",
        { "ecall", "mul", "$sc_t2", "$sc_mulop", "$sc_t", "$sc_t" }, { "pop" },
        { "ecall", "mul", "$sc_2t", "$sc_mulop", "$sc_t", "$sc_two" }, { "pop" },
        { "ecall", "add", "$sc_k", "$sc_subop", "$sc_three", "$sc_2t" }, { "pop" },
        { "ecall", "mul", "$sc_s", "$sc_mulop", "$sc_t2", "$sc_k" }, { "pop" },
        { "ecall", "mul", "$sc_d", "$sc_mulop", "$sc_s", "$sc_mspan" }, { "pop" },
        { "ecall", "add", "$sc_m", "$sc_addop", "$sc_mmin", "$sc_d" }, { "pop" },
        { "iconst0" }, { "gstore", "$sc_dmg_s" }, { "iconst0" }, { "gstore", "$sc_dmg_g" },
        { "ecall", "applyAttributeValue", "$sc_dmg_attr", "$sc_mulop", "$sc_dmg_s", "$sc_dmg_g", "$w", "_", "$sc_m",
            site = "scale_dmg" }, { "pop" },
        { "iconst1" }, { "gstore", "$sc_applied" },
        { "gload", "$sc_base" }, { "gstore", "$sc_applied_base" },
        { "gload", "$sc_lvl" }, { "gstore", "$sc_applied_lvl" },
        "sc_done:",
    }
end

-- Shared pet attributes used by scale_tick, mend_tick, and the dead-pet check (role-based HP scaling and fixed
-- susceptibilities are baked directly into every companion template).
local function shared_attr_vars()
    return {
        { "v_lvlattr", "AttributeReference", guid = LEVEL_ATTRIBUTE },
        { "v_lvl", "sint32" },
        { "v_add", "impact_nodes.ValuesMathOperator", u8 = 0 },
        { "v_healthattr", "AttributeReference", guid = HEALTH },
    }
end

-- Mend Pet (skills/mend_pet.lua): bandage heal on the player -> 10 s of healing on the pet.
local MEND_NODE = ids.node_guid("mend_pet")
local BANDAGE_HEAL = "5ada390c-603b-4fdb-8a9e-e5bc2190f2c4"   -- buff 2418652641
local HEALTH_MAX = "f774bdd4-13a8-4f62-a33e-9630f601b285"

local function mend_vars()
    return {
        { "mend", "skilltree_nodes.NodeReference", guid = MEND_NODE },
        { "m_band", "BuffTypeReference", guid = BANDAGE_HEAL },
        { "m_was", "bool" },
        { "m_until", "Time" },
        { "m_next", "Time" },
        { "m_dur", "Time", ns = 10 * SEC },
        { "m_maxattr", "AttributeReference", guid = HEALTH_MAX },
        { "m_max", "sint32" },
        { "m_pm", "sint32" },
        { "m_heal", "sint32" },
        { "m_scratch", "sint32" },
        { "m_fx", "BuffTypeReference", guid = buff_guid("mend_fx") },
    }
end

local function mend_tick()
    return {
        { "ecall", "hasBuff", "$m_band", "$p" }, { "brf", "m_off" },
        { "gload", "$m_was" }, { "brt", "m_run" },
        { "iconst1" }, { "gstore", "$m_was" },
        { "ecall", "IsSkillUnlocked", "$mend", "$p" }, { "brf", "m_run" },
        { "ltime" }, { "gload", "$m_dur" }, { "iadd" }, { "gstore", "$m_until" },
        { "ltime" }, { "gload", "$sec" }, { "iadd" }, { "gstore", "$m_next" },
        { "ecall", "applyBuff", "$m_fx", "$w", "_", "_", "$m_dur" }, { "pop" },
        { "br", "m_run" },
        "m_off:",
        { "iconst0" }, { "gstore", "$m_was" },
        "m_run:",
        { "ltime" }, { "gload", "$m_until" }, { "ileq" }, { "brf", "m_end" },
        { "gload", "$m_next" }, { "ltime" }, { "ileq" }, { "brf", "m_end" },
        { "ltime" }, { "gload", "$sec" }, { "iadd" }, { "gstore", "$m_next" },
        { "ecall", "fetchAttribute", "$v_lvl", "$v_lvlattr", "$p" }, { "pop" },
        { "ecall", "fetchAttribute", "$m_max", "$m_maxattr", "$w" }, { "pop" },
        { "gload", "$v_lvl" }, { "iconst", 40 }, { "iadd" }, { "gstore", "$m_pm" },
        { "iconst", 80 }, { "gload", "$m_pm" }, { "ilt" }, { "brf", "m_pm_ok" },
        { "iconst", 80 }, { "gstore", "$m_pm" },
        "m_pm_ok:",
        { "gload", "$m_max" }, { "gload", "$m_pm" }, { "imul" }, { "iconst", 1000 }, { "idiv" }, { "gstore", "$m_heal" },
        { "ecall", "changeAttributeValue", "$v_healthattr", "$v_add", "$m_scratch", "$w", "_", "$m_heal" }, { "pop" },
        "m_end:",
    }
end

-- Companion Impact program generator, parameterized per pet role.
-- opts = { name = "wolf_ai"|"boar_ai"|"tiger_ai", hp_flat = N, hp_per_lvl = N, taunt_hex = "<le-f32-hex>" }
function M.pet_program(opts)
    opts = opts or {}
    return {
        name = opts.name or "wolf_ai",
        template = PROGRAM_STRUCT,
        source = {
            vars = concat({
                { "w", "ecs.EntityId" },
                { "p", "ecs.EntityId" },
                { "mine", "sint32" },
                { "alive", "BuffTypeReference", guid = buff_guid("alive") },
                { "recall", "BuffTypeReference", guid = buff_guid("recall") },
                { "self", "BuffTypeReference", guid = buff_guid("wolf") },
                { "sec", "Time", ns = SEC },
                { "short", "Time", ns = 3 * SEC },
                { "long", "Time", ns = 86400 * SEC },
                { "next", "Time" },
                { "deadline", "Time" },
                { "fired_r", "bool" },
                { "tr", "WorldTransform" },
                { "dst", "WorldTransform" },
                { "w_tr", "WorldTransform" },
                { "w_dst", "WorldTransform" },
                { "dst_pos", "float3" },
                { "w_pos", "float3" },
                { "w_delta", "float3" },
                { "ahead", "float3", hex = AHEAD },
                { "fx", "ecs.TemplateReference", guid = M.CALL_FX },
                { "yes", "bool", u8 = 1 },
                { "no", "bool", u8 = 0 },
                { "hp_now", "sint32" },   -- dead-pet check
                { "t_attr", "AttributeReference", guid = ENEMY_ATTENTION },
                { "t_op", "impact_nodes.ValuesMathOperator", u8 = 0 },   -- Add
                { "t_val", "float32", hex = opts.taunt_hex or TAUNT_HEX },
                { "t_s", "float32" }, { "t_g", "bool" },
            }, gen_vars(), scale_vars(), shared_attr_vars(), mend_vars()),
            code = concat(
                {
                    { "ecall", "getSelf", "$w" }, { "pop" },
                    { "ecall", "getRoot", "$p" }, { "pop" },
                    { "ecall", "applyBuff", "$self", "$w", "_", "_", "$long" }, { "pop" },
                    { "ecall", "applyAttributeValue", "$t_attr", "$t_op", "$t_s", "$t_g", "$w", "_", "$t_val",
                        site = "taunt" }, { "pop" },
                    { "ltime" }, { "gload", "$short" }, { "iadd" }, { "gstore", "$deadline" },
                    "find:",
                },
                find_gen(),
                {
                    { "gload", "$deadline" }, { "ltime" }, { "ileq" }, { "brt", "gone" },
                    { "rvm" }, { "br", "find" },
                    "found:",
                    "loop:",
                    { "gload", "$next" }, { "ltime" }, { "ileq" }, { "brf", "recall" },
                    { "ltime" }, { "gload", "$sec" }, { "iadd" }, { "gstore", "$next" },
                },
                check_gen(),
                {
                    "gen_ok:",
                    { "ecall", "hasBuff", "$self", "$w" }, { "brf", "gone" },
                    { "ecall", "fetchAttribute", "$hp_now", "$v_healthattr", "$w" }, { "pop" },
                    { "iconst0" }, { "gload", "$hp_now" }, { "ilt" }, { "brf", "gone" },
                    { "ecall", "applyBuff", "$alive", "$p", "_", "_", "$short" }, { "pop" },
                },
                scale_tick(opts),
                {
                    "recall:",
                },
                mend_tick(),
                {
                    { "ecall", "hasBuff", "$recall", "$p" }, { "brf", "recall_clear" },
                    { "gload", "$fired_r" }, { "brt", "wait" },
                    { "iconst1" }, { "gstore", "$fired_r" },
                    { "ecall", "getTransform", "$tr", "_", "$p" }, { "pop" },
                    { "ecall", "applyOffset", "$dst", "$tr", "$ahead", "_", "_" }, { "pop" },
                    -- preserve pet's own scale (e.g. Tiger 0.72) on recall by shifting pet's own WorldTransform
                    -- via worldOffset = dst_pos - w_pos instead of writing the player's (1,1,1)-scaled transform.
                    { "ecall", "fromTransform", "$dst_pos", "_", "_", "_", "$dst", "_" }, { "pop" },
                    { "ecall", "getTransform", "$w_tr", "$w_pos", "$w" }, { "pop" },
                    { "ecall", "add", "$w_delta", "$sc_subop", "$dst_pos", "$w_pos" }, { "pop" },
                    { "ecall", "applyOffset", "$w_dst", "$w_tr", "_", "$w_delta", "_" }, { "pop" },
                    { "ecall", "SetTransform", "$w_dst" }, { "pop" },
                    { "ecall", "spawnEntity", "_", "$yes", "$no", "$no", "$no", "$fx", "$dst", "_", "_", "_",
                        "_", "_", "_" }, { "pop" },
                    { "br", "wait" },
                    "recall_clear:",
                    { "iconst0" }, { "gstore", "$fired_r" },
                    "wait:",
                    { "rvm" }, { "br", "loop" },
                    "gone:",
                    { "ecall", "destroyEntity", "$w" }, { "pop" },
                    "idle:", { "rvm" }, { "br", "idle" },
                    { "halt" },
                }),
            shutdown = { { "halt" } },
        },
    }
end

-- Pregame-only: whistle sound spec (nil if asset missing).
function M.whistle_sound()
    local sounds = require("build.sounds")
    if not sounds.exists(WHISTLE_FILE) then return nil end
    return {
        { name = "whistle", file = WHISTLE_FILE, base_sound = "747acf88-db0e-4abf-97a0-8bc5780fe0f7",   -- amb_wolf_howl_01
            base_container = HOWL },
    }
end

-- Pregame-only: shared summon/recall VFX + audio template ("howl_fx", GUID = M.CALL_FX).
function M.call_fx_template()
    local sounds = require("build.sounds")
    local call_sound = sounds.exists(WHISTLE_FILE) and sounds.guid_for(SLUG .. ":whistle") or HOWL
    return {
        name = "howl_fx", source = SPAWN_VFX,
        expect_name = "VFX_Player_Companion_Skeleton_GemOfNecromancy_Spawn",
        add = {
            { from = WISP_SHOOT, component = "keen::ecs::AudioComponent" },
            { from = WISP_SHOOT, component = "keen::ecs::AudioResourceComponent",
                set = { soundContainer = call_sound } },
        },
    }
end

M.SEC, M.AHEAD, M.TESTING, M.SUMMON_COOLDOWN_NS, M.GENS, M.MARK_NS = SEC, AHEAD, TESTING, SUMMON_COOLDOWN_NS, GENS, MARK_NS
M.LEVEL_ATTRIBUTE = LEVEL_ATTRIBUTE
M.buff_guid, M.concat, M.gen_vars, M.apply_current_gen, M.remove_all_gens = buff_guid, concat, gen_vars, apply_current_gen, remove_all_gens
M.mark_vars, M.mark_tick = mark_vars, mark_tick
return M
