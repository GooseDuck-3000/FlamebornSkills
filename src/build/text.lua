-- Localisation. Loads each language's tag collection once, lets callers add/replace tags,
-- and writes everything back in flush(). Tags must stay sorted by id (Warriors Enhance
-- inserts in order; we do the same).
local M = {}
local TYPE = "keen::LocaTagCollectionResourceData"
local log = require("lib.log")

-- Index (startup time): walking a language's whole tag list (tens of thousands of tags) per exists() and add() call,
-- for all 15 languages, took about 45 of the core's 50 startup seconds (measured). Each language now gets, once at open: `ids` (the tag ids as plain numbers, parallel to tags.tags) and
-- `sorted`. exists(), the args_from lookup and add()'s insert position all use a binary search on `ids` (the same
-- results as the old walks, because the tags are sorted by id); an unsorted list falls back to the walks.
-- The index holds NO tag objects, only numbers: an id -> tag map of all 251,100 tags is a Lua reference each, startup
-- references are never freed, and with a heavy dumper export on the same start the pool ran out ("out of auxiliary
-- stack space", every mod failed; docs/mechanics/lua-runtime.md#pitfalls).
local function num(x) return tonumber(tostring(x)) end
local function index(l)
    local ids, sorted, prev = {}, true, nil
    for i, tag in ipairs(l.tags.tags) do
        local v = num(tag.id.value)
        ids[i] = v
        if v == nil or (prev ~= nil and v < prev) then sorted = false end
        prev = v
    end
    l.ids, l.sorted = ids, sorted
end

function M.open()
    local s = { langs = {} }
    for _, r in ipairs(game.assets.get_resources_by_type("keen::LocaTagCollectionResource")) do
        s.res = r
        s.data = r.data
        for _, lang in ipairs(s.data.languages) do
            local content = assert(game.assets.get_content(lang.data.hash), "Localization content missing")
            s.langs[#s.langs + 1] = {
                name = tostring(lang.language), entry = lang,
                tags = content:read_data():read_resource(TYPE), dirty = false,
            }
        end
    end
    assert(s.res, "No localization collection found")
    local unsorted, total = {}, 0
    for _, l in ipairs(s.langs) do
        index(l)
        total = total + #l.ids
        if not l.sorted then unsorted[#unsorted + 1] = l.name end
    end
    s.added = 0
    log.info(string.format("text index: %d language(s), %d tags; %s", #s.langs, total,
        #unsorted == 0 and "all sorted (binary search)" or ("NOT sorted, slow path: " .. table.concat(unsorted, ", "))))
    return s
end

local function find(l, id)
    for _, tag in ipairs(l.tags.tags) do if tag.id.value == id then return tag end end
end

-- First position whose id is >= key (strict = false) or > key (strict = true). Binary search on the plain ids.
local function bound(ids, key, strict)
    local lo, hi = 1, #ids + 1
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        local v = ids[mid]
        if v > key or (not strict and v == key) then hi = mid else lo = mid + 1 end
    end
    return lo
end

-- The first tag with this id (as the old walk), or nil. Reads exactly one tag on the sorted path.
local function find_fast(l, id)
    if not l.sorted then return find(l, id) end
    local key = num(id)
    local pos = bound(l.ids, key, false)
    if l.ids[pos] == key then return l.tags.tags[pos] end
    return nil
end

function M.exists(s, id)
    local l = s.langs[1]
    if not l.sorted then return find(l, id) ~= nil end
    local key = num(id)
    return l.ids[bound(l.ids, key, false)] == key
end

-- Where the old walk stopped: the first position whose id is greater than `id`.
local function insert_pos(l, id)
    if not l.sorted then
        local pos = 1
        for _, tag in ipairs(l.tags.tags) do
            if tag.id.value > id then break end
            pos = pos + 1
        end
        return pos
    end
    return bound(l.ids, num(id), true)
end

-- texts = { En_Us = "..." }; missing languages fall back to En_Us then to any value.
local function pick(texts, lang)
    return texts[lang] or texts.En_Us or select(2, next(texts))
end

-- Copy argument metadata from an existing tag (`args_from`) so %k markers keep working.
function M.add(s, id, texts, args_from)
    for _, l in ipairs(s.langs) do
        local src = args_from and find_fast(l, args_from)
        local pos = insert_pos(l, id)
        local tag = {
            id = { value = id }, text = pick(texts, l.name),
            arguments = src and src.arguments or {},
            -- genericArguments is a u32 (not a list); 0 when there is no source tag ({} fails).
            genericArguments = src and src.genericArguments or 0,
        }
        table.insert(l.tags.tags, pos, tag)
        table.insert(l.ids, pos, num(id))
        l.dirty = true
    end
    s.added = (s.added or 0) + 1
end

function M.set(s, id, texts)
    for _, l in ipairs(s.langs) do
        local tag = find(l, id)
        if not tag then return false end
        tag.text = pick(texts, l.name)
        l.dirty = true
    end
    return true
end

function M.get(s, id)
    local tag = find(s.langs[1], id)
    return tag and tag.text
end

function M.flush(s)
    local n = 0
    -- Index self-check: in every language the tag list and its id index must have the same length.
    local off = {}
    for _, l in ipairs(s.langs) do
        if #l.tags.tags ~= #l.ids then off[#off + 1] = string.format("%s %d/%d", l.name, #l.tags.tags, #l.ids) end
    end
    if #off > 0 then log.err("text index: length mismatch (" .. table.concat(off, ", ") .. ")")
    else log.info(string.format("text index: %d text(s) added, lists and index agree", s.added or 0)) end
    for _, l in ipairs(s.langs) do
        if l.dirty then
            collectgarbage("collect")
            local bytes = buffer.create()
            bytes:write_resource(TYPE, l.tags)
            local updated = game.assets.create_content(bytes)
            l.entry.data.hash = game.guid.to_content_hash(updated.guid)
            n = n + 1
        end
    end
    s.res.data = s.data
    return n
end
return M
