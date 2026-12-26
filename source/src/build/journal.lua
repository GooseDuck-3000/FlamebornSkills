-- Custom in-game Journal entries.
-- Entry point for providing in-game guidance to players about Flameborn Skills mechanics (Skill key, combos, etc.).
-- Pure pregame Lua (zero DLL): appends Tutorial collections (isTutorial = true) to keen::JournalRegistryResource
-- by cloning an existing 1-entry vanilla tutorial collection so all sub-structs (knowledgeRequirement,
-- completionRequirement, voiceover, referencedDocumentName) keep valid vanilla defaults.
-- Mechanic doc: docs/mechanics/journal.md.
--
-- Currently gated on "Load test skills" (load_test_ops) in build/apply.lua while holding placeholder test pages;
-- drop the gate in apply.lua once the real player-facing guide text is authored.
local log = require("lib.log")
local ids = require("lib.ids")
local text = require("build.text")

local M = {}

local function listof(arr)
    local l = {}
    for _, v in ipairs(arr) do l[#l + 1] = v end
    return l
end

local function set_id(obj, field, val)
    local ok = pcall(function() obj[field].value = val end)
    if not ok then obj[field] = val end
end

local function add_tag(s, slug, key, en_text)
    local id = ids.text(slug, key)
    if not text.exists(s, id) then
        text.add(s, id, { En_Us = en_text })
    else
        text.set(s, id, { En_Us = en_text })
    end
    return id
end

-- Append one Tutorial collection (`pages` = list of { slug, title, body }) to `data.collections`.
-- Clones `tmpl` (a 1-entry vanilla tutorial collection) so all unedited sub-structs stay valid.
local function append_tutorial(s, data, tmpl, spec)
    assert(spec.pages and #spec.pages >= 1, "Journal collection needs at least 1 page: " .. tostring(spec.slug))
    local col_id = tonumber(hasher.fnv1a32("bs:journal:" .. spec.slug))
    local col_name = add_tag(s, "journal_" .. spec.slug, "collection_name", spec.title)

    local list = listof(data.collections)
    list[#list + 1] = tmpl
    data.collections = list
    local col = data.collections[#data.collections]

    set_id(col, "entryId", col_id)
    set_id(col, "name", col_name)
    col.priority = spec.priority or 100
    col.isTutorial = true

    -- Grow col.entries to #spec.pages by cloning entry 1.
    if #spec.pages > 1 then
        local elist = listof(col.entries)
        local page_tmpl = elist[1]
        for i = 2, #spec.pages do elist[i] = page_tmpl end
        col.entries = elist
    end

    for i, p in ipairs(spec.pages) do
        local e = col.entries[i]
        local pid = tonumber(hasher.fnv1a32("bs:journal:" .. spec.slug .. ":" .. p.slug))
        local pname = add_tag(s, "journal_" .. spec.slug, p.slug .. "_name", p.title)
        local ptext = add_tag(s, "journal_" .. spec.slug, p.slug .. "_text", p.body)
        set_id(e, "entryId", pid)
        set_id(e, "name", pname)
        set_id(e, "text", ptext)
        set_id(e, "mapMarkerReference", 0)
    end
    return col_id, #col.entries
end

-- Collections to add to Journal -> Tutorials. Replace this placeholder when writing the real player guide.
local COLLECTIONS = {
    {
        slug = "test_guide",
        title = "Flameborn Skills (Test)",
        priority = 100,
        pages = {
            {
                slug = "p1",
                title = "Skill Key & Overview",
                body = "This is a <b>Flameborn Skills</b> test journal page.\n\n"
                    .. "If you can read this in <b>Journal -> Tutorials</b>, custom pregame Lua journal entries work with zero DLL hooks.",
            },
            {
                slug = "p2",
                title = "Multi-Page Test",
                body = "Second page in the same collection.\n\n"
                    .. "Confirm that paging between entries and <b>bold formatting</b> render cleanly.",
            },
        },
    },
}

function M.run(s)
    local regs = game.assets.get_resources_by_type("keen::JournalRegistryResource")
    assert(regs and #regs == 1, "Expected one keen::JournalRegistryResource, got " .. tostring(regs and #regs or 0))
    local res = regs[1]
    local data = res.data

    -- Pick a 1-entry vanilla tutorial collection as template (e.g. The Flameborn, priority 99).
    local tmpl
    for _, c in ipairs(data.collections) do
        if c.isTutorial == true and #c.entries == 1 then
            tmpl = c
            break
        end
    end
    assert(tmpl, "No 1-entry vanilla tutorial collection found to clone")

    local total_pages = 0
    for _, spec in ipairs(COLLECTIONS) do
        local _, n = append_tutorial(s, data, tmpl, spec)
        total_pages = total_pages + n
    end

    res.data = data
    log.info(string.format("journal: appended %d collection(s), %d page(s); total collections %d",
        #COLLECTIONS, total_pages, #data.collections))
end

return M
