-- PREGAME: copies of vanilla entity templates (keen::ecs::TemplateResource) under our own GUID, changed:
--   * `program`: the Impact component runs another program (Barbarian Shout: the shockwave copy);
--   * `set`:     top-level fields of components get other values, e.g. Faction = PlayerAlly (Rat King);
--   * `add`:     components copied from another template are appended, e.g. the Skull Companion's LifeTime on a
--                rat (Rat King; VERIFIED: startup clean. Template components are BlobVariants and the
--                same kind of rebuild on an action sequence once panicked the startup save: check the log for
--                "Asset mods failed" when adding a new component type).
-- The vanilla templates are not changed: every edit is made in place (the data objects are shared with the source,
-- VERIFIED: an in-place edit without restore changed the vanilla shockwave too), the copy is created from
-- it, and the sources are restored right after FROM FRESH READS (component list first, then every value by path),
-- then verified; a mismatch is logged as "SOURCE NOT RESTORED". (Restoring through handles kept from before a
-- component-list replacement writes into detached copies: every vanilla rat stayed a PlayerAlly.)
--
-- spec = { source = "<template guid>", expect_name = "...", program = "<program guid>" | nil,
--          set = { { component = "keen::ecs::Faction", field = "faction", value = "PlayerAlly", optional = false },
--                  { component = "...", path = "combatSetup.cooldownGroups[1].cooldown.value", value = ... }, ... },
--                  (`value_from = { template = <guid>, path = .. }` instead of `value`: read from that template's same component)
--                  (`scale = <factor>` instead of `value`: the copy's own number times the factor, rounded)
--          add = { { from = "<template guid>", component = "keen::ecs::LifeTime",
--                    set = { ["lifeTime.value"] = 15000000000 } }, ... } }   -- `set` keys are paths
-- Returns the copy's GUID.
local log = require("lib.log")
local ids = require("lib.ids")

local M = {}

local TEMPLATE_TYPE = "keen::ecs::TemplateResource"

function M.guid_for(key) return ids.guid_for(key .. ":template") end

local function find(components, type_name)
    for _, c in ipairs(components) do
        if tostring(c.type) == type_name then return c end
    end
end

-- Sets top-level fields of a component's value in place; returns a restore function.
-- Path "a.b[2].c" -> { "a", "b", 2, "c" } (indexes 1-based, as Lua sees arrays).
local function split_path(path)
    local out = {}
    for part in path:gmatch("[^%.]+") do
        local name, rest = part:match("^([^%[]*)(.*)$")
        if name ~= "" then out[#out + 1] = name end
        for idx in rest:gmatch("%[(%d+)%]") do out[#out + 1] = tonumber(idx) end
    end
    return out
end

-- Sets one nested field of a component's value: reads each level, sets the leaf, and writes every level back up to
-- the component (nested values are copies, VERIFIED for top-level fields). Returns a restore function.
local function set_path(c, path, value)
    local keys = split_path(path)
    local function write(leaf_value)
        local chain = { c.value }
        for i = 1, #keys - 1 do
            local nxt = chain[i][keys[i]]
            if nxt == nil then error("path " .. path .. ": no '" .. tostring(keys[i]) .. "'") end
            chain[i + 1] = nxt
        end
        local old = chain[#keys][keys[#keys]]
        chain[#keys][keys[#keys]] = leaf_value
        for i = #keys - 1, 1, -1 do chain[i][keys[i]] = chain[i + 1] end
        c.value = chain[1]
        return old
    end
    local old = write(value)
    return function() write(old) end, old
end


-- Reads one value by path ("a.b[2].c") from a template's component, fresh from the resource.
local function read_path(template, comp_type, path)
    local c = find(game.assets.get_resource(template, TEMPLATE_TYPE).data.components, comp_type)
    if not c then return nil end
    local v = c.value
    for _, k in ipairs(split_path(path)) do
        if type(v) ~= "table" and type(v) ~= "userdata" then return nil end
        v = v[k]
    end
    return v
end

-- A path may pick a config list entry by its config id instead of its index: "configValues.simple[#2458828771].value.x"
-- (Sapper: T4's crater keeps the terraform config at another index than T1/T3). Resolved from a fresh read to
-- "simple[<i>]"; no such entry is an error that lists what the list holds (type and config id per entry).
local function resolve_path(template, comp_type, path)
    local prefix, id, rest = path:match("^(.-)%[#(%d+)%](.*)$")
    if not prefix then return path end
    local list = read_path(template, comp_type, prefix)
    if list == nil then error(comp_type .. "." .. prefix .. ": no such list") end
    local seen = {}
    for i, e in ipairs(list) do
        local okc, cid = pcall(function() return tonumber(tostring(e.value.configId.value)) end)
        if okc and cid == tonumber(id) then return prefix .. "[" .. i .. "]" .. rest end
        -- game values raise on an unknown field (`e.variant_type` broke every non-matching entry): pcall each read
        local okt, vt = pcall(function() return tostring(e.type) end)
        seen[#seen + 1] = i .. "=" .. (okt and vt or "?") .. "/" .. tostring(okc and cid or "?")
    end
    error(comp_type .. "." .. prefix .. ": no entry with config id " .. id .. " (has: " .. table.concat(seen, ", ") .. ")")
end

-- Writes one value by path into a template's component, fresh from the resource (never through a handle kept from
-- before: after a component list is replaced, old handles are detached and writes through them are lost, VERIFIED:
-- Rat King once left every vanilla rat a PlayerAlly).
local function write_path(template, comp_type, path, value)
    local c = find(game.assets.get_resource(template, TEMPLATE_TYPE).data.components, comp_type)
    if not c then error("no " .. comp_type .. " in " .. template) end
    set_path(c, path, value)
end

-- Old values are kept as plain Lua data: scalars as they are, lists/structs (e.g. a flag list like enabledFeatures)
-- copied element by element (depth-limited), anything else as its string.
local function scalar(x, depth)
    depth = depth or 4
    if type(x) == "number" or type(x) == "boolean" or type(x) == "string" or x == nil then return x end
    if depth > 0 then
        local okc, copy = pcall(function()
            local out, any = {}, false
            for k, v in pairs(x) do any = true; out[k] = scalar(v, depth - 1) end
            return any and out or nil
        end)
        if okc and copy then return copy end
        local okl, list = pcall(function()   -- arrays that only iterate with ipairs
            local out = {}
            for i, v in ipairs(x) do out[i] = scalar(v, depth - 1) end
            return out
        end)
        if okl and list and #list > 0 then return list end
    end
    return tostring(x)
end

-- Stable text of a plain value, for comparing (keys sorted).
local function ser(x)
    if type(x) ~= "table" then return tostring(x) end
    local keys = {}
    for k in pairs(x) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. ser(x[k]) end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- Retarget (Echoing Throwables): a vanilla template's Impact component runs our patched copy of its own
-- program instead (as patches retarget vanilla buffs and perks). Only the program reference changes; the vanilla
-- program is untouched, and the copy is expected to behave as vanilla unless a node is owned. Refused unless the
-- template has the expected name and runs `expect_program` (game-update guard). Written by path from fresh reads and
-- verified from a fresh read. Errors on failure (the caller logs it; nothing else changes).
function M.retarget(key, guid, expect_name, expect_program, program)
    local ok, res = pcall(game.assets.get_resource, guid, TEMPLATE_TYPE)
    if not ok or not res then error("template " .. guid .. " not found") end
    local name = tostring(res.data.name)
    if expect_name and name ~= expect_name then
        error("template is '" .. name .. "', expected '" .. expect_name .. "' (game update?)")
    end
    local cur = tostring(read_path(guid, "keen::ecs::Impact", "program"))
    if cur ~= expect_program then error(name .. " runs " .. cur .. ", expected " .. expect_program) end
    write_path(guid, "keen::ecs::Impact", "program", program)
    write_path(guid, "keen::ecs::Impact", "programId.value", tonumber(ids.guid_hash(program)))
    local now = tostring(read_path(guid, "keen::ecs::Impact", "program"))
    if now ~= program then error(name .. ": program reads " .. now .. " after the write") end
    log.info("templates: " .. key .. ": " .. name .. " (" .. guid .. ") now runs " .. program .. " (was " .. cur .. ")")
end

function M.copy(key, spec)
    local ok, res = pcall(game.assets.get_resource, spec.source, TEMPLATE_TYPE)
    if not ok or not res then error("template " .. spec.source .. " not found") end
    local d = res.data
    local name = tostring(d.name)
    if spec.expect_name and name ~= spec.expect_name then
        error("template is '" .. name .. "', expected '" .. spec.expect_name .. "' (game update?)")
    end
    -- Every change is a path write; `undo` keeps { template, component, path, old } as plain data.
    local undo, added = {}, {}
    local function change(template, comp_type, path, value)
        local old = scalar(read_path(template, comp_type, path))
        write_path(template, comp_type, path, value)
        undo[#undo + 1] = { template = template, component = comp_type, path = path, old = old }
        return old
    end
    local okedit, erredit = pcall(function()
        -- 1. program
        if spec.program then
            if not find(d.components, "keen::ecs::Impact") then error("no Impact component") end
            local old = change(spec.source, "keen::ecs::Impact", "program", spec.program)
            change(spec.source, "keen::ecs::Impact", "programId.value", tonumber(ids.guid_hash(spec.program)))
            log.info("templates: " .. key .. ": Impact program " .. tostring(old) .. " -> " .. spec.program)
        end
        -- 2. values (`field` = a top-level field, `path` = any nested field)
        for _, st in ipairs(spec.set or {}) do
            if not find(game.assets.get_resource(spec.source, TEMPLATE_TYPE).data.components, st.component) then
                if not st.optional then error("no component " .. st.component) end
                log.info("templates: " .. key .. ": no " .. st.component .. " (optional, skipped)")
            else
                local path = resolve_path(spec.source, st.component, st.path or st.field)
                -- `value_from = { template = <guid>, path = <path, default the same> }`: the value is read from
                -- another template's same component at build time (Pyromancy's trail borrows a visual and its parameters)
                local value = st.value
                if st.value_from then
                    value = read_path(st.value_from.template, st.component, st.value_from.path or path)
                    if value == nil then error("value_from " .. st.value_from.template .. ": no " .. st.component .. "." .. path) end
                end
                -- `scale = <factor>` (Sapper): the copy's own value times the factor, rounded to a whole number
                -- (the terraform damage per hardness); a missing or non-number path is an error
                if st.scale then
                    local cur = tonumber(tostring(read_path(spec.source, st.component, path)))
                    if not cur then error("scale: " .. st.component .. "." .. path .. " is not a number") end
                    value = math.floor(cur * st.scale + 0.5)
                end
                -- `expect`: the current value must be this (by tostring), else nothing is written (an index
                -- into a config list can point at another entry after an update)
                local expect_ok = true
                if st.expect ~= nil then
                    local cur = read_path(spec.source, st.component, path)
                    if tostring(cur) ~= tostring(st.expect) then
                        expect_ok = false
                        local msg = st.component .. "." .. path .. " is " .. tostring(cur) .. ", expected " .. tostring(st.expect)
                        if not st.optional then error(msg) end
                        log.err("templates: " .. key .. ": " .. msg .. " (optional, not set)")
                    end
                end
                -- `optional` also covers a missing path (Wolf Companion: AI fields copied from the rat's
                -- tuning may not exist on another creature); the write fails before changing anything.
                local okc, old = true, nil
                if expect_ok then okc, old = pcall(change, spec.source, st.component, path, value) end
                if not expect_ok then
                    -- skipped above
                elseif okc then
                    log.info(string.format("templates: %s: %s.%s = %s (was %s)%s", key, st.component, path,
                        ser(value), ser(old), st.value_from and (" from " .. st.value_from.template) or ""))
                elseif st.optional then
                    log.info("templates: " .. key .. ": " .. st.component .. "." .. path .. " not set (optional): "
                        .. tostring(old))
                else
                    error(old)
                end
            end
        end
        -- 3. added components (copied from other templates; `set` = { ["path"] = value } on the copied one)
        if spec.add and #spec.add > 0 then
            local fresh = game.assets.get_resource(spec.source, TEMPLATE_TYPE).data
            local list = {}
            for i, c in ipairs(fresh.components) do list[i] = c end
            for _, ad in ipairs(spec.add) do
                if find(list, ad.component) then   -- has it already: only its fields change
                    for path, value in pairs(ad.set or {}) do change(spec.source, ad.component, path, value) end
                    log.info("templates: " .. key .. ": has " .. ad.component .. " already; fields set")
                else
                    for path, value in pairs(ad.set or {}) do change(ad.from, ad.component, path, value) end
                    local other = game.assets.get_resource(ad.from, TEMPLATE_TYPE)
                    local oc = other and find(other.data.components, ad.component)
                    if not oc then error("template " .. ad.from .. " has no " .. ad.component) end
                    list[#list + 1] = oc
                    added[#added + 1] = ad.component
                    log.info("templates: " .. key .. ": + " .. ad.component .. " from " .. ad.from)
                end
            end
            if #added > 0 then fresh.components = list end
        end
    end)
    local copy_ok, created
    if okedit then
        local cur = game.assets.get_resource(spec.source, TEMPLATE_TYPE).data
        pcall(function() cur.name = name .. "_BS" end)
        copy_ok, created = pcall(game.assets.create_resource, cur, TEMPLATE_TYPE, M.guid_for(key), 0)
        pcall(function() cur.name = name end)
    end
    -- Restore the sources from fresh reads, whatever happened above: first the component list, then the values.
    local problems = {}
    if #added > 0 then
        local okl, errl = pcall(function()
            local fresh = game.assets.get_resource(spec.source, TEMPLATE_TYPE).data
            local drop, list = {}, {}
            for _, t in ipairs(added) do drop[t] = true end
            for _, c in ipairs(fresh.components) do
                if not drop[tostring(c.type)] then list[#list + 1] = c end
            end
            fresh.components = list
        end)
        if not okl then problems[#problems + 1] = "component list: " .. tostring(errl) end
    end
    for i = #undo, 1, -1 do
        local u = undo[i]
        local okw, errw = pcall(write_path, u.template, u.component, u.path, u.old)
        if not okw then problems[#problems + 1] = u.component .. "." .. u.path .. ": " .. tostring(errw) end
    end
    -- Verify: every value back, no added component left on the source. A path written twice (Pyromancy's trail:
    -- `value_from` then a fixed value on parameters.data[2]) is checked against its FIRST old value only, the vanilla one
    -- (comparing with the second write's old value logs a false "SOURCE NOT RESTORED").
    local checked = {}
    for _, u in ipairs(undo) do
        local pkey = u.template .. "|" .. u.component .. "|" .. u.path
        local first = not checked[pkey]
        checked[pkey] = true
        local now = first and scalar(read_path(u.template, u.component, u.path))
        if first and ser(now) ~= ser(u.old) then
            problems[#problems + 1] = string.format("%s %s.%s is %s, should be %s", u.template, u.component, u.path,
                ser(now), ser(u.old))
        end
    end
    for _, t in ipairs(added) do
        if find(game.assets.get_resource(spec.source, TEMPLATE_TYPE).data.components, t) then
            problems[#problems + 1] = "source still has the added " .. t
        end
    end
    if #problems > 0 then
        log.err("templates: " .. key .. ": SOURCE NOT RESTORED: " .. table.concat(problems, "; "))
    else
        log.info(string.format("templates: %s: sources restored and verified (%d value(s), %d component(s))", key,
            #undo, #added))
    end
    if not okedit then error(erredit) end
    if not copy_ok or not created then error("create_resource failed: " .. tostring(created)) end
    -- The copy must keep our values.
    local guid = M.guid_for(key)
    for _, u in ipairs(undo) do
        if u.template == spec.source then
            local mine = scalar(read_path(guid, u.component, u.path))
            if ser(mine) == ser(u.old) and #problems == 0 then
                log.info("templates: " .. key .. ": note: the copy has the original " .. u.component .. "." .. u.path)
            end
        end
    end
    log.info(string.format("templates: %s = copy of %s (%s) as %s", key, spec.source, name, guid))
    return guid
end

return M
