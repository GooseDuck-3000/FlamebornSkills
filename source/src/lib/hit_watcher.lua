-- PREGAME data: the **Flameborn Skills hit watcher** (named so other watchers can follow). One hidden, always-on buff on the player whose program walks the frame's hit events once and serves every
-- effect that needs the damage a hit DEALT (after crits, weak spots, backstabs, the player's mods, the enemy's resistance) handed
-- to something else. The route VERIFIED by a confirm run (docs/mechanics/impact-programs.md, "Dealt damage into an
-- explosion").
-- Docs: docs/flameborn-skills/skills/elemental-effects.md (Open issue 28); docs/flameborn-skills/BACKLOG.md "Port to Kiln" (single listener)
--
-- How an effect uses it (a program cannot call another; they leave things for each other):
--   1. the effect's program puts a short hidden MARKER on the enemy (one marker type per effect: the marker is the label);
--   2. the watcher, on the player's hit on an enemy carrying that marker, removes it (unless `keep`) and acts by `kind`:
--      "spawn": publishes the hit's dealt damage in the hand-off attribute on the player (M.SLOT) and spawns the effect's
--      template at the enemy; the template's program reads the hand-off from its root (the player) and applies its own share;
--      "buff": applies the effect's buff to the enemy with a damage setup of Explosion = the dealt damage (as
--      Rend, skills/maim.lua; Explosion: no enemy resists it, so a resistance is not applied twice).
-- What the effect does is declared with the effect: an entry { name, marker = <buff GUID>, kind = "spawn" | "buff",
--   keep = true: the marker stays (a lasting debuff as the trigger),
--   spawn: template = <template GUID>, lift = <float3 hex>: spawn at the enemy's transform raised by it;
--   buff: buff = <buff GUID>, life_ns }. The entries come from lib/elemental_effects.lua M.LIST and M.MIXES
--   (`pending`, a list or one; elements too: Vile Poison, Scorched).
-- The published value is the raw dealt damage (each template applies its own share): two spawns in one frame then only mix
-- two hits' amounts, never two shares.
--
-- Keeping it on: every node with an entry runs M.node_program(): once a second "no watcher on the player -> apply it" (one
-- watcher however many such nodes are owned; back within a second after death, VERIFIED with a test node). Its
-- shutdown (respec, world exit) removes the watcher; another owning node puts it back within a second.
-- Host: a buff and its program need a skill with a node (build/compile.lua), so the watcher's records sit in the HOST skill's
-- extra_buffs / programs (M.extra_buff(), M.program()); the GUIDs below follow from that.
-- Shared fate (the rejected merged "hit hub", to-do 18): each entry is its own section that runs only on its own marker; the
-- watcher serves only hand-off effects, not every on-hit skill (Maim, Momentum ... keep their own programs).
-- Hand-off caveat (ASSUMED harmless): two spawns in one frame share the one attribute; both read the later hit's amount.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): one
-- hit loop per frame, cheapest exits first (own hit, not a damage-over-time tick), then one hasBuff per entry; the keeper
-- time-gated to once a second; no Lua at runtime.
local ids = require("lib.ids")
local elemental = require("lib.elemental_effects")

local M = {}

