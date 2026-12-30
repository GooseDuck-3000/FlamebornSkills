-- Skills written as data: skills/<slug>.toml instead of skills/<slug>.lua, for a node without a program of its own (its C# part or a
-- changed action sequence does the work, or other skills check it). lib/skills.lua loads them beside the Lua files, from the same _list.lua.
--
--   class = "Mage"                 Neutral, Warrior, Ranger or Mage
--   cost = 3
--   levels = 3                     left out: bought once
--   name = "Rapid Blink"
--   description = """..."""        percent signs as %%, a value of `values` as %k
--   per_level = "..."
--   values = [0.07, 1]             per level, one for each %k: below 1 shown as percent, a whole number as it is
--   icon = "assets/icons/x.png"    110 x 110; without one Rebound's
--   [[sequence]]                   a copy of an action sequence that owners play in its place (src/SequenceSwap.cs)
--   name, source, expect_name      our name for the copy; GUID and name of the vanilla sequence
--   replaces                       GUID of the sequence it is played for, when that is not `source`
--   [[sequence.add]]               an event copied from another sequence: from, event_type, nth or match, time (seconds), set
--   [[sequence.set]]               fields of the copy's own events: event_type, match or index, set
--   [[copy]]                       the same, but played by our C# or an arsenal, not swapped in
--
-- The reader takes the part of TOML 1.0 these files need: comments, bare keys, "..." and """...""" strings, numbers, true / false, arrays,
-- inline tables, [[tables]]. Anything else is an error; tools/build.py also reads each file with Python's tomllib and compares.
local M = {}
local REBOUND = 2166505620

