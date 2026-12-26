-- Ingame entry: the one update loop (250 ms). Each part runs in its own pcall: an error must never reach the runtime
-- (it would stop the loop), and each distinct error is logged once.
-- Docs: docs/mechanics/core-architecture.md
local log = require("lib.log")
local skills = require("lib.skills")
local native = require("native.bridge")
local hotkey = require("ingame.hotkey")
local items = require("ingame.items")
local devscan = require("ingame.devscan")
local tree_check = require("ingame.tree_check")
local seq_mods = require("ingame.seq_mods")

local started = false
local last_error = {}

local function report(label, err)
    err = tostring(err)
    if last_error[label] ~= err then
        last_error[label] = err
        log.err(label .. ": " .. err)
    end
end

local function run(label, fn)
    local ok, err = pcall(fn)
    if not ok then report(label, err) end
end

local function start()
    native.init()
    -- Loading the skill files registers the nodes whose id comes from a GUID (lib/ids.lua use_guid_id): without it their
    -- levels are not found in the save.
    skills.load(shroudforge.settings.get("load_test_ops", false))
end

local function update()
    if not started then started = true; run("startup", start) end
    -- Skill tree limits: once per run, is the Better Skills Extension running when the tree needs it?
    run("tree check", tree_check.step)
    -- The item index is built from the moment a world is loaded (one slice per update), so the held item is known
    -- before the first key press (built on demand, the first presses after loading read "holding nil").
    run("item index", items.step)
    -- Live action sequence values (Heavy Hitter tuning): once per world.
    run("attack speed (live)", seq_mods.step)
    -- DEVELOPMENT: template name search (ingame/devscan.lua), only with "Load test skills"
    if hotkey.dev() then run("devscan", devscan.step) end
    -- The shared Skill key (Smithing, Barbarian Shout) and every skill with a part in Lua
    run("skill key", hotkey.update)
    -- Every value read from the game holds a Lua reference until collected, and all mods share one pool
    -- of about 1 million (error "out of auxiliary stack space" after ~6 min without collecting). Collect every update.
    collectgarbage("collect")
end

return { on_update = update, update_interval_ms = 250 }
