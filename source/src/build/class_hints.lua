-- Class labels, placed from the editor's layout.
-- The skill tree's class labels ("Survivor", "Beastmaster", ...) are data: keen::FbUiBundle -> menu.skilltree.classHints,
-- one keen.UiSkillTreeClassHint per label (docs/mechanics/skill-tree.md "Class labels"). The Better Skills editor drags them
-- and its Export writes `class_hints` into tuning/vanilla.lua (shared by both layouts; docs/flameborn-skills/editor.md "Dumps and class labels"):
--   class_hints = { { index = 1, label = "<label GUID>", text = "Survivor", direction = 225, distance = 1800 }, ... }
-- index: the game's array position (1-based, as the dumper counts); label: the label's LocaTag GUID, checked so a game
-- update that reorders the array cannot move the wrong label; text: for the reader only. Only direction (whole degrees, an
-- i32 in the game) and distance past the centre ring change; text, colour and isPrimary stay the game's.
-- No detached copy possible: the game reads its one UI bundle, so this writes onto it, as build/tree_zoom.lua does (VERIFIED
-- there). Risk: the startup save may fail to convert this large resource (log "Asset mods failed"); an empty
-- class_hints writes nothing. Pregame only; runs after build/apply.lua.
local log = require("lib.log")
local skills = require("lib.skills")

local M = {}

local BUNDLE_TYPE = "keen::FbUiBundle"

local function norm_guid(g) return (tostring(g or ""):gsub("[{}]", "")):lower() end

-- Plain values of the native label array: { { label, direction, distance }, ... } in array order.
local function read(hints)
    local out = {}
    for i, h in ipairs(hints) do
        out[i] = { label = norm_guid(tostring(h.label)), direction = tonumber(tostring(h.directionDegrees)),
            distance = tonumber(tostring(h.distanceFromRing)) }
    end
    return out
end

function M.run()
    local d = skills.optional("tuning.vanilla")
    local want = type(d) == "table" and type(d.class_hints) == "table" and d.class_hints or {}
    if #want == 0 then return end

    local list = game.assets.get_resources_by_type(BUNDLE_TYPE)
    if #list ~= 1 then
        log.err(string.format("class labels: expected one %s, found %d; nothing written", BUNDLE_TYPE, #list))
        return
    end
    local res = list[1]
    local data = res.data
    local menu = data.menu
    local st = menu.skilltree
    local have = read(st.classHints)

    -- Validate first, write after: a label whose GUID does not match its index is skipped (logged), the rest go on.
    local todo, skipped = {}, 0
    for _, w in ipairs(want) do
        local i, cur = tonumber(w.index), nil
        if i then cur = have[i] end
        local name = tostring(w.text or w.index)
        if not cur then
            log.err("class labels: " .. name .. ": no label at index " .. tostring(w.index)); skipped = skipped + 1
        elseif w.label and norm_guid(w.label) ~= cur.label then
            log.err(string.format("class labels: %s: index %d holds label %s, not %s (game update?); skipped", name, i,
                cur.label, norm_guid(w.label)))
            skipped = skipped + 1
        elseif type(w.direction) ~= "number" or type(w.distance) ~= "number" then
            log.err("class labels: " .. name .. ": direction / distance missing"); skipped = skipped + 1
        elseif math.floor(w.direction + 0.5) ~= cur.direction or math.abs(w.distance - (cur.distance or 0)) > 0.01 then
            todo[#todo + 1] = { i = i, name = name, direction = math.floor(w.direction + 0.5) % 360, distance = w.distance,
                was = cur }
        end
    end
    if #todo == 0 then
        log.info(string.format("class labels: %d in tuning/vanilla.lua, none differs from the game%s", #want,
            skipped > 0 and string.format(", %d skipped", skipped) or ""))
        return
    end

    -- Field writes on the elements (as tree.lua writes link fields), then the chain back up, as build/tree_zoom.lua does.
    local hints = st.classHints
    for _, c in ipairs(todo) do
        local h = hints[c.i]
        h.directionDegrees = c.direction
        h.distanceFromRing = c.distance
    end
    st.classHints = hints
    menu.skilltree = st
    data.menu = menu
    res.data = data

    -- Read back from a fresh lookup: the log says what the game now holds.
    local check = read(game.assets.get_resources_by_type(BUNDLE_TYPE)[1].data.menu.skilltree.classHints)
    local ok, parts = 0, {}
    for _, c in ipairs(todo) do
        local r = check[c.i]
        local good = r and r.direction == c.direction and math.abs((r.distance or 0) - c.distance) < 0.01
        if good then ok = ok + 1 end
        parts[#parts + 1] = string.format("%s %s/%s -> %s/%s%s", c.name, tostring(c.was.direction), tostring(c.was.distance),
            tostring(c.direction), tostring(c.distance), good and "" or " (READ BACK " .. tostring(r and r.direction) .. "/" ..
            tostring(r and r.distance) .. ")")
    end
    local line = string.format("class labels: %d of %d moved (direction/distance): %s", ok, #todo, table.concat(parts, "; "))
    if ok == #todo then log.info(line) else log.err(line) end
end

return M
