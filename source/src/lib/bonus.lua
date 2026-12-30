-- The node program of "an attribute bonus while something holds".
--   bonus.program{ attributes = { GUID, ... }, ... }   -> node.program
--   bonus.buff{ name =, description =, hidden = }      -> node.buff, the indicator (no effect of its own)
--
-- Program options:
--   attributes  float32 attributes that get the bonus (Add). An entry { GUID, negative = true } gets it with a minus: the tooltip's %k
--               shows a config as it is, so the config stays positive (docs/mechanics/skill-tree.md, "Text arguments").
--   unless      states that switch it off, any one of them: names from M.STATES, or "Day" / "Night".
--   when        states that must all hold.
--   per_point   { GUID of a sint32 attribute, base = 0.02 }: the bonus is points x (base + value). base may be left out.
--   every       seconds between two checks, default 1; 0 = every frame (for states that come and go quickly).
--   buff        true: node.buff is shown while the bonus is on (renewed at every check, so its lifetime is 3 s).
-- The value is the node's config 168593383 (Rebound's: scale_factor x level).
--
-- How: every check works out the bonus and compares it with the one applied; another one (first time, level bought, points changed)
-- reverts and applies again. States off, respec, death, world exit: revert. One call site per attribute, shared by apply and revert, and
-- scratch variables zeroed before every apply (docs/mechanics/impact-programs.md "Natives we use").
-- With per_point, buff and one attribute it is Spellblade's program word for word (VERIFIED in game).
-- Not for: sint32 / uint32 attributes (skills/breathing_technique.lua, flame_protect_me.lua), a bonus for some seconds after an event
-- (quickdraw.lua), two different values (veil_of_night.lua).
local M = {}

M.VALUE = 168593383
M.STATES = { Blocking = 2, Dodging = 3, InFog = 13, HasAggro = 23, InCombat = 24, InRangeCombat = 25 }   -- actor.StateFlag, docs/data/enums.md
local LIFE_NS = 3000000000

local function f32(x) return string.pack("<f", x):gsub(".", function(c) return string.format("%02x", c:byte()) end) end

