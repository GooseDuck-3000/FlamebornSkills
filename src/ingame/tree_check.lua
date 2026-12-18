-- Runtime cross-check of the skill tree limits (treeext.status, the core DLL's own native function;
-- docs/mechanics/native-dll.md#pitfalls).
--
-- Why: the tree is built in pregame, before any DLL loads, and the pregame guard (build/apply.lua) only knows
-- whether the Better Skills Extension mod is INSTALLED (loader.has_mod). If its DLL then refuses to patch (new game
-- build, no native bridge, another mod hooking the same functions), nodes past tree position 255 or with
-- levelIndex 255 sit in a game that cannot handle them: it writes out of bounds when they are owned or bought
-- (docs/mechanics/skill-tree.md). This module checks, once per game run, what the LOADED tree needs and
-- whether the extension reports itself ready, and logs one verdict line:
--   - within the vanilla limits                       -> info, nothing to do
--   - beyond them, extension "ready"                   -> info (traceability: counts + the DLL's own detail)
--   - beyond them, extension missing / not ready       -> ERROR lines with the reason and the fix, and the core's
--     own effects and Skill-key skills of the affected nodes are switched off (allowed(slug) = false), so our
--     code does not act on a digest the game cannot keep. It cannot undo the pregame tree: the fix is a restart,
--     where the mod stays off by itself (native/refusal.lua), or a working extension.
-- Reads the tree once (261 nodes ~ a few hundred references) and collects garbage right after.
local log = require("lib.log")
local ids = require("lib.ids")
local native = require("native.bridge")

local M = { state = "pending" }   -- pending | ok | unsafe | unknown

local TREE_TYPE = "keen::SkillTreeResource"
local VANILLA_POSITIONS = 256        -- tree positions 0-255
local EXT_LEVEL_INDEX = 255          -- levelIndex given by apply.lua to levelled nodes past slot 98
local STATUS_TRIES = 120             -- updates (250 ms) to wait for the DLL's status function: 30 s
local TREE_TRIES = 2400              -- updates to wait for the tree resource: 10 min (it is loaded with a world)

local blocked = {}                   -- node id -> true (only in state "unsafe")
local tree_info                      -- { nodes, beyond, ext_levels, ids = { [id] = true } }
local status_tries, tree_tries = 0, 0

local function num(x) return tonumber(tostring(x)) end

-- What the loaded tree needs from the extension: node count, nodes at positions 256+, levelled nodes at slot 255.
local function read_tree()
    local ok, list = pcall(game.assets.get_loaded_resources_by_type, TREE_TYPE)
    if not ok or type(list) ~= "table" or #list ~= 1 then return nil end
    -- ipairs over the native array (`#` on it is not relied on).
    local info = { nodes = 0, beyond = 0, ext_levels = 0, ids = {} }
    for i, n in ipairs(list[1].data.nodes) do
        info.nodes = i
        local id = num(n.id.value)
        local position = i - 1
        local ext = false
        if position >= VANILLA_POSITIONS then info.beyond = info.beyond + 1; ext = true end
        if (num(n.maxLevel) or 0) > 0 and num(n.levelIndex) == EXT_LEVEL_INDEX then
            info.ext_levels = info.ext_levels + 1
            ext = true
        end
        if ext and id then info.ids[id] = true end
    end
    if info.nodes == 0 then return nil end   -- not readable yet: try again next update
    return info
end

-- The skill tree SCREEN holds a fixed number of node widgets (vanilla 256; the DLL raises it, 7th value
-- of treeext.status; 4096 when Kiln draws the page and our screen patch stepped aside). Past it the screen silently
-- leaves nodes out, in hash order (vanilla Blink and Shrapnel Blast vanished at 264 nodes); buying and effects are not
-- affected. Display only, so it never makes the state "unsafe".
local function check_screen(capacity)
    local t = tree_info
    capacity = tonumber(capacity)
    if not capacity then
        log.err("tree check: the DLL does not report the skill tree screen capacity (older DLL?): with " .. t.nodes ..
            " nodes the screen may leave nodes out")
    elseif t.nodes > capacity then
        log.err(string.format("tree check: %d nodes, but the skill tree screen holds only %d: %d node(s) (possibly " ..
            "vanilla ones) are missing from the tree view. Buying and effects are not affected. Look for 'skill tree " ..
            "screen not patched' in the log.", t.nodes, capacity, t.nodes - capacity))
    end
end

local function decide(state, detail, screen)
    local t = tree_info
    local needed = t.beyond > 0 or t.ext_levels > 0
    local counts = string.format("%d nodes, %d past position 255, %d levelled at level slot 255", t.nodes, t.beyond,
        t.ext_levels)
    if not needed then
        M.state = "ok"
        log.info("tree check: " .. counts .. ": within the vanilla limits, the tree extension is not needed" ..
            (state and (" (extension: " .. tostring(state) .. ")") or ""))
        return
    end
    if state == "ready" then
        M.state = "ok"
        log.info("tree check: " .. counts .. ": handled by the tree extension (core DLL), which reports ready (" ..
            tostring(detail) .. ")")
        check_screen(screen)
        return
    end
    M.state = "unsafe"
    blocked = t.ids
    local n = 0
    for _ in pairs(blocked) do n = n + 1 end
    log.err("tree check: " .. counts .. ", but the tree extension (core DLL) is " ..
        (state and ("'" .. tostring(state) .. "': " .. tostring(detail)) or "not loaded (no treeext.status)") ..
        ". The game cannot handle these nodes: owning or buying them corrupts skill data (wrong levels, tree resets," ..
        " possibly crashes).")
    log.err("tree check: effects and Skill-key skills of the " .. n .. " affected node(s) are switched off for " ..
        "this run. Fix: close the game and disable Flameborn Skills until it is updated for this game version; " ..
        "the log line 'Tree extension disabled: ...' says why the extension is not active.")
end

-- Every update until decided (cheap once decided).
function M.step()
    if M.state ~= "pending" then return end
    if not tree_info then
        tree_tries = tree_tries + 1
        tree_info = read_tree()
        collectgarbage("collect")
        if not tree_info then
            if tree_tries >= TREE_TRIES then
                M.state = "unknown"
                log.err("tree check: the skill tree resource could not be read; the extension check did not run")
            end
            return
        end
    end
    -- Nothing beyond the vanilla limits: no need to wait for the DLL.
    if tree_info.beyond == 0 and tree_info.ext_levels == 0 then
        decide(nil, nil)
        return
    end
    local state, detail, _, _, _, _, screen = native.call("treeext.status")
    if state == nil then
        status_tries = status_tries + 1
        if status_tries < STATUS_TRIES then return end   -- the DLL may still be loading
    end
    decide(state, detail, screen)
end

-- false for a skill whose node the game cannot handle right now (state "unsafe"); true otherwise.
function M.allowed(slug)
    if M.state ~= "unsafe" then return true end
    return not blocked[ids.node(slug)]
end

return M
