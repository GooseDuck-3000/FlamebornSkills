-- The ONLY module that writes live action sequence values (attack speed tuning).
--
-- Why live: rewriting an attack sequence in pregame makes ShroudForge's startup save panic and rolls back every mod
-- (docs/mechanics/attack-speed-and-animation.md#pitfalls). In game, game.assets.write_loaded_field changes one scalar of a loaded resource
-- (the item-values route, docs/mechanics/items.md#how-to) without any save.
--
-- What: skill files with `attack_speed.windows` list SetActionOportunity events:
-- { sequence GUID, event index (pregame scan, informational), open s, gated s, ungated s }. Their followUpTime (ns)
-- becomes min(gated, ungated / (1 + bonus)), never before the window opens.
--   * Gated windows (Heavy Hitter): only players owning the node use them, so they are always set.
--   * `ungated = true` + `owner_only = true` (wand test): the window has no gate, so it is set only
--     while the LOCAL player owns the skill's node and restored otherwise. CLIENT/SINGLE-PLAYER TEST ONLY: the value
--     lives on the shared resource, so every player on this machine (or host) gets it. The DLL version comes later.
-- Values are in memory only (a restart gives the vanilla values back).
--
-- The pregame event index does NOT match the live list; windows are found by content (followUpTime = the
-- scanned vanilla value, requiredSkill when readable). A value shared by more events than the scan has
-- windows is ambiguous and skipped. One diagnostic line per sequence (first world) shows what was found where.
local log = require("lib.log")
local skills = require("lib.skills")
local context = require("ingame.context")

local M = {}

local SEQ_TYPE = "keen::actor::ActorSequenceResource"
local TOL = 2000000          -- 2 ms: scanned values are logged rounded to 1 ms
local MAX_EVENTS = 80
local MAX_TRIES = 8          -- runs per change; resources may be unavailable right after loading
local OWNER_EVERY = 4        -- updates between node level reads (1 s)
local EV = "subSequences[1].events[%d]"
local FIELD_PATHS = { ".value.%s", ".%s" }   -- the event is a BlobVariant: with and without its `.value`
local ZERO = "00000000-0000-0000-0000-000000000000"

local seqs                   -- { [guid] = { slug, node_guid, bonus, ungated, owner_only, windows = { w... } } }
local owner_slugs            -- slugs whose node level decides owner_only sequences
local session
local applied, tries = {}, {}        -- guid -> desired state applied this session / runs spent on it
local originals = {}         -- "guid#i" -> original ns (kept across worlds until restored)
local diag_done = {}
local tick, owned = 0, {}

local function load_jobs()
    seqs, owner_slugs = {}, {}
    local seen_owner = {}
    for _, s in ipairs(skills.load(shroudforge.settings.get("load_test_ops", false))) do
        local a = s.attack_speed
        if type(a) == "table" and (type(a.windows) == "table" or type(a.edits) == "table") then
            a.windows = a.windows or {}
            local function seq_of(guid)
                local q = seqs[guid]
                if not q then
                    q = { slug = s.slug, node_guid = a.node_guid, bonus = a.bonus or 0, ungated = a.ungated == true,
                          owner_only = a.owner_only == true, windows = {}, edits = {} }
                    seqs[guid] = q
                end
                return q
            end
            for _, w in ipairs(a.windows) do local q = seq_of(w[1]); q.windows[#q.windows + 1] = w end
            -- `edits = { { sequence, field ("time" | "duration"), at s (the event's time), from s, to s } }`:
            -- every event at `at` whose `field` reads `from` is set to `to` (all events sharing that time move together,
            -- so the event list stays in time order).
            for _, e in ipairs(a.edits or {}) do local q = seq_of(e[1]); q.edits[#q.edits + 1] = e end
            if a.owner_only and not seen_owner[s.slug] then
                seen_owner[s.slug] = true
                owner_slugs[#owner_slugs + 1] = s.slug
            end
        end
    end
end

local function read(res, i, field)
    for _, fp in ipairs(FIELD_PATHS) do
        local path = string.format(EV, i) .. string.format(fp, field)
        local ok, v = pcall(game.assets.read_loaded_field, res, path)
        if ok and v ~= nil then return v, path end
    end
    return nil
end

local function target_of(w, bonus)
    local t = math.min(w[4] * 1e9, w[5] * 1e9 / (1 + bonus))
    if t < w[3] * 1e9 then t = w[3] * 1e9 end
    return math.floor(t + 0.5)
end

local function gate_ok(q, req)
    if req == nil then return true end
    if q.ungated then return req == ZERO or req:find("^0+%-0+%-0+%-0+%-0+$") ~= nil end
    return req == q.node_guid
end

-- One sequence: find its windows by content and write (enabled) or restore them. Returns set, wanted, notes, retry.
local function run_seq(guid, q, enabled)
    local okr, res = pcall(game.assets.get_loaded_resource, guid, SEQ_TYPE)
    if not okr or not res then return 0, #q.windows, { guid:sub(1, 8) .. " not loaded" }, true end
    local found, readable, misses = {}, 0, 0
    for i = 1, MAX_EVENTS do
        local fut, path = read(res, i, "followUpTime.value")
        if type(fut) == "number" then
            readable = readable + 1
            misses = 0
            -- requiredSkill alone can read nothing; try the GUID's likely sub-paths too.
            local req
            for _, f in ipairs({ "requiredSkill", "requiredSkill.value", "requiredSkill.guid", "requiredSkill.id" }) do
                local v = read(res, i, f)
                if v ~= nil then req = tostring(v):lower(); break end
            end
            found[#found + 1] = { i = i, fut = fut, path = path, req = req }
        else
            misses = misses + 1
            if misses >= 12 and i > 20 then break end
        end
    end
    local set, notes, retry, used = 0, {}, false, {}
    for _, w in ipairs(q.windows) do
        local target = target_of(w, q.bonus)
        local hit, cands = nil, 0
        for _, e in ipairs(found) do
            local key = guid .. "#" .. e.i
            local val_ok = math.abs(e.fut - w[4] * 1e9) < TOL or (originals[key] and math.abs(e.fut - target) < TOL)
            if not used[e.i] and gate_ok(q, e.req) and val_ok then
                cands = cands + 1
                hit = hit or e
            end
        end
        -- Without a readable gate, a value shared by more events than the scan has windows with that value is
        -- ambiguous (the wrong event would be changed): skip it.
        local same = 0
        for _, w2 in ipairs(q.windows) do if math.abs(w2[4] - w[4]) < 0.002 then same = same + 1 end end
        if hit and hit.req == nil and cands > same then
            notes[#notes + 1] = string.format("%s window %.3f s ambiguous (%d events, gate unreadable): skipped",
                guid:sub(1, 8), w[4], cands)
        elseif not hit then
            notes[#notes + 1] = string.format("%s window %.3f s not found", guid:sub(1, 8), w[4])
        else
            used[hit.i] = true
            local key = guid .. "#" .. hit.i
            if not originals[key] and math.abs(hit.fut - w[4] * 1e9) < TOL then originals[key] = hit.fut end
            local want = enabled and target or originals[key]
            if want == nil or math.abs(hit.fut - want) < 1 then
                set = set + 1
            else
                local okw, wrote, why = pcall(game.assets.write_loaded_field, res, hit.path, want, hit.fut)
                if okw and wrote then set = set + 1
                else notes[#notes + 1] = key .. " write: " .. tostring(okw and why or wrote); retry = true end
            end
        end
    end
    if not diag_done[guid] then
        diag_done[guid] = true
        local parts = {}
        for _, e in ipairs(found) do
            local mark = ""
            if e.req ~= nil then mark = (e.req == q.node_guid) and "*" or (gate_ok({ ungated = true }, e.req) and "" or "?") end
            parts[#parts + 1] = string.format("%d:%.3f%s", e.i, e.fut / 1e9, mark)
        end
        log.info(string.format("attack speed (live) %s %s: %d event(s) with followUpTime [%s] (* = gated by the node%s)",
            q.slug, guid:sub(1, 8), readable, table.concat(parts, " "),
            (found[1] and found[1].req == nil) and "; gate unreadable" or ""))
    end
    return set, #q.windows, notes, retry
end

-- Event time / duration edits of one sequence. Matches by the event's live `time` and the field's value;
-- restores from `originals` (key guid#i#field). Returns set, wanted, notes, retry.
local function run_edits(guid, q, enabled)
    local okr, res = pcall(game.assets.get_loaded_resource, guid, SEQ_TYPE)
    if not okr or not res then return 0, #q.edits, { guid:sub(1, 8) .. " not loaded" }, true end
    local events, misses = {}, 0
    for i = 1, MAX_EVENTS do
        local t, tpath = read(res, i, "time.value")
        if type(t) == "number" then
            misses = 0
            local d, dpath = read(res, i, "duration.value")
            events[#events + 1] = { i = i, time = t, tpath = tpath, dur = d, dpath = dpath }
        else
            misses = misses + 1
            if misses >= 12 and i > 20 then break end
        end
    end
    local set, notes, retry, wanted = 0, {}, false, 0
    for _, e in ipairs(q.edits) do
        local field, at, from, to = e[2], e[3] * 1e9, e[4] * 1e9, e[5] * 1e9
        local n = 0
        for _, ev in ipairs(events) do
            local key = guid .. "#" .. ev.i .. "#" .. field
            local cur = field == "time" and ev.time or ev.dur
            local path = field == "time" and ev.tpath or ev.dpath
            -- The event is identified by its ORIGINAL time (for a time edit: the original value itself).
            local orig_time = originals[guid .. "#" .. ev.i .. "#time"] or ev.time
            if type(cur) == "number" and path and math.abs(orig_time - at) < TOL then
                local orig = originals[key]
                if not orig and math.abs(cur - from) < TOL then orig = cur; originals[key] = cur end
                if orig then
                    n = n + 1
                    wanted = wanted + 1
                    local want = enabled and math.floor(to + 0.5) or orig
                    if math.abs(cur - want) < 1 then set = set + 1
                    else
                        local okw, wrote, why = pcall(game.assets.write_loaded_field, res, path, want, cur)
                        if okw and wrote then set = set + 1
                        else notes[#notes + 1] = key .. " write: " .. tostring(okw and why or wrote); retry = true end
                    end
                end
            end
        end
        if n == 0 then
            notes[#notes + 1] = string.format("%s: no event at %.3f s with %s %.3f s", guid:sub(1, 8), e[3], field, e[4])
        end
    end
    if not diag_done[guid .. "#edits"] then
        diag_done[guid .. "#edits"] = true
        local parts = {}
        for _, ev in ipairs(events) do
            parts[#parts + 1] = string.format("%d:%.3f%s", ev.i, ev.time / 1e9,
                type(ev.dur) == "number" and ev.dur > 0 and string.format("+%.3f", ev.dur / 1e9) or "")
        end
        log.info(string.format("attack speed (live) %s %s: %d event time(s) [%s]", q.slug, guid:sub(1, 8), #events,
            table.concat(parts, " ")))
    end
    return set, wanted, notes, retry
end

function M.step()
    if not seqs then load_jobs() end
    if next(seqs) == nil then return end
    local s = runtime.world.session_id()
    if s == 0 then return end
    if s ~= session then session, applied, tries, owned = s, {}, {}, {} end
    -- Always on; kept as a flag for run_seq / run_edits.
    local enabled = true
    -- Node levels of owner_only skills (local player), about once a second.
    if #owner_slugs > 0 then
        tick = tick + 1
        if tick % OWNER_EVERY == 1 then
            local ctx = context.read(owner_slugs)
            if ctx then for _, slug in ipairs(owner_slugs) do owned[slug] = ctx.level(slug) > 0 end end
        end
    end
    local results = {}   -- slug -> { desired, set, total, notes }
    for guid, q in pairs(seqs) do
        local desired = enabled
        if q.owner_only then
            if owned[q.slug] == nil then desired = nil else desired = enabled and owned[q.slug] end
        end
        if desired ~= nil and applied[guid] ~= desired then
            tries[guid] = (tries[guid] or 0) + 1
            local a, b, n, retry = 0, 0, {}, false
            if #q.windows > 0 then a, b, n, retry = run_seq(guid, q, desired) end
            if #q.edits > 0 then
                local a2, b2, n2, r2 = run_edits(guid, q, desired)
                a, b, retry = a + a2, b + b2, retry or r2
                for _, x in ipairs(n2) do n[#n + 1] = x end
            end
            if not retry or tries[guid] >= MAX_TRIES then
                applied[guid], tries[guid] = desired, 0
                local r = results[q.slug] or { desired = desired, set = 0, total = 0, notes = {} }
                results[q.slug] = r
                r.set, r.total = r.set + a, r.total + b
                for _, x in ipairs(n) do r.notes[#r.notes + 1] = x end
            end
            collectgarbage("collect")
        end
    end
    for slug, r in pairs(results) do
        log.info(string.format("attack speed (live) %s: %s %d of %d window(s)%s", slug,
            r.desired and "set" or "restored", r.set, r.total,
            #r.notes > 0 and ("; " .. table.concat(r.notes, ", ")) or ""))
    end
end

return M
