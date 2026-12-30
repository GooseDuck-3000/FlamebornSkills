-- PREGAME: a tiny assembler for the game's Impact VM (enough for our own skill programs).
--
-- Format and semantics: Kiln (MIT) docs/re/impact.md and tools/impact/impact/ops.py, plus our
-- dumps. An instruction is one opcode word followed by its operand words. Literals live in variables; natives
-- read and write variables by handle (0xFFFF0000 | index). ECALL pops argc handles, args[0] = the value pushed
-- LAST, then pushes a result byte (always pop it, or branch on it).
-- Limits the VM does not check (we must): stack depth <= 31; every path ends in HALT; a loop needs RVM (yield)
-- or it hangs the simulation step.
--
-- Source form (Lua tables):
--   vars = { { "root", "ecs.EntityId" }, { "buff", "BuffTypeReference", guid = "..." }, { "life", "Time", ns = 3e9 },
--            { "val", "float32", config = 168593383 } }    -- config: the node/buff/item writes this config's value
--   code = { { "ecall", "getRoot", "$root" }, { "pop" }, "loop:", { "brt", "day" }, ..., { "halt" } }
-- Arguments: "$name" = variable handle, "_" = unconnected (ICONST0).
-- Call sites: { "ecall", ..., site = "a" } gives a named site id; natives keep per-site state, so an
-- applyAttributeValue and its revertApplyAttributeValue MUST use the same site (also across code and shutdown).
-- Unnamed calls get a fresh site each.
local M = {}

local OPS = {
    iadd = 1, isub = 2, imul = 3, idiv = 4, ilt = 5, ieq = 6, ileq = 7, br = 8, brt = 9, brf = 10, iconst = 11,
    iconst0 = 12, iconst1 = 13, inc = 14, dec = 15, dup = 17, ecall = 19, gload = 22, gstore = 24, ltime = 25,
    timeff = 26, pop = 27, rvm = 28, dself = 29, halt = 30,
}
local BRANCH = { br = true, brt = true, brf = true }
local HANDLE_OPS = { gload = true, gstore = true }
local HANDLE = 4294901760   -- 0xFFFF0000

