-- PREGAME: action sequences (keen::actor::ActorSequenceResource), the data behind item use, interactions and
-- attacks. Research (sequences.jsonl):
--   * a resource has subSequences; each has `events` = BlobVariant<SequenceEvent>[] (typed events with a `time`).
--   * repair kit (e46613ca): UseItem_Consumable_RepairKit, PayUsageCost (consume = true) at 0.07 s and six
--     keen::actor::RepairAllItems { percentage = 0.08 } between 0.53 s and 4.3 s.
--   * sitting (b5e65ebc, the chair's InteractionOfferRuntime.defaultSequence 671400695): Interaction_Sit; two
--     keen::actor::SetActionOportunity at 0.8 s (triggeredBy Block / Primary, no follow-up) and a LoopEvent that
--     keeps you seated until you move or an action opportunity triggers.
--   * SetActionOportunity: triggeredBy (keen::actor::ActionSequenceTrigger: Primary, Heavy, Secondary, Tool, Evade,
--     Block, Jump, Glider, Interact, InteractHold, SpecialAbility, Sneak, Sit, ...), requiredSkill / forbiddenSkill
--     (node GUIDs), followUp (an ActorSequenceResource GUID), followUpTime.
-- ShroudForge builds a new event from { type = "<concrete type>", value = { fields } } and clones existing event
-- objects when they are assigned into a list.
local log = require("lib.log")
local programs = require("build.programs")

local M = {}

local SEQ_TYPE = "keen::actor::ActorSequenceResource"
local ZERO = "00000000-0000-0000-0000-000000000000"

local function num(x) return tonumber(tostring(x)) end

-- Reflected value -> plain Lua table (for building a new event from a vanilla one). Variants stay as they are.
local function plain(v, depth)
    local t = type(v)
    if t ~= "table" and t ~= "userdata" then return v end
    if depth <= 0 then return v end
    local name = tostring(v)
    if name:sub(1, 18) == "MappedVariantValue" or name:sub(1, 12) == "VariantValue" then return v end
    local out, any = {}, false
    local ok = pcall(function()
        for k, x in pairs(v) do any = true; out[k] = plain(x, depth - 1) end
    end)
    if not ok or not any then return v end
    return out
end

M.plain = plain   -- also used by build/attack_speed.lua

local function event_type(e) return tostring((pcall(function() return e.type end)) and e.type or "?") end

local function load_sub(guid, sub)
    local ok, res = pcall(game.assets.get_resource, guid, SEQ_TYPE)
    if not ok or not res then error("sequence " .. guid .. " not found") end
    local d = res.data
    local ss = d.subSequences[sub or 1]
    if not ss then error("sequence " .. guid .. " has no subSequence " .. tostring(sub or 1)) end
    return res, d, ss
end

-- Config values for a SpawnImpact, taken from vanilla SpawnImpacts (Begone). A SpawnImpact's
-- `impactValues.simple` (ImpactConfig variants: configId + value) fill the config-bound variables of the program it
-- spawns; data written into the program for such a variable did not show in game (Begone, ASSUMED: the
-- config value wins). The variants are vanilla objects, only read and placed in the new list (cloned on assignment, as
-- events are). picks = { { from = <sequence>, match = { field = "value" } (which SpawnImpact), configs = { ids } }, ... }
function M.pick_impact_values(picks)
    local out = {}
    for _, p in ipairs(picks) do
        local _, _, ss = load_sub(p.from, 1)
        local ev
        for _, e in ipairs(ss.events) do
            if event_type(e) == "keen::actor::SpawnImpact" then
                local ok = true
                for k, want in pairs(p.match or {}) do
                    if tostring(e.value[k]) ~= want then ok = false end
                end
                if ok then ev = e; break end
            end
        end
        if not ev then error("no matching SpawnImpact in " .. p.from) end
        for _, id in ipairs(p.configs) do
            local found
            for _, c in ipairs(ev.value.impactValues.simple) do
                if num(c.value.configId.value) == id then found = c; break end
            end
            if not found then error("config " .. id .. " not in the SpawnImpact of " .. p.from) end
            out[#out + 1] = found
        end
    end
    log.info("sequences: " .. #out .. " config value(s) picked from vanilla SpawnImpacts")
    return out
end

-- New sequence: a copy of a vanilla one, under our own GUID, without the event types in `drop`.
-- spec = { source = guid, expect_name = "...", drop = { ["keen::actor::PayUsageCost"] = true } }. Returns the GUID.
-- Every change to the copy is made HERE, before create_resource. A sequence we created cannot be edited
-- afterwards: re-reading it and assigning into its subSequences fails ("expected BlobArray<ActorSubSequenceResource>,
-- got userdata"). Optional, applied to the copy's event list:
--   add_events = { { from = guid, event_type = "...", time_ns = .., set = { field = value } } }  (as M.add_event)
--   retarget = { trigger = "Heavy", from = guid }: windows on `trigger` that lead to `from` lead to the copy itself
--   set_events = { { event_type = "...", set = { field = value } } }: fields of the copy's own events of that
--   type replaced (Evasion Lunge: the dodge attack's root motion scale). Every entry must match at least one event.
--   An entry may also hold `sphere_radius = r`: the event's sphere collider(s) get radius r.
-- DETACHED (rule "copies, not vanilla edits"; docs/mechanics/impact-programs.md#facts "Detached copies"). `res.data` is a
-- live view: editing it changes the vanilla sequence's events and resourceId in memory (Dagger Lunge once made
-- every player's vanilla heavy lunge, and the vanilla heavy took the copy's id; Smithing: the vanilla repair kit lost
-- its PayUsageCost). So the resource data and its subSequence are plain tables; the events stay the vanilla objects,
-- only read and cloned into the copy's new list.
function M.copy(key, spec)
    local _, live, live_ss = load_sub(spec.source, 1)
    local d, ss = plain(live, 1), plain(live_ss, 1)
    if type(d) ~= "table" or type(ss) ~= "table" then error("could not detach the source data (fields not listable)") end
    local name = tostring(ss.name)
    if spec.expect_name and name ~= spec.expect_name then
        error("source subSequence is '" .. name .. "', expected '" .. spec.expect_name .. "' (game update?)")
    end
    local guid = programs.guid_for(key .. ":sequence")
    local kept, dropped, retargeted, edited = {}, 0, 0, 0
    -- `match = { field = "value" }` (Begone): only events whose fields read back as these strings (e.g. the one
    -- SpawnImpact of several whose `impact` is the hit program).
    local function matches(e, s)
        if s.event_type ~= event_type(e) then return false end
        for k, want in pairs(s.match or {}) do
            local okf, have = pcall(function() return tostring(e.value[k]) end)
            if not okf or have ~= want then return false end
        end
        return true
    end
    local function set_spec(e)
        for _, s in ipairs(spec.set_events or {}) do
            if matches(e, s) then return s end
        end
    end
    -- `drop_where = { { event_type, match } }`: drops only the matching events of a type.
    local function drop_this(e)
        for _, s in ipairs(spec.drop_where or {}) do
            if matches(e, s) then return true end
        end
        return false
    end
    local set_hits = {}
    for _, e in ipairs(ss.events) do
        if (spec.drop and spec.drop[event_type(e)]) or drop_this(e) then
            dropped = dropped + 1
        elseif spec.retarget and event_type(e) == "keen::actor::SetActionOportunity"
                and tostring(e.value.triggeredBy) == spec.retarget.trigger
                and tostring(e.value.followUp) == spec.retarget.from then
            local v = plain(e.value, 6)   -- a plain table, never the reflected struct (see set_event_field)
            v.followUp = guid
            kept[#kept + 1] = { type = "keen::actor::SetActionOportunity", value = v }
            retargeted = retargeted + 1
        elseif set_spec(e) then
            local s = set_spec(e)
            local v = plain(e.value, 6)   -- a plain table, as above; the vanilla event stays untouched
            for k, x in pairs(s.set or {}) do v[k] = x end
            -- `sphere_radius = r` (Death from Above): every keen::ecs::SphereColliderData in the event's
            -- colliderData.dataArray gets shape.radius r (Crash Down's blast: 2.4, docs/mechanics/area-hits.md#facts). The array
            -- holds variants, which plain() leaves as the vanilla objects: each is rebuilt as a new { type, value } table from
            -- a plain copy of its value (the vanilla collider is only read). Other variants are rebuilt unchanged.
            -- the radius ALONE does nothing (VERIFIED). `joltObjects[].hash` keys the
            -- physics shape: every vanilla 2.4 m sphere carries 2659331098, other shapes other hashes (OBSERVED, all exports), so
            -- the copy kept hitting with the cached 2.4 m shape. So `jolt_hash` = the hash of a vanilla collider with that radius
            -- (and otherwise the same fields; `sphere_set` / `collider_set` give its remaining fields): reuse its shape.
            if s.sphere_radius then
                if not s.jolt_hash then error("sphere_radius needs jolt_hash (a vanilla collider's hash for that radius)") end
                local cd = plain(e.value.colliderData, 6)   -- plain throughout; the variants in dataArray stay objects (replaced below)
                if type(cd) ~= "table" then error("colliderData of the event is not listable") end
                local list, spheres = {}, 0
                for i, item in ipairs(e.value.colliderData.dataArray) do
                    local ty = tostring(item.type)
                    local val = plain(item.value, 6)
                    if type(val) ~= "table" then error("collider " .. i .. " (" .. ty .. ") is not listable") end
                    if ty == "keen::ecs::SphereColliderData" then
                        val.shape = { radius = s.sphere_radius }
                        for k, x in pairs(s.sphere_set or {}) do val[k] = x end
                        spheres = spheres + 1
                    end
                    list[i] = { type = ty, value = val }
                end
                if spheres ~= 1 then error(spheres .. " SphereColliderData in the event's colliderData (sphere_radius: exactly 1)") end
                if type(cd.joltObjects) ~= "table" or #cd.joltObjects ~= 1 then error("joltObjects: exactly 1 expected (jolt_hash)") end
                cd.joltObjects[1].hash = { value = s.jolt_hash }
                for k, x in pairs(s.collider_set or {}) do cd[k] = x end
                cd.dataArray = list
                v.colliderData = cd
            end
            if s.impact_values then
                if type(v.impactValues) ~= "table" then error("impactValues of the event are not listable") end
                v.impactValues.simple = M.pick_impact_values(s.impact_values)
            end
            kept[#kept + 1] = { type = s.event_type, value = v }
            set_hits[s] = true
            edited = edited + 1
        else
            kept[#kept + 1] = e
        end
    end
    for _, s in ipairs(spec.set_events or {}) do
        if not set_hits[s] then error("no " .. s.event_type .. " in " .. name .. " (set_events; game update?)") end
    end
    if spec.retarget and retargeted == 0 then
        error("no " .. spec.retarget.trigger .. " window to " .. spec.retarget.from .. " in " .. name)
    end
    for _, ev in ipairs(spec.add_events or {}) do
        local _, _, src = load_sub(ev.from, 1)
        -- (Kick's Begone effects) `match = { field = "value" }` and `nth` (default 1) pick one event of several,
        -- e.g. the second SpawnImpact running the VFX program 54afb1f0
        local picked, seen = nil, 0
        for _, e in ipairs(src.events) do
            if matches(e, { event_type = ev.event_type, match = ev.match }) then
                seen = seen + 1
                if seen == (ev.nth or 1) then picked = e; break end
            end
        end
        if not picked then error("no " .. ev.event_type .. " #" .. tostring(ev.nth or 1) .. " in " .. ev.from) end
        local v = plain(picked.value, 6)
        v.time = { value = ev.time_ns }
        for k, x in pairs(ev.set or {}) do v[k] = x end
        local placed, list = false, {}
        for _, e in ipairs(kept) do
            local okt, t = pcall(function() return num(e.value.time.value) end)
            if not placed and okt and t and t > ev.time_ns then
                list[#list + 1] = { type = ev.event_type, value = v }; placed = true
            end
            list[#list + 1] = e
        end
        if not placed then list[#list + 1] = { type = ev.event_type, value = v } end
        kept = list
    end
    -- `length_ns` (Begone! on G): the copy ends earlier. The subSequence's `length` is set, and every event
    -- starting at or after it is dropped (they would not fire anyway; ASSUMED). The actor is free again when the sequence
    -- ends: the vanilla fists' jab runs 1.68 s for a hit at 0.3 s, and no emote is taken until it ends (v-begone.md issue 6).
    if spec.length_ns then
        local cut = {}
        for _, e in ipairs(kept) do
            local okt, t = pcall(function() return num(e.value.time.value) end)
            if okt and t and t >= spec.length_ns then dropped = dropped + 1 else cut[#cut + 1] = e end
        end
        kept = cut
        ss.length = { value = spec.length_ns }
    end
    ss.events = kept
    d.subSequences = { ss }
    d.resourceId = guid
    local okc, res = pcall(game.assets.create_resource, d, SEQ_TYPE, guid, 0)
    if not okc or not res then error("create_resource failed: " .. tostring(res)) end
    -- Proof that the source stayed vanilla: its own id and event count, read fresh.
    local okv, vid, vn = pcall(function()
        local _, vd, vss = load_sub(spec.source, 1)
        local n = 0
        for _ in ipairs(vss.events) do n = n + 1 end
        return tostring(vd.resourceId), n
    end)
    log.info(string.format("sequences: %s = copy of %s (%s) as %s, %d events, %d dropped, %d added, %d edited, %d window(s) "
        .. "retargeted to itself; source after: resourceId %s, %s events", key, spec.source, name, guid, #kept,
        dropped, #(spec.add_events or {}), edited, retargeted, okv and vid or "?", okv and tostring(vn) or tostring(vid)))
    if okv and vid ~= spec.source then log.err("sequences: " .. key .. ": the SOURCE changed id to " .. vid) end
    M.register(key, guid)
    return guid
end

-- The game keeps one registry of every action sequence, keen::ActorSequenceCollectionResource.sequences
-- (2157 GUIDs, VERIFIED). A sequence started by id (an item entry's sequenceId) is looked up there: a gated
-- entry that selects an unregistered copy plays nothing (Dagger Lunge). Our copies are appended, as our Impact
-- programs are to keen::ImpactRegistryResource (build/programs.lua commit). A vanilla registry edited in place, on
-- purpose (the only way to register).
local COLLECTION_TYPE = "keen::ActorSequenceCollectionResource"
function M.register(key, guid)
    local list = game.assets.get_resources_by_type(COLLECTION_TYPE)
    if #list ~= 1 then error("expected one " .. COLLECTION_TYPE .. ", found " .. #list) end
    local res = list[1]
    local data = res.data
    local seqs, first = {}, nil
    for _, s in ipairs(data.sequences) do
        if tostring(s) == guid then log.info("sequences: " .. key .. ": already registered"); return end
        seqs[#seqs + 1] = s
        first = first or s
    end
    -- Only the shape we have seen: entries that are GUIDs. Anything else: stop, do not guess a struct layout.
    if first ~= nil and not tostring(first):match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-") then
        error("collection entries are not GUIDs (first: " .. tostring(first) .. "); copy not registered")
    end
    seqs[#seqs + 1] = guid
    data.sequences = seqs
    res.data = data
    local n = 0
    pcall(function() n = #game.assets.get_resources_by_type(COLLECTION_TYPE)[1].data.sequences end)
    log.info(string.format("sequences: %s: registered in the sequence collection, %d -> %d (read back %d)", key,
        #seqs - 1, #seqs, n))
end

-- Adds an action opportunity to a vanilla sequence: while it runs, the input `trigger` starts `follow_up` (a
-- sequence GUID), only if the actor owns `required_skill` (a node GUID). The new event is built from an existing
-- SetActionOportunity of the same subSequence (template), so every field has a valid value.
-- spec = { sequence = guid, expect_name = "...", trigger = "SpecialAbility", follow_up = guid,
--          follow_up_time_ns = .., required_skill = node guid }
function M.add_opportunity(key, spec)
    local res, d, ss = load_sub(spec.sequence, 1)
    local name = tostring(ss.name)
    if spec.expect_name and name ~= spec.expect_name then
        error("subSequence is '" .. name .. "', expected '" .. spec.expect_name .. "' (game update?)")
    end
    local events, template, after = {}, nil, nil
    for i, e in ipairs(ss.events) do
        events[i] = e
        if event_type(e) == "keen::actor::SetActionOportunity" then template = template or e; after = i end
    end
    if not template then error("no SetActionOportunity to copy in " .. name) end
    local v = plain(template.value, 6)
    for _, e in ipairs(events) do
        if event_type(e) == "keen::actor::SetActionOportunity" and tostring(e.value.triggeredBy) == spec.trigger then
            error("trigger " .. spec.trigger .. " is already used in " .. name)
        end
    end
    v.triggeredBy = spec.trigger
    v.requiredSkill = spec.required_skill
    v.forbiddenSkill = ZERO
    v.followUp = spec.follow_up
    v.followUpTime = { value = spec.follow_up_time_ns or num(v.followUpTime.value) }
    v.eventGuid = programs.guid_for(key .. ":opportunity")
    local new = {}
    for i, e in ipairs(events) do
        new[#new + 1] = e
        if i == after then new[#new + 1] = { type = "keen::actor::SetActionOportunity", value = v } end
    end
    ss.events = new
    d.subSequences[1] = ss
    res.data = d
    log.info(string.format("sequences: %s: %s (%s) +opportunity %s -> %s (skill %s), %d -> %d events", key,
        spec.sequence, name, spec.trigger, spec.follow_up, spec.required_skill, #events, #new))
end

-- Changes one field of every event of `event_type` in place (no new events, the list keeps its objects).
-- spec = { sequence = guid, expect_name = "...", event_type = "...", field = "...", value = .. }
function M.set_event_field(key, spec)
    local res, d, ss = load_sub(spec.sequence, 1)
    local name = tostring(ss.name)
    if spec.expect_name and name ~= spec.expect_name then
        error("subSequence is '" .. name .. "', expected '" .. spec.expect_name .. "' (game update?)")
    end
    local list, changed, before = {}, 0, nil
    for i, e in ipairs(ss.events) do
        if event_type(e) == spec.event_type then
            -- A plain table, not the reflected struct: assigning the struct object made the startup save panic
            -- ("failed to convert modified value ... BlobVariant<SequenceEvent>"), VERIFIED. Every mod's
            -- asset changes were then rolled back. Replace the event with a new one built from a table instead.
            local v = plain(e.value, 6)
            before = before or tostring(v[spec.field])
            v[spec.field] = spec.value
            e = { type = spec.event_type, value = v }
            changed = changed + 1
        end
        list[i] = e
    end
    ss.events = list
    d.subSequences[1] = ss
    res.data = d
    local _, _, check = load_sub(spec.sequence, 1)
    local after
    for _, e in ipairs(check.events) do
        if event_type(e) == spec.event_type then after = tostring(e.value[spec.field]); break end
    end
    log.info(string.format("sequences: %s: %s (%s) %d x %s.%s %s -> %s (read back %s)", key, spec.sequence, name,
        changed, spec.event_type, spec.field, tostring(before), tostring(spec.value), tostring(after)))
end

-- Copies one event of type `event_type` from sequence `from` into `sequence` at `time_ns` (kept in time order).
-- spec = { sequence = guid, expect_name = "...", from = guid, event_type = "...", time_ns = .. }
function M.add_event(key, spec)
    local _, _, src = load_sub(spec.from, 1)
    local picked
    for _, e in ipairs(src.events) do
        if event_type(e) == spec.event_type then picked = e; break end
    end
    if not picked then error("no " .. spec.event_type .. " in " .. spec.from) end
    local v = plain(picked.value, 6)
    v.time = { value = spec.time_ns }
    -- `set = { field = plain value, ... }` (dagger lunge): fields of the copied event replaced, e.g.
    -- duration = { value = ns }, scaleMod = { x = 1, y = 1, z = 2 }
    for k, x in pairs(spec.set or {}) do v[k] = x end
    local res, d, ss = load_sub(spec.sequence, 1)
    local name = tostring(ss.name)
    if spec.expect_name and name ~= spec.expect_name then
        error("subSequence is '" .. name .. "', expected '" .. spec.expect_name .. "' (game update?)")
    end
    local new, placed = {}, false
    for _, e in ipairs(ss.events) do
        local t = num(e.value.time.value) or 0
        if not placed and t > spec.time_ns then
            new[#new + 1] = { type = spec.event_type, value = v }; placed = true
        end
        new[#new + 1] = e
    end
    if not placed then new[#new + 1] = { type = spec.event_type, value = v } end
    ss.events = new
    d.subSequences[1] = ss
    res.data = d
    -- Read back: did the write land?
    local _, _, check = load_sub(spec.sequence, 1)
    local n = 0
    for _ in ipairs(check.events) do n = n + 1 end
    log.info(string.format("sequences: %s: %s (%s) +%s at %.2f s, now %d events (read back %d)", key, spec.sequence,
        name, spec.event_type, spec.time_ns / 1e9, #new, n))
end

-- The vanilla window on `trigger` that leads to `source` gets forbiddenSkill = node, and a twin with requiredSkill =
-- node that leads to `copy` (the vanilla pattern of Swift Blades: one window requires the node, its twin forbids it,
-- so exactly one applies). The vanilla window must not be gated already.
local function twin_window(key, w, source, copy, node)
    local res, d, ss = load_sub(w.sequence, 1)
    local name = tostring(ss.name)
    if w.expect_name and name ~= w.expect_name then
        error("subSequence is '" .. name .. "', expected '" .. w.expect_name .. "' (game update?)")
    end
    local list, found = {}, 0
    for _, e in ipairs(ss.events) do
        if event_type(e) == "keen::actor::SetActionOportunity" and tostring(e.value.triggeredBy) == w.trigger
                and tostring(e.value.followUp) == source then
            if tostring(e.value.requiredSkill) ~= ZERO or tostring(e.value.forbiddenSkill) ~= ZERO then
                error(w.trigger .. " window in " .. name .. " is already skill-gated")
            end
            local vanilla, twin = plain(e.value, 6), plain(e.value, 6)
            vanilla.forbiddenSkill = node
            twin.requiredSkill = node
            twin.forbiddenSkill = ZERO
            twin.followUp = copy
            twin.eventGuid = programs.guid_for(key .. ":window:" .. w.sequence)
            list[#list + 1] = { type = "keen::actor::SetActionOportunity", value = vanilla }
            list[#list + 1] = { type = "keen::actor::SetActionOportunity", value = twin }
            found = found + 1
        else
            list[#list + 1] = e
        end
    end
    if found == 0 then error("no " .. w.trigger .. " window to " .. source .. " in " .. name) end
    ss.events = list
    d.subSequences[1] = ss
    res.data = d
    log.info(string.format("sequences: %s: %s (%s) %s window twinned: vanilla forbids the node, twin -> %s",
        key, w.sequence, name, w.trigger, copy))
end

-- A window that a VANILLA node already gates (Begone over Kick): the window on `trigger` with requiredSkill =
-- `w.gate` gets forbiddenSkill = node, and a twin before it (requiredSkill = node) leads to `copy`. So an owner of `node`
-- gets ours, an owner of only `w.gate` keeps the vanilla move. Refuses a window that already forbids a node.
-- w = { sequence, expect_name, trigger, gate = vanilla node GUID }
function M.twin_gated_window(key, w, copy, node)
    local res, d, ss = load_sub(w.sequence, 1)
    local name = tostring(ss.name)
    if w.expect_name and name ~= w.expect_name then
        error("subSequence is '" .. name .. "', expected '" .. w.expect_name .. "' (game update?)")
    end
    local list, found = {}, 0
    for _, e in ipairs(ss.events) do
        if event_type(e) == "keen::actor::SetActionOportunity" and tostring(e.value.triggeredBy) == w.trigger
                and tostring(e.value.requiredSkill) == w.gate then
            if tostring(e.value.forbiddenSkill) ~= ZERO then
                error(w.trigger .. " window in " .. name .. " already forbids " .. tostring(e.value.forbiddenSkill))
            end
            local vanilla, twin = plain(e.value, 6), plain(e.value, 6)
            vanilla.forbiddenSkill = node
            twin.requiredSkill = node
            twin.followUp = copy
            twin.eventGuid = programs.guid_for(key .. ":window:" .. w.sequence)
            list[#list + 1] = { type = "keen::actor::SetActionOportunity", value = twin }
            list[#list + 1] = { type = "keen::actor::SetActionOportunity", value = vanilla }
            found = found + 1
        else
            list[#list + 1] = e
        end
    end
    if found == 0 then error("no " .. w.trigger .. " window gated by " .. w.gate .. " in " .. name) end
    ss.events = list
    d.subSequences[1] = ss
    res.data = d
    log.info(string.format("sequences: %s: %s (%s) %s window of %s twinned: it forbids %s, the twin -> %s",
        key, w.sequence, name, w.trigger, w.gate, node, copy))
end

-- Skill-gated variant of a vanilla attack (dagger lunge; docs/mechanics/skill-gating.md). Owners of the
-- node play our copy of `source`, everyone else the vanilla sequence:
--   1. copy `source` (own GUID) and add `add_events` to the copy;
--   2. in the copy, the `self_trigger` window that led back to `source` leads to the copy (heavy -> heavy stays ours);
--   3. `windows`: each vanilla window into `source` is twinned (twin_window);
--   4. `items`: every listed ItemInfo with an ungated entry that starts `source` gets a twin entry (same fields,
--      sequence = the copy, sequenceId = its GUID hash, requiredSkill = node). A passing gated entry scores 1 more
--      than the ungated one, so it wins (skill-gating.md, layer 1). Other mods that copy these items later (e.g.
--      forged-and-found variants) inherit the twin.
--   source_skill: the source entry is itself gated by this vanilla node GUID (the evasion attacks). Both
--   entries then score the same, and on a tie the earlier one wins (skill-gating.md, layer 1), so the twin goes BEFORE
--   the vanilla entry. An entry has one requiredSkill: put our node behind that vanilla node in the tree.
-- spec = { source, expect_name, required_skill = node guid, add_events = { { from, event_type, time_ns, set } },
--          self_trigger = "Heavy", windows = { { sequence, expect_name, trigger } }, items = { item guids } }
-- Items are vanilla resources edited in place, as sequences are (own-program.md, "Detached copies": the exceptions).
local ITEM_TYPE = "keen::ItemInfo"
function M.gated_variant(key, spec)
    local node = spec.required_skill
    if not node or node == ZERO then error("gated_variant needs required_skill (the node GUID; node.id_guid)") end
    -- Steps 1 and 2 happen inside the copy (a created sequence cannot be edited afterwards; M.copy).
    local copy = M.copy(key, { source = spec.source, expect_name = spec.expect_name, add_events = spec.add_events,
        set_events = spec.set_events, drop = spec.drop, retarget = spec.self_trigger and { trigger = spec.self_trigger, from = spec.source } or nil })
    for _, w in ipairs(spec.windows or {}) do twin_window(key, w, spec.source, copy, node) end
    -- `gated_windows = { { sequence, expect_name, trigger, gate = vanilla node GUID } }` (Death from Above): windows into
    -- the source that a vanilla node already gates (Crash Down from the slash-up, gated by Crash Down Attack) get our twin first
    -- (M.twin_gated_window, as Begone's Kick window); the vanilla window then forbids our node.
    for _, w in ipairs(spec.gated_windows or {}) do M.twin_gated_window(key, w, copy, node) end
    -- The copy must be registered in the sequence collection (M.register).

    local copy_id = num(game.guid.hash(copy))
    local gate = spec.source_skill or ZERO   -- the gate the vanilla entry must carry
    -- `ability_items = { item guids }` (Death from Above; skill-gating.md, "Jump attacks"): dedicated Ability_* ItemInfo
    -- resources selected by WeaponCategoryType in C++ (sub_1402C7C80) after C++ already checked the vanilla skill node. Every entry in
    -- the ability item for `source` (ungated or carrying `source_skill`) gets a twin before it gated by `node`, and the vanilla entry
    -- forbids `node`. Fails loud if an ability item is missing or holds no entry for `source`.
    for _, g in ipairs(spec.ability_items or {}) do
        local okr, res = pcall(game.assets.get_resource, g, ITEM_TYPE)
        if not okr or not res then error("ability item " .. g .. " not found") end
        local d = res.data
        local dbg = tostring(d.debugName)
        local list, matched, total, gates_seen, seqs_seen = {}, 0, 0, {}, {}
        for _, s in ipairs(d.sequences) do
            total = total + 1
            local s_seq = tostring(s.sequence)
            local s_req = tostring(s.requiredSkill)
            seqs_seen[#seqs_seen + 1] = string.sub(s_seq, 1, 8)
            if s_seq == copy then error("ability item " .. dbg .. " already has the twin") end
            if s_seq == spec.source and (s_req == ZERO or s_req == gate) then
                if tostring(s.forbiddenSkill) ~= ZERO then
                    error("ability item " .. dbg .. " entry already forbids " .. tostring(s.forbiddenSkill))
                end
                local p, v = plain(s, 6), plain(s, 6)
                p.sequence = copy
                if type(p.sequenceId) == "table" then p.sequenceId.value = copy_id else p.sequenceId = copy_id end
                p.requiredSkill = node
                v.forbiddenSkill = node
                list[#list + 1] = p
                list[#list + 1] = v
                gates_seen[#gates_seen + 1] = string.sub(s_req, 1, 8)
                matched = matched + 1
            else
                list[#list + 1] = s
            end
        end
        if matched == 0 then
            error("ability item " .. dbg .. " (" .. g .. ") has no entry for " .. spec.source
                .. " (sequences: " .. table.concat(seqs_seen, ", ") .. ")")
        end
        d.sequences = list
        res.data = d
        log.info(string.format("sequences: %s: ability %s (%s): %d of %d entry/entries twinned (was gate [%s], sequenceId %s; vanilla forbids %s)",
            key, string.sub(g, 1, 8), dbg, matched, total, table.concat(gates_seen, ", "), tostring(copy_id), node))
    end

    local changed, skipped = 0, {}
    for _, g in ipairs(spec.items or {}) do
        local ok, err = pcall(function()
            local okr, res = pcall(game.assets.get_resource, g, ITEM_TYPE)
            if not okr or not res then error("not found") end
            local d = res.data
            local list, src, at = {}, nil, nil
            for i, s in ipairs(d.sequences) do
                list[i] = s
                if tostring(s.sequence) == copy then error("already has the twin") end
                if not src and tostring(s.sequence) == spec.source and tostring(s.requiredSkill) == gate then src, at = s, i end
            end
            if not src then error("no entry for the source with the expected gate") end
            local p = plain(src, 6)
            p.sequence = copy
            if type(p.sequenceId) == "table" then p.sequenceId.value = copy_id else p.sequenceId = copy_id end
            p.requiredSkill = node
            -- `forbid_vanilla` (Death from Above): the vanilla entry also forbids the twin's gate, so an owner can
            -- only get the twin, whatever the entry order (skill-gating.md, "Our node beats another gated entry").
            if spec.forbid_vanilla then
                local zero = tostring(src.forbiddenSkill) == ZERO
                if not zero then error("the vanilla entry already has a forbiddenSkill") end
                local v = plain(src, 6)
                v.forbiddenSkill = node
                list[at] = v
            end
            if gate == ZERO then list[#list + 1] = p else table.insert(list, at, p) end
            d.sequences = list
            res.data = d
            changed = changed + 1
        end)
        if not ok then skipped[#skipped + 1] = string.sub(g, 1, 8) .. " (" .. tostring(err) .. ")" end
    end
    if spec.items then
        log.info(string.format("sequences: %s: %d of %d item(s) got the gated entry (sequenceId %s, gate %s%s)%s", key, changed,
            #spec.items, tostring(copy_id), tostring(node),
            spec.forbid_vanilla and "; the vanilla entry forbids it" or "",
            #skipped > 0 and ("; skipped: " .. table.concat(skipped, ", ")) or ""))
    end
    return copy
end

return M
