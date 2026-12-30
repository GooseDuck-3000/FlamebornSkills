-- Validate-then-apply. Each operation is isolated: a failed `expect` or error skips that
-- operation only. Order: add_node, texts, configs, cost/max_level, move, set_class, link, unlink.
-- Input: the file list from build/compile.lua ({ {name, ops}, ... }).
local log = require("lib.log")
local ids = require("lib.ids")
local tree = require("build.tree")
local text = require("build.text")
local programs = require("build.programs")
local buffs = require("build.buffs")
local tags = require("build.tags")
local impact_patch = require("build.impact_patch")
local sequences = require("build.sequences")
local templates = require("build.templates")
local arsenals = require("build.arsenals")

local M = {}
-- unlink after link: a test layout may unlink a link that a skill file's own `links` creates (link phase).
-- set_class after move: it uses the layout index (tree.index, on from the move phase).
local ORDER = { "add_node", "detach_text", "set_text", "set_config", "set_cost", "set_max_level", "vanilla_build", "move",
    "set_class", "link", "unlink" }

local function near(a, b) return math.abs((tonumber(a) or 0) - (tonumber(b) or 0)) < 0.01 end
local function bad(op, why) log.skip((op.op or "?") .. " " .. tostring(op.node or op.slug or op.a) .. ": " .. why) end

local function find_config(node, config_id)
    for _, c in ipairs(node.configValues.simple) do
        if c.value.configId.value == config_id then return c, "simple" end
    end
    for _, c in ipairs(node.configValues.scaled) do
        if c.value.configId.value == config_id then return c, "scaled" end
    end
end

