-- Loads the skill definitions. Used by both phases:
--   pregame (build/compile.lua) turns each skill's `node` into an add_node operation,
--   ingame  (ingame/loop.lua)   needs the node ids the files register (id_guid).
-- A skill file returns { slug, node = {...} }. A skill without a program of its own may be a data file instead: skills/<slug>.toml
-- (lib/toml_skill.lua), listed in _list.lua like the others.
local log = require("lib.log")
local ids = require("lib.ids")

local toml = require("lib.toml_skill")

local M = {}

-- require() for a skill: its .lua file, or its .toml file.
local function load_file(folder, file)
    local path = package.searchpath(folder .. "." .. file, (package.path:gsub("%.lua", ".toml")))
    if not path then return require(folder .. "." .. file) end
    if package.searchpath(folder .. "." .. file, package.path) then error("there is a .lua and a .toml file", 0) end
    local f = assert(io.open(path, "rb"))
    local text = f:read("a")
    f:close()
    return toml.skill(file, text)
end

-- True when a require error says this module does not exist (and not, say, a syntax error inside it).
function M.is_missing(err, name)
    err = tostring(err)
    return err:find("not found", 1, true) ~= nil and err:find(name, 1, true) ~= nil
end

-- require() that returns nil for a missing module and logs any other error.
function M.optional(name)
    local ok, mod = pcall(require, name)
    if ok then return mod end
    if not M.is_missing(mod, name) then log.err("failed to load " .. name .. ": " .. tostring(mod)) end
    return nil
end

local function load_folder(folder, out, seen)
    local list = M.optional(folder .. "._list")
    if type(list) ~= "table" then return end
    for _, file in ipairs(list) do
        local where = folder .. "/" .. tostring(file)
        local ok, s = pcall(load_file, folder, tostring(file))
        if not ok then
            log.err("failed to load " .. where .. ": " .. tostring(s))
        elseif type(s) ~= "table" or not ids.valid_slug(s.slug) then
            log.err(where .. ": missing or invalid slug (lowercase a-z, 0-9, _)")
        elseif seen[s.slug] then
            log.err(where .. ": slug '" .. s.slug .. "' already used by " .. seen[s.slug])
        else
            seen[s.slug] = where
            s.source = where
            if type(s.node) == "table" and s.node.id_guid then ids.use_guid_id(s.slug) end
            out[#out + 1] = s
        end
    end
end

-- All skills from skills/, plus test/ when `with_test` is on. Order follows the _list files.
function M.load(with_test)
    local out, seen = {}, {}
    load_folder("skills", out, seen)
    if with_test then load_folder("test", out, seen) end
    return out
end

return M