function M.program(o)
    for k in pairs(o) do
        if not ({ attributes = 1, unless = 1, when = 1, per_point = 1, every = 1, buff = 1 })[k] then error("bonus.program: no option " .. tostring(k)) end
    end
    local vars, code, off = {}, {}, {}
    local function var(...) vars[#vars + 1] = { ... } end
    local function typed(v) vars[#vars + 1] = v end
    local function add(...) for _, x in ipairs({ ... }) do code[#code + 1] = x end end
    local every, states = o.every or 1, {}
    if not o.attributes or #o.attributes == 0 then error("bonus.program: no attributes") end
    for _, s in ipairs(o.unless or {}) do states[#states + 1] = { s, "brt" } end
    for _, s in ipairs(o.when or {}) do states[#states + 1] = { s, "brf" } end

    var("root", "ecs.EntityId")
    if o.buff then
        typed({ "buff", "BuffTypeReference", guid = "buff" })
        typed({ "life", "Time", ns = LIFE_NS })
    end
    if every > 0 then typed({ "wait", "Time", ns = math.floor(every * 1000000000 + 0.5) }) end
    if o.buff then var("was", "bool") end
    var("active", "bool")                                                     -- 1 while the bonus is applied
    for _, s in ipairs(states) do
        if s[1] ~= "Day" and s[1] ~= "Night" then
            typed({ "in_" .. s[1], "actor.StateFlag", u8 = M.STATES[s[1]] or error("bonus.program: unknown state " .. tostring(s[1])) })
        end
    end
    if o.per_point then
        typed({ "intattr", "AttributeReference", guid = o.per_point[1] })
        var("int", "sint32")
    end
    local minus
    for _, a in ipairs(o.attributes) do minus = minus or type(a) == "table" and a.negative end
    if o.per_point or minus then typed({ "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 }) end   -- Mul
    if o.per_point then
        typed({ "addop", "impact_nodes.ValuesMathOperator", u8 = 0 })         -- Add
        typed({ "base", "float32", hex = f32(o.per_point.base or 0) })
    end
    typed({ "lvl", "float32", config = M.VALUE })                             -- the value at the player's level
    if o.per_point then var("per", "float32") end
    var("bonus", "float32")
    var("last", "float32")                                                    -- the bonus applied now
    var("eqop", "impact_nodes.ValuesCompareOperator")                         -- 0 = equal
    if minus then typed({ "minus", "float32", hex = f32(-1) }) end
    local changes = {}
    for i, a in ipairs(o.attributes) do
        local n = i == 1 and "" or tostring(i)
        local guid = type(a) == "table" and a[1] or a
        typed({ "attr" .. n, "AttributeReference", guid = guid })
        var("val" .. n, "float32")
        changes[i] = { n = n, negative = type(a) == "table" and a.negative }
    end
    var("op", "impact_nodes.ValuesMathOperator")                              -- 0 = Add
    for _, c in ipairs(changes) do var("store" .. c.n, "float32"); var("sign" .. c.n, "bool") end

    local function each(native, out)
        for _, c in ipairs(changes) do
            out[#out + 1] = { "ecall", native, "$attr" .. c.n, "$op", "$store" .. c.n, "$sign" .. c.n, "$root", "_", "$val" .. c.n, site = "change" .. c.n }
            out[#out + 1] = { "pop" }
        end
    end

    add({ "ecall", "getRoot", "$root" }, { "pop" }, "loop:")
    for _, s in ipairs(states) do
        if s[1] == "Day" or s[1] == "Night" then
            add({ "ecall", "isDaytime" }, { (s[1] == "Day") == (s[2] == "brt") and "brt" or "brf", "off" })
        else
            add({ "ecall", "isInState", "$in_" .. s[1], "$root" }, { s[2], "off" })
        end
    end
    if o.per_point then
        add({ "ecall", "fetchAttribute", "$int", "$intattr", "$root" }, { "pop" },
            { "ecall", "add", "$per", "$addop", "$base", "$lvl" }, { "pop" },
            { "ecall", "mul", "$bonus", "$mulop", "$int", "$per" }, { "pop" })
    else
        add({ "gload", "$lvl" }, { "gstore", "$bonus" })
    end
    if o.buff then add({ "ecall", "applyBuff", "$buff", "$root", "_", "_", "$life" }, { "pop" }) end
    add({ "gload", "$active" }, { "brf", "apply" }, { "ecall", "equal", "$eqop", "$bonus", "$last" }, { "brt", "wait" })   -- unchanged
    each("revertApplyAttributeValue", code)
    add({ "iconst0" }, { "gstore", "$active" }, "apply:")
    for _, c in ipairs(changes) do add({ "iconst0" }, { "gstore", "$store" .. c.n }, { "iconst0" }, { "gstore", "$sign" .. c.n }) end   -- fresh scratch
    for _, c in ipairs(changes) do
        if c.negative then add({ "ecall", "mul", "$val" .. c.n, "$mulop", "$bonus", "$minus" }, { "pop" })
        else add({ "gload", "$bonus" }, { "gstore", "$val" .. c.n }) end
    end
    each("applyAttributeValue", code)
    add({ "gload", "$bonus" }, { "gstore", "$last" }, { "iconst1" }, { "gstore", "$active" })
    if #states > 0 then
        add({ "br", "wait" }, "off:")
        if o.buff then add({ "ecall", "removeBuff", "$was", "$buff", "$root" }, { "pop" }) end
        add({ "gload", "$active" }, { "brf", "wait" })
        each("revertApplyAttributeValue", code)
        add({ "iconst0" }, { "gstore", "$active" })
    end
    add("wait:")
    if every > 0 then
        add({ "gload", "$wait" }, { "ltime" }, { "iadd" },
            "tick:",
            { "dup" }, { "ltime" }, { "ileq" }, { "brt", "go" }, { "rvm" }, { "br", "tick" },
            "go:",
            { "pop" })
    else
        add({ "rvm" })
    end
    add({ "br", "loop" }, { "halt" })

    if o.buff then off[1] = { "ecall", "removeBuff", "$was", "$buff", "$root" }; off[2] = { "pop" } end
    off[#off + 1] = { "gload", "$active" }; off[#off + 1] = { "brf", "done" }
    each("revertApplyAttributeValue", off)
    off[#off + 1] = "done:"; off[#off + 1] = { "halt" }
    return { template = "9781b46d-d823-4d49-a488-1f9eb99623db", source = { vars = vars, code = code, shutdown = off } }   -- struct template only (Rebound's)
end

-- An indicator: plain "Buff" slot record with Nemesis's program at 0. `hidden`: no icon (a permanent bonus needs no reminder).
function M.buff(o)
    local MOVEMENT_MOD, ENEMY_ATTENTION = "75f222d4-8cb9-4e4b-bb99-73f692d78f07", "57069383-e483-461b-bd7f-8f44c18e6391"
    return {
        base_id = 3819962759, hidden = o.hidden, name = o.name, description = o.description, lifetime_ns = LIFE_NS,
        impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",
        configs = {
            { from_node = 2346031477, config_id = 921759303, attribute = MOVEMENT_MOD },
            { from_buff = 2886977219, config_id = 168593383, value = 0 },
            { from_node = 2346031477, config_id = 4261284165, attribute = ENEMY_ATTENTION },
            { from_buff = 2886977219, config_id = 1106870070, value = 0 },
        },
    }
end

return M