M.HOST = "elemental_fire"
M.NAME = "hit_watcher"
M.BUFF = ids.guid_for(M.HOST .. ":" .. M.NAME .. ":buff")      -- buffs.guid_for("<slug>:<name>")
-- the hand-off: Movement_Flee, an enemy-only movement speed, 0 on the player (constructed GUID; docs/data/attributes.md)
M.SLOT = "612d5342-7474-2d72-666e-76955a004f63"
M.LIFE_NS = 24 * 3600 * 1000000000                              -- "always on": 24 h, the countdown hidden; refreshed by the keeper
local KEEP_NS = 1000000000                                      -- the keeper's check, once a second
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local BLOOD_MAGIC_COOLDOWN_BUFF = 3284170290                    -- a plain base buff (Consecrated's cooldowns)

-- The entries: every element and mix with `pending` (lib/elemental_effects.lua).
function M.entries()
    local out = {}
    local owners = {}
    for _, e in ipairs(elemental.LIST) do owners[#owners + 1] = e end
    for _, m in ipairs(elemental.MIXES) do owners[#owners + 1] = m end
    for _, m in ipairs(owners) do
        for _, p in ipairs(elemental.pending_list(m)) do   -- one entry or a list
            out[#out + 1] = { name = m.name, marker = p.marker, kind = p.kind or "spawn", keep = p.keep,
                template = p.template, lift = p.lift, buff = p.buff, life_ns = p.life_ns }
        end
    end
    return out
end

-- forEachHitEvent with the slots we read (25 arguments; docs/flameborn-skills/skills/momentum.md has the table). `health` is the hit's health
-- change: **negative** for damage (OBSERVED from the tick rounding; Rend takes
-- its magnitude). A setup built from it holds the negative amount and still deals it; anything rounding it takes |x| first
-- (lib/tick_ceil.lua).
local function hit_event()
    local slots = { [0] = "$parried", [5] = "$immune", [11] = "$acat", [14] = "$hroot", [16] = "$troot", [21] = "$health",
        [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end

local function publish(native)
    return { "ecall", native, "$slot", "$addop", "$store", "$sign", "$e", "_", "$val", site = "publish" }
end

-- The watcher's program (the HOST's `programs` entry).
function M.program()
    local entries = M.entries()
    local vars = {
        { "self", "ecs.EntityId" }, { "e", "ecs.EntityId" }, { "ttype", "ecs.TargetType" },
        { "parried", "bool" }, { "immune", "bool" },
        { "acat", "impact.AttackCategoryMask" },
        { "other", "impact.AttackCategoryMask", u8 = 0x10 },   -- Other: damage-over-time ticks
        { "all", "bool" },                                      -- 0: any of the mask
        { "hroot", "ecs.EntityId" }, { "troot", "ecs.EntityId" },
        { "health", "sint32" },
        { "hidx", "uint32" }, { "htick", "uint32" },
        { "gone", "bool" },
        { "slot", "AttributeReference", guid = M.SLOT },
        { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },
        { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
        { "store", "float32" }, { "sign", "bool" }, { "val", "float32" },
        { "applied", "bool" },
        { "tr", "WorldTransform" },
        { "fac", "bool", u8 = 1 }, { "lvl", "bool", u8 = 1 }, { "desp", "bool", u8 = 0 },
        { "brk", "bool", u8 = 0 },   -- hierarchy kept: the spawn is rooted in the player (it reads the hand-off from its root)
        { "one", "float32", hex = "0000803f" },
        { "dset", "impact.DamageSetup" },   -- "buff" entries' setup (Explosion = the dealt damage)
    }
    for i, x in ipairs(entries) do
        vars[#vars + 1] = { "mark" .. i, "BuffTypeReference", guid = x.marker }
        if x.kind == "buff" then
            vars[#vars + 1] = { "buf" .. i, "BuffTypeReference", guid = assert(x.buff, "hit_watcher: entry " .. x.name .. " has no buff") }
            vars[#vars + 1] = { "life" .. i, "Time", ns = assert(x.life_ns, "hit_watcher: entry " .. x.name .. " has no life_ns") }
        else
            vars[#vars + 1] = { "tpl" .. i, "ecs.TemplateReference", guid = assert(x.template, "hit_watcher: entry " .. x.name .. " has no template") }
            if x.lift then vars[#vars + 1] = { "lift" .. i, "float3", hex = x.lift } end
        end
    end
    -- the raised transform for entries with `lift` (as the mixes' `lift`, lib/elemental_effects.lua)
    vars[#vars + 1] = { "xtr", "WorldTransform" }
    local code = {
        { "ecall", "getSelf", "$self" }, { "pop" },
        { "ecall", "getLockedTarget", "$e", "$ttype", "$self" }, { "pop" },   -- the holder (the player)
        "frame:",
        { "iconst0" }, { "gstore", "$hidx" },
        "hnext:",
        hit_event(), { "brf", "idle" },
        { "ecall", "isSameEntity", "$hroot", "$e" }, { "brf", "hnext" },
        { "ecall", "hasAttackCategory", "$other", "$all", "$acat" }, { "brt", "hnext" },
        { "gload", "$parried" }, { "brt", "hnext" },
        { "gload", "$immune" }, { "brt", "hnext" },
    }
    local function add(...) for _, x in ipairs({ ... }) do code[#code + 1] = x end end
    for i, x in ipairs(entries) do
        -- entry `x.name`: its marker on the hit enemy -> used up (unless `keep`), then by kind
        local skip = "skip" .. i
        add({ "ecall", "hasBuff", "$mark" .. i, "$troot" }, { "brf", skip })
        if not x.keep then add({ "ecall", "removeBuff", "$gone", "$mark" .. i, "$troot" }, { "pop" }) end
        if x.kind == "buff" then
            -- createDamageSetup(out, Cut, Pierce, Blunt, Fire, Ice, Fog, Lightning, Healing, Poison, Wood, Stone, Metal, Explosion)
            local cds = { "ecall", "createDamageSetup", "$dset" }
            for s = 1, 13 do cds[#cds + 1] = s == 13 and "$health" or "_" end
            add(cds, { "pop" })
            add({ "ecall", "applyBuff", "$buf" .. i, "$troot", "$dset", "_", "$life" .. i }, { "pop" })
        else
            add({ "gload", "$applied" }, { "brf", "fresh" .. i })
            add(publish("revertApplyAttributeValue"), { "pop" })
            add("fresh" .. i .. ":")
            add({ "ecall", "mul", "$val", "$mulop", "$health", "$one" }, { "pop" })   -- sint32 -> float, the raw dealt damage
            add({ "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" })
            add(publish("applyAttributeValue"), { "pop" })
            add({ "iconst1" }, { "gstore", "$applied" })
            add({ "ecall", "getTransform", "$tr", "_", "$troot" }, { "pop" })
            local at = "$tr"
            if x.lift then
                add({ "ecall", "applyOffset", "$xtr", "$tr", "$lift" .. i, "_", "_" }, { "pop" })
                at = "$xtr"
            end
            add({ "ecall", "spawnEntity", "_", "$brk", "$desp", "$lvl", "$fac", "$tpl" .. i, at, "_", "_", "_", "_", "_", "_" },
                { "pop" })
        end
        add(skip .. ":")
    end
    add({ "br", "hnext" }, "idle:", { "rvm" }, { "br", "frame" }, { "halt" })
    return {
        name = M.NAME,
        template = PROGRAM_STRUCT,
        source = {
            vars = vars,
            code = code,
            shutdown = {
                { "gload", "$applied" }, { "brf", "done" },
                publish("revertApplyAttributeValue"), { "pop" },
                "done:",
                { "halt" },
            },
        },
    }
end

-- The watcher's buff record (the HOST's `extra_buffs` entry): hidden, on the player, not saved.
function M.extra_buff()
    return {
        name = M.NAME,
        base_id = BLOOD_MAGIC_COOLDOWN_BUFF,
        slot = "Buff",
        hidden = true,
        name_text = "Flameborn Skills hit watcher",
        description = "Watches your hits for Flameborn Skills.",
        lifetime_ns = M.LIFE_NS,
        apply_type = "ResetTime",
        hide_duration = true,
        saved = false,
        program_own = M.NAME,
        configs = {},
    }
end

-- The keeper: the `program` of a node with an entry (time-gated).
function M.node_program()
    return {
        template = PROGRAM_STRUCT,
        source = {
            vars = {
                { "root", "ecs.EntityId" },
                { "watch", "BuffTypeReference", guid = M.BUFF },
                { "life", "Time", ns = M.LIFE_NS },
                { "keep", "Time", ns = KEEP_NS },
                { "next", "Time" },
                { "gone", "bool" },
            },
            code = {
                { "ecall", "getRoot", "$root" }, { "pop" },
                "frame:",
                { "gload", "$next" }, { "ltime" }, { "ileq" }, { "brf", "idle" },
                { "ltime" }, { "gload", "$keep" }, { "iadd" }, { "gstore", "$next" },
                { "ecall", "hasBuff", "$watch", "$root" }, { "brt", "idle" },
                { "ecall", "applyBuff", "$watch", "$root", "_", "_", "$life" }, { "pop" },
                "idle:",
                { "rvm" },
                { "br", "frame" },
                { "halt" },
            },
            shutdown = {
                { "ecall", "removeBuff", "$gone", "$watch", "$root" }, { "pop" },
                { "halt" },
            },
        },
    }
end

return M
