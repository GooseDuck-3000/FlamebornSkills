-- Item index and item classification.
--
-- Index: item id -> technical name (debugName).
-- ItemInfo has 8000+ entries and every value read creates Lua references, so the index is built a
-- slice per update, with a garbage collection after each slice (without it the runtime reaches its
-- reference limit and stops). Stores ids and names only, never resource objects.
local log = require("lib.log")
local M = {}

local SLICE = 400   -- items per update while building (100 took ~10 s after loading)
local ITEM_TYPE = "keen::ItemInfo"

local function num(x) return tonumber(tostring(x)) end

local index   -- { session, items, i, total, byid = {id -> name}, done }
              -- Built once per game launch and kept across worlds (Lua state persists; ids do not change).

-- Advances the index by one slice. Returns the finished index, or nil while it is still being built.
function M.step()
    if index and index.done then return index end
    local session = runtime.world.session_id()
    if session == 0 then return nil end
    -- A build interrupted by leaving the world holds stale resource objects: start over.
    if index and index.session ~= session then index = nil; collectgarbage("collect") end
    if not index then
        -- Right after a world loads the listing can be "unavailable" for one update; just try again later.
        local ok, items = pcall(game.assets.get_loaded_resources_by_type, ITEM_TYPE)
        if not ok or not items then return nil end
        index = { session = session, items = items, i = 1, total = #items, byid = {}, done = false }
        log.info("indexing " .. index.total .. " items")
        return nil
    end
    local last = math.min(index.i + SLICE - 1, index.total)
    for n = index.i, last do
        local res = index.items[n]
        local ok, name, id = pcall(function()
            local d = res.data
            return tostring(d.debugName or ""), num(d.itemId.value)
        end)
        if ok and id then index.byid[id] = name end
    end
    index.i = last + 1
    collectgarbage("collect")
    if index.i > index.total then
        index.done, index.items = true, nil
        collectgarbage("collect")
        log.info("item index ready: " .. index.total .. " items")
        return index
    end
    return nil
end

-- Classification from the technical name. Observed patterns:
--   Weapon_T3_2H_DaggersEpic_02, Weapon_T0-TX_1H_Sword_Enemy_DepletedFogger, Tool_T1_Pickaxe_Scrap_Grassland
--   lore weapons: Weapon_T2_2H_Lore_BowEpic_Ministory_15, crafted ones Craft_Weapon_T2_2H_Lore_Daggers_... (their kind
--   must not read as "Lore", or the Skill key never sees a lore bow)
-- Daggers are stored as 2H ("2H_Daggers"). A rarity suffix on the kind (Epic, Leg, Legendary) is dropped. The only 1H
-- "Hammer" names are lore maces, so a one-handed Hammer counts as a Mace.
local class_cache = {}
function M.classify(name)
    local c = class_cache[name]
    if c then return c end
    local base = name:gsub("^Craft_", "")
    local hands, rest = base:match("^Weapon_[^_]+_([12]H)_(.+)")
    local kind = rest and rest:gsub("^Lore_", ""):match("^%a+")
    if kind then
        kind = kind:gsub("Epic$", ""):gsub("Legendary$", ""):gsub("Leg$", "")
        if hands == "1H" and kind == "Hammer" then kind = "Mace" end
        c = { family = "weapon", hands = hands, kind = kind }
    else
        kind = base:match("^Tool_[^_]+_(%a+)")
        c = kind and { family = "tool", kind = kind } or { family = "other" }
    end
    class_cache[name] = c
    return c
end

local function has(list, v)
    for _, x in ipairs(list) do if x == v then return true end end
    return false
end

-- Item filter used by skill files:
--   { family = "weapon"|"tool", hands = "1H"|"2H", kinds = {...}, exclude_kinds = {...} }
-- Every given key must match; absent keys match anything.
function M.matches(name, f)
    if not f then return true end
    local c = M.classify(name)
    if f.family and c.family ~= f.family then return false end
    if f.hands and c.hands ~= f.hands then return false end
    if f.kinds and not has(f.kinds, c.kind) then return false end
    if f.exclude_kinds and has(f.exclude_kinds, c.kind) then return false end
    return true
end

return M
