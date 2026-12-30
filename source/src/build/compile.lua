-- Collects every operation for build/apply.lua, in this order of files:
--   1. skills (and test skills): one add_node per skill that has a `node` AND is placed by the active layout (below);
--      a skill file's own `ops` (vanilla changes: texts, configs, programs)
--   2. tuning/vanilla.lua: editor-owned edits to vanilla nodes, in both layers
--   3. the active layout (docs/flameborn-skills/editor.md "Layers"), editor-owned:
--        "Load test skills" on:  tuning/test_layout.lua  (the test roots, our skills on the side of the tree, their links)
--        "Load test skills" off: tuning/layout.lua       (the shipped tree: our skills' positions and links)
-- A skill is placed when the active layout moves it (or makes it, add_node). An unplaced skill is not built, and layout
-- ops naming it (move / set_class / link / unlink) are dropped: a link waits until both its ends are placed. Positions and links live
-- only in the layout files; a skill file's node x / y / links are ignored (warned).
-- apply.lua then sorts all operations by kind (see its ORDER), so file order only matters within a kind.
local skills = require("lib.skills")
local log = require("lib.log")

local M = {}

local function add_node_op(skill)
    local op = { op = "add_node", slug = skill.slug }
    for k, v in pairs(skill.node) do op[k] = v end
    op.x, op.y, op.links = nil, nil, nil
    return op
end

local function ops_of(name)
    local d = skills.optional("tuning." .. name)
    if type(d) == "table" and type(d.ops) == "table" then return d.ops end
    return {}
end

local function join(list, max)
    if #list <= max then return table.concat(list, ", ") end
    local head = {}
    for i = 1, max do head[i] = list[i] end
    return table.concat(head, ", ") .. string.format(" and %d more", #list - max)
end

function M.files(with_test)
    local layout_name = with_test and "test_layout" or "layout"
    local layout = {}
    for _, o in ipairs(ops_of(layout_name)) do
        -- `test = true` (an editor mark) only counts with test skills on
        if type(o) == "table" and (with_test or not o.test) then layout[#layout + 1] = o end
    end
    local placed = {}
    for _, o in ipairs(layout) do
        if o.op == "add_node" and type(o.slug) == "string" then placed[o.slug] = true end
        if o.op == "move" and type(o.node) == "string" then placed[o.node] = true end
    end

    local ops, built, unplaced, stale = {}, {}, {}, {}
    for _, s in ipairs(skills.load(with_test)) do
        if type(s.node) == "table" then
            if s.node.x or s.node.y or s.node.links then stale[#stale + 1] = s.slug end
            if placed[s.slug] then
                ops[#ops + 1] = add_node_op(s)
                built[s.slug] = true
            else
                unplaced[#unplaced + 1] = s.slug
            end
        end
        -- A skill file's own operations (vanilla changes: v_*.lua).
        if type(s.ops) == "table" then for _, o in ipairs(s.ops) do ops[#ops + 1] = o end end
    end
    for _, o in ipairs(layout) do
        if o.op == "add_node" and type(o.slug) == "string" then built[o.slug] = true end
    end

    -- Drop ops that name a skill that is not built (by slug; a number is a vanilla node and always there).
    local function ok(r) return type(r) ~= "string" or built[r] == true end
    local function keep(list)
        local out, dropped = {}, 0
        for _, o in ipairs(list) do
            if (o.op == "move" or o.op == "set_class" or o.op == "link" or o.op == "unlink") and not (ok(o.node) and ok(o.a) and ok(o.b)) then
                dropped = dropped + 1
            else
                out[#out + 1] = o
            end
        end
        return out, dropped
    end
    local layout_kept, dropped = keep(layout)

    local n_built = 0
    for _ in pairs(built) do n_built = n_built + 1 end
    log.info(string.format("layout: tuning/%s.lua (%s), %d node(s) placed, %d skill(s) not placed%s",
        layout_name, with_test and "test skills on" or "shipped tree", n_built, #unplaced,
        dropped > 0 and string.format(", %d op(s) waiting for an unplaced skill", dropped) or ""))
    if #unplaced > 0 then
        if with_test then
            log.err("not in tuning/test_layout.lua, so not built (add a move and a link from the canvas root): " .. join(unplaced, 12))
        else
            log.info("not placed in tuning/layout.lua, so not built: " .. join(unplaced, 12))
        end
    end
    if #stale > 0 then
        log.info("skill files with x / y / links (ignored since core 0.187.0; positions live in the layout files): " .. join(stale, 12))
    end

    local out = { { name = "skills", ops = ops } }
    local van = ops_of("vanilla")
    if #van > 0 then out[#out + 1] = { name = "tuning/vanilla", ops = van } end
    out[#out + 1] = { name = "tuning/" .. layout_name, ops = layout_kept }
    return out
end

return M
