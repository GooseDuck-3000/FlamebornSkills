-- PREGAME: clone a vanilla Impact program under our own GUID and patch it ("repurpose what we cannot reuse").
--
-- The vanilla program stays untouched; the clone gets new variables, code inserted at one place, and operand
-- words replaced. Branch targets after the insertion point are shifted; a branch to the insertion point itself
-- lands on the inserted code (so code reached by a label runs our addition first).
--
-- Guards (DLL-style discipline, see docs/mechanics/native-dll.md): the source program's id and the exact original words at
-- every position the patch relies on (`checks`) must match, otherwise nothing is created and the reason is logged.
-- A game update that changes the program therefore disables the patch instead of breaking it.
--
-- Spec:
--   source = "<vanilla program guid>", expect_id = <its id>, expect_words = <code length>,
--   vars = { { "name", "<impact type>", u32 = .. | u8 = .. | guid = .. }, ... }   -- appended after the originals
--   checks = { { word = <0-based index>, value = <u32> }, ... }                  -- on the ORIGINAL code
--   replace = { { word = <0-based index>, value = "$name" | "$#N" | <u32> }, ... } -- on the ORIGINAL code
--   set_data = { { offset = <data byte offset>, expect = "<hex>", guid = .. | hex = .. | u32 = .. }, ... }
--             -- an ORIGINAL variable's value (e.g. a hard-coded AttributeReference / NodeReference), guarded by
--             -- `expect`; no code words needed (offsets from the program's dataLayout export)
--   insert = { at = <0-based word index>, code = { assembler instructions } }     -- "$#N" = original variable N
--   splices = { { at = .., remove = <words>, code = { .. } }, ... }  -- several insertions/replacements; in their
--             code "@<word>" is a branch target in the ORIGINAL code (shifted like every other branch)
--   retarget_buffs = { buff ids }, retarget_perks = { perk GUIDs }  -- vanilla users switched to the patched copy
--   retarget_templates = { { guid = .., name = .. }, ... }          -- vanilla templates whose Impact runs the source
--             switched to the copy (build/templates.lua M.retarget, guarded by name and program)
--   queries = { "<site name>" }   -- call sites of query natives (site = "<name>"), added to queryCallIds
--   shutdown = { assembler instructions }   -- replaces the shutdown code (e.g. destroyFactionQuery at the same site)
-- Disassembly for designing a patch: dumper programs.jsonl (src/research.lua) + an offline disassembler (docs/mechanics/impact-programs.md, Tools).
local log = require("lib.log")
local asm = require("build.impact_asm")
local programs = require("build.programs")

local M = {}

local PROGRAM_TYPE = "keen::ImpactProgram"
local NOPS = { [8] = 1, [9] = 1, [10] = 1, [11] = 1, [16] = 2, [18] = 2, [19] = 2, [21] = 1, [22] = 1, [23] = 1, [24] = 1 }
local BRANCHES = { [8] = true, [9] = true, [10] = true }

local function num(x) return tonumber(tostring(x)) end

-- Returns the new program GUID, or nil + reason.
function M.apply(key, spec)
    local ok, src = pcall(game.assets.get_resource, spec.source, PROGRAM_TYPE)
    if not ok or not src then return nil, "source program " .. tostring(spec.source) .. " not found" end
    local okp, value = pcall(programs.plain_copy, src.data)   -- detached plain copy: the vanilla program is only read
    if not okp then return nil, tostring(value) end
    local id = num(value.id.value)
    if spec.expect_id and id ~= spec.expect_id then return nil, "source id " .. tostring(id) .. " ~= " .. spec.expect_id end
    local code = {}
    for _, w in ipairs(value.code) do code[#code + 1] = num(w) end
    if spec.expect_words and #code ~= spec.expect_words then
        return nil, "source has " .. #code .. " code words, expected " .. spec.expect_words
    end
    for _, c in ipairs(spec.checks or {}) do
        if code[c.word + 1] ~= c.value then
            return nil, string.format("word %d is %s, expected %s (game update?)", c.word, tostring(code[c.word + 1]), tostring(c.value))
        end
    end
    -- Instruction starts and branch operand positions of the original code.
    local branch_operand = {}   -- 1-based word index of each branch target operand
    local pc = 0
    while pc < #code do
        local op = code[pc + 1]
        local n = NOPS[op] or 0
        if op == 0 or op > 30 then return nil, "unknown opcode " .. tostring(op) .. " at word " .. pc end
        if BRANCHES[op] then branch_operand[#branch_operand + 1] = pc + 2 end
        pc = pc + 1 + n
    end
    if pc ~= #code then return nil, "code does not decode cleanly" end

    -- New variables after the originals.
    local nvars = 0
    local layout = {}
    for _, v in ipairs(value.dataLayout) do nvars = nvars + 1; layout[nvars] = v end
    local data = {}
    for _, b in ipairs(value.data) do data[#data + 1] = num(b) end
    -- Original variables' values (e.g. Recovery): bytes at a data offset replaced, only where they still read
    -- as `expect` (hex, memory order) - a game update that moved or changed the variable disables the patch.
    for _, sd in ipairs(spec.set_data or {}) do
        local exp = {}
        for i = 1, #(sd.expect or ""), 2 do exp[#exp + 1] = tonumber(sd.expect:sub(i, i + 1), 16) end
        for j, b in ipairs(exp) do
            if data[sd.offset + j] ~= b then
                return nil, string.format("data at offset %d differs from the expected value (game update?)", sd.offset)
            end
        end
        local bytes = asm.init_bytes(sd)
        if not bytes then return nil, "set_data at offset " .. tostring(sd.offset) .. ": no value" end
        if #exp > 0 and #bytes ~= #exp then return nil, "set_data at offset " .. sd.offset .. ": size differs" end
        for j, b in ipairs(bytes) do data[sd.offset + j] = b end
    end
    -- `config = <config id>` on a var (as own programs: build/impact_asm.lua): its value is read from the
    -- configuration, up the impact hierarchy (docs/mechanics/impact-programs.md); 0 = a plain variable
    local index = {}
    for i, v in ipairs(spec.vars or {}) do
        local t = asm.TYPES[v[2]]
        if not t then return nil, "unknown type " .. tostring(v[2]) end
        local offset = math.ceil(#data / 16) * 16
        if v.over then   -- shares the first bytes of original variable number `over` (build/impact_asm.lua `over`)
            local under = layout[v.over + 1]
            if not under or v.over >= nvars or t.size > num(under.size) or asm.init_bytes(v) then return nil, "bad `over` on " .. v[1] end
            offset = num(under.offsetInBytes)
        else
            for k = #data + 1, offset + t.size do data[k] = 0 end
        end
        local bytes = asm.init_bytes(v)
        if bytes then for j, b in ipairs(bytes) do data[offset + j] = b end end
        layout[nvars + i] = { name = { value = hasher.fnv1a32("bs:var:" .. key .. ":" .. v[1]) }, configId = { value = v.config or 0 },
            type = { value = t.hash }, size = t.size, offsetInBytes = offset, dbgName = "BS." .. v[1] .. "::value" }
        index[v[1]] = nvars + i - 1
    end
    local function handle_of(arg)
        if type(arg) == "number" then return arg end
        local orig = arg:match("^%$#(%d+)$")
        if orig then
            assert(tonumber(orig) < nvars, "original variable " .. orig .. " out of range")
            return asm.HANDLE + tonumber(orig)
        end
        local name = arg:match("^%$(.+)$")
        assert(name and index[name], "unknown variable " .. tostring(arg))
        return asm.HANDLE + index[name]
    end

    -- Operand replacements on the original code.
    for _, r in ipairs(spec.replace or {}) do code[r.word + 1] = handle_of(r.value) end

    -- Splices: code inserted at `at`, optionally replacing `remove` original words (whole instructions; no branch
    -- may target inside them). Branch targets are shifted; a target == at lands on the spliced code. Inside spliced
    -- code, "@<word>" branches to a position of the original code.
    local splices = {}
    for _, s in ipairs(spec.splices or {}) do splices[#splices + 1] = s end
    if spec.insert then splices[#splices + 1] = spec.insert end
    table.sort(splices, function(a, b) return a.at < b.at end)
    for i, s in ipairs(splices) do
        s.remove = s.remove or 0
        if i > 1 and splices[i - 1].at + splices[i - 1].remove > s.at then return nil, "splices overlap at word " .. s.at end
        for _, k in ipairs(branch_operand) do
            if code[k] > s.at and code[k] < s.at + s.remove then return nil, "a branch targets removed word " .. code[k] end
        end
    end
    local sites = { n = 0 }
    -- Pass 1: sizes (branch targets do not change sizes).
    for _, s in ipairs(splices) do
        local okE, ins = pcall(asm.encode, key, s.code, handle_of, 0, false, { n = 0 }, function() return 0 end)
        if not okE then return nil, "assembler: " .. tostring(ins) end
        s.delta = #ins - s.remove
    end
    local function new_pos(t)   -- original word position -> position in the patched code
        local p = t
        for _, s in ipairs(splices) do if t > s.at then p = p + s.delta end end
        return p
    end
    local function extern(name)
        local w = tostring(name):match("^@(%d+)$")
        return w and new_pos(tonumber(w)) or nil
    end
    -- Pass 2: encode at the final positions.
    for _, s in ipairs(splices) do
        local okE, ins = pcall(asm.encode, key, s.code, handle_of, new_pos(s.at), false, sites, extern)
        if not okE then return nil, "assembler: " .. tostring(ins) end
        s.words = ins
    end
    for _, k in ipairs(branch_operand) do code[k] = new_pos(code[k]) end
    local out = {}
    local k = 1
    for _, s in ipairs(splices) do
        while k <= s.at do out[#out + 1] = code[k]; k = k + 1 end
        for _, w in ipairs(s.words) do out[#out + 1] = w end
        k = k + s.remove
    end
    while k <= #code do out[#out + 1] = code[k]; k = k + 1 end

    if spec.shutdown then
        local okS, sh = pcall(asm.encode, key, spec.shutdown, handle_of, 0, true, sites)
        if not okS then return nil, "assembler (shutdown): " .. tostring(sh) end
        value.codeShutdown = sh
    end
    if spec.queries then
        -- Appended to the source's own (19b143a8 registers one; replacing it dropped it). Plain u32, same id as
        -- build/impact_asm.lua assemble.
        local q = {}
        for _, v in ipairs(value.queryCallIds or {}) do q[#q + 1] = num(v) end
        for _, name in ipairs(spec.queries) do
            q[#q + 1] = tonumber(hasher.fnv1a32("bs:site:" .. key .. ":named:" .. name))
        end
        value.queryCallIds = q
    end

    local guid = programs.guid_for(key)
    local new_id = tonumber(game.guid.hash(guid))
    value.programGuid = guid
    -- `value` is our detached plain copy (programs.plain_copy), so setting its id touches only the copy.
    value.id = { value = new_id }
    value.code = out
    value.dataLayout = layout
    value.data = data
    local okc, res = pcall(game.assets.create_resource, value, PROGRAM_TYPE, guid, 0)
    programs.check_source_id("patch " .. key, spec.source, id)   -- read-only guard
    if not okc or not res then return nil, "create_resource failed: " .. tostring(res) end
    programs.verify_copy("patch " .. key, guid, value)
    programs.register(guid)
    local back = game.assets.get_resource(guid, PROGRAM_TYPE)
    local bd = back and back.data
    log.info(string.format("patch: %s = %s patched as %s (id %d): %d -> %d code words, %d new variable(s)"
        .. " (stored: %s code, %s shutdown, %s queries)", key, spec.source, guid, new_id, #code, #out,
        #(spec.vars or {}), bd and tostring(#bd.code) or "?", bd and tostring(#bd.codeShutdown) or "?",
        bd and tostring(#bd.queryCallIds) or "?"))
    return guid
end

return M
