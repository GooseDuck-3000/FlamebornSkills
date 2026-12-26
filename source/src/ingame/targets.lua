-- Shared enemy detection. Any skill can ask for the living
-- enemies around an entity or a point. Recipe: docs/mechanics/player-and-world-state.md#how-to.
--
--   targets.warm()                         keep the scan and the id list current; about once a second while a skill
--                                          that uses targets could fire
--   targets.around(entity, range, opts)    enemies around an entity
--   targets.scan(x, y, z, range, opts)     enemies around a point
--     opts: max (default 32, the DLL's limit), exclude (entity handle), what (name in the error), log_tag (log prefix),
--           health = true: only enemies whose Health is readable and above 0 (no corpses, no props without
--           Health); the value is in .info[id].health
--     returns a list of game entity ids, plus .handles[handle] = id and .info[id] = { x, y, z, dist }; or nil + reason
--
-- Why not an Impact range query: forEachEntityWithFactionInRange is a physics overlap capped at 64 colliders BEFORE
-- the faction filter (sub_14123AA60 -> sub_140960180) and returned 0-1 of 4-6 enemies in range (census).
local log = require("lib.log")
local native = require("native.bridge")

local M = {}

local HEALTH = 2394442133   -- the Health attribute (the hash the game's own hit function uses, sub_1403EFD10)

-- Enemy factions = Faction_AllEnemies (raw bytes 7c e6 = value 0xE67C, in the poison perk 4abf7534).
M.ENEMY = { Fogger = true, Vukah = true, Scavenger = true, Wildlife = true, WildBeast = true, HitOthers = true,
    Skeleton = true, Cyclops = true, Drak = true, Ancients = true }

function M.position(e)
    local ct = runtime.ecs.read(e, "keen::ecs::CurrentTransform")
    if not ct then return nil end
    local p = ct.transform.position
    local function f(v) return (tonumber(tostring(v)) or 0) / 4294967296 end   -- 32.32 fixed point
    return f(p.x), f(p.y), f(p.z)
end

-- The game's own id of an actor (NetworkActor.sequenceRuntimeId.actorEntityId), and whether it is dead.
function M.actor_info(e)
    local na = runtime.ecs.read(e, "keen::ecs::NetworkActor")
    if not na then return nil end
    local id, dead
    pcall(function() id = tonumber(tostring(na.sequenceRuntimeId.actorEntityId.id)) end)
    pcall(function() for _, name in pairs(na.currentState) do if name == "Dead" then dead = true end end end)
    return id, dead
end

-- NetworkActor.sequenceRuntimeId.actorEntityId is 0 while an actor runs no sequence (seen for the idle
-- player and enemies): ids are remembered per handle once seen (verified with runtime.ecs.resolve).
local known_ids = {}

-- Ids of idle actors: the DLL lists the entity ids of every actor the buff system handles (idle ones too);
-- each is resolved to its handle once.
function M.refresh_ids()
    local list = native.call("skills.actor_ids")
    if type(list) ~= "string" then return end
    for v in list:gmatch("%d+") do
        local id = math.tointeger(tonumber(v))
        if id then
            local h = runtime.ecs.resolve(id)
            if h then known_ids[h] = id end
        end
    end
end

-- ShroudForge's entity scan returns nil until its first pass is done and shows new entities only after a refresh.
function M.warm()
    pcall(runtime.ecs.query, "keen::ecs::NetworkActor")
    pcall(M.refresh_ids)
end

-- Current Health, or nil when the entity has none.
function M.health(e)
    local ok, v = pcall(runtime.ecs.read_attribute, e, HEALTH)
    return ok and tonumber(v) or nil
end

function M.scan(px, py, pz, range, opts)
    opts = opts or {}
    local max = opts.max or 32
    local ents, why = runtime.ecs.query("keen::ecs::NetworkActor")
    if not ents then return nil, "entity scan not ready (" .. tostring(why) .. ")" end
    local out, lines = { handles = {}, info = {} }, {}
    for _, e in ipairs(ents) do
        if e ~= opts.exclude and #out < max then
            local fac = runtime.ecs.read(e, "keen::ecs::Faction")
            local name = fac and tostring(fac.faction)
            if name and M.ENEMY[name] then
                local x, y, z = M.position(e)
                if x then
                    local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2 + (z - pz) ^ 2)
                    if d <= range then
                        local id, dead = M.actor_info(e)
                        if id and id ~= 0 and runtime.ecs.resolve(id) == e then known_ids[e] = id end
                        if not id or id == 0 then id = known_ids[e] end
                        local same = id and runtime.ecs.resolve(id) == e
                        local hp = opts.health and id and same and not dead and M.health(e) or nil
                        if id and same and not dead and (not opts.health or (hp and hp > 0)) then
                            out[#out + 1] = id
                            out.handles[e] = id
                            out.info[id] = { x = x, y = y, z = z, dist = d, health = hp }
                        end
                        if opts.log_tag then
                            lines[#lines + 1] = string.format("%s id=%s %.1f m %s%s%s", tostring(e), tostring(id), d,
                                name, dead and " dead" or "", same and "" or " ID MISMATCH")
                        end
                    end
                end
            end
        end
    end
    if opts.log_tag then for _, l in ipairs(lines) do log.info(opts.log_tag .. l) end end
    return out
end

function M.around(entity, range, opts)
    local x, y, z = M.position(entity)
    if not x then return nil, ((opts and opts.what) or "entity") .. " position unreadable" end
    return M.scan(x, y, z, range, opts)
end

return M
