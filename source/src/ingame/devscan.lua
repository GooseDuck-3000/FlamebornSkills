-- DEVELOPMENT ONLY (setting "Load test skills"): research scans in the running game, once per world, in slices with
-- garbage collection (safe for the shared Lua reference pool; startup could not read all templates). Runs in the
-- core because the dumper's update never ran under ShroudForge 1.8.1.
--   * templates (off; found rats and wolves): names matching TEMPLATE_PATTERNS;
--   * emotes (off: one resource ba29e2d5…, 11 entries { emoteId, actionSequence, chatMessage }):
--     every keen::EmoteResource written out;
--   * sounds: keen::SoundResource debug names matching SOUND_PATTERNS, then the
--     keen::SoundContainerResource entries that play them (a container GUID is what a sound event plays);
--   * every update: the player's keen::ecs::TriggerEmoteAction component and PlayerInput.fromClient emote fields,
--     logged when they change (use the emote wheel once to see what an emote writes).
-- Log lines start with "devscan:".
local log = require("lib.log")

local M = {}

local TEMPLATE_SCAN = false
local TEMPLATE_PATTERNS = { "Rat", "_rat", "rat_", "Companion", "Summon", "Totem", "Wolf" }   -- case-sensitive
-- lower-case substrings of sound debug names
-- a wide net: "whistl" alone found nothing (557 matches: NPC emotes, wolves, the player's pet dog); wider net
local SOUND_PATTERNS = { "whist", "player_foley_emote", "player_emote", "vo_player", "player_vo", "player_voice",
    "horn", "flute", "signal", "beckon", "_call" }
local MAX_SOUND_HITS = 300
local SLICE = 300

local function ser(x, depth)
    depth = depth or 5
    local t = type(x)
    if t == "string" then return '"' .. x .. '"' end
    if t ~= "table" and t ~= "userdata" then return tostring(x) end
    if depth <= 0 then return tostring(x) end
    local parts = {}
    local ok = pcall(function()
        for k, v in pairs(x) do parts[#parts + 1] = tostring(k) .. "=" .. ser(v, depth - 1) end
    end)
    if not ok or #parts == 0 then
        pcall(function() for i, v in ipairs(x) do parts[#parts + 1] = ser(v, depth - 1) end end)
    end
    if #parts == 0 then return tostring(x) end
    table.sort(parts)
    return "{" .. table.concat(parts, " ") .. "}"
end

local function long_line(prefix, text)
    -- split very long dumps into numbered log lines of 1500 characters
    local n = math.ceil(#text / 1500)
    for i = 1, n do
        log.info(string.format("devscan: %s [%d/%d] %s", prefix, i, n, text:sub((i - 1) * 1500 + 1, i * 1500)))
    end
end

local scan = { session = nil }

local function reset(session)
    scan = { session = session, stage = TEMPLATE_SCAN and "templates" or "sounds", i = 0, hits = 0,
        sound_names = {}, sound_hits = 0, emote_seen = nil, input_seen = nil }
end

local function sliced(type_name, per_item)
    local ok, list = pcall(game.assets.get_loaded_resources_by_type, type_name)
    if not ok or not list then return false end
    local total = #list
    local last = math.min(scan.i + SLICE, total)
    for k = scan.i + 1, last do
        local res = list[k]
        pcall(per_item, res)
        list[k] = nil
    end
    scan.i = last
    list = nil
    collectgarbage("collect")
    if scan.i >= total then
        scan.i = 0
        return true, total
    end
    return false
end

local function lower_match(name)
    local l = name:lower()
    for _, p in ipairs(SOUND_PATTERNS) do
        if l:find(p, 1, true) then return true end
    end
    return false
end

local STAGES = {
    templates = function()
        local done, total = sliced("keen::ecs::TemplateResource", function(res)
            local name = tostring(res.data.name)
            for _, p in ipairs(TEMPLATE_PATTERNS) do
                if name:find(p, 1, true) then
                    scan.hits = scan.hits + 1
                    log.info("devscan: template " .. name .. " " .. tostring(res.guid))
                    return
                end
            end
        end)
        if done then log.info("devscan: " .. total .. " templates read, " .. scan.hits .. " matching"); return "emotes" end
    end,
    emotes = function()
        local done, total = sliced("keen::EmoteResource", function(res)
            long_line("emote " .. tostring(res.guid), ser(res.data, 6))
        end)
        if done then log.info("devscan: " .. tostring(total) .. " emote resource(s) read"); return "sounds" end
    end,
    sounds = function()
        local done, total = sliced("keen::SoundResource", function(res)
            local name = tostring(res.data.debugName)
            if lower_match(name) then
                scan.sound_names[tostring(res.guid)] = name
                scan.sound_hits = scan.sound_hits + 1
                if scan.sound_hits <= MAX_SOUND_HITS then
                    local dur
                    pcall(function() dur = (tonumber(tostring(res.data.duration.value)) or 0) / 1e9 end)
                    log.info(string.format("devscan: sound %s %s (%.2f s)", name, tostring(res.guid), dur or -1))
                end
            end
        end)
        if done then
            log.info("devscan: " .. total .. " sounds read, " .. scan.sound_hits .. " matching "
                .. table.concat(SOUND_PATTERNS, " "))
            return "containers"
        end
    end,
    containers = function()
        local done, total = sliced("keen::SoundContainerResource", function(res)
            local names = {}
            for _, e in ipairs(res.data.entries) do
                local sg
                pcall(function() sg = tostring(e.value.sound) end)
                local n = sg and scan.sound_names[sg]
                if n then names[#names + 1] = n end
            end
            if #names > 0 then
                log.info("devscan: sound container " .. tostring(res.guid) .. " plays " .. table.concat(names, ", "))
            end
        end)
        if done then log.info("devscan: " .. total .. " sound containers read"); return "done" end
    end,
}

-- The player's emote state, logged when it changes.
local function watch_emotes()
    local players = runtime.ecs.query("keen::ecs::PlayerInput")
    if not players or #players ~= 1 then return end
    local p = players[1]
    local ok, comp = pcall(runtime.ecs.read, p, "keen::ecs::TriggerEmoteAction")
    local text = ok and comp and ser(comp, 4) or ("unreadable: " .. tostring(comp))
    if text ~= scan.emote_seen then
        scan.emote_seen = text
        long_line("player TriggerEmoteAction", text)
    end
    local inp = runtime.ecs.read(p, "keen::ecs::PlayerInput")
    if inp then
        local parts = {}
        pcall(function()
            for k, v in pairs(inp.fromClient) do
                if tostring(k):lower():find("emote", 1, true) then parts[#parts + 1] = tostring(k) .. "=" .. ser(v, 4) end
            end
        end)
        local t2 = #parts > 0 and table.concat(parts, " ") or "no emote field in PlayerInput.fromClient"
        if t2 ~= scan.input_seen then
            scan.input_seen = t2
            long_line("player PlayerInput.fromClient emote", t2)
        end
    end
end

function M.step()
    local session = runtime.world.session_id()
    if session == 0 then return end
    if scan.session ~= session then reset(session) end
    pcall(watch_emotes)
    local stage = STAGES[scan.stage]
    if stage then
        local nxt = stage()
        if nxt then scan.stage = nxt end
    end
end

return M
