-- PREGAME: our own entity tags, added to templates, so Impact programs can test them (hasEntityTag).
--
-- Boss tag: the game has no tag shared by all bosses (research: 54 boss templates of 12269,
-- best existing tag "heavy" on 30). Every boss template has a keen::ecs::Boss component, which programs cannot test.
-- So we create one EntityTag resource and append it to the EntityTagContainer of every template with a Boss
-- component. Templates without an EntityTagContainer are counted and logged (not changed).
-- The boss templates come from a fixed list (build/boss_templates.lua): reading all 12269 templates at startup
-- fills the shared Lua reference pool and every Lua mod fails (VERIFIED; collectgarbage does not help).
local log = require("lib.log")
local ids = require("lib.ids")

local M = {}

local TEMPLATE_TYPE = "keen::ecs::TemplateResource"
local TAG_TYPE = "keen::ecs::EntityTag"

local boss_done   -- nil: not yet; GUID string once tagged

function M.boss_tag_guid() return ids.guid_for("bs:tag:boss") end

-- Creates the boss tag and tags every boss template (once per startup). Returns the tag GUID, or nil + reason.
function M.ensure_boss_tag()
    if boss_done then return boss_done end
    local guid = M.boss_tag_guid()
    local okc, res = pcall(game.assets.create_resource, {}, TAG_TYPE, guid, 0)
    if not okc or not res then return nil, "EntityTag resource: " .. tostring(res) end
    local tagged, no_container, failed, missing, not_boss = 0, 0, 0, 0, 0
    -- Only the known boss templates: a scan of all templates fills the shared Lua reference pool (startup panic).
    for _, tg in ipairs(require("build.boss_templates")) do
        local okg, tpl = pcall(game.assets.get_resource, tg, TEMPLATE_TYPE)
        if not okg then tpl = nil end
        local ok, err = true, nil
        if not tpl then missing = missing + 1 else ok, err = pcall(function()
            local d = tpl.data
            local is_boss, container = false, nil
            for _, c in ipairs(d.components) do
                local ty = tostring(c.type)
                if ty == "keen::ecs::Boss" then is_boss = true
                elseif ty == "keen::ecs::EntityTagContainer" then container = c end
            end
            if not is_boss then not_boss = not_boss + 1; return end
            if not container then no_container = no_container + 1; return end
            local v = container.value
            local list = {}
            for _, e in ipairs(v.tags) do
                if tostring(e.tag) == guid then return end   -- already tagged
                list[#list + 1] = e
            end
            list[#list + 1] = { tag = guid, time = { value = 0 }, duration = { value = 0 } }
            v.tags = list
            container.value = v
            tpl.data = d
            tagged = tagged + 1
        end) end
        if not ok then failed = failed + 1; log.err("tags: template " .. tg .. ": " .. tostring(err)) end
    end
    log.info(string.format("tags: boss tag %s on %d boss template(s); %d without a tag container; %d not found; "
        .. "%d without a Boss component; %d failed", guid, tagged, no_container, missing, not_boss, failed))
    boss_done = guid
    return guid
end

return M
