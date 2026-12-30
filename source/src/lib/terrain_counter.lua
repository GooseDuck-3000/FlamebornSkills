-- Terrain counter (shared by Marshwalker and Snowwalker: one node per terrain, more terrains may come with a DLC): a node program that cancels part of the movement penalty of the terrain debuff the player stands in.
-- Mechanic: docs/mechanics/buffs-and-attributes.md ("Terrain debuffs"). Skills: docs/flameborn-skills/skills/marshwalker.md, docs/flameborn-skills/skills/snowwalker.md.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): runs only for
-- owners, in the game's VM, every 100 ms; no Lua, no DLL.
--
-- The program: every 100 ms, the first listed terrain buff the player has (hasBuff; the game has one terrain slot, so at most one
-- is active) sets the wanted counter: PER_LEVEL x the node's level (the share of the slowdown removed) x PENALTY (0 = no terrain). When it changes: revert the old counter, apply the new one (Add on the node's
-- attribute config 921759303, Movement_Mod). Shutdown (respec, death, world exit): revert. Floats are compared by their bits.
-- Every listed debuff has a penalty of -0.5, so one counter fits all.
-- The node must clone Rebound (2166505620) with M.configs(): 921759303 -> Movement_Mod, 168593383 = the share per level, so the tooltips' %k shows 25 / 50 / 75 %.
local M = {}

M.MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
M.REBOUND = 2166505620
M.PER_LEVEL = 0.25       -- of the slowdown, per level
local PENALTY = "0000003f"   -- 0.5f (little endian): what every listed debuff takes off Movement_Mod

-- The node configs every terrain node needs.
function M.configs()
    return {
        { config_id = 921759303, attribute = M.MOVEMENT_MOD },   -- Attribute (Rebound's own config)
        { config_id = 168593383, scale_factor = M.PER_LEVEL },   -- Value: 0.25 / 0.5 / 0.75
    }
end

local function change(native)
    return { "ecall", native, "$attr", "$op", "$store", "$sign", "$root", "_", "$val", site = "change" }
end

-- terrain: { { buff id (comment only), buff GUID }, ... }
-- Returns a fresh `program` table (the build fills GUID placeholders in place, so every node gets its own).
function M.program(terrain)
    local vars = {
        { "root", "ecs.EntityId" },
        { "wait", "Time", ns = 100000000 },
        { "active", "bool" },                             -- 1 while a counter is applied
        { "want", "float32" },                            -- counter for the current terrain debuff (0 = none)
        { "share", "float32", config = 168593383 },        -- the share of the slowdown removed at the node's level
        { "penalty", "float32", hex = PENALTY },
        { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },   -- 2 = Mul
        { "attr", "AttributeReference", config = 921759303 },
        { "val", "float32" },                             -- the counter applied now (0 = none)
        { "op", "impact_nodes.ValuesMathOperator" },      -- 0 = Add
        { "store", "float32" },
        { "sign", "bool" },
    }
    local code = {
        { "ecall", "getRoot", "$root" }, { "pop" },
        "loop:",
        { "iconst0" }, { "gstore", "$want" },
    }
    for i, t in ipairs(terrain) do
        vars[#vars + 1] = { "b" .. i, "BuffTypeReference", guid = t[2] }
        code[#code + 1] = { "ecall", "hasBuff", "$b" .. i, "$root" }
        code[#code + 1] = { "brf", "n" .. i }
        code[#code + 1] = { "ecall", "mul", "$want", "$mulop", "$share", "$penalty" }
        code[#code + 1] = { "pop" }
        code[#code + 1] = { "br", "decide" }
        code[#code + 1] = "n" .. i .. ":"
    end
    local rest = {
        "decide:",
        { "gload", "$want" }, { "gload", "$val" }, { "ieq" }, { "brt", "wait" },   -- unchanged
        { "gload", "$active" }, { "brf", "set" },
        change("revertApplyAttributeValue"), { "pop" },
        { "iconst0" }, { "gstore", "$active" },
        "set:",
        { "gload", "$want" }, { "gstore", "$val" },
        { "gload", "$want" }, { "brf", "wait" },          -- no terrain debuff: nothing to apply
        { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },   -- fresh scratch
        change("applyAttributeValue"), { "pop" },
        { "iconst1" }, { "gstore", "$active" },
        "wait:",
        { "gload", "$wait" }, { "ltime" }, { "iadd" },
        "tick:",
        { "dup" }, { "ltime" }, { "ileq" }, { "brt", "go" }, { "rvm" }, { "br", "tick" },
        "go:",
        { "pop" },
        { "br", "loop" },
        { "halt" },
    }
    for _, c in ipairs(rest) do code[#code + 1] = c end
    return {
        template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Rebound's, as Fresh Air)
        source = {
            vars = vars,
            code = code,
            shutdown = {
                { "gload", "$active" }, { "brf", "done" },
                change("revertApplyAttributeValue"), { "pop" },
                "done:",
                { "halt" },
            },
        },
    }
end

return M
