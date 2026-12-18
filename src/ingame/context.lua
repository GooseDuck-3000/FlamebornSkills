-- The local player and the levels of some of our nodes, for ingame/seq_mods.lua (owner-only sequence edits).
-- read(slugs) -> { session, player, level(slug) -> current level, 0 if not bought }; nil while the game is not ready
-- (main menu, not exactly one player, skill data not loaded).
local ids = require("lib.ids")

local M = {}
local LEVEL_UNIT = 32   -- the save stores 32 per skill level (VERIFIED)

local function num(x) return tonumber(tostring(x)) end

local slug_ids = {}     -- slug -> node id (cached; the hash never changes)
local function node_id(slug)
    local id = slug_ids[slug]
    if not id then id = ids.node(slug); slug_ids[slug] = id end
    return id
end

function M.read(slugs)
    local session = runtime.world.session_id()
    if session == 0 then return nil end
    local players = runtime.ecs.query("keen::ecs::PlayerInput")
    if not players or #players ~= 1 then return nil end
    local player = players[1]
    local skills = runtime.ecs.read(player, "keen::ecs::UnlockedSkillNodes")
    if not skills or not skills.initialized then return nil end
    -- A node the player can buy but has not bought is stored with 0; bought nodes store 32 per level, and nodes
    -- without levels (max level 0) store 32 once bought (VERIFIED with the probe).
    local levels = {}
    for _, slug in ipairs(slugs) do levels[node_id(slug)] = 0 end
    for i, node in ipairs(skills.knownSkillNodes) do
        local id = num(node.value)
        if levels[id] then levels[id] = math.floor((num(skills.unlockLevel[i].value) or 0) / LEVEL_UNIT) end
    end
    return { session = session, player = player, level = function(slug) return levels[node_id(slug)] or 0 end }
end

return M