-- Impact types: hash (FNV-1a of the impact type name) and size. Hashes as seen in vanilla dataLayouts (our dump).
M.TYPES = {
    ["ecs.EntityId"] = { hash = 1937543046, size = 4 },
    ["BuffTypeReference"] = { hash = 811144921, size = 16 },
    ["Time"] = { hash = 3756319748, size = 8 },
    ["bool"] = { hash = 3365180733, size = 1 },
    ["float32"] = { hash = 3902764048, size = 4 },
    ["AttributeReference"] = { hash = 3088526428, size = 16 },
    ["impact_nodes.ValuesMathOperator"] = { hash = 38291025, size = 1 },   -- 0 Add, 1 Sub, 2 Mul, 3 Div
    ["ecs.EntityTagReference"] = { hash = 3282758806, size = 16 },
    ["skilltree_nodes.NodeReference"] = { hash = 2694721439, size = 16 },  -- GUID; its FNV-1a = the node id
    -- keen::impact::AttackCategory bits: 0x01 Melee, 0x02 Ranged, 0x04 Magic, 0x08 Tool, 0x10 Other, 0x20 AoE,
    -- 0x40 SkillShot (enum dump; vanilla values 0x21/0x22/0x24 = AoE + Melee/Ranged/Magic)
    ["impact.AttackCategoryMask"] = { hash = 1513547491, size = 1 },
    -- Focus Gain: keen::impact::DamageTypeNew bits, 2 bytes little-endian: 0 Physical_Cut, 1 Pierce,
    -- 2 Blunt, 3 Magical_Fire, 4 Ice, 5 Fog, 6 Lightning, 7 Healing, 8 Poison, 9 Wood, 10 Stone, 11 Metal, 12 Explosion
    -- (types.lua order; bits 0-3 VERIFIED from vanilla HasDamageType_Cut/Pierce/Blunt/Fire::contains 01/02/04/08)
    ["DamageTypeMask"] = { hash = 1424316130, size = 2 },
    -- keen::actor::StateFlag index (0 Grounded, 1 Jumping, 29 HeavyAttack, 32 Falling ...), as IsInState::state
    ["actor.StateFlag"] = { hash = 1787142139, size = 1 },
    -- Barbarian Shout, as in the vanilla Shockwave program 48531bb8:
    ["WorldTransform"] = { hash = 2492704965, size = 56 },
    ["float3"] = { hash = 1025475970, size = 12 },
    ["ecs.TemplateReference"] = { hash = 709155311, size = 16 },
    -- Sapper: the crater program 577a3e7e's DamageTerraformingSetup (var 2, 20 bytes: sint32 soft, slightly
    -- hard, moderately hard, hard, very hard; the terraform native 0x9aabd181 reads it, IDA)
    ["DamageTerraformingSetup"] = { hash = 3300208651, size = 20 },
    -- Barbarian Shout area effect, as in the shockwave entity's program 19b143a8:
    ["sint32"] = { hash = 2556031774, size = 4 },
    ["uint32"] = { hash = 848563180, size = 4 },
    ["FactionMask"] = { hash = 357126447, size = 2 },
    ["impact_nodes.ValuesCompareOperator"] = { hash = 1883392102, size = 1 },   -- 0 = equal
    ["impact.MajorDirection"] = { hash = 462749665, size = 1 },    -- 1 SourceTarget
    ["impact.PushBackForce"] = { hash = 575130251, size = 1 },     -- 3 Big
    ["impact.HitReactionType"] = { hash = 983808991, size = 2 },   -- 2 Light, 6 LongStun
    ["impact.DamageSetup"] = { hash = 1257606903, size = 52 },
    ["WeaponCategoryReference"] = { hash = 2278571282, size = 16 },
    ["MaterialFeedbackId"] = { hash = 283622266, size = 4 },
    -- Barbarian Shout debuff: keen::ecs::TargetType (0 Combat), as GetDefaultTarget::type (f10ff30e)
    ["ecs.TargetType"] = { hash = 36380817, size = 1 },
    -- Rat King: keen::WeaponCategoryType bits (0-3 one-handed, 4 bow, 5 staff, 6 wand, 7-10 two-handed,
    -- 11 fists, 13 dagger), as HasWeaponCategoryType::allowedCategories (Necromancer bfcd8d16: 0x0060 = staff + wand)
    ["WeaponCategoryTypeMask"] = { hash = 776012601, size = 2 },
    -- Wolf Companion: keen::ecs::Faction value (11 = PlayerAlly), as Faction::value in the Necromancer
    -- program bfcd8d16 (its spawnEntity faction argument)
    ["ecs.Faction"] = { hash = 871012291, size = 1 },
    -- Physics queries (as the explosive arrow 12313fe2): StartQuery::queryId, StartQuery::colliderFlag
    ["ecs.QueryId"] = { hash = 2073429849, size = 4 },
    ["ecs.ColliderFlags"] = { hash = 2214366935, size = 2 },
}
-- Natives: FNV-1a of the node name, argc (Kiln tools/impact/data/natives.json).
M.NATIVES = {
    -- our own C# native (src/Natives.cs): (player); result 1 = a ward, not a shield, in the off-hand slot
    ["flameborn-skills.HoldsWard"] = { hash = 0x5bb0e96e, argc = 1 },
    -- (player); result 1 = a two-handed melee weapon in hand
    ["flameborn-skills.HoldsTwoHander"] = { hash = 0x099a1cc0, argc = 1 },
    -- (out sint32 mana, player, float32 share): this share of the parry value of the player's shield (Zealotry)
    ["flameborn-skills.ShieldMana"] = { hash = 0x23534234, argc = 3 },
    getRoot = { hash = 0xbf5ad13b, argc = 1 },     -- (out root)
    getSelf = { hash = 0x01d09759, argc = 1 },     -- (out self): the entity running the program
    isDaytime = { hash = 0x52de54cc, argc = 0 },   -- result 1 = day
    applyBuff = { hash = 0x91f30b26, argc = 5 },   -- (buffType, target, damage, item, lifetime)
    removeBuff = { hash = 0xca687904, argc = 3 },  -- (out wasRemoved, buffType, entity)
    -- (attribute, operation, valueStorage, valueStorageSign, entity, attributeOverride, value); a lasting modifier
    -- kept per call site; the revert at the same site removes it.
    applyAttributeValue = { hash = 0x798388df, argc = 7 },
    revertApplyAttributeValue = { hash = 0xe41652a7, argc = 7 },
    mul = { hash = 0xc19163a7, argc = 4 },            -- (out result, op, a, b); op is a ValuesMathOperator variable
    hasEntityTag = { hash = 0x0afc5954, argc = 2 },   -- (entity, tag); result 1 = has it
    IsSkillUnlocked = { hash = 0x4b131213, argc = 2 }, -- (skill NodeReference, entity); result 1 = unlocked
    -- (contains mask, matchAll bool, value mask = a hit's attackCategory); result 1 = value has the categories
    hasAttackCategory = { hash = 0x2d3e3e5f, argc = 3 },
    isInState = { hash = 0x44396293, argc = 2 },       -- (state actor.StateFlag, entity); result 1 = in that state
    hasBuff = { hash = 0x9866d55a, argc = 2 },         -- (buffType, entity); result 1 = has it
    getTransform = { hash = 0xa18f5959, argc = 3 },    -- (out transform, out position, entity)
    applyOffset = { hash = 0x90cf9818, argc = 5 },     -- (out result, transform, localOffset, worldOffset, ?)
    -- (out entity, breakImpactHierarchy, addDespawnLink, copyParentLevel, copyParentFaction, template, transform,
    --  position, velocity, owner, target, level, faction); parent = the entity running the program
    spawnEntity = { hash = 0x61b11b03, argc = 13 },
    -- (out entity, out transform, index, factions, origin, range); result 1 = an entity was returned (index advances)
    forEachEntityWithFactionInRange = { hash = 0x19143416, argc = 6 },
    -- same arguments and site as the query call; in the shutdown code (releases the query)
    destroyFactionQuery = { hash = 0x93e40aa9, argc = 6 },
    fetchAttribute = { hash = 0xdb35d7c9, argc = 3 },        -- (out value, attribute, entity)
    -- (attributeRef, entity, value); sets the value, the last write wins (no per-site modifier; VERIFIED,
    -- Scorched's burn). Order read from
    -- vanilla gem program 43c91603 (SetStamina) and 19bbc764 (SetDurability), OBSERVED; first use Scorched's burn hand-off
    setAttribute = { hash = 0x93853d29, argc = 3 },
    -- (attribute, operation, scratch, entity, attributeOverride, value)
    changeAttributeValue = { hash = 0x044e4187, argc = 6 },
    add = { hash = 0x53f7fdba, argc = 4 },                   -- (out result, op, a, b)
    equal = { hash = 0x0294c6df, argc = 3 },                 -- (op, a, b); result 1 = true
    -- (out wasBlocked, attacker, target, position, normal, hitDirection, attackMod, staminaMod, noiseRange, ?,
    --  specialAbilityGain, damageScaleAttribute, pushBackStrength, hitReactionType, damage, attackCategory,
    --  weaponCategory, material, ?, canBeBlocked, canCrit, forceInterrupt, visceralAttackType,
    --  ignoreConsecutiveHits, pushbackDirectionOverride)
    applyDamage = { hash = 0xb04d0e7a, argc = 25 },
    getBuffTarget = { hash = 0xc24cb9bb, argc = 1 },     -- (out target): the entity a running buff is applied to
    getLockedTarget = { hash = 0x1f5adf94, argc = 3 },   -- (out target, type ecs.TargetType, entity)
    -- (factions FactionMask, entity, factionsAlt); result 1 = the entity has one of the factions
    hasFaction = { hash = 0x695e7565, argc = 3 },
    isSameEntity = { hash = 0x530b5054, argc = 2 },      -- (a, b); result 1 = same
    -- (faction ecs.Faction): posts ActivateFactionPacifyEvent for the program's ROOT entity; enemies of that faction
    -- within 50 m of it get a 1 s pacify lease (IDA, handler sub_1403E9260; aggro-threat-focus.md). Result 1
    pacifyFaction = { hash = 0x39ee6f5d, argc = 1 },
    -- (out blocker, out ?, out ?, index uint32, tick uint32); result 1 = a parry event was returned (index advances).
    -- Loop as the vanilla Shockwave program 48531bb8 does: index = 0 each frame, call until 0, compare the blocker
    -- with getRoot. Handler sub_1403E49D0 (IDA): outputs event fields 5 (blocker), 4 and 6 (unknown).
    forEachParryEvent = { hash = 0xc5453cfb, argc = 5 },
    -- 25 arguments (handler sub_1403E3750). Slots (args[0] = first listed; docs/flameborn-skills/skills/rat-king.md, research):
    -- full table docs/flameborn-skills/skills/momentum.md (types.lua field order). 2 wasBlockBroken, 4 wasCrit, 6 wasKillingBlow, 12 weaponCategory, 14 rootEntity, 15 sourceEntity, 21 healthChange,
    -- 16 targetRootEntity, 17 targetEntity, 18 weaponEntity, 19 position, 23 index, 24 tick. Result 1 = an event.
    forEachHitEvent = { hash = 0x9f34f4ea, argc = 25 },
    -- (mask WeaponCategoryTypeMask, category WeaponCategoryReference); result 1 = the category's type bit is in the
    -- mask (handler sub_1403E7950: looks the category up, tests its type byte). A VALUE test, not "what is equipped".
    hasWeaponCategoryType = { hash = 0xb67b054f, argc = 2 },
    -- (contains DamageTypeMask, matchAll bool, value DamageTypeMask = a hit's damageTypeMask, slot 13); result 1 = the
    -- value has the types. Argument order ASSUMED from hasAttackCategory (same node shape).
    hasDamageType = { hash = 0x84891ee2, argc = 3 },
    -- (out entity, out transform, index, origin, range); a per-site query like forEachEntityWithFactionInRange
    forEachPlayerInRange = { hash = 0xa8787e70, argc = 5 },
    destroyPlayerQuery = { hash = 0x22a62ea4, argc = 5 },   -- same arguments and site; in the shutdown code
    -- (entity); result 1 when destroyed; a failed request suspends the ECALL and retries next step (5 vanilla programs)
    destroyEntity = { hash = 0xc691c4da, argc = 1 },
    -- (transform WorldTransform): moves THE ENTITY RUNNING THE PROGRAM (IDA, handler sub_1403EA9E0: the
    -- context entity, not an argument); result error 22 = invalid transform, 31 = no transform component
    SetTransform = { hash = 0x236b6555, argc = 1 },
    -- (chance float32); result 1 = the roll passed (Maim; as the chance node of Necromancer bfcd8d16)
    randomBranchNode = { hash = 0x9dcb0a66, argc = 1 },
    -- (out DamageSetup, Cut, Pierce, Blunt, Fire, Ice, Fog, Lightning, Healing, Poison, Wood, Stone, Metal, Explosion);
    -- integer inputs (Rend; as Venomous Blades 4abf7534, which wires a hit's healthChange to Poison)
    createDamageSetup = { hash = 0x947a6bd5, argc = 14 },
    -- Persistent physics queries (IDA, as the explosive arrow 12313fe2; docs/mechanics/area-hits.md):
    -- (queryId in/out, colliderFlag u16 (vanilla 9), sortByDistance bool, transform WorldTransform, range float32, -)
    -- creates the query on the first call (stores the id), later calls move it; the site must be in `queries`.
    startQuery = { hash = 0x59edd145, argc = 6 },
    stopQuery = { hash = 0xe27c52c3, argc = 1 },               -- (queryId)
    getQueryResultCount = { hash = 0xf39c6af3, argc = 2 },     -- (out count uint32, queryId)
    -- (out entity, out position float3, out normal float3, out bit0 bool, out bit1 bool (queryNew), out bit2 bool,
    --  queryId, index uint32)
    fetchQueryResult = { hash = 0x1b467fe0, argc = 8 },
    -- (out count uint32, entity): synchronous, a per-entity byte another system maintains (no ids)
    GetEnemyCountInRange = { hash = 0xe8912af0, argc = 2 },
    -- (entity a, entity b; a unconnected = the running entity): result 1 = their factions are hostile (sub_1403E7AB0)
    isEnemy = { hash = 0x79b5a97b, argc = 2 },
    -- Vector nodes (IDA; registered with these hashes next to applyDamage's, sub_1404A4521):
    -- (out position, out up, out forward, out toReferenceNormal, transform, referenceTransform): handler sub_1403E9EF0;
    -- forward = the rotation applied to (0, 0, 1), up to (0, 1, 0) (y is up); toReferenceNormal = normalize(reference
    -- position - position), skipped when either is unconnected.
    fromTransform = { hash = 0x866dfbeb, argc = 6 },
    -- argc 3 (registration byte; declared as 2, the VM pops one handle too many and the program stops):
    -- (out result float3, input float3, -): sub_1403EE100 reads only the first two
    normalize = { hash = 0x4adde30c, argc = 3 },
    getLength = { hash = 0xd8e52c57, argc = 2 },         -- (out result float32, input float3): sub_1403EAFD0
    -- `add` / `mul` above share one handler (sub_1403F45D0 -> sub_1403F3EF0): float3 op float3 per component (Add, Sub,
    -- Mul, Div), float3 Mul/Div a scalar, or scalar op scalar; result = a op b.
}

local function guid_bytes_le(g)
    local h = g:gsub("-", "")
    assert(#h == 32, "bad GUID " .. tostring(g))
    local b = {}
    for i = 1, 16 do b[i] = tonumber(h:sub(i * 2 - 1, i * 2), 16) end
    -- the first three groups are stored little-endian
    return { b[4], b[3], b[2], b[1], b[6], b[5], b[8], b[7], b[9], b[10], b[11], b[12], b[13], b[14], b[15], b[16] }
end

local function int_bytes_le(n, count)
    local out = {}
    n = math.floor(n)
    for i = 1, count do out[i] = n % 256; n = math.floor(n / 256) end
    return out
end

-- Returns { layout = { {name_hash, type_hash, size, offset, dbg}... }, data = {u8...}, code = {u32...},
--           shutdown = {u32...} } or raises with a message naming the problem.

-- Encodes an instruction list (see the header). `handle_of(arg)` turns "$name" into a variable handle; `base` is
-- the word offset the list will start at (branch targets are absolute word indexes; 0 for a whole program).
-- `require_halt`: the list must end in halt (true for whole programs, false for inserted snippets).
-- `sites`: a table shared by all lists of one program, so unnamed call sites stay unique across them.
-- `extern(name)`: optional resolver for branch targets that are not labels of `list` (impact_patch: "@<word>" =
-- a position in the original program).
function M.encode(key, list, handle_of, base, require_halt, sites, extern)
    base = base or 0
    sites = sites or { n = 0 }
    local labels, pos = {}, base
    local function size(ins)
        local op = ins[1]
        if op == "ecall" then
            local n = M.NATIVES[ins[2]]; assert(n, "unknown native " .. tostring(ins[2]))
            assert(#ins - 2 == n.argc, ins[2] .. " takes " .. n.argc .. " argument(s)")
            return n.argc * 2 + 3   -- each argument is ICONST + handle, or ICONST 0 (unconnected)
        end
        assert(OPS[op], "unknown op " .. tostring(op))
        return (BRANCH[op] or HANDLE_OPS[op] or op == "iconst") and 2 or 1
    end
    for _, ins in ipairs(list) do
        if type(ins) == "string" then labels[(ins:gsub(":$", ""))] = pos else pos = pos + size(ins) end
    end
    local words = {}
    local function w(x) words[#words + 1] = x end
    for _, ins in ipairs(list) do
        if type(ins) ~= "string" then
            local op = ins[1]
            if op == "ecall" then
                local n = M.NATIVES[ins[2]]
                for a = #ins, 3, -1 do   -- last argument first: args[0] ends on top
                    if ins[a] == "_" then w(OPS.iconst); w(0)
                    else w(OPS.iconst); w(handle_of(ins[a])) end
                end
                local site
                if ins.site then site = "named:" .. ins.site else sites.n = sites.n + 1; site = tostring(sites.n) end
                w(OPS.ecall); w(hasher.fnv1a32("bs:site:" .. key .. ":" .. site)); w(n.hash)
            elseif BRANCH[op] then
                local target = labels[ins[2]]
                if target == nil and extern then target = extern(ins[2]) end
                assert(target, "unknown label " .. tostring(ins[2]))
                w(OPS[op]); w(target)
            elseif HANDLE_OPS[op] then
                w(OPS[op]); w(handle_of(ins[2]))
            elseif op == "iconst" then
                w(OPS.iconst); w(type(ins[2]) == "string" and handle_of(ins[2]) or ins[2])   -- "$var" or a number
            else
                w(OPS[op])
            end
        end
    end
    if require_halt ~= false then assert(words[#words] == OPS.halt, "code must end in halt") end
    return words
end

-- Initial bytes of a variable from its source entry: guid = "...", ns = <i64 nanoseconds>, u32 = <raw 32 bits>,
-- hex = "<raw bytes>"
-- (e.g. a float32's bit pattern), u8 = <byte>. Nil when the variable starts at zero.
function M.init_bytes(v)
    if v.guid then return guid_bytes_le(v.guid)
    elseif v.ns then return int_bytes_le(v.ns, 8)
    elseif v.u32 then return int_bytes_le(v.u32, 4)
    elseif v.u8 then return { v.u8 % 256 }
    elseif v.hex then   -- raw bytes as hex, e.g. a float3 "000000009a99993f0000803f" = (0, 1.2, 1)
        local out = {}
        for i = 1, #v.hex, 2 do out[#out + 1] = tonumber(v.hex:sub(i, i + 1), 16) end
        return out
    end
end

function M.assemble(key, src)
    local vars, index = {}, {}
    local offset = 0
    for i, v in ipairs(src.vars) do
        local name, tname = v[1], v[2]
        local t = M.TYPES[tname]
        assert(t, "unknown type " .. tostring(tname))
        offset = math.ceil(offset / 16) * 16
        -- `over = "<name>"`: shares the first bytes of an earlier variable instead of its own place, as vanilla programs lay
        -- Damage.Physical_Cut over Damage (no own start value). Used to clear a reference: lib/hit_category.lua.
        local at, under = offset, v.over and vars[index[v.over] + 1]
        if under then
            assert(t.size <= under.size and M.init_bytes(v) == nil, "bad `over` on " .. name)
            at = under.offset
        end
        vars[i] = { name = name, type = t.hash, size = t.size, offset = at, init = v, config = v.config or 0,
            name_hash = hasher.fnv1a32("bs:var:" .. key .. ":" .. name), dbg = "BS." .. name .. "::value" }
        index[name] = i - 1
        if not under then offset = offset + t.size end
    end
    local data = {}
    for i = 1, offset do data[i] = 0 end
    for _, v in ipairs(vars) do
        local bytes = M.init_bytes(v.init)
        if bytes then for j, b in ipairs(bytes) do data[v.offset + j] = b end end
    end
    local function handle(arg)
        local name = arg:match("^%$(.+)$")
        assert(name and index[name], "unknown variable " .. tostring(arg))
        return HANDLE + index[name]
    end
    local sites = { n = 0 }
    -- `queries = { "<site name>" }`: call sites of query natives (forEachEntityWithFactionInRange). VERIFIED in vanilla
    -- programs 687c106a / 5e913a5f (research): the program's queryCallIds lists exactly the site id of its
    -- forEachEntityWithFactionInRange call, and its shutdown calls destroyFactionQuery at the same site. Without the
    -- registration the query returns nothing (a query without it hits no enemy).
    local queries = {}
    for _, name in ipairs(src.queries or {}) do
        queries[#queries + 1] = tonumber(hasher.fnv1a32("bs:site:" .. key .. ":named:" .. name))
    end
    return { vars = vars, data = data, code = M.encode(key, src.code, handle, 0, true, sites),
        -- a missing shutdown list is a plain halt (without one: "attempt to index a nil value")
        shutdown = M.encode(key, src.shutdown or { { "halt" } }, handle, 0, true, sites), queries = queries }
end

M.HANDLE = HANDLE
M.OPS = OPS

return M
