-- PREGAME: our own Impact programs (keen::ImpactProgram resources). Route A of docs/mechanics/native-dll.md.
--
-- The base: a vanilla program cloned under our own GUID, registered, and referenced from one of our nodes (VERIFIED:
-- creating + registering + referencing programs works).
--
-- Facts used (Kiln docs/re/impact.md, MIT; our dumps):
--   * a program's `id` = FNV-1a 32 of its GUID's 16 bytes (little-endian layout); `programGuid` = its resource GUID
--     (all 571 vanilla programs). `game.guid.hash(guid)` computes that hash; self-checked below against Silent
--     Stride's program (9781b46d-... -> 902105509, from the skill dump).
--   * every program is listed in the one keen::ImpactRegistryResource (`programs`, ObjectReference list).
--   * a skill node runs the program named by its `impactReference` (an ObjectReference = GUID string).
-- Our GUIDs are derived from a key ("<slug>"), so they are the same on every launch.
local log = require("lib.log")

local M = {}

local PROGRAM_TYPE = "keen::ImpactProgram"
local REGISTRY_TYPE = "keen::ImpactRegistryResource"
local CHECK_GUID, CHECK_ID = "9781b46d-d823-4d49-a488-1f9eb99623db", 902105509   -- Silent Stride's program

local pending = {}      -- GUIDs to add to the registry at commit
local checked           -- nil: not yet, true/false: result of the hash self-check

-- Deterministic GUIDs: lib/ids.lua (shared with the in-world part).
M.guid_for = require("lib.ids").guid_for

local function self_check()
    if checked ~= nil then return checked end
    local ok, v = pcall(game.guid.hash, CHECK_GUID)
    local ok2, v2 = pcall(require("lib.ids").guid_hash, CHECK_GUID)   -- our own byte-level hash must agree
    checked = ok and tonumber(v) == CHECK_ID and ok2 and v2 == CHECK_ID
    if not (ok2 and v2 == CHECK_ID) then log.err("programs: lib/ids guid_hash self-check failed (" .. tostring(v2) .. ")") end
    if not checked then
        log.err("programs: game.guid.hash self-check failed (" .. tostring(v) .. ", expected " .. CHECK_ID ..
            "); not creating programs")
    end
    return checked
end

