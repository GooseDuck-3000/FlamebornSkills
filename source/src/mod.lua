-- Flameborn Skills 0.216.1
-- Entry point.
--   pregame: build the skill tree from skills/*.lua (+ test/, tuning/)   -> build/
--   ingame:  one update loop for what the game data cannot do            -> ingame/loop.lua
-- Layout and rules: docs/mechanics/core-architecture.md in the Flameborn Skills repo.
if runtime.phase == "ingame" then return require("ingame.loop") end

assert(loader.features.patch, "Flameborn Skills requires the patch capability")
collectgarbage("collect")

local log = require("lib.log")
if not shroudforge.settings.get("apply_enabled", true) then
    log.info("disabled in settings; vanilla skill tree left untouched")
    return
end

-- The DLL refused to start in the last run (usually a new game version): stay off (native/refusal.lua).
local refused = require("native.refusal").reason()
if refused then
    log.err("Flameborn Skills is OFF in this run, the game data is left vanilla: its DLL does not support this game (" ..
        refused .. "). Update Flameborn Skills, or disable the mod until an update is out.")
    return
end

-- The native layer (the Flameborn Skills DLL; native/bridge.lua). The mod still loads without it.
require("native.bridge").init()
-- Skill tree zoom-out badge hiding (setting tree_hide_badges_zoomed_out, live-synced in ingame/tree_badges.lua).
do
    local ok, err = pcall(require("ingame.tree_badges").sync, true)
    if not ok then log.err("tree badges: " .. tostring(err)) end
end

local with_test = shroudforge.settings.get("load_test_ops", false)
local files = require("build.compile").files(with_test)
local report = require("build.apply").run(files)

-- Vanilla attack speed tuning in attack sequences (skill files with `attack_speed`, build/attack_speed.lua).
for _, s in ipairs(require("lib.skills").load(with_test)) do
    if type(s.attack_speed) == "table" then
        local ok, err = pcall(require("build.attack_speed").run, s.slug, s.attack_speed)
        if not ok then log.err("attack speed " .. s.slug .. ": " .. tostring(err)) end
    end
end
-- Skill tree zoom-out (build/tree_zoom.lua, settings tree_zoom_out_pct / tree_zoom_keep_count).
do
    local ok, err = pcall(require("build.tree_zoom").run)
    if not ok then log.err("tree zoom: " .. tostring(err)) end
end
-- Class labels from the editor (build/class_hints.lua, tuning/vanilla.lua `class_hints`).
do
    local ok, err = pcall(require("build.class_hints").run)
    if not ok then log.err("class labels: " .. tostring(err)) end
end
-- Poison Spitter targetability for companions (build/spitter_targets.lua, docs/flameborn-skills/neon-research.md thread 8).
do
    local ok, err = pcall(require("build.spitter_targets").run)
    if not ok then log.err("spitter targets: " .. tostring(err)) end
end
-- Vanilla item data fixes (build/item_fixes.lua, docs/data/vanilla-bugs.md).
do
    local ok, err = pcall(function() require("build.item_fixes").run() end)
    if not ok then log.err("item fixes: " .. tostring(err)) end
end
-- Test only: "+1 <our skill>" perks on the Sacrificial Vukah Daggers (test/skill_perk.lua). An optional module:
-- test/ is not in the release, so it is loaded with pcall(require, ...).
if with_test then
    local okm, perk = pcall(require, "test.skill_perk")
    local ok, err = okm, perk
    if okm then ok, err = pcall(perk.run) end
    if not ok then log.err("skill perk test: " .. tostring(err)) end
end
log.info(string.format("done: %d applied, %d skipped, %d errors; restart required for changes to show",
    report.applied, report.skipped, report.errors))
