-- Wolf Companion: attack what the player attacks. Works in part (the game rewrites the target, below); parked, as good
-- as it gets for now (docs/flameborn-skills/skills/wolf-companion.md issue 9).
-- Called by ingame/wolf.lua every update while the wolf is alive; nothing runs otherwise.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): one
-- read of the wolf's target slots per update, the marks of at most six enemies, writes only on a change.
--
-- The node program (skills/wolf_companion.lua) puts the hidden buff "mark" (2.5 s) on every enemy the player hits, while
-- the wolf is alive. Here: is a marked enemy in one of the wolf's six target slots (keen::ecs::DynamicAggro)? The most
-- recently marked one counts. Then
--   * the wolf's combat target (SelectedTargets.targets[1], TargetType 0 Combat) becomes that enemy, and
--   * allowTargetSwitches = false holds it: enemy_combat_targets then keeps a current target that is in a slot (IDA,
--     docs/mechanics/aggro-threat-focus.md). No mark left -> true again.
-- Both writes are allowed (VERIFIED in the log), but the game writes both fields too: the hold lasts only until it does.
local log = require("lib.log")

local M = {}

local SEL = "keen::ecs::SelectedTargets"
local SLOTS = 6
local SLOT_PATHS = { "allowTargetSwitches" }
for i = 1, SLOTS do SLOT_PATHS[#SLOT_PATHS + 1] = "targets[" .. i .. "].entityId.id" end
local SEL_PATHS = { "targets[1].targetEntityId.id", "targets[1].targetRootEntityId.id", "targets[1].changeCounter" }

local aggro_type           -- the component name that could be read
local policy_logged, holding, last_line
local since, ticks = {}, 0 -- entity id -> update its mark was first seen (without a gap)

local function num(x) return tonumber(tostring(x)) end

-- One log line per distinct message (development only).
local function say(h, text)
    if h.dev() and text ~= last_line then last_line = text; log.info("wolf assist: " .. text) end
end

local function read(e, comp, paths)
    local ok, v, why = pcall(runtime.ecs.read_fields, e, comp, paths)
    if ok and v then return v end
    return nil, tostring(ok and why or v)
end

local function write(e, comp, fields)
    local ok, done, why = pcall(runtime.ecs.write_fields, e, comp, fields)
    if ok and done then return true end
    return false, tostring(ok and why or done)
end

local function log_policy()
    for _, comp in ipairs({ "keen::ecs::Aggro", "keen::ecs::DynamicAggro", SEL }) do
        local ok, c, r = pcall(runtime.ecs.get_component, comp)
        if ok and c then
            log.info(string.format("wolf assist: %s: read_fields=%s write_fields=%s (%s)", comp,
                tostring(c.read_fields_available), tostring(c.write_fields_available),
                tostring(c.write_fields_reason or c.reason or "ok")))
        else
            log.info("wolf assist: " .. comp .. ": info unavailable (" .. tostring(ok and r or c) .. ")")
        end
    end
end

local function read_slots(wolf)
    if aggro_type then return read(wolf, aggro_type, SLOT_PATHS) end
    local why
    for _, comp in ipairs({ "keen::ecs::DynamicAggro", "keen::ecs::Aggro" }) do
        local v, w = read(wolf, comp, SLOT_PATHS)
        if v then aggro_type = comp; return v end
        why = (why and (why .. "; ") or "") .. comp .. ": " .. w
    end
    return nil, why
end

-- wolf: entity handle; mark_id: id of the "mark" buff.
function M.tick(wolf, h, mark_id)
    if h.dev() and not policy_logged then policy_logged = true; log_policy() end
    local slots, why = read_slots(wolf)
    if not slots then say(h, "target slots unreadable: " .. tostring(why)); return end
    ticks = ticks + 1
    local marked, n, ids, seen = nil, 0, {}, {}
    for i = 1, SLOTS do
        local id = num(slots["targets[" .. i .. "].entityId.id"]) or 0
        if id ~= 0 then
            n = n + 1
            ids[#ids + 1] = string.format("%d", id)
            local e = runtime.ecs.resolve(id)
            if e and h.has_buff(e, mark_id) then
                seen[id] = since[id] or ticks
                if not marked or seen[id] > seen[marked] then marked = id end
            end
        end
    end
    since = seen
    if not marked then
        if holding then
            holding = nil
            local ok, w = write(wolf, aggro_type, { allowTargetSwitches = true })
            say(h, "released" .. (ok and "" or (" (write refused: " .. w .. ")")))
        elseif n > 0 then
            say(h, n .. " known target(s), none marked: " .. table.concat(ids, " "))
        end
        return
    end
    local sel, swhy = read(wolf, SEL, SEL_PATHS)
    if not sel then say(h, "combat target unreadable: " .. swhy); return end
    local cur, root = num(sel[SEL_PATHS[1]]) or 0, num(sel[SEL_PATHS[2]]) or 0
    -- Which of the two ids the game uses here is not known: the one(s) in use are replaced, none in use -> the entity id.
    local change = {}
    if cur ~= marked and (cur ~= 0 or root == 0) then change[SEL_PATHS[1]] = marked end
    if root ~= 0 and root ~= marked then change[SEL_PATHS[2]] = marked end
    if next(change) then
        change[SEL_PATHS[3]] = ((num(sel[SEL_PATHS[3]]) or 0) + 1) % 65536
        local ok, w = write(wolf, SEL, change)
        say(h, string.format("target %d (root %d) -> %d: %s", cur, root, marked, ok and "written" or ("refused: " .. w)))
        if not ok then return end
    end
    if tostring(slots.allowTargetSwitches) ~= "false" then
        local ok, w = write(wolf, aggro_type, { allowTargetSwitches = false })
        say(h, "holding " .. marked .. (ok and "" or (" refused: " .. w)))
        if ok then holding = marked end
    else
        holding = marked
    end
end

-- The wolf is gone: forget it (a new wolf starts with its own values).
function M.reset() holding, last_line, since = nil, nil, {} end

return M
