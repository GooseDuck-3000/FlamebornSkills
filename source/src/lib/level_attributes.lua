-- A node program that holds attribute bonuses scaled by the node's level, for as long as the node is owned (and, with `gate`,
-- only while one of our C# natives answers yes for the player). Used by the vanilla reworks v_barbarians_path, v_titan_edge
-- and v_fishermans_resolve, in place of the vanilla one-attribute program 9781b46d.
--
-- How: the node's value config (168593383, float32: the value per level x level) is compared with the value applied, 4 times
-- a second with a gate, else once; on a change the old bonus is reverted and the new one applied (Add). Shutdown (respec,
-- death, world exit) reverts. Each attribute has its own call site and scratch, zeroed before every apply.
-- M.program{ attributes = { { guid = .., factor = <x the node's value> } or { guid = .., steps = { <sint32 at level 1>, .. },
--   per_level = <the node's value per level> } }, gate = "<native>" }
-- `steps` are whole numbers for a sint32 attribute; levels above the last step keep it.
-- Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): owners only,
-- in the game's VM, one compare per poll.
local M = {}

M.VALUE = 168593383
M.VANILLA_PROGRAM = "9781b46d-d823-4d49-a488-1f9eb99623db"

local function float_bits(x) return (string.unpack("<I4", string.pack("<f", x))) end
local function float_hex(x) return (string.pack("<f", x):gsub(".", function(c) return string.format("%02x", c:byte()) end)) end

function M.program(spec)
    local vars = {
        { "root", "ecs.EntityId" },
        { "wait", "Time", ns = spec.gate and 250000000 or 1000000000 },
        { "val", "float32", config = M.VALUE },
        { "want", "float32" },
        { "was", "float32" },                          -- the node value applied now; 0 = nothing applied
        { "op", "impact_nodes.ValuesMathOperator" },   -- 0 = Add
        { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
    }
    local code, revert = {}, {}
    local function add(...) for _, ins in ipairs({ ... }) do code[#code + 1] = ins end end
    local function change(native, n)
        return { "ecall", native, "$attr" .. n, "$op", "$store" .. n, "$sign" .. n, "$root", "_", "$amount" .. n, site = "attr" .. n }
    end
    for n, a in ipairs(spec.attributes) do
        local kind = a.steps and "sint32" or "float32"
        vars[#vars + 1] = { "attr" .. n, "AttributeReference", guid = a.guid }
        vars[#vars + 1] = { "amount" .. n, kind }
        vars[#vars + 1] = { "store" .. n, kind }
        vars[#vars + 1] = { "sign" .. n, "bool" }
        if a.steps then
            for l, v in ipairs(a.steps) do vars[#vars + 1] = { "step" .. n .. "_" .. l, "sint32", u32 = v } end
        else
            vars[#vars + 1] = { "factor" .. n, "float32", hex = float_hex(a.factor) }
        end
        revert[#revert + 1] = change("revertApplyAttributeValue", n)
        revert[#revert + 1] = { "pop" }
    end

    add({ "ecall", "getRoot", "$root" }, { "pop" }, "loop:")
    add({ "gload", "$val" }, { "gstore", "$want" })
    if spec.gate then
        add({ "ecall", spec.gate, "$root" }, { "brt", "compare" }, { "iconst0" }, { "gstore", "$want" })
    end
    add("compare:", { "gload", "$want" }, { "gload", "$was" }, { "ieq" }, { "brt", "wait" })
    add({ "gload", "$was" }, { "brf", "apply" })
    add(table.unpack(revert))
    add("apply:", { "gload", "$want" }, { "gstore", "$was" }, { "gload", "$was" }, { "brf", "wait" })
    for n, a in ipairs(spec.attributes) do
        if a.steps then
            for l = 1, #a.steps do
                add({ "gload", "$step" .. n .. "_" .. l }, { "gstore", "$amount" .. n })
                -- below the middle to the next level: this step (positive floats order like integers)
                if l < #a.steps then
                    add({ "gload", "$was" }, { "iconst", float_bits((l + 0.5) * a.per_level) }, { "ilt" }, { "brt", "picked" .. n })
                end
            end
            add("picked" .. n .. ":")
        else
            add({ "ecall", "mul", "$amount" .. n, "$mulop", "$was", "$factor" .. n }, { "pop" })
        end
        add({ "iconst0" }, { "gstore", "$store" .. n }, { "iconst0" }, { "gstore", "$sign" .. n })
        add(change("applyAttributeValue", n), { "pop" })
    end
    add("wait:", { "gload", "$wait" }, { "ltime" }, { "iadd" },
        "tick:", { "dup" }, { "ltime" }, { "ileq" }, { "brt", "go" }, { "rvm" }, { "br", "tick" },
        "go:", { "pop" }, { "br", "loop" }, { "halt" })

    local shutdown = { { "gload", "$was" }, { "brf", "done" } }
    for _, ins in ipairs(revert) do shutdown[#shutdown + 1] = ins end
    shutdown[#shutdown + 1] = "done:"
    shutdown[#shutdown + 1] = { "halt" }
    return { template = M.VANILLA_PROGRAM, replaces = M.VANILLA_PROGRAM, source = { vars = vars, code = code, shutdown = shutdown } }
end

return M
