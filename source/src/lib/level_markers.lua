-- PREGAME data: a node's level for programs that cannot read it (an entity the player spawned, another node). Used by Sapper
-- (skills/sapper.lua) and Pocket Bombs (skills/echoing_throwables.lua). VERIFIED with Sapper.
--
-- A program reads only its own node's config, so the node announces its level: its own program keeps one hidden buff on the player,
-- "lvl<N>" for the current level (3 s, renewed every second), and removes the others; shutdown (refund, death, world exit)
-- removes all. The other program asks hasBuff(M.guid(slug, N), <the player>). Levels 1 to 3.
-- The node needs M.config(per_level) and M.program(per_level) with the same value: its config 168593383 holds per_level x level, so the
-- tooltip's %k can show it, and the program tells the levels apart by it.
-- Docs: docs/mechanics/impact-programs.md#4-one-nodes-level-read-by-another-nodes-program-rat-mischief--rat-king
local ids = require("lib.ids")

local M = {}

M.LEVELS = 3
function M.config(per_level) return { config_id = 168593383, scale_factor = per_level } end

local MARK_BASE = 3284170290       -- Blood Magic's cooldown record: a plain hidden marker base
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MARK_NS = 3000000000         -- renewed every second

function M.guid(slug, level) return ids.guid_for(slug .. ":lvl" .. level .. ":buff") end   -- as build/buffs.lua names extra_buffs

-- The node's `extra_buffs`.
function M.buffs(title)
    local list = {}
    for level = 1, M.LEVELS do
        list[level] = {
            name = "lvl" .. level, name_text = title .. " " .. level,
            description = title .. " level " .. level .. " (hidden marker).",
            base_id = MARK_BASE, slot = "Buff",
            lifetime_ns = MARK_NS, hidden = true, saved = false,
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = "75f222d4-8cb9-4e4b-bb99-73f692d78f07" },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = "57069383-e483-461b-bd7f-8f44c18e6391" },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        }
    end
    return list
end

local function remove(l) return { { "ecall", "removeBuff", "$gone", "$m" .. l, "$root" }, { "pop" } } end
local function concat(...)
    local out = {}
    for _, part in ipairs({ ... }) do for _, x in ipairs(part) do out[#out + 1] = x end end
    return out
end

-- The node's `program` (a fresh table: the build fills its GUID placeholders in place).
function M.program(per_level)
    local function bits(x) return (string.unpack("<I4", string.pack("<f", x))) end
    return {
        template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Silent Stride's / Rebound's)
        source = {
            vars = {
                { "root", "ecs.EntityId" },
                { "lvl", "float32", config = 168593383 },
                { "th2", "float32", u32 = bits(1.5 * per_level) },   -- below = level 1
                { "th3", "float32", u32 = bits(2.5 * per_level) },   -- below = level 2
                { "ltop", "impact_nodes.ValuesCompareOperator", u8 = 1 },   -- less than
                { "m1", "BuffTypeReference", guid = "buff:lvl1" },
                { "m2", "BuffTypeReference", guid = "buff:lvl2" },
                { "m3", "BuffTypeReference", guid = "buff:lvl3" },
                { "life", "Time", ns = MARK_NS },
                { "wait", "Time", ns = 1000000000 },
                { "gone", "bool" },
            },
            code = concat({
                { "ecall", "getRoot", "$root" }, { "pop" },
                "loop:",
                { "ecall", "equal", "$ltop", "$lvl", "$th2" }, { "brt", "l1" },
                { "ecall", "equal", "$ltop", "$lvl", "$th3" }, { "brt", "l2" },
                { "ecall", "applyBuff", "$m3", "$root", "_", "_", "$life" }, { "pop" },
            }, remove(1), remove(2), { { "br", "wait" },
                "l2:",
                { "ecall", "applyBuff", "$m2", "$root", "_", "_", "$life" }, { "pop" },
            }, remove(1), remove(3), { { "br", "wait" },
                "l1:",
                { "ecall", "applyBuff", "$m1", "$root", "_", "_", "$life" }, { "pop" },
            }, remove(2), remove(3), {
                "wait:",
                { "gload", "$wait" }, { "ltime" }, { "iadd" },
                "tick:",
                { "dup" }, { "ltime" }, { "ileq" }, { "brt", "go" }, { "rvm" }, { "br", "tick" },
                "go:",
                { "pop" },
                { "br", "loop" },
                { "halt" },
            }),
            shutdown = concat(remove(1), remove(2), remove(3), { { "halt" } }),
        },
    }
end

return M
