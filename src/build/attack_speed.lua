-- PREGAME: melee attack speed of a vanilla node (two-handed weapons a bit stronger).
--
-- How the game does it (research; docs/mechanics/attack-speed-and-animation.md#pitfalls): Heavy Hitter / Swift Blades have no program.
-- Every combo step of an attack sequence (keen::actor::ActorSequenceResource) holds keen::actor::SetActionOportunity
-- events in pairs per input (triggeredBy Primary / Heavy): one ungated, one with requiredSkill = the node GUID and an
-- earlier followUpTime (the moment the next attack starts). Greatsword: 0.816 s -> 0.716 s with Heavy Hitter.
-- The node's own config (1674724000) only fills the tooltip.
--
-- This step walks the attack sequences of seed weapons (ItemInfo.sequences, then every opportunity's followUp),
-- logs every gated opportunity with its ungated twin, and sets the gated followUpTime to
--   ungated / (1 + bonus)        (attack speed +bonus; never before the window opens, `time`)
-- mode = "scan": log only; "one": edit the first sequence found (test whether ShroudForge saves the edit); "all".
-- RISK (docs/mechanics/attack-speed-and-animation.md#pitfalls): rewriting the event list of a sequence with complex events made the startup save panic once
-- (dagger Crash Down) and every mod's asset changes were rolled back. Check the log for "Asset mods failed".
local log = require("lib.log")
local sequences = require("build.sequences")

local M = {}

local SEQ_TYPE = "keen::actor::ActorSequenceResource"
local OPP = "keen::actor::SetActionOportunity"
local ZERO = "00000000-0000-0000-0000-000000000000"
local MAX_SEQUENCES = 300

local function num(x) return tonumber(tostring(x)) end
local function s(x) return tostring(x) end

-- Walk: returns the list of sequences with gated opportunities:
-- { guid, edits = { [sub] = { [event index] = { trigger, time, fut, twin } } }, n }
local function walk(spec)
    local queue, seen, found, visited = {}, {}, {}, 0
    local function push(g)
        g = s(g)
        if g ~= ZERO and #g == 36 and not seen[g] then seen[g] = true; queue[#queue + 1] = g end
    end
    for _, item in ipairs(spec.seeds) do
        local ok, res = pcall(game.assets.get_resource, item, "keen::ItemInfo")
        if ok and res then
            for _, e in ipairs(res.data.sequences) do push(e.sequence) end
        else log.err("attack speed: seed item " .. item .. " not found") end
    end
    local qi = 1
    while qi <= #queue and visited < MAX_SEQUENCES do
        local g = queue[qi]; qi = qi + 1
        local ok, res = pcall(game.assets.get_resource, g, SEQ_TYPE)
        if ok and res then
            visited = visited + 1
            local rec = { guid = g, edits = {}, n = 0 }
            for k, ss in ipairs(res.data.subSequences) do
                local gated, twins = {}, {}
                local types, order = {}, {}
                if spec.scan_all then
                    -- (wand/staff research) every event type of the subSequence, in first-seen order.
                    for _, e in ipairs(ss.events) do
                        local ty = s(e.type):gsub("^keen::actor::", "")
                        if not types[ty] then types[ty] = 0; order[#order + 1] = ty end
                        types[ty] = types[ty] + 1
                    end
                    local parts = {}
                    for _, ty in ipairs(order) do parts[#parts + 1] = ty .. " x" .. types[ty] end
                    local okl, len = pcall(function() return num(ss.sequence.length.value) end)
                    log.info(string.format("scan %s: %s sub%d '%s' length %s: %s", spec.key, g, k, s(ss.name),
                        (okl and len) and string.format("%.3f s", len / 1e9) or "?", table.concat(parts, ", ")))
                end
                for i, e in ipairs(ss.events) do
                    if s(e.type) == OPP then
                        local v = e.value
                        local fu = s(v.followUp)
                        push(fu)
                        if spec.scan_all then
                            local req = s(v.requiredSkill)
                            local node = "-"
                            if req ~= ZERO then
                                local okh, hv = pcall(function() return num(game.guid.hash(req)) end)
                                node = (okh and hv) or req
                            end
                            log.info(string.format("scan %s: %s sub%d ev%d %s open %.3f s followUp %.3f s -> %s req %s",
                                spec.key, g, k, i, s(v.triggeredBy), (num(v.time.value) or 0) / 1e9,
                                (num(v.followUpTime.value) or 0) / 1e9, fu == ZERO and "-" or fu, tostring(node)))
                        end
                        local key = s(v.triggeredBy) .. "|" .. fu
                        local req = s(v.requiredSkill)
                        if req == spec.node_guid then
                            gated[#gated + 1] = { i = i, key = key, trigger = s(v.triggeredBy),
                                time = num(v.time.value), fut = num(v.followUpTime.value) }
                        elseif req == ZERO then
                            twins[key] = num(v.followUpTime.value)
                        end
                    end
                end
                for _, ge in ipairs(gated) do
                    ge.twin = twins[ge.key]
                    rec.edits[k] = rec.edits[k] or {}
                    rec.edits[k][ge.i] = ge
                    rec.n = rec.n + 1
                end
            end
            if rec.n > 0 then found[#found + 1] = rec end
        end
    end
    return found, visited, #queue
end

local function target_time(spec, ge)
    if not ge.twin then return nil end
    local t = math.floor(ge.twin / (1 + spec.bonus) + 0.5)
    if ge.time and t < ge.time then t = ge.time end
    return t
end

local function edit(spec, rec)
    local res = game.assets.get_resource(rec.guid, SEQ_TYPE)
    local d = res.data
    local changed = 0
    for k, evs in pairs(rec.edits) do
        local ss = d.subSequences[k]
        local list = {}
        for i, e in ipairs(ss.events) do
            local ge = evs[i]
            local t = ge and target_time(spec, ge)
            if t then
                -- A new event from a plain table (assigning the reflected struct made the save panic, build/sequences.lua)
                local v = sequences.plain(e.value, 6)
                v.followUpTime = { value = t }
                e = { type = OPP, value = v }
                changed = changed + 1
            end
            list[i] = e
        end
        ss.events = list
        d.subSequences[k] = ss
    end
    res.data = d
    -- Read back the first edited value.
    local check = game.assets.get_resource(rec.guid, SEQ_TYPE).data
    for k, evs in pairs(rec.edits) do
        for i, ge in pairs(evs) do
            local now = num(check.subSequences[k].events[i].value.followUpTime.value)
            return changed, string.format("sub%d ev%d %s: %.3f -> read back %.3f s", k, i, ge.trigger,
                (ge.fut or 0) / 1e9, (now or 0) / 1e9)
        end
    end
    return changed, "nothing to read back"
end

function M.run(key, spec)
    if type(spec.seeds) ~= "table" then return end   -- live windows only (ingame/seq_mods.lua), nothing to scan
    spec.key = key
    spec.bonus = spec.bonus or 0
    spec.mode = spec.mode or "scan"
    local found, visited, queued = walk(spec)
    local total = 0
    for _, rec in ipairs(found) do
        for k, evs in pairs(rec.edits) do
            for i, ge in pairs(evs) do
                total = total + 1
                local t = target_time(spec, ge)
                log.info(string.format("attack speed %s: %s sub%d ev%d %s open %.3f s, followUp %.3f s (ungated %s) -> %s",
                    key, rec.guid, k, i, ge.trigger, (ge.time or 0) / 1e9, (ge.fut or 0) / 1e9,
                    ge.twin and string.format("%.3f", ge.twin / 1e9) or "none",
                    t and string.format("%.3f s", t / 1e9) or "unchanged (no twin)"))
            end
        end
    end
    log.info(string.format("attack speed %s: %d sequence(s) walked (%d queued), %d with the node, %d gated opportunities; mode %s, bonus +%d%%",
        key, visited, queued, #found, total, spec.mode, math.floor(spec.bonus * 100 + 0.5)))
    if spec.mode == "scan" then return end
    local limit = spec.mode == "one" and 1 or #found
    for n = 1, math.min(limit, #found) do
        local ok, changed, info = pcall(edit, spec, found[n])
        if ok then
            log.info(string.format("attack speed %s: edited %s, %d event(s); %s", key, found[n].guid, changed, info))
        else
            log.err("attack speed " .. key .. ": edit of " .. found[n].guid .. " failed: " .. tostring(changed))
        end
    end
end

return M