function M.run(files)
    local report = { applied = 0, skipped = 0, errors = 0 }
    local ok0, err0 = pcall(function()
        local t = tree.open()
        local s = text.open()
        local ctx = { t = t, s = s, slugs = {}, reg = ids.registry() }
        -- Skill tree limits (docs/mechanics/skill-tree.md): without the Better Skills Extension the game
        -- handles at most 256 nodes (tree positions 0-255) and level slots 0-99; beyond that it writes out of
        -- bounds. With the extension (its DLL replaces the code that has these limits), nodes may go past 256, and
        -- levelled nodes past slot 98 get levelIndex 255 ("level kept by the extension"; slot 99 is its key).
        -- The extension is part of the core DLL (native/src/treeext.cpp) and always on (the shipped tree has 310
        -- nodes, so it is load bearing). If the DLL refuses the extension (game update), the log says so; the tree is built as before.
        ctx.ext = true
        log.info("tree limits: tree extension on (core DLL; no 256-node / 100-slot limit)")

        -- DEVELOPMENT (Wolf Companion emote research): the English chat message of every emote in
        -- keen::EmoteResource ba29e2d5… ({ emoteId, chatMessage id }, devscan), to name the emotes.
        if shroudforge.settings.get("load_test_ops", false) == true then
            local EMOTES = { { 1773809286, 231578948 }, { 4225489684, 439231010 }, { 1770915642, 366335265 },
                { 617285553, 1185655670 }, { 1134034531, 2769445873 }, { 1355035795, 4205984308 },
                { 8651945, 3001485696 }, { 871915254, 3563421942 }, { 3919348086, 861161044 },
                { 3591134147, 3835968616 } }
            for _, e in ipairs(EMOTES) do
                local okt, txt = pcall(text.get, s, e[2])
                log.info("devscan: emote " .. e[1] .. " chat message " .. e[2] .. " = " .. tostring(okt and txt or txt))
            end
        end

        -- Pre-claim every vanilla node id so a new slug cannot collide with it.
        -- Also find the highest levelIndex: every node with levels needs its own (see add_node).
        ctx.next_level_index = 0
        for _, n in ipairs(t.data.nodes) do
            ids.claim(ctx.reg, n.id.value, "vanilla")
            local li = tonumber(tostring(n.levelIndex)) or 0
            if li >= ctx.next_level_index then ctx.next_level_index = li + 1 end
        end

        -- Bucket operations by kind, keeping file order.
        local buckets = {}
        for _, k in ipairs(ORDER) do buckets[k] = {} end
        for _, f in ipairs(files) do
            for _, op in ipairs(f.ops) do
                if buckets[op.op] then table.insert(buckets[op.op], op)
                else log.err(f.name .. ": unknown op '" .. tostring(op.op) .. "'"); end
            end
        end

        local function ref(r) return ids.resolve(r, ctx.slugs) end
        local H = {}

        function H.add_node(op)
            if not ids.valid_slug(op.slug) then return bad(op, "invalid slug") end
            local id = ids.node(op.slug)
            local ok, prev = ids.claim(ctx.reg, id, op.slug)
            if not ok then return bad(op, "id collision with " .. tostring(prev)) end
            local src = tree.find_node(t, op.clone_of)
            if not src then return bad(op, "clone_of " .. tostring(op.clone_of) .. " not found") end
            -- Even with the extension the skill tree screen holds 1024 node widgets (the DLL grows it from
            -- 256; kScreenNodes in native/src/treeext.cpp). More would be left out of the tree view.
            if #t.data.nodes >= 1024 then
                return bad(op, "tree is full (1024 nodes: the skill tree screen cannot show more, even with the extension)")
            end
            local n = tree.append_node(t, src)
            if tree.find_node(t, op.clone_of) == nil or n.id.value ~= op.clone_of then
                -- append returns the copy; if the source disappeared the array held references.
                return log.err("add_node " .. op.slug .. ": array append is not copy-by-value; aborting this op")
            end
            n.id.value = id
            tree.clear_links(n)
            n.costs = op.cost or n.costs
            n.maxLevel = op.max_level or n.maxLevel
            -- levelIndex is the node's own level slot in the skill UI: unique for every node with levels
            -- (vanilla: 0..90 for the 91 levelled nodes), 0 for nodes without levels. A clone keeps its
            -- source's index, and clones sharing one showed the same level and could not go past 1/3
            -- (VERIFIED). Indexes follow skill load order, so add new skills at the END of
            -- skills/_list.lua. The save stores levels by node id, so a changed index loses nothing.
            if (tonumber(tostring(n.maxLevel)) or 0) > 0 then
                if ctx.ext and ctx.next_level_index > 98 then
                    n.levelIndex = 255   -- level kept by the extension (slot 99 is its record key)
                    ctx.ext_levelled = (ctx.ext_levelled or 0) + 1
                else
                    n.levelIndex = ctx.next_level_index
                    ctx.next_level_index = ctx.next_level_index + 1
                end
            else
                n.levelIndex = 0
            end
            -- type: PassiveSkill / ActiveSkill / ... (keen.SkillNodeType), applied: otherwise a clone keeps
            -- its source's type (Veil of Night as a Nemesis clone was drawn as a big ActiveSkill node). Passive nodes
            -- have no icon reference and are drawn as the normal small node. `class` is NOT applied (yet): the
            -- existing skill files say "Neutral" but were verified with their source's class.
            if op.type then
                local okt, errt = pcall(function() n.type = op.type end)
                if not okt then log.err(op.slug .. ": type not set (" .. tostring(errt) .. ")") end
            end
            -- icon = "default": clear both icon references (a clone shows its source's icon otherwise); the game
            -- then draws its default node icon, as for vanilla nodes without an icon (e.g. Silent Stride).
            if op.icon == "default" then
                local oki, erri = pcall(function()
                    local none = game.guid.NONE or "00000000-0000-0000-0000-000000000000"
                    n.iconActive.image = none
                    n.iconInactive.image = none
                end)
                if not oki then log.err(op.slug .. ": icon not cleared (" .. tostring(erri) .. "); keeps the source's") end
            end
            -- Own node icon: `icon_files = { active = { file, width, height },
            -- inactive = { file, width, height } }`, PNGs (RGBA; RGB 0 where alpha is 0) made into keen::UiTextureResource
            -- like buff icons (build/buffs.lua create_icon), with Begone!'s icon textures as the base (streaming category,
            -- bundle). Only ActiveSkill nodes draw an icon (vanilla passives have none): set `type = "ActiveSkill"`.
            if op.icon_files then
                local BASE = { active = "86bbb87c-2fcf-4c20-98da-ec37aa4e3e1a", inactive = "ebe5e97e-8045-477a-91bb-eeb5ad4b465b" }
                for _, state in ipairs({ "active", "inactive" }) do
                    local f = op.icon_files[state]
                    if f then
                        local oki, gi = pcall(buffs.create_icon, op.slug .. ":node_" .. state, f.file, f.width, f.height,
                            f.base or BASE[state])
                        if oki then
                            local oks, errs = pcall(function()
                                if state == "active" then n.iconActive.image = gi else n.iconInactive.image = gi end
                            end)
                            if oks then log.info(op.slug .. ": node icon " .. state .. " = " .. tostring(gi) .. " (" .. f.file .. ")")
                            else log.err(op.slug .. ": node icon " .. state .. " not set: " .. tostring(errs)) end
                        else
                            log.err(op.slug .. ": node icon " .. state .. " not created: " .. tostring(gi))
                        end
                    end
                end
            end
            if op.x then n.uiPosition.x = op.x end
            if op.y then n.uiPosition.y = op.y end
            ctx.slugs[op.slug] = id
            ctx.new = ctx.new or {}
            ctx.new[op.slug] = op
            ctx.src = ctx.src or {}
            ctx.src[op.slug] = op.clone_of

            -- Texts: new tags for name/description, reuse or create per-level. A node without configs (its clone source's or
            -- its own) whose text tag has no arguments shows its text unformatted: text.plain writes "%%" as "%" there.
            local has_configs = text.count(n.configs) > 0 or #(op.configs or {}) > 0
            local function tag(field, texts, existing)
                if not texts then return end
                local tid = ids.text(op.slug, field)
                if text.exists(ctx.s, tid) then return log.err(op.slug .. ": text tag collision " .. field) end
                texts = text.plain(ctx.s, texts, existing, has_configs, op.slug .. " " .. field)
                text.add(ctx.s, tid, texts, existing)
                return tid
            end
            local nm = tag("name", op.name, src.name.value)
            if nm then n.name.value = nm end
            -- The texts take their values (%k) from the clone source's text tags; `args_from = <vanilla node id>` takes them from another
            -- node's instead, when ours shows other configs than its source does (Veil of Night).
            local args = op.args_from and tree.find_node(t, op.args_from) or src
            if op.args_from and args == src then log.err(op.slug .. ": args_from node not found; %k may show the wrong value") end
            local ds = tag("description", op.description, args.description.value)
            if ds then n.description.value = ds end
            if op.per_level then
                if op.per_level.tag then n.perLevelEffectDescription.value = op.per_level.tag
                else
                    local pl = tag("per_level", op.per_level, args.perLevelEffectDescription.value)
                    if pl then n.perLevelEffectDescription.value = pl end
                end
            end
            for _, c in ipairs(op.configs or {}) do
                H.set_config({ op = "set_config", node = id, config_id = c.config_id, value = c.value,
                    scale_factor = c.scale_factor, attribute = c.attribute, format = c.format })
            end
            -- Own buff (route A): `buff = { base_id, name, description, impact, lifetime_ns, configs }` adds a buff
            -- record at commit (build/buffs.lua). Its GUID is known now, for the program below.
            local buff_guid
            if op.buff then buff_guid = buffs.add(op.slug, op.buff) end
            -- Own Impact program (route A): `program = { clone_of = "<guid>", expect_id = <id> }` copies a vanilla
            -- program; `program = { source = {...}, template = "<guid>" }` assembles our own (build/impact_asm.lua).
            -- A source variable with guid = "buff" gets this skill's buff GUID. The node then runs that program.
            if op.program then
                local guid, why
                if op.program.source then
                    for _, v in ipairs(op.program.source.vars) do
                        if v.guid == "buff" then
                            if not buff_guid then error(op.slug .. ": program uses the buff, but the skill has none") end
                            v.guid = buff_guid
                        elseif v.guid == "boss_tag" then   -- our boss entity tag (build/tags.lua)
                            local g, why_tag = tags.ensure_boss_tag()
                            if not g then error(op.slug .. ": boss tag: " .. tostring(why_tag)) end
                            v.guid = g
                        elseif type(v.guid) == "string" and v.guid:match("^buff:") then
                            -- "buff:<name>" = one of this skill's `extra_buffs` (created below, the
                            -- GUID is fixed: buffs.guid_for("<slug>:<name>"))
                            v.guid = buffs.guid_for(op.slug .. ":" .. v.guid:match("^buff:(.+)$"))
                        elseif type(v.guid) == "string" and v.guid:match("^template:") then
                            -- "template:<name>" = this skill's template copy (`templates`, created below)
                            v.guid = templates.guid_for(op.slug .. ":" .. v.guid:match("^template:(.+)$"))
                        end
                    end
                    guid, why = programs.create(op.slug .. ":program", op.program.source, op.program.template)
                elseif op.program.patch then
                    -- `program = { patch = "<name>" }`: the node runs one of this skill's patched programs (created
                    -- below under ids.guid_for("<slug>:<name>"); the GUID is fixed, so it can be set first).
                    guid = ids.guid_for(op.slug .. ":" .. op.program.patch)
                else
                    guid, why = programs.clone(op.slug, op.program.clone_of, op.program.expect_id)
                end
                if not guid then
                    log.err(op.slug .. ": program not created (" .. tostring(why) .. "); node keeps " .. tostring(n.impactReference))
                else
                    local before = tostring(n.impactReference)
                    n.impactReference = guid
                    log.info(op.slug .. ": impactReference " .. before .. " -> " .. tostring(n.impactReference))
                end
            end
            -- `flag = true`: the node only marks that it is owned (Lua, the DLL or another program does the work). It must not keep its
            -- clone source's program: a Rebound clone would add Stamina Regeneration. No program = the zero GUID, as vanilla's own flags.
            if op.flag then
                n.impactReference = "00000000-0000-0000-0000-000000000000"
            elseif not op.program and not op.configs and not tostring(n.impactReference):match("^0+%-") then
                log.err(op.slug .. ": no program, so it runs its clone source's " .. tostring(n.impactReference) .. "; set flag = true or a program")
            end
            -- Patched copies of vanilla programs (build/impact_patch.lua). Variable guid placeholders:
            -- "boss_tag" = our boss entity tag (build/tags.lua), "node" = this node's GUID (node.id_guid),
            -- "buff" = this skill's own buff.
            for _, pt in ipairs(op.patches or {}) do
                local okp, errp = pcall(function()
                    for _, v in ipairs(pt.vars or {}) do
                        if v.guid == "boss_tag" then
                            local g, why = tags.ensure_boss_tag(); if not g then error("boss tag: " .. tostring(why)) end
                            v.guid = g
                        elseif v.guid == "node" then v.guid = ids.node_guid(op.slug)
                        elseif v.guid == "buff" then
                            if not buff_guid then error("patch uses the buff, but the skill has none") end
                            v.guid = buff_guid
                        elseif type(v.guid) == "string" and v.guid:match("^template:") then
                            v.guid = templates.guid_for(op.slug .. ":" .. v.guid:match("^template:(.+)$"))
                        end
                    end
                    local g, why = impact_patch.apply(op.slug .. ":" .. pt.name, pt)
                    if not g then error(why) end
                    for _, b in ipairs(pt.retarget_buffs or {}) do buffs.retarget(op.slug .. ":" .. pt.name, b, g) end
                    -- Perks are single resources: switched right away. Every perk must still use the source program.
                    local moved = 0
                    for _, pg in ipairs(pt.retarget_perks or {}) do
                        local okr, why2 = pcall(function()
                            local res = game.assets.get_resource(pg, "keen::Perk")
                            if not res then error("not found") end
                            local d = res.data
                            if tostring(d.impact) ~= pt.source then error("impact is " .. tostring(d.impact)) end
                            d.impact = g
                            res.data = d
                        end)
                        if okr then moved = moved + 1
                        else log.err(op.slug .. ": perk " .. pg .. " not retargeted: " .. tostring(why2)) end
                    end
                    if pt.retarget_perks then
                        log.info(string.format("perks: %s:%s: %d of %d perk(s) -> %s", op.slug, pt.name, moved,
                            #pt.retarget_perks, g))
                    end
                    -- Templates: { guid = .., name = .. } each; every one must still run the source
                    -- (or `expect_program`: a test copy taking over templates another skill retargeted).
                    local tmoved = 0
                    for _, rt in ipairs(pt.retarget_templates or {}) do
                        local okt, why3 = pcall(templates.retarget, op.slug .. ":" .. pt.name, rt.guid, rt.name,
                            rt.expect_program or pt.source, g)
                        if okt then tmoved = tmoved + 1
                        else log.err(op.slug .. ": template " .. tostring(rt.name) .. " not retargeted: " .. tostring(why3)) end
                    end
                    if pt.retarget_templates then
                        log.info(string.format("templates: %s:%s: %d of %d template(s) -> %s", op.slug, pt.name,
                            tmoved, #pt.retarget_templates, g))
                    end
                end)
                if not okp then log.err(op.slug .. ": patch " .. tostring(pt.name) .. " not applied: " .. tostring(errp)) end
            end
            -- Action opportunities added to vanilla sequences (build/sequences.lua): `opportunities = { { name,
            -- sequence, expect_name, trigger, follow_up = guid | copy = { source, expect_name, drop } ... } }`.
            -- Gated by this node (requiredSkill = its GUID, so the node needs id_guid).
            -- Extra assembled programs (e.g. for a spawned entity): `programs = { { name, template, source } }`,
            -- GUID = guid_for("<slug>:<name>") (build/programs.lua).
            for _, pr in ipairs(op.programs or {}) do
                local g, why = programs.create(op.slug .. ":" .. pr.name, pr.source, pr.template)
                if not g then log.err(op.slug .. ": program " .. tostring(pr.name) .. " not created: " .. tostring(why)) end
            end
            -- More buffs of this skill (e.g. a debuff Lua puts on enemies): `extra_buffs = { { name, program_own =
            -- "<one of this skill's programs>" | impact = guid, ...buff spec as `buff` } }`, GUID =
            -- buffs.guid_for("<slug>:<name>").
            for _, eb in ipairs(op.extra_buffs or {}) do
                local spec = {}
                for k, v in pairs(eb) do spec[k] = v end
                spec.name = eb.name_text or eb.name   -- `name` is the key here; `name_text` the shown name
                if eb.program_own then spec.impact = programs.guid_for(op.slug .. ":" .. eb.program_own) end
                local g = buffs.add(op.slug .. ":" .. eb.name, spec)
                log.info(op.slug .. ": extra buff " .. eb.name .. " = " .. g .. " (program " .. tostring(spec.impact) .. ")")
            end
            -- Plain sequence copies (Boar Companion's lunge): `sequence_copies = { { name, <sequences.copy spec:
            -- source, expect_name, add_events, set_events, drop> } }`, GUID = guid_for("<slug>:<name>:sequence"), registered;
            -- no item entry, no window (an arsenal attack points at it: `description.actionSequence`). Before the arsenals.
            for _, sc in ipairs(op.sequence_copies or {}) do
                local okc, errc = pcall(sequences.copy, op.slug .. ":" .. sc.name, sc)
                if not okc then log.err(op.slug .. ": sequence copy " .. tostring(sc.name) .. " not created: " .. tostring(errc)) end
            end
            -- Arsenal copies (build/arsenals.lua): `arsenals = { { name, source, keep, set } }`, GUID =
            -- arsenals.guid_for("<slug>:<name>"); a template copy points at it via EnemyArsenalReference.arsenal.
            for _, ar in ipairs(op.arsenals or {}) do
                local oka, erra = pcall(arsenals.copy, op.slug .. ":" .. ar.name, ar)
                if not oka then log.err(op.slug .. ": arsenal " .. tostring(ar.name) .. " not created: " .. tostring(erra)) end
            end
            -- Own sounds (build/sounds.lua): `sounds = { { name, file, base_sound, base_container, volume } }`,
            -- container GUID = sounds.guid_for("<slug>:<name>"); before the templates that play them.
            for _, sd in ipairs(op.sounds or {}) do
                local oks, errs = pcall(require("build.sounds").make, op.slug .. ":" .. sd.name, sd)
                if not oks then log.err(op.slug .. ": sound " .. tostring(sd.name) .. " not created: " .. tostring(errs)) end
            end
            -- Template copies (build/templates.lua): `templates = { { name, source, expect_name, program = guid |
            -- program_patch = "<one of this skill's patches>" | program_own = "<one of this skill's programs>" } }`.
            for _, tp in ipairs(op.templates or {}) do
                local okt, errt = pcall(function()
                    local prog = tp.program
                    if not prog and (tp.program_own or tp.program_patch) then
                        prog = ids.guid_for(op.slug .. ":" .. (tp.program_own or tp.program_patch))
                    end
                    templates.copy(op.slug .. ":" .. tp.name, { source = tp.source, expect_name = tp.expect_name,
                        program = prog, set = tp.set, add = tp.add })
                end)
                if not okt then log.err(op.slug .. ": template " .. tostring(tp.name) .. " not created: " .. tostring(errt)) end
            end
            -- Single events copied into vanilla sequences: `sequence_events = { { name, sequence, expect_name, from,
            -- event_type, time_ns } }` (build/sequences.lua add_event).
            for _, se in ipairs(op.sequence_events or {}) do
                local fn = se.field and sequences.set_event_field or sequences.add_event   -- field = in-place edit
                local oke, erre = pcall(fn, op.slug .. ":" .. se.name, se)
                if not oke then log.err(op.slug .. ": event " .. tostring(se.name) .. " not added: " .. tostring(erre)) end
            end
            -- Skill-gated variant of a vanilla attack (build/sequences.lua gated_variant): `gated_sequence =
            -- { name, source, expect_name, add_events, self_trigger, windows, items = list | "module.name" }`. Gated by
            -- this node's GUID, so the node needs id_guid.
            -- Several per node: `gated_sequences = { <the same>, ... }`, each with its own `name`; one failing does not stop the others.
            local gated = {}
            if op.gated_sequence then gated[1] = op.gated_sequence end
            for _, gs in ipairs(op.gated_sequences or {}) do gated[#gated + 1] = gs end
            for _, gs in ipairs(gated) do
                local okg, errg = pcall(function()
                    local spec = {}
                    for k, v in pairs(gs) do spec[k] = v end
                    if type(spec.items) == "string" then spec.items = require(spec.items) end
                    spec.required_skill = ids.node_guid(op.slug)
                    sequences.gated_variant(op.slug .. ":" .. (gs.name or "variant"), spec)
                end)
                if not okg then log.err(op.slug .. ": gated sequence " .. tostring(gs.name) .. " not built: " .. tostring(errg)) end
            end
            for _, sq in ipairs(op.opportunities or {}) do
                local oks, errs = pcall(function()
                    local key = op.slug .. ":" .. sq.name
                    local follow = sq.follow_up
                    if sq.copy then follow = sequences.copy(key, sq.copy) end
                    -- follow_up_of = "<name>": the sequence copied by an earlier entry of this node
                    if sq.follow_up_of then follow = programs.guid_for(op.slug .. ":" .. sq.follow_up_of .. ":sequence") end
                    sequences.add_opportunity(key, { sequence = sq.sequence, expect_name = sq.expect_name,
                        trigger = sq.trigger, follow_up = follow, follow_up_time_ns = sq.follow_up_time_ns,
                        -- required_skill = "none": no skill gate (diagnostics only)
                        required_skill = sq.required_skill == "none" and "00000000-0000-0000-0000-000000000000"
                            or ids.node_guid(op.slug) })
                end)
                if not oks then log.err(op.slug .. ": opportunity " .. tostring(sq.name) .. " not added: " .. tostring(errs)) end
            end
            for _, other in ipairs(op.links or {}) do
                buckets.link[#buckets.link + 1] = { op = "link", a = op.slug, b = other }
            end
            report.applied = report.applied + 1
        end

        function H.set_text(op)
            local n = tree.find_node(t, ref(op.node))
            if not n then return bad(op, "node not found") end
            local field = ({ name = "name", description = "description", per_level = "perLevelEffectDescription" })[op.field]
            if not field then return bad(op, "bad field") end
            local texts = text.plain(ctx.s, op.texts, n[field].value, text.count(n.configs) > 0,
                tostring(op.node) .. " " .. op.field)
            if not text.set(ctx.s, n[field].value, texts) then return bad(op, "text tag missing") end
            report.applied = report.applied + 1
        end

        function H.detach_text(op)
            local n = tree.find_node(t, ref(op.node))
            if not n then return bad(op, "node not found") end
            local field = ({ name = "name", description = "description", per_level = "perLevelEffectDescription" })[op.field]
            if not field then return bad(op, "bad field") end
            local key = type(op.node) == "string" and op.node or ("n" .. tostring(op.node))
            local tid = ids.text(key, op.field)
            local ok, prev = ids.claim(ctx.reg, tid, key .. ":" .. op.field)
            if not ok or text.exists(ctx.s, tid) then return bad(op, "text id collision") end
            local texts = text.plain(ctx.s, op.texts, n[field].value, text.count(n.configs) > 0, key .. " " .. op.field)
            text.add(ctx.s, tid, texts, n[field].value)
            n[field].value = tid
            report.applied = report.applied + 1
        end

        function H.set_config(op)
            local n = tree.find_node(t, ref(op.node))
            if not n then return bad(op, "node not found") end
            local c, kind = find_config(n, op.config_id)
            if not c then return bad(op, "config " .. tostring(op.config_id) .. " not found") end
            -- `format`: how a %k shows the value (keen valueFormat: "Percentage" 0.15 -> 15%, "Normal" -0.1 -> -0.1, "Duration";
            -- OBSERVED in the vanilla configs, dumper 0.35.3). With or without a value change.
            if op.format then
                local okf, errf = pcall(function() c.value.valueFormat = op.format end)
                if not okf or tostring(c.value.valueFormat) ~= op.format then
                    return bad(op, "format " .. op.format .. " not set (" .. tostring(errf or c.value.valueFormat) .. ")")
                end
                if op.attribute == nil and op.scale_factor == nil and op.value == nil then
                    report.applied = report.applied + 1
                    return
                end
            end
            if op.attribute then
                if tostring(c.type) ~= "keen::impact::AttributeReferenceConfig" then return bad(op, "config is not an attribute reference") end
                if op.expect and tostring(c.value.value) ~= op.expect then return bad(op, "expect mismatch: " .. tostring(c.value.value)) end
                c.value.value = op.attribute
            elseif op.scale_factor ~= nil then
                if kind ~= "scaled" then return bad(op, "config is not scaled") end
                if op.expect ~= nil and not near(c.value.scaleFactor, op.expect) then return bad(op, "expect mismatch: " .. tostring(c.value.scaleFactor)) end
                c.value.scaleFactor = op.scale_factor
            elseif op.value ~= nil then
                if kind ~= "simple" then return bad(op, "config is not simple") end
                if op.expect ~= nil and not near(c.value.value, op.expect) then return bad(op, "expect mismatch: " .. tostring(c.value.value)) end
                c.value.value = op.value
            else return bad(op, "no value given") end
            report.applied = report.applied + 1
        end

        local function simple(field, expect_ok)
            return function(op)
                local n = tree.find_node(t, ref(op.node))
                if not n then return bad(op, "node not found") end
                if op.expect ~= nil and n[field] ~= op.expect then return bad(op, "expect mismatch: " .. tostring(n[field])) end
                n[field] = op.value
                report.applied = report.applied + 1
            end
        end
        H.set_cost = simple("costs")
        H.set_max_level = simple("maxLevel")

        -- Node colour (docs/flameborn-skills/editor.md "Tree edits"): the editor's Class, written into the
        -- layout files (our skills, per view) and tuning/vanilla.lua (vanilla nodes, with `expect` = the dump's class).
        -- { op = "set_class", node = <id or slug>, value = "Warrior" | "Ranger" | "Mage" | "Neutral", expect = ... }.
        -- Sets classAlignment by name (as add_node sets `type`). VERIFIED: the game colours the node by it
        -- (39 of our skills recoloured in the shipped tree; the dumper's `class` is this field). A skill file's own `class` is documentation only (never applied).
        local CLASSES = { Warrior = true, Ranger = true, Mage = true, Neutral = true }
        function H.set_class(op)
            if not CLASSES[op.value] then return bad(op, "unknown class " .. tostring(op.value)) end
            local n = tree.find_node(t, ref(op.node))
            if not n then return bad(op, "node not found") end
            local cur = tostring(n.classAlignment)
            if op.expect ~= nil and cur ~= op.expect then return bad(op, "expect mismatch: " .. cur) end
            if cur == op.value then return end
            n.classAlignment = op.value
            local now = tostring(n.classAlignment)
            if now ~= op.value then return bad(op, "read back " .. now) end
            report.applied = report.applied + 1
        end

        function H.move(op)
            local n = tree.find_node(t, ref(op.node))
            if not n then return bad(op, "node not found") end
            local e = op.expect
            if e and not (near(n.uiPosition.x, e.x) and near(n.uiPosition.y, e.y)) then
                return bad(op, string.format("expect mismatch: (%s,%s)", tostring(n.uiPosition.x), tostring(n.uiPosition.y)))
            end
            n.uiPosition.x = op.x
            n.uiPosition.y = op.y
            report.applied = report.applied + 1
        end

        function H.link(op)
            local a, b = ref(op.a), ref(op.b)
            if not (a and b and tree.find_node(t, a) and tree.find_node(t, b)) then return bad(op, "endpoint missing") end
            local lid = ids.link(a, b)
            local ok, prev = ids.claim(ctx.reg, lid, "link:" .. a .. ":" .. b)
            local r, why = tree.link(t, a, b, lid)
            if not r then
                if why == "already linked" then return end
                return bad(op, why)
            end
            report.applied = report.applied + 1
        end

        function H.unlink(op)
            local a, b = ref(op.a), ref(op.b)
            if not (a and b) then return bad(op, "endpoint missing") end
            local r, why = tree.unlink(t, a, b)
            if not r then return bad(op, why) end
            report.applied = report.applied + 1
        end

        -- Changes to a VANILLA skill that need game data of their own (Begone rework; skills/v_*.lua,
        -- docs/mechanics/skill-tree.md#change-a-vanilla-skill): `{ op = "vanilla_build", slug, node = <vanilla id>,
        -- node_guid = <its NodeReference GUID>, patches = { <impact_patch specs with `name`> },
        -- sequences = { { name, <sequences.copy spec>, windows = { { sequence, expect_name, trigger, gate } } } } }`.
        -- A `set_events` value "patch:<name>" is that patch's program GUID. The node itself is not changed here
        -- (texts, configs: the other ops), except by `program` (below). A patch or sequence failing stops this op (logged).
        -- `node_guid` is needed only for `sequences` (the gate of twin windows); when given, it is checked.
        function H.vanilla_build(op)
            local n = tree.find_node(t, op.node)
            if not n then return bad(op, "node not found") end
            if op.node_guid or (op.sequences and #op.sequences > 0) then
                if not op.node_guid or tonumber(tostring(game.guid.hash(op.node_guid))) ~= op.node then
                    return bad(op, "node_guid " .. tostring(op.node_guid) .. " does not hash to the node id")
                end
            end
            local made = {}
            for _, pt in ipairs(op.patches or {}) do
                -- a patch variable with guid = "buff:<name>" gets one of this op's `extra_buffs` (GUID fixed:
                -- buffs.guid_for("<slug>:<name>"), so it is known before the buff is created below)
                for _, v in ipairs(pt.vars or {}) do
                    if type(v.guid) == "string" and v.guid:match("^buff:") then
                        v.guid = buffs.guid_for(op.slug .. ":" .. v.guid:match("^buff:(.+)$"))
                    elseif type(v.guid) == "string" and v.guid:match("^template:") then
                        -- (Begone echo) "template:<name>" = one of this op's `templates` (GUID fixed in advance)
                        v.guid = templates.guid_for(op.slug .. ":" .. v.guid:match("^template:(.+)$"))
                    end
                end
                -- (Kick's smaller Force burst) the same "template:<name>" in `set_data` guids
                for _, sd in ipairs(pt.set_data or {}) do
                    if type(sd.guid) == "string" and sd.guid:match("^template:") then
                        sd.guid = templates.guid_for(op.slug .. ":" .. sd.guid:match("^template:(.+)$"))
                    end
                end
                local g, why = impact_patch.apply(op.slug .. ":" .. pt.name, pt)
                if not g then error("patch " .. tostring(pt.name) .. ": " .. tostring(why)) end
                made[pt.name] = g
            end
            -- (Begone! 50 Mana) `node_program_patch = "<one of the patches above>"`: the vanilla node runs that
            -- patched copy of its own program. Guarded: the patch's source must be the program the node runs now.
            if op.node_program_patch then
                local pt
                for _, p in ipairs(op.patches or {}) do if p.name == op.node_program_patch then pt = p end end
                if not pt or not made[pt.name] then error("node_program_patch: no patch '" .. tostring(op.node_program_patch) .. "'") end
                local cur = tostring(n.impactReference or "")
                if (cur:gsub("[{}]", "")):lower() ~= pt.source:lower() then
                    error("node_program_patch: the node runs " .. cur .. ", not " .. pt.source .. " (game update?)")
                end
                n.impactReference = made[pt.name]
                log.info(op.slug .. ": impactReference " .. cur .. " -> " .. tostring(n.impactReference))
            end
            -- (Begone echo) `templates = { { name, source, expect_name, program_patch = "<one of the patches
            -- above>" | program = guid, set, add } }`, copies as for our skills (build/templates.lua). Errors stop the op.
            for _, tp in ipairs(op.templates or {}) do
                local prog = tp.program
                if tp.program_patch then
                    prog = made[tp.program_patch] or error("template " .. tp.name .. ": no patch '" .. tp.program_patch .. "'")
                end
                templates.copy(op.slug .. ":" .. tp.name, { source = tp.source, expect_name = tp.expect_name,
                    program = prog, set = tp.set, add = tp.add })
            end
            -- (Shockwave) `programs = { { name, template, source } }`: own assembled programs, for an `extra_buffs` entry with
            -- `program_own = "<name>"`. As the skills' `programs`, but a failure stops the op.
            for _, pr in ipairs(op.programs or {}) do
                local g, why = programs.create(op.slug .. ":" .. pr.name, pr.source, pr.template)
                if not g then error("program " .. tostring(pr.name) .. ": " .. tostring(why)) end
                made[pr.name] = g
            end
            -- (Begone push buff) `extra_buffs = { { name, program_patch = "<one of the patches above>" |
            -- impact = guid, ...buff spec as for skills } }`, as the skills' extra_buffs.
            for _, eb in ipairs(op.extra_buffs or {}) do
                local spec = {}
                for k, v in pairs(eb) do spec[k] = v end
                spec.name = eb.name_text or eb.name
                if eb.program_patch then
                    spec.impact = made[eb.program_patch] or error("extra buff " .. eb.name .. ": no patch '" .. eb.program_patch .. "'")
                elseif eb.program_own then
                    spec.impact = made[eb.program_own] or error("extra buff " .. eb.name .. ": no program '" .. eb.program_own .. "'")
                end
                local g = buffs.add(op.slug .. ":" .. eb.name, spec)
                log.info(op.slug .. ": extra buff " .. eb.name .. " = " .. g .. " (program " .. tostring(spec.impact) .. ")")
            end
            -- (Sneak Attack) `program = { source = {...}, template = "<guid>" }` gives a vanilla node that has
            -- NO program one of our own, assembled as for our nodes (build/impact_asm.lua); a variable with guid "buff:<name>"
            -- gets one of this op's `extra_buffs`. Refused when the node already runs a program (patch that one instead).
            if op.program then
                local cur = tostring(n.impactReference or "")
                if cur:gsub("[0%-{}]", "") ~= "" and cur ~= "nil" then
                    error("program: the node already runs " .. cur)
                end
                for _, v in ipairs(op.program.source.vars) do
                    if type(v.guid) == "string" and v.guid:match("^buff:") then
                        v.guid = buffs.guid_for(op.slug .. ":" .. v.guid:match("^buff:(.+)$"))
                    end
                end
                local g, why = programs.create(op.slug .. ":program", op.program.source, op.program.template)
                if not g then error("program: " .. tostring(why)) end
                n.impactReference = g
                log.info(op.slug .. ": impactReference " .. cur .. " -> " .. tostring(n.impactReference))
            end
            for _, sq in ipairs(op.sequences or {}) do
                local spec = {}
                for k, v in pairs(sq) do spec[k] = v end
                spec.set_events = {}
                for i, se in ipairs(sq.set_events or {}) do
                    local set = {}
                    for k, v in pairs(se.set or {}) do
                        if type(v) == "string" and v:match("^patch:") then
                            v = made[v:sub(7)] or error("set_events: no patch '" .. v:sub(7) .. "'")
                        end
                        set[k] = v
                    end
                    spec.set_events[i] = { event_type = se.event_type, match = se.match, set = set, impact_values = se.impact_values }
                end
                -- (Kick's Begone effects) "patch:<name>" in an added event's `set` is one of the patches above
                if sq.add_events then
                    spec.add_events = {}
                    for i, ae in ipairs(sq.add_events) do
                        local c = {}
                        for k, v in pairs(ae) do c[k] = v end
                        c.set = {}
                        for k, v in pairs(ae.set or {}) do
                            if type(v) == "string" and v:match("^patch:") then
                                v = made[v:sub(7)] or error("add_events: no patch '" .. v:sub(7) .. "'")
                            end
                            c.set[k] = v
                        end
                        spec.add_events[i] = c
                    end
                end
                local key = op.slug .. ":" .. sq.name
                local copy = sequences.copy(key, spec)
                for _, w in ipairs(sq.windows or {}) do sequences.twin_gated_window(key, w, copy, op.node_guid) end
            end
            -- (Shockwave) `retarget_templates = { { guid, name, expect_program, program_patch = "<one of the patches above>" } }`:
            -- a vanilla template runs that patch. Refused unless it still runs `expect_program`. Last, so a failure above leaves it vanilla.
            for _, rt in ipairs(op.retarget_templates or {}) do
                local g = made[rt.program_patch] or error("retarget " .. rt.name .. ": no patch '" .. tostring(rt.program_patch) .. "'")
                templates.retarget(op.slug .. ":" .. rt.program_patch, rt.guid, rt.name, rt.expect_program, g)
            end
            report.applied = report.applied + 1
        end

        for _, kind in ipairs(ORDER) do
            -- from the move phase on no node is added or renamed; index the tree once as plain numbers
            -- so move / link / unlink do not scan the native arrays per op (tree.lua M.index: the reference pool)
            if kind == "move" then tree.index(t) end
            -- Index loop: add_node appends to the link bucket while running.
            local list = buckets[kind]
            local i = 1
            while i <= #list do
                local op = list[i]
                local ok, err = pcall(H[kind], op)
                if not ok then log.err(kind .. " " .. tostring(op.node or op.slug or op.a) .. ": " .. tostring(err)) end
                i = i + 1
            end
        end
        local okf, added, dropped = pcall(tree.flush_links, t)
        if okf then
            log.info(string.format("links: %d added, %d removed (written once)", added, dropped))
        else
            log.err("links: write failed: " .. tostring(added))
        end

        local nodes = #t.data.nodes
        -- Isolated: a registry failure must not cost the whole tree.
        local okp, errp = pcall(programs.commit)
        if not okp then log.err("programs: registry update failed: " .. tostring(errp)) end
        local okb, errb = pcall(buffs.commit, s)   -- before text.flush: buff texts are tags too
        if not okb then log.err("buffs: not added: " .. tostring(errb)) end
        if shroudforge.settings.get("load_test_ops", false) == true then
            local okj, errj = pcall(require("build.journal").run, s)
            if not okj then log.err("journal: " .. tostring(errj)) end
        end
        tree.commit(t)
        local langs = text.flush(s)
        log.info(string.format("tree now has %d nodes, %d links, level indexes up to %d; %d language(s) rewritten",
            nodes, #t.data.links, ctx.next_level_index - 1, langs))
        if nodes > 256 or (ctx.ext_levelled or 0) > 0 then
            log.info(string.format("tree limits: %d node(s) beyond position 256 and %d levelled node(s) beyond slot " ..
                "98 rely on the tree extension (core DLL); check the 'Tree extension ready' and 'tree check' lines in game",
                math.max(nodes - 256, 0), ctx.ext_levelled or 0))
        end
        -- The skill tree screen keeps at most 8 neighbours per node (sub_140D54840: `if count != 8`) and drops the rest
        -- silently; its refund check floods from the roots through those lists, so anything reached only through a
        -- dropped link cannot be refunded (Fortified chain on the Finished Skills root). Vanilla max is 7.
        for _, n in ipairs(t.data.nodes) do
            local links = 0
            pcall(function()   -- a check only: never let it cost the tree
                for _ in ipairs(n.incomingLinks) do links = links + 1 end
                for _ in ipairs(n.outgoingLinks) do links = links + 1 end
            end)
            if links > 8 then
                log.err(string.format("node %s has %d links; the skill tree screen keeps 8 per node (the rest are not " ..
                    "drawn and block refunds). Split it, e.g. a second root. See docs/mechanics/skill-tree.md.",
                    tostring(n.id.value), links))
            end
        end
        -- The skill tree screen draws at most 512 links (not raised by the DLL); past it links silently go missing.
        if #t.data.links > 480 then
            log.err(string.format("tree has %d links; the skill tree screen draws at most 512 (links past that are " ..
                "not shown). See docs/data/dll-addresses.md, 'Skill tree screen'.", #t.data.links))
        end
    end)
    if not ok0 then log.err("aborted: " .. tostring(err0)) end
    report.skipped = log.skipped
    report.errors = log.errors
    return report
end
return M
