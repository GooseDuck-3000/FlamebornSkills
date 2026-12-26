-- Stable ids. Must match the editor: new node = fnv1a32("bs:node:"..slug), text tag =
-- fnv1a32("bs:text:"..slug..":"..field), link = fnv1a32("bs:link:"..a..":"..b).
local M = {}
local SLUG = "^[a-z0-9_]+$"

function M.valid_slug(s) return type(s) == "string" and s:match(SLUG) ~= nil end

-- Deterministic GUIDs (version-4 style) from a key: the same on every launch. Never change a released key.
local function hex(n, width)
    return string.format("%0" .. width .. "x", math.floor(n) % (16 ^ width))
end
function M.guid_for(key)
    local function h(tag) return tonumber(hasher.fnv1a32("bs:guid:" .. tag .. ":" .. key)) end
    local a, b, c, d = h("a"), h("b"), h("c"), h("d")
    return hex(a, 8) .. "-" .. hex(math.floor(b / 65536), 4) .. "-" .. hex(0x4000 + b % 0x1000, 4) .. "-"
        .. hex(0x8000 + math.floor(c / 65536) % 0x4000, 4) .. "-" .. hex(c % 65536, 4) .. hex(d, 8)
end

-- FNV-1a 32 of a GUID's 16 bytes in little-endian layout: how the game derives ids of programs, buffs,
-- attributes, LocaTags and skill nodes referenced by GUID (VERIFIED, docs/mechanics/skill-gating.md#how-to).
function M.guid_hash(g)
    local h = g:gsub("-", "")
    local b = {}
    for i = 1, 16 do b[i] = tonumber(h:sub(i * 2 - 1, i * 2), 16) end
    local le = { b[4], b[3], b[2], b[1], b[6], b[5], b[8], b[7], b[9], b[10], b[11], b[12], b[13], b[14], b[15], b[16] }
    local unpack_ = table.unpack or unpack   -- not `a and f() or g()`: that keeps only the first value
    return tonumber(hasher.fnv1a32(string.char(unpack_(le))))
end

-- Nodes that programs must be able to reference (IsSkillUnlocked takes a NodeReference = a GUID whose hash is
-- the node id) get id = guid_hash(node_guid(slug)) instead of fnv1a32("bs:node:" .. slug). Set by lib/skills.lua
-- for skills with `node.id_guid = true`. Only for NEW nodes: changing an existing node's id loses saved points.
local guid_nodes = {}
function M.use_guid_id(slug) guid_nodes[slug] = true end
function M.node_guid(slug) return M.guid_for(slug .. ":node") end
function M.node(slug)
    if guid_nodes[slug] then return M.guid_hash(M.node_guid(slug)) end
    return hasher.fnv1a32("bs:node:" .. slug)
end
function M.text(slug, field) return hasher.fnv1a32("bs:text:" .. slug .. ":" .. field) end
function M.link(a, b) return hasher.fnv1a32("bs:link:" .. tostring(a) .. ":" .. tostring(b)) end

-- Tracks every id handed out in this run so two slugs hashing to one id are caught.
function M.registry() return { used = {} } end
function M.claim(reg, id, owner)
    local prev = reg.used[id]
    if prev and prev ~= owner then return false, prev end
    reg.used[id] = owner
    return true
end

-- Resolve a node reference (vanilla number or slug string) to its id.
function M.resolve(ref, slugs)
    if type(ref) == "number" then return ref end
    if type(ref) == "string" then return slugs[ref] end
end
return M
