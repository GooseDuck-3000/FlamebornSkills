-- Keeps the mod off while the Flameborn Skills DLL does not support this game version.
--
-- The tree is built in pregame, before any DLL loads, so pregame cannot ask the DLL. Instead the DLL leaves a note in
-- the mod folder when its tree extension refuses to start (native/src/treeext.cpp, update_note) and deletes it when it
-- starts normally. mod.lua reads the note here at the next start and then leaves the whole game data vanilla.
--   bin/refused.txt: line 1 = the Steam build the DLL was made for, line 2 = the reason.
-- A note of another build comes from an older version of the mod and is ignored: M.BUILD is the build of the DLL shipped
-- with this Lua. It must equal BS_GAME_BUILD in native/src/game_build.h (docs/tools/dll-port.pl writes both,
-- docs/tools/lua-check.sh compares them).
-- Limits: the first start on a new game version still builds the tree (ingame/tree_check.lua covers that run).
-- Docs: docs/mechanics/game-updates.md
local M = { BUILD = "27410447", FILE = "bin/refused.txt" }

-- The reason of a valid note, or nil when the mod may run.
function M.reason()
    -- No note = the read fails: the normal case.
    local ok, text = pcall(io.read_to_string, M.FILE)
    if not ok or text == nil then return nil end
    local build, reason = tostring(text):match("^(%d+)\r?\n([^\r\n]*)")
    if build ~= M.BUILD then return nil end
    return reason
end

return M