-- A program copy is built from a fully DETACHED plain table, never by editing the object `res.data`
-- returns. That object is not independent: setting `id` on it renames the vanilla program in memory (then
-- a second patch of the same program fails "source id … ~= …"; docs/mechanics/impact-programs.md#pitfalls). Every field of keen::ImpactProgram
-- is copied by value here; callers change the copy, then create_resource(copy).
local function n(x) return tonumber(tostring(x)) end

-- Schema guard: the fields plain_copy knows. A field the game has but we do not copy would be silently
-- missing from our copies (an in-place edit would carry every field automatically), so an unknown field
-- STOPS the copy with an error naming it (e.g. after a game update). Extend plain_copy, verify_copy and these lists
-- together. Procedure: docs/mechanics/impact-programs.md#facts, "Detached copies".
M.PROGRAM_FIELDS = { id = true, programGuid = true, stackSize = true, usedStreams = true, code = true,
    codeShutdown = true, dataLayout = true, data = true, queryCallIds = true }
M.VARIABLE_FIELDS = { name = true, configId = true, type = true, size = true, offsetInBytes = true, dbgName = true }
local schema_unchecked_logged = false
local function check_fields(obj, known, what)
    local keys = {}
    local ok = pcall(function() for k in pairs(obj) do keys[#keys + 1] = tostring(k) end end)
    if not ok or #keys == 0 then
        -- the API cannot list this object's fields: say so once, copy what we know
        if not schema_unchecked_logged then
            schema_unchecked_logged = true
            log.info("programs: WARNING " .. what .. " fields cannot be listed; schema guard inactive")
        end
        return
    end
    for _, k in ipairs(keys) do
        if not known[k] then
            error(what .. " has field '" .. k .. "' that plain_copy does not copy (game update?); extend programs.lua")
        end
    end
end

function M.plain_copy(d)
    check_fields(d, M.PROGRAM_FIELDS, "keen::ImpactProgram")
    if d.dataLayout[1] ~= nil then check_fields(d.dataLayout[1], M.VARIABLE_FIELDS, "keen::ImpactVariable") end
    local t = {
        id = { value = n(d.id.value) },
        programGuid = tostring(d.programGuid),
        stackSize = n(d.stackSize),
        usedStreams = {}, code = {}, codeShutdown = {}, dataLayout = {}, data = {}, queryCallIds = {},
    }
    for _, s in ipairs(d.usedStreams) do t.usedStreams[#t.usedStreams + 1] = tostring(s) end
    for _, w in ipairs(d.code) do t.code[#t.code + 1] = n(w) end
    for _, w in ipairs(d.codeShutdown) do t.codeShutdown[#t.codeShutdown + 1] = n(w) end
    for _, w in ipairs(d.queryCallIds) do t.queryCallIds[#t.queryCallIds + 1] = n(w) end
    for _, b in ipairs(d.data) do t.data[#t.data + 1] = n(b) end
    for _, v in ipairs(d.dataLayout) do
        t.dataLayout[#t.dataLayout + 1] = { name = { value = n(v.name.value) }, configId = { value = n(v.configId.value) },
            type = { value = n(v.type.value) }, size = n(v.size), offsetInBytes = n(v.offsetInBytes),
            dbgName = tostring(v.dbgName) }
    end
    return t
end

-- Read-back verification: what the game stored for our copy equals what we built, field by field
-- (a dropped or misread field, e.g. usedStreams, shows as an ERROR instead of a quietly broken program). Returns
-- true when everything matches.
function M.verify_copy(key, guid, t)
    local okr, d = pcall(function() return game.assets.get_resource(guid, PROGRAM_TYPE).data end)
    if not okr or not d then
        log.err("programs: " .. key .. ": copy " .. guid .. " cannot be read back")
        return false
    end
    local bad
    local function same(what, a, b) if not bad and a ~= b then bad = what .. ": stored " .. tostring(a) .. ", built " .. tostring(b) end end
    local function list(what, field, conv)
        local i = 0
        pcall(function() for _, x in ipairs(d[field]) do i = i + 1; same(what .. "[" .. i .. "]", conv(x), t[field][i]) end end)
        same(what .. " count", i, #t[field])
    end
    same("id", n(d.id.value), t.id.value)
    same("programGuid", tostring(d.programGuid), t.programGuid)
    same("stackSize", n(d.stackSize), t.stackSize)
    list("usedStreams", "usedStreams", tostring)
    list("code", "code", n)
    list("codeShutdown", "codeShutdown", n)
    list("queryCallIds", "queryCallIds", n)
    list("data", "data", n)
    local i = 0
    pcall(function()
        for _, v in ipairs(d.dataLayout) do
            i = i + 1
            local e = t.dataLayout[i] or {}
            same("var" .. i .. ".name", n(v.name.value), e.name and e.name.value)
            same("var" .. i .. ".configId", n(v.configId.value), e.configId and e.configId.value)
            same("var" .. i .. ".type", n(v.type.value), e.type and e.type.value)
            same("var" .. i .. ".size", n(v.size), e.size)
            same("var" .. i .. ".offset", n(v.offsetInBytes), e.offsetInBytes)
        end
    end)
    same("dataLayout count", i, #t.dataLayout)
    if bad then
        log.err("programs: " .. key .. ": copy " .. guid .. " differs from what was built (" .. bad .. ")")
        return false
    end
    return true
end

-- Read-only guard: the source program still has its id (nothing of ours wrote into it). Logs an ERROR otherwise.
function M.check_source_id(key, source_guid, old_id)
    local now = n(game.assets.get_resource(source_guid, PROGRAM_TYPE).data.id.value)
    if now ~= old_id then
        log.err(string.format("programs: %s: SOURCE %s id changed %d -> %s", key, source_guid, old_id, tostring(now)))
        return false
    end
    return true
end

-- Creates `key`'s program as an unchanged copy of `source_guid`. Returns the new GUID, or nil + reason.
function M.clone(key, source_guid, expect_id)
    if not self_check() then return nil, "hash self-check failed" end
    local ok, src = pcall(game.assets.get_resource, source_guid, PROGRAM_TYPE)
    if not ok or not src then return nil, "source program " .. source_guid .. " not found" end
    local okp, value = pcall(M.plain_copy, src.data)   -- detached: the source is only read
    if not okp then return nil, tostring(value) end
    local old_id = value.id.value
    if expect_id and old_id ~= expect_id then
        return nil, "source id " .. tostring(old_id) .. " ~= expected " .. expect_id
    end
    local guid = M.guid_for(key)
    local id = tonumber(game.guid.hash(guid))
    value.programGuid = guid
    value.id = { value = id }
    local okc, res = pcall(game.assets.create_resource, value, PROGRAM_TYPE, guid, 0)
    M.check_source_id(key, source_guid, old_id)
    if not okc or not res then return nil, "create_resource failed: " .. tostring(res) end
    M.verify_copy(key, guid, value)
    pending[#pending + 1] = guid
    log.info(string.format("programs: %s = copy of %s as %s (id %d, %d code words)", key, source_guid, guid, id,
        #value.code))
    return guid
end

-- Creates `key`'s program from source (build/impact_asm.lua format). `template_guid`: any vanilla program whose
-- value serves as the struct template (its code, variables and data are replaced). Returns the GUID, or nil + reason.
function M.create(key, src, template_guid)
    if not self_check() then return nil, "hash self-check failed" end
    local asm = require("build.impact_asm")
    local okA, prog = pcall(asm.assemble, key, src)
    if not okA then return nil, "assembler: " .. tostring(prog) end
    local ok, tpl = pcall(game.assets.get_resource, template_guid, PROGRAM_TYPE)
    if not ok or not tpl then return nil, "template program " .. template_guid .. " not found" end
    local okp, value = pcall(M.plain_copy, tpl.data)   -- detached: the template program is only read
    if not okp then return nil, tostring(value) end
    local old_id = value.id.value
    -- Fresh plain tables (keen.ImpactVariable), never shared element references.
    local layout = {}
    for i, v in ipairs(prog.vars) do
        layout[i] = { name = { value = v.name_hash }, configId = { value = v.config }, type = { value = v.type },
            size = v.size, offsetInBytes = v.offset, dbgName = v.dbg }
    end
    local guid = M.guid_for(key)
    local id = tonumber(game.guid.hash(guid))
    value.programGuid = guid
    value.id = { value = id }
    value.code = prog.code
    value.codeShutdown = prog.shutdown
    value.dataLayout = layout
    value.data = prog.data
    local queries = {}
    for i, id in ipairs(prog.queries or {}) do queries[i] = id end   -- plain u32 (VERIFIED: a {value=} table is refused)
    value.queryCallIds = queries
    local okc, res = pcall(game.assets.create_resource, value, PROGRAM_TYPE, guid, 0)
    M.check_source_id(key, template_guid, old_id)
    if not okc or not res then return nil, "create_resource failed: " .. tostring(res) end
    M.verify_copy(key, guid, value)
    pending[#pending + 1] = guid
    -- Read back what the game stored, so a silently dropped field shows in the log.
    local back = game.assets.get_resource(guid, PROGRAM_TYPE)
    local bd = back and back.data
    log.info(string.format("programs: %s = own program %s (id %d): %d code + %d shutdown words, %d variables, %d data bytes"
        .. " (stored: %s code, %s variables, %s queries)", key, guid, id, #prog.code, #prog.shutdown, #prog.vars,
        #prog.data, bd and tostring(#bd.code) or "?", bd and tostring(#bd.dataLayout) or "?",
        bd and tostring(#bd.queryCallIds) or "?"))
    return guid
end

-- Queues a program created elsewhere (build/impact_patch.lua) for the registry.
function M.register(guid) pending[#pending + 1] = guid end

-- Appends the new programs to the program registry. Call once after all clones.
function M.commit()
    if #pending == 0 then return end
    local list = game.assets.get_resources_by_type(REGISTRY_TYPE)
    if #list ~= 1 then
        log.err("programs: expected one " .. REGISTRY_TYPE .. ", found " .. #list .. "; new programs not registered")
        return
    end
    local res = list[1]
    local data = res.data
    local programs, seen = {}, {}
    for _, p in ipairs(data.programs) do programs[#programs + 1] = p; seen[tostring(p)] = true end
    local added = 0
    for _, g in ipairs(pending) do
        if not seen[g] then programs[#programs + 1] = g; added = added + 1 end
    end
    data.programs = programs
    res.data = data
    log.info(string.format("programs: registry now lists %d programs (%d added)", #programs, added))
    pending = {}
end

return M
