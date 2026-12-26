-- PREGAME: fixes for vanilla item data (docs/data/vanilla-bugs.md), for every player, no node needed.
--
-- V4, Bronze Poison arrows: the item's action sequence entry carries the tag of the REGULAR arrows; every other poison arrow
-- has the SPECIAL one. The bow reads the tag to choose the multi-shot node (docs/mechanics/ammunition.md): regular = Multi
-- Shot and Spread, special = Multi Shot Trigger. The fix gives the item the special tag.
--
-- In-place edit of the vanilla item, as the gated item entries (build/sequences.lua gated_variant): inventories and recipes refer
-- to it by GUID. Every startup begins from vanilla data, so ENABLE = false retires it cleanly. An item with another name, or
-- without the expected tag (game update, or fixed by the game), is left as it is.
local log = require("lib.log")
local plain = require("build.sequences").plain

local M = {}

local ENABLE = true
local ITEM_TYPE = "keen::ItemInfo"
local TAG_REGULAR = "5f69ab04-2623-4a34-9765-cc521a918944"
local TAG_SPECIAL = "b6e99650-1a6f-4566-8584-5e97e303b15f"

local ITEMS = {
    { guid = "9b5f2028-13bc-4913-abb2-9a87fc94aad7", name = "Ammo_T3_Arrow_Bronze_Poison_lvl20",
      from = TAG_REGULAR, to = TAG_SPECIAL },
}

local function fix(it)
    local res = game.assets.get_resource(it.guid, ITEM_TYPE)
    if not res then error("not found") end
    local d = res.data
    if tostring(d.debugName) ~= it.name then error("is " .. tostring(d.debugName) .. ", expected " .. it.name) end
    local list, changed, seen = {}, 0, {}
    for i, s in ipairs(d.sequences) do
        local tag = tostring(s.sequenceEntityTag)
        seen[#seen + 1] = tag
        if tag == it.from then
            local p = plain(s, 6)   -- detached copy of the entry: only the tag differs
            p.sequenceEntityTag = it.to
            list[i] = p
            changed = changed + 1
        else
            list[i] = s
        end
    end
    if changed == 0 then
        log.info("item fixes: " .. it.name .. ": tag is " .. table.concat(seen, ", ") .. ", nothing to fix")
        return
    end
    d.sequences = list
    res.data = d
    local back = {}
    for _, s in ipairs(game.assets.get_resource(it.guid, ITEM_TYPE).data.sequences) do
        back[#back + 1] = tostring(s.sequenceEntityTag)
    end
    log.info(string.format("item fixes: %s: %d of %d sequence tag(s) %s -> %s (stored: %s)", it.name, changed, #list, it.from, it.to,
        table.concat(back, ", ")))
end

function M.run()
    if not ENABLE then return end
    for _, it in ipairs(ITEMS) do
        local ok, err = pcall(fix, it)
        if not ok then log.err("item fixes: " .. it.name .. ": " .. tostring(err)) end
    end
    collectgarbage("collect")
end

return M
