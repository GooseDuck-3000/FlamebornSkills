-- Connection to the Flameborn Skills DLL (bin/flameborn_skills_native.dll, loaded by ShroudForge through
-- native-plugin.ini; source in native/). The DLL registers functions for this mod's Lua code
-- (shroudforge.native, ShroudForge 1.8.0+). Everything else in the mod works without it.
--
-- Features:
--   "core":     shared native bridge is loaded and offers skills.apply_buff (gates ingame/hotkey.lua).
--   "smithing": smithing.status() reports "ready" (game build, code bytes and hook checked by the DLL itself).
local log = require("lib.log")

local M = { initialized = false, features = {}, reasons = {} }

local function sf_native() return type(shroudforge) == "table" and shroudforge.native or nil end

function M.init()
    if M.initialized then return end
    local api = sf_native()
    if not api or type(api.functions) ~= "function" then
        local msg = "ShroudForge has no native bridge (needs 1.8.0 or later)"
        M.reasons.core, M.reasons.smithing = msg, msg
        M.initialized = true
        log.info("native: " .. msg)
        return
    end
    local ok, list = pcall(api.functions)
    if not ok or type(list) ~= "table" or #list == 0 then
        -- The DLL may still be loading: try again on a later update.
        local msg = "native DLL not loaded (yet)"
        M.reasons.core, M.reasons.smithing = msg, msg
        return
    end
    M.initialized = true
    local names = {}
    for _, n in ipairs(list) do names[n] = true end
    if names["skills.apply_buff"] then
        M.features.core = true
    else
        M.reasons.core = "the DLL does not offer skills.apply_buff"
    end
    if names["smithing.status"] then
        local state, detail, fired, pending, mismatch = api.call("smithing.status")
        log.info(string.format("native: smithing %s (%s)", tostring(state), tostring(detail)))
        if state == "ready" then M.features.smithing = true else M.reasons.smithing = tostring(detail) end
    else
        M.reasons.smithing = "the DLL does not offer smithing"
    end
end

function M.available(name)
    if not M.initialized then M.init() end
    return M.features[name] == true
end

function M.reason(name) return M.reasons[name] or "unavailable" end

-- Calls a DLL function; returns its values, or nil + reason.
function M.call(name, ...)
    local api = sf_native()
    if not api then return nil, "no native bridge" end
    -- Every result is passed on (treeext.status returns 7).
    -- No table.pack: the runtime may be Lua 5.1 / LuaJIT (see lib/ids.lua).
    local r = { n = 0 }
    local function keep(...) r.n = select("#", ...); for i = 1, r.n do r[i] = select(i, ...) end end
    keep(pcall(api.call, name, ...))
    if not r[1] then return nil, tostring(r[2]) end
    local unpack_ = table.unpack or unpack
    return unpack_(r, 2, r.n)
end

return M