function M.parse(src, where)
    src = src:gsub("\r\n", "\n")
    local i = 1
    local function fail(why)
        local _, n = src:sub(1, i):gsub("\n", "")
        error(where .. " line " .. (n + 1) .. ": " .. why, 0)
    end
    local function skip(newlines)
        while true do
            i = src:match("^[ \t]*()", i)
            if src:sub(i, i) == "#" then i = src:match("^[^\n]*()", i) end
            if newlines and src:sub(i, i) == "\n" then i = i + 1 else return end
        end
    end
    local ESC = { n = "\n", t = "\t", ['"'] = '"', ["\\"] = "\\" }
    local function unescape(s)
        s = s:gsub("\\[ \t]*\n%s*", "\0")
        s = s:gsub("\\(.)", function(c) return ESC[c] or fail("escape \\" .. c) end)
        return (s:gsub("%z", ""))
    end
    local value
    local function key()
        local k, e = src:match("^([%w_%-]+)()", i)
        if not k then fail("a key expected") end
        i = e; skip(); return k
    end
    local function pair(t)
        local k = key()
        if src:sub(i, i) ~= "=" then fail("'=' expected after " .. k) end
        i = i + 1; skip()
        if t[k] ~= nil then fail(k .. " is there twice") end
        t[k] = value()
    end
    function value()
        local c = src:sub(i, i)
        if src:sub(i, i + 2) == '"""' then
            local a = i + 3
            if src:sub(a, a) == "\n" then a = a + 1 end
            local e = a
            while src:sub(e, e + 2) ~= '"""' do
                if e > #src then fail('""" is not closed') end
                e = e + (src:sub(e, e) == "\\" and 2 or 1)
            end
            i = e + 3
            return unescape(src:sub(a, e - 1))
        elseif c == '"' then
            local e = i + 1
            while src:sub(e, e) ~= '"' do
                if e > #src or src:sub(e, e) == "\n" then fail("the string is not closed") end
                e = e + (src:sub(e, e) == "\\" and 2 or 1)
            end
            local s = src:sub(i + 1, e - 1)
            i = e + 1
            return unescape(s)
        elseif c == "[" then
            local t = {}
            i = i + 1; skip(true)
            while src:sub(i, i) ~= "]" do
                t[#t + 1] = value(); skip(true)
                if src:sub(i, i) == "," then i = i + 1; skip(true) elseif src:sub(i, i) ~= "]" then fail("',' or ']' expected") end
            end
            i = i + 1
            return t
        elseif c == "{" then
            local t = {}
            i = i + 1; skip()
            while src:sub(i, i) ~= "}" do
                pair(t); skip()
                if src:sub(i, i) == "," then i = i + 1; skip() elseif src:sub(i, i) ~= "}" then fail("',' or '}' expected") end
            end
            i = i + 1
            return t
        end
        local w, e = src:match("^([%w_.+%-]+)()", i)
        if w == "true" or w == "false" then i = e; return w == "true" end
        if w and (w:match("^[+-]?%d+$") or w:match("^[+-]?%d+%.%d+$")) then i = e; return math.tointeger(tonumber(w)) and not w:find("%.") and math.tointeger(tonumber(w)) or tonumber(w) end
        fail("a value expected")
    end
    local root = {}
    local at = root
    skip(true)
    while i <= #src do
        local path, e = src:match("^%[%[([%w_.%-]+)%]%]()", i)
        if path then
            at = root
            local parts = {}
            for p in path:gmatch("[^.]+") do parts[#parts + 1] = p end
            for n, p in ipairs(parts) do
                at[p] = at[p] or {}
                if n == #parts then at[p][#at[p] + 1] = {} end
                at = at[p][#at[p]] or fail("[[" .. path .. "]] without its [[" .. p .. "]]")
            end
            i = e
        else
            pair(at)
        end
        skip()
        if i <= #src and src:sub(i, i) ~= "\n" then fail("the line goes on") end
        skip(true)
    end
    return root
end

local function known(t, keys, where)
    for k in pairs(t) do if not keys[k] then error(where .. ": unknown key " .. k, 0) end end
end
local TOP = { class = 1, cost = 1, levels = 1, name = 1, description = 1, per_level = 1, values = 1, icon = 1, sequence = 1, copy = 1 }
local SEQ = { name = 1, source = 1, replaces = 1, expect_name = 1, add = 1, set = 1 }
local ADD = { from = 1, event_type = 1, nth = 1, match = 1, time = 1, set = 1 }
local SET = { event_type = 1, match = 1, index = 1, set = 1 }

local function sequences(list, where)
    if not list then return nil end
    local out = {}
    for n, s in ipairs(list) do
        known(s, SEQ, where)
        for _, k in ipairs({ "name", "source", "expect_name" }) do if not s[k] then error(where .. ": a sequence without " .. k, 0) end end
        out[n] = { name = s.name, source = s.source, expect_name = s.expect_name, replaces = s.replaces }
        for _, a in ipairs(s.add or {}) do
            known(a, ADD, where)
            if not (a.from and a.event_type and a.time) then error(where .. ": an added event needs from, event_type and time", 0) end
            out[n].add_events = out[n].add_events or {}
            table.insert(out[n].add_events, { from = a.from, event_type = a.event_type, nth = a.nth, match = a.match, set = a.set, time_ns = math.floor(a.time * 1e9 + 0.5) })
        end
        for _, c in ipairs(s.set or {}) do
            known(c, SET, where)
            out[n].set_events = out[n].set_events or {}
            table.insert(out[n].set_events, { event_type = c.event_type, match = c.match, index = c.index, set = c.set })
        end
    end
    return out
end

-- The skill as a Lua skill file would return it.
function M.skill(slug, text)
    local where = "skills/" .. slug .. ".toml"
    local t = M.parse(text, where)
    known(t, TOP, where)
    for _, k in ipairs({ "class", "cost", "name", "description" }) do if t[k] == nil then error(where .. ": no " .. k, 0) end end
    if not ({ Neutral = 1, Warrior = 1, Ranger = 1, Mage = 1 })[t.class] then error(where .. ": class " .. tostring(t.class), 0) end
    return { slug = slug, toml = t, node = {
        class = t.class,
        type = t.icon and "ActiveSkill" or "PassiveSkill",   -- only ActiveSkill nodes draw an icon (docs/mechanics/icons.md)
        clone_of = REBOUND, clone_expect = "Rebound",
        id_guid = true,
        flag = true,                                         -- no program: Rebound's would add Stamina Regeneration
        cost = t.cost, max_level = t.levels or 0,
        name = { En_Us = t.name }, description = { En_Us = t.description }, per_level = t.per_level and { En_Us = t.per_level } or nil,
        tooltip_values = t.values,
        icon_files = t.icon and { active = { file = t.icon, width = 110, height = 110 } } or nil,
        gated_sequences = sequences(t.sequence, where), sequence_copies = sequences(t.copy, where),
    } }
end

return M
