-- PREGAME helper: Point Blank (skills/point_blank.lua) and Artillery (skills/artillery.lua)
-- scale an arrow hit's damage by distance, and the splinters of its burst too.
-- Docs: docs/flameborn-skills/skills/point-blank-artillery.md
--
-- The distance: from the shooter's position (feet) when the hit happens to the hit point (3D); the same as the DLL damage log's `dist`.
-- The splinters carry the factor too: the burst cannot see the arrow's launch point, but it can read the shooter, so arrow and burst both measure from the shooter;
-- they agree at the band edges. (Not from the arrow's first frame: a launch splice measured a hit at 16.5 m on the log
-- as under 15 m.)
--
-- M.factor_code(target, pos, root): Artillery owned (it wins when both are) or Point Blank owned -> d = |pos - shooter| ->
--        d <= 10 m:  Point Blank x1.25, Artillery x0.75
--        10 m - 15 m: x1 (nothing)
--        d > 15 m:   Point Blank x0.75, Artillery x1.25
--    -> target x factor. Mutually exclusive: Artillery takes precedence if both are owned. Nothing else runs without a node.
-- Users:
--   * the arrow programs (M.add, from Splinter Shot's / Arrow Burst's patches: a template runs one program, so the code goes into
--     their copies): target mul2 (variation x AttackMod, applyDamage's attack modifier), pos the collision position.
--   * the burst grid (lib/arrow_burst_code.lua M.patches, M.burst_code): target $am (the splinter's AttackMod), pos the burst's
--     own position (spawned at the hit), root $#29 (its GetRoot: the shooter). Once per burst.
-- Floats are compared as their bit patterns (non-negative floats order like their bits; lib/arrow_burst_code.lua does the same).
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): data only; per
-- arrow hit and per burst one or two node checks, the distance math only for an owner; nothing per frame.
local ids = require("lib.ids")

local M = {}

M.NEAR_MAX = 10.0
M.FAR_MIN = 15.0
local NEAR_MAX_BITS = 0x41200000   -- 10.0
local FAR_MIN_BITS = 0x41700000    -- 15.0
local UP_BITS = 0x3FA00000         -- 1.25
local DOWN_BITS = 0x3F400000       -- 0.75

-- Per program: where the damage splice goes (the word after mul2's `pop`), mul2::result, the hit position, and the shooter's
-- root (nil: the program has none, the code reads its own). Words and variables from the disassembly (dumper ammo_programs.jsonl,
-- docs/tools/impact_dis.ps1); `checks` guard them.
M.PROGRAMS = {
    -- regular arrows (and the eternal Fire / Ice / Lightning arrows): mul2 @132, pop @135; $#39 mul2::result, $#27 ForEach::position,
    -- $#32 GetRoot (applyDamage's attacker)
    shot = { at = 136, mul2 = "$#39", pos = "$#27", root = "$#32",
        checks = { { word = 132, value = 19 }, { word = 135, value = 27 }, { word = 136, value = 12 }, { word = 131, value = 4294901799 } } },
    -- bone arrows: mul2 @149, pop @152; $#11 mul2::result, $#1 ForEach::position, $#17 GetRoot
    bone = { at = 153, mul2 = "$#11", pos = "$#1", root = "$#17",
        checks = { { word = 149, value = 19 }, { word = 152, value = 27 }, { word = 153, value = 12 }, { word = 148, value = 4294901771 } } },
    -- poison arrows: mul2 @142, pop @145; $#31 mul2::result, $#13 ForEach::position; no GetRoot (GetParent is applyDamage's attacker)
    poison = { at = 146, mul2 = "$#31", pos = "$#13", root = nil,
        checks = { { word = 142, value = 19 }, { word = 145, value = 27 }, { word = 146, value = 12 }, { word = 141, value = 4294901791 } } },
}

-- target x the band factor; `pos` the hit point, `root` the shooter (nil: getRoot here). Labels are local to one splice / insert.
function M.factor_code(target, pos, root)
    local c = {}
    if not root then
        c[#c + 1] = { "ecall", "getRoot", "$rl_root" }; c[#c + 1] = { "pop" }
        root = "$rl_root"
    end
    local rest = {
        { "ecall", "IsSkillUnlocked", "$rl_art", root }, { "brt", "art" },
        { "ecall", "IsSkillUnlocked", "$rl_pb", root }, { "brf", "done" },
        -- Point Blank: near up, far down
        { "gload", "$rl_up" }, { "gstore", "$rl_near" }, { "gload", "$rl_down" }, { "gstore", "$rl_far" }, { "br", "dist" },
        -- Artillery (wins when both are owned): near down, far up
        "art:", { "gload", "$rl_down" }, { "gstore", "$rl_near" }, { "gload", "$rl_up" }, { "gstore", "$rl_far" },
        "dist:",
        { "ecall", "getTransform", "_", "$rl_from", root }, { "pop" },                -- the shooter's feet, now
        { "ecall", "add", "$rl_d", "$rl_subop", pos, "$rl_from" }, { "pop" },        -- hit - shooter
        { "ecall", "getLength", "$rl_len", "$rl_d" }, { "pop" },
        { "gload", "$rl_len" }, { "gload", "$rl_nearmax" }, { "ileq" }, { "brt", "near" },   -- len <= 10
        { "gload", "$rl_len" }, { "gload", "$rl_farmin" }, { "ileq" }, { "brt", "done" },    -- len <= 15: nothing
        { "ecall", "mul", target, "$rl_mulop", target, "$rl_far" }, { "pop" }, { "br", "done" },
        "near:", { "ecall", "mul", target, "$rl_mulop", target, "$rl_near" }, { "pop" },
        "done:",
    }
    for _, x in ipairs(rest) do c[#c + 1] = x end
    return c
end

-- The burst's part: its own position (spawned at the hit), then the factor on $am. Appended to the burst grid's
-- insert, after the tier scaling (lib/arrow_burst_code.lua).
function M.burst_code()
    local c = {
        { "ecall", "getSelf", "$rl_self" }, { "pop" },
        { "ecall", "getTransform", "_", "$rl_here", "$rl_self" }, { "pop" },
    }
    for _, x in ipairs(M.factor_code("$am", "$rl_here", "$#29")) do c[#c + 1] = x end
    return c
end

-- Adds the splice, its guard words and variables to an existing arrow patch spec of program `name` ("shot", "bone", "poison").
-- Called by the skills that own the arrow patches (Splinter Shot, Arrow Burst).
function M.add(patch, name)
    local p = assert(M.PROGRAMS[name], "arrow_range_code: unknown program " .. tostring(name))
    patch.splices = patch.splices or {}
    patch.splices[#patch.splices + 1] = { at = p.at, remove = 0, code = M.factor_code(p.mul2, p.pos, p.root) }
    patch.checks = patch.checks or {}
    for _, c in ipairs(p.checks) do patch.checks[#patch.checks + 1] = c end
    patch.vars = patch.vars or {}
    for _, v in ipairs(M.vars()) do patch.vars[#patch.vars + 1] = v end
    return patch
end

-- The variables (prefix rl_: no clash with the burst code's names).
function M.vars()
    return {
        { "rl_self", "ecs.EntityId" },
        { "rl_root", "ecs.EntityId" },
        { "rl_from", "float3" },
        { "rl_here", "float3" },
        { "rl_d", "float3" },
        { "rl_len", "float32" },
        { "rl_near", "float32" },
        { "rl_far", "float32" },
        { "rl_up", "float32", u32 = UP_BITS },
        { "rl_down", "float32", u32 = DOWN_BITS },
        { "rl_nearmax", "float32", u32 = NEAR_MAX_BITS },
        { "rl_farmin", "float32", u32 = FAR_MIN_BITS },
        { "rl_subop", "impact_nodes.ValuesMathOperator", u8 = 1 },   -- Sub
        { "rl_mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },   -- Mul
        { "rl_pb", "skilltree_nodes.NodeReference", guid = ids.node_guid("point_blank") },
        { "rl_art", "skilltree_nodes.NodeReference", guid = ids.node_guid("artillery") },
    }
end

return M
