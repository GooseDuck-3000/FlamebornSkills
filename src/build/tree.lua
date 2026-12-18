-- Skill tree access. Native arrays are fixed-size windows: to grow one, a Lua table is
-- assigned to the field. Any node/link reference taken before a swap is stale afterwards,
-- so the helpers below re-find by id.
local M = {}

function M.open()
    local trees = game.assets.get_resources_by_type("keen::SkillTreeResource")
    assert(#trees == 1, "Expected one skill tree; game version may be unsupported")
    local t = { res = trees[1] }
    t.data = t.res.data
    return t
end
function M.commit(t) t.res.data = t.data end

local function listof(arr) local l = {}; for _, v in ipairs(arr) do l[#l + 1] = v end; return l end

-- Plain-data index for the layout phases. Every native element read takes a Lua reference, and in
-- pregame none is ever freed (docs/mechanics/lua-runtime.md#facts, Fact 1): scanning the 319 nodes / 381 links for
-- every move, link and unlink cost ~3,500 references per link and ~2,500 per unlink, and the shipped layout (147 links,
-- 72 unlinks) ran the shared pool out ("out of auxiliary stack space", the whole startup rolled back; docs/mechanics/lua-runtime.md#pitfalls).
-- M.index(t) reads both arrays once into plain numbers; while it is on, find_node fetches by position, link and unlink
-- change only the index and the nodes' own link lists, and M.flush_links(t) writes the links array once.
-- Start it only when no node id changes any more (add_node renames its clone after appending it: move phase on).
function M.index(t)
    local ix = { node = {}, link = {}, pair = {}, added = {}, dirty = false }
    for i, n in ipairs(t.data.nodes) do ix.node[n.id.value] = i end
    for _, l in ipairs(t.data.links) do
        local id, s, e = l.id.value, l.sourceNode.value, l.targetNode.value
        ix.link[id] = { s = s, e = e }
        ix.pair[s] = ix.pair[s] or {}
        ix.pair[s][e] = id
    end
    t.ix = ix
end
-- Link id between a and b in the index (either direction), or nil.
local function ix_between(ix, a, b)
    local id = ix.pair[a] and ix.pair[a][b]
    if id == nil then id = ix.pair[b] and ix.pair[b][a] end
    return id
end
local function ix_drop(ix, id)
    local l = ix.link[id]
    if not l then return end
    if ix.pair[l.s] then ix.pair[l.s][l.e] = nil end
    ix.link[id] = nil
end

function M.find_node(t, id)
    if t.ix then
        local i = t.ix.node[id]
        return i and t.data.nodes[i] or nil
    end
    for _, n in ipairs(t.data.nodes) do if n.id.value == id then return n end end
end
function M.find_link(t, id)
    for _, l in ipairs(t.data.links) do if l.id.value == id then return l end end
end
function M.link_between(t, a, b)
    for _, l in ipairs(t.data.links) do
        local s, e = l.sourceNode.value, l.targetNode.value
        if (s == a and e == b) or (s == b and e == a) then return l end
    end
end

-- Append a copy of `node` (any existing node) and return the stored element.
function M.append_node(t, node)
    assert(not t.ix, "append_node while the layout index is on")
    local list = listof(t.data.nodes)
    list[#list + 1] = node
    t.data.nodes = list
    return t.data.nodes[#t.data.nodes]
end
function M.append_link(t, template)
    local list = listof(t.data.links)
    list[#list + 1] = template
    t.data.links = list
    return t.data.links[#t.data.links]
end

local function hashlist(vals)
    local out = {}
    for _, v in ipairs(vals) do out[#out + 1] = { value = v } end
    return out
end
local function ids_of(arr) local r = {}; for _, h in ipairs(arr) do r[#r + 1] = h.value end; return r end

local function add_id(node, field, id)
    local cur = ids_of(node[field])
    for _, v in ipairs(cur) do if v == id then return end end
    cur[#cur + 1] = id
    node[field] = hashlist(cur)
end
local function drop_id(node, field, id)
    local cur, keep = ids_of(node[field]), {}
    for _, v in ipairs(cur) do if v ~= id then keep[#keep + 1] = v end end
    node[field] = hashlist(keep)
end

-- Undirected link between two existing nodes. Returns link id, or nil + reason.
function M.link(t, a, b, link_id)
    local ix = t.ix
    if ix then
        if ix_between(ix, a, b) ~= nil then return nil, "already linked" end
        if ix.link[link_id] then return nil, "link id collision " .. tostring(link_id) end
        local na, nb = M.find_node(t, a), M.find_node(t, b)
        if not (na and nb) then return nil, "node vanished" end
        ix.link[link_id] = { s = a, e = b }
        ix.pair[a] = ix.pair[a] or {}
        ix.pair[a][b] = link_id
        ix.added[link_id] = true
        ix.dirty = true
        add_id(na, "outgoingLinks", link_id)
        add_id(nb, "incomingLinks", link_id)
        return link_id
    end
    if M.link_between(t, a, b) then return nil, "already linked" end
    if M.find_link(t, link_id) then return nil, "link id collision " .. tostring(link_id) end
    local tmpl = t.data.links[1]
    if not tmpl then return nil, "no template link available" end
    local l = M.append_link(t, tmpl)
    l.id.value = link_id
    l.sourceNode.value = a
    l.targetNode.value = b
    l.isBidirectional = false
    local na, nb = M.find_node(t, a), M.find_node(t, b)
    if not (na and nb) then return nil, "node vanished" end
    add_id(na, "outgoingLinks", link_id)
    add_id(nb, "incomingLinks", link_id)
    return link_id
end

-- Remove the link between a and b, however stored. Rebuilds the links array without it.
function M.unlink(t, a, b)
    local ix = t.ix
    if ix then
        local id = ix_between(ix, a, b)
        if id == nil then return nil, "not linked" end
        ix_drop(ix, id)
        ix.added[id] = nil
        ix.dirty = true
        for _, x in ipairs({ a, b }) do
            local n = M.find_node(t, x)
            if n then
                drop_id(n, "incomingLinks", id)
                drop_id(n, "outgoingLinks", id)
            end
        end
        return id
    end
    local l = M.link_between(t, a, b)
    if not l then return nil, "not linked" end
    local id = l.id.value
    local keep = {}
    for _, x in ipairs(t.data.links) do if x.id.value ~= id then keep[#keep + 1] = x end end
    t.data.links = keep
    for _, n in ipairs(t.data.nodes) do
        if n.id.value == a or n.id.value == b then
            drop_id(n, "incomingLinks", id)
            drop_id(n, "outgoingLinks", id)
        end
    end
    return id
end

-- Write the index's links into the native array in one pass and turn the index off. Kept: every native link still
-- in the index and not added since; added links are copies of the first native link with their own id and ends.
-- A link unlinked and linked again with the same id is dropped from the native array and added fresh.
function M.flush_links(t)
    local ix = t.ix
    t.ix = nil
    if not ix or not ix.dirty then return 0, 0 end
    local list, tmpl, dropped = {}, nil, 0
    for _, x in ipairs(t.data.links) do
        tmpl = tmpl or x
        local id = x.id.value
        if ix.link[id] and not ix.added[id] then list[#list + 1] = x else dropped = dropped + 1 end
    end
    local new = {}
    for id in pairs(ix.added) do new[#new + 1] = id end
    table.sort(new)
    if #new > 0 and not tmpl then error("no template link available") end
    local first = #list + 1
    for _ = 1, #new do list[#list + 1] = tmpl end
    t.data.links = list
    for k, id in ipairs(new) do
        local l = t.data.links[first + k - 1]
        local e = ix.link[id]
        l.id.value = id
        l.sourceNode.value = e.s
        l.targetNode.value = e.e
        l.isBidirectional = false
    end
    return #new, dropped
end

-- Detach all link ids of a freshly cloned node so it does not claim the template's links.
function M.clear_links(node)
    node.incomingLinks = {}
    node.outgoingLinks = {}
end

M.hashlist = hashlist
return M
