-- Skill tree zoom-out: lets the skill tree zoom out further than vanilla, by a setting (100 = vanilla, the default).
-- The zoom levels are data, keen::FbUiBundle -> menu.skilltree.zoomSteps (BlobArray<float32>; OBSERVED in the reflected types,
-- docs/mechanics/skill-tree.md "Zoom levels"). Pregame only: logs the vanilla steps, then writes a new list.
--
-- Settings (extended.mod.json):
--   tree_zoom_out_pct  100 = vanilla, nothing written (the vanilla steps are still logged once).
--                      < 100: the farthest step becomes that percent of vanilla's farthest scale (50 = twice as far out).
--   tree_zoom_keep_count  off: extra steps are added beyond the farthest one, spaced like vanilla's two farthest.
--                         on:  the step count stays; the steps from the nearest to the new farthest are spread evenly
--                              (geometric), in case the screen code expects vanilla's count.
-- VERIFIED: vanilla {2.3, 1.5}, a smaller value is further
-- out; the screen uses the array's count, so extra steps work (keep_count is the untested fallback).
-- No detached copy possible: the game reads its one UI bundle, so this writes onto it (an exception to the copies rule); the list
-- written is a plain Lua table, never the native array. Risk: the startup save may fail to convert this large resource
-- (check the log for "Asset mods failed"); set 100 to undo.
local log = require("lib.log")

local M = {}

local BUNDLE_TYPE = "keen::FbUiBundle"
local MAX_EXTRA = 16

local function fmt(list)
    local out = {}
    for i, v in ipairs(list) do out[i] = string.format("%.4g", v) end
    return "{" .. table.concat(out, ", ") .. "}"
end

-- Plain numbers from the native array (ipairs first, an index loop as the fallback).
local function read_steps(native)
    local list = {}
    local ok = pcall(function() for i, v in ipairs(native) do list[i] = tonumber(v) end end)
    if not ok or #list == 0 then
        list = {}
        local n = 0
        pcall(function() n = #native end)
        for i = 1, n do list[i] = tonumber(native[i]) end
    end
    return list
end

local function sorted(list, ascending)
    local s = {}
    for i, v in ipairs(list) do s[i] = v end
    table.sort(s, function(a, b) if ascending then return a < b end return a > b end)
    return s
end

-- New steps, in the vanilla list's order. Returns nil and a reason when nothing sensible can be built.
local function build(vanilla, pct, keep_count)
    local n = #vanilla
    if n < 2 then return nil, "fewer than 2 vanilla steps" end
    local ascending = vanilla[1] < vanilla[n]
    local asc = sorted(vanilla, true)                 -- asc[1] = farthest (ASSUMED), asc[n] = nearest
    local far, near = asc[1], asc[n]
    if not far or far <= 0 then return nil, "farthest step is not positive" end
    local target = far * pct / 100
    local new = {}
    if keep_count then
        -- n steps from target to near, evenly spaced on a log scale.
        local r = (near / target) ^ (1 / (n - 1))
        for i = 1, n do new[i] = target * r ^ (i - 1) end
        new[n] = near
    else
        local ratio = asc[2] / far                     -- spacing of vanilla's two farthest steps
        if not ratio or ratio <= 1.01 then ratio = 1.5 end
        for i, v in ipairs(asc) do new[i] = v end
        local v = far
        for _ = 1, MAX_EXTRA do
            v = v / ratio
            if v <= target * 1.001 then break end
            table.insert(new, 1, v)
        end
        if new[1] > target * 1.001 then table.insert(new, 1, target) end
    end
    return sorted(new, ascending)
end

function M.run()
    local pct = tonumber(shroudforge.settings.get("tree_zoom_out_pct", 100)) or 100
    local keep_count = shroudforge.settings.get("tree_zoom_keep_count", false) == true
    local list = game.assets.get_resources_by_type(BUNDLE_TYPE)
    if #list ~= 1 then
        log.err(string.format("tree zoom: expected one %s, found %d", BUNDLE_TYPE, #list))
        return
    end
    local res = list[1]
    local data = res.data
    local menu = data.menu
    local st = menu.skilltree
    local vanilla = read_steps(st.zoomSteps)
    log.info(string.format("tree zoom: vanilla zoomSteps %s (%d steps, %s)", fmt(vanilla), #vanilla,
        (#vanilla > 1 and vanilla[1] < vanilla[#vanilla]) and "ascending" or "descending"))
    if pct >= 100 then return end
    if pct < 1 then pct = 1 end

    local new, why = build(vanilla, pct, keep_count)
    if not new then log.err("tree zoom: " .. why .. "; nothing written"); return end
    st.zoomSteps = new
    menu.skilltree = st
    data.menu = menu
    res.data = data

    -- Read back from a fresh lookup.
    local check = read_steps(game.assets.get_resources_by_type(BUNDLE_TYPE)[1].data.menu.skilltree.zoomSteps)
    log.info(string.format("tree zoom: %d %% (%s): wrote %s, read back %s", pct,
        keep_count and "same step count" or "extra steps", fmt(new), fmt(check)))
end

return M
