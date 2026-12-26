-- Prefixed logging. warn/error also count so the loader can report totals.
local M = { skipped = 0, errors = 0 }
local PREFIX = ""  -- the loader already tags lines with the mod id
function M.info(msg) shroudforge.log.info(PREFIX .. tostring(msg)) end
function M.skip(msg) M.skipped = M.skipped + 1; shroudforge.log.info(PREFIX .. "SKIP " .. tostring(msg)) end
function M.err(msg) M.errors = M.errors + 1; shroudforge.log.info(PREFIX .. "ERROR " .. tostring(msg)) end
return M
