-- Arrow Burst (Ranger node; 1 level, 1 point, cost: balancing pass): a skill shot (a hit on a weak spot) or a backstab
-- (the shooter behind the enemy) with an ELEMENTAL or POISON arrow bursts at the point of impact: every enemy within 4 m,
-- the target included, takes half of the hit's damage with its weak-spot or backstab multiplier (the burst grid,
-- lib/arrow_burst_code.lua). Bought behind Splinter Shot (skills/arrow_burst_simple.lua), which does the same for the
-- simple arrows and owns the shared burst templates.
-- Docs: docs/flameborn-skills/skills/arrow-burst.md
-- Built as data, no scan, no Lua, no DLL; nothing runs until an arrow lands:
--   * node: a clone of Echoing Explosives (530860338), a flag; id_guid so the patched programs can check it.
--   * patch "shot": a copy of the regular arrow program c0a8231a. After a landed hit (word 187, where `brt -> @187`
--     lands) and not blocked: SkillShot susceptibility of the struck part >= 1.25 (weak spots have 1.5 to 3, bodies 1)
--     -> IsSkillUnlocked(this node, root) -> spawnEntity(burst at the collision position, hierarchy kept: it inherits the
--     arrow's damage, as the echo does). On the eternal Ice, Fire and Lightning arrow projectiles.
--   * patch "poison": the poison arrow program d8f3b9a5 (236 words; every poison arrow, Bronze Poison included,
--     whatever its tag: docs/data/vanilla-bugs.md V4). Inserted where `brt -> @195` lands (the hit landed), before its
--     debuff: weak spot -> IsSkillUnlocked(node, own getRoot: the program's GetParent is not known to be the player)
--     -> spawnEntity(burst at $#13).
-- Elemental school: an element's arrows (lib/elemental_effects.lua) run their own copy
-- "shot_<element>": on the landed, unblocked hit the element's debuff (its node owned, an enemy), then the burst of that
-- element's grid row, which carries the debuff to every enemy it hits. The rest stay on "shot" (row plain).
-- The burst code (node owned -> weak spot or backstab -> burst) is shared with Splinter Shot:
-- lib/arrow_burst_code.lua. The backstab is measured from applyDamage's attacker: GetRoot ($#32) in c0a8231a, GetParent ($#36)
-- in d8f3b9a5.
-- There is no eternal poison arrow (ammo export: eternal = Ice, Fire, Lightning, Bone Eternal; Bone Eternal fires the plain
-- bone projectile, so it bursts through Splinter Shot).
-- `ForEach::otherEntity` is the struck part (not the whole enemy), and fetchAttribute reads its
-- DamageSusceptibility_SkillShot: VERIFIED for c0a8231a, ASSUMED for d8f3b9a5.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local ids = require("lib.ids")
local burst = require("lib.arrow_burst_code")

local elemental = require("lib.elemental_effects")

local ECHOING_EXPLOSIVES = 530860338
-- Splinter Shot's burst grid (build/templates.lua guid_for("<slug>:<name>:template")); created there, only referenced here.
-- Row "plain", and one row per element of the elemental school (lib/elemental_effects.lua), whose burst
-- carries the element's debuff.
local function row_of(name)
    return function(tier) return ids.guid_for("arrow_burst_simple:" .. burst.cell(name, tier) .. ":template") end
end
local plain = row_of("plain")
-- Splinter Shot's primary-target marker buff
local MARK = burst.MARK_GUID

-- The arrows of c0a8231a this skill covers. An element's arrows (elemental.LIST `arrows`) leave the "shot" patch
-- for a copy of their own ("shot_<element>"): one template runs one program, and the program decides the burst row.
local SHOT_ARROWS = {
    { guid = "68c8c747-8cd0-4571-90c6-2654b53ca41a", name = "Projectile_Player_T2_Arrow_Magic_Ice_Eternal" },
    { guid = "fc43aba9-95e9-4d68-95fd-c245ef91fad0", name = "Projectile_Player_T5_Arrow_Magic_Ice_Eternal" },
    { guid = "c29c9063-a06d-442b-9978-74293dbb1f54", name = "Projectile_Player_T7_Arrow_Magic_Ice_Eternal" },
    { guid = "f1174ce0-7b9f-40c8-a208-2018a58e532c", name = "Projectile_Player_T3_Arrow_Magic_Fire_Eternal" },
    { guid = "12056e78-fbb4-4929-9765-be94c69b91b9", name = "Projectile_Player_T5_Arrow_Magic_Fire_Eternal" },
    { guid = "d6dca074-b8df-454b-a973-608740cf86c4", name = "Projectile_Player_T7_Arrow_Magic_Fire_Eternal" },
    { guid = "9e8b9693-f81f-4dbd-82a2-f9a638d7fe6f", name = "Projectile_Player_T4_Arrow_Magic_Lightning_Eternal" },
    { guid = "805d84da-8e66-4757-abee-03271ada0155", name = "Projectile_Player_T6_Arrow_Magic_Lightning_Eternal" },
    { guid = "ee33f908-7e96-449c-b1fe-8596a1e7fe28", name = "Projectile_Player_T7_Arrow_Magic_Lightning_Eternal" },
}

-- A copy of c0a8231a for `arrows`, bursting in grid row `row`; `element` (or nil): its debuff on the arrow's own landed hit
-- (lib/elemental_effects.lua M.code: node owned, an enemy), before the burst code.
local function shot_patch(name, row, arrows, element)
    local code = { { "gload", "$#5" }, { "brt", "skip" } }   -- c0a8231a: not blocked ($#5 ApplyDamage::wasBlocked)
    if element then
        -- the arrow's damage setup ($#6 Damage, config 1921402148) for the buffs that take one (Static Poison's
        -- ticks when a Voltaic Arrow makes the mix); ice and fire apply none
        local ec = elemental.code(element, { target = "$oroot", root = "$#32", damage = "$#6", done = "el_done" })
        for _, c in ipairs(ec) do code[#code + 1] = c end
    end
    for _, c in ipairs(burst.code("$#4", "$oroot", "$#27", "$#32", "$#32")) do code[#code + 1] = c end
    local extra = { { "oroot", "ecs.EntityId" } }
    if element then for _, v in ipairs(elemental.vars(element)) do extra[#extra + 1] = v end end
    local templates = {}
    for _, a in ipairs(arrows) do templates[#templates + 1] = { guid = a.guid, name = a.name } end
    return {
        name = name,
        source = "c0a8231a-f87f-467c-ad9d-6d4fe93ecda7", expect_id = 102728174, expect_words = 223,
        checks = {
            { word = 180, value = 19 },            -- ecall
            { word = 182, value = 2957839994 },    -- applyDamage
            { word = 183, value = 9 },             -- brt (the hit landed) ...
            { word = 184, value = 187 },           -- ... -> @187
            { word = 187, value = 22 },            -- gload
            { word = 188, value = 4294901765 },    -- $#5 ApplyDamage::wasBlocked
            { word = 54, value = 12 },             -- iconst0 (ForEach otherRootEntity slot, unused)
            { word = 55, value = 11 },             -- iconst ...
            { word = 56, value = 4294901764 },     -- ... $#4 ForEach::otherEntity
            { word = 57, value = 19 },             -- ecall (the collision loop 0xd0a532b0)
        },
        vars = burst.vars(row_of(row), MARK, extra),
        -- the collision loop's otherRootEntity slot (word 54, `iconst0`: unused) -> $oroot, the struck
        -- enemy's owner, for the backstab angle and the element's debuff
        splices = { { at = 54, remove = 1, code = { { "iconst", "$oroot" } } } },
        -- $#4 = ForEach::otherEntity, $#5 = ApplyDamage::wasBlocked, $#27 = ForEach::position, $#32 = root
        insert = { at = 187, code = code },
        retarget_templates = templates,
    }
end

local shot_patches = {}
local taken = {}
for _, e in ipairs(elemental.LIST) do
    if e.program == "shot" and e.arrows and #e.arrows > 0 then
        shot_patches[#shot_patches + 1] = shot_patch("shot_" .. e.name, e.name, e.arrows, e)
        for _, a in ipairs(e.arrows) do taken[a.guid] = true end
    end
end
local rest = {}
for _, a in ipairs(SHOT_ARROWS) do if not taken[a.guid] then rest[#rest + 1] = a end end
table.insert(shot_patches, 1, shot_patch("shot", "plain", rest, nil))

local poison_code = { { "ecall", "getRoot", "$root" }, { "pop" } }
-- $#36 GetParent = applyDamage's attacker in d8f3b9a5; $#6 ForEach::otherRootEntity = the struck enemy (backstab angle)
for _, c in ipairs(burst.code("$#37", "$#6", "$#13", "$root", "$#36")) do poison_code[#poison_code + 1] = c end
-- Poisoner (lib/elemental_effects.lua "poison"). Owned: Vile Poison (or the mix) with the arrow's
-- damage setup ($#17 Damage, the one vanilla hands its debuff), then @208 (dself): the vanilla tier poison is skipped. Not owned:
-- on to the vanilla applyBuff at word 195. Its burst spawns the poison row.
local POISON = elemental.by_name("poison")
local poison_row, poison_vars = plain, { { "root", "ecs.EntityId" } }
if POISON then
    poison_row = row_of(POISON.name)
    local ec = elemental.code(POISON, { target = "$#6", root = "$root", damage = "$#17", done = "el_done", unowned = "el_vanilla" })
    for _, c in ipairs(ec) do poison_code[#poison_code + 1] = c end
    poison_code[#poison_code + 1] = { "br", "@208" }
    poison_code[#poison_code + 1] = "el_vanilla:"
    for _, v in ipairs(elemental.vars(POISON)) do poison_vars[#poison_vars + 1] = v end
end

local skill = {
    slug = "arrow_burst",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = ECHOING_EXPLOSIVES, clone_expect = "Echoing Explosives",
        id_guid = true,
        cost = 3, max_level = 0,
        name = { En_Us = "Arrow Burst" },
        description = { En_Us = "<b>Splinter Shot</b> also works with <b>Fire</b>, <b>Ice</b>, <b>Lightning</b> and "
            .. "<b>Poison Arrows</b>: hitting a <b>weak spot</b> or shooting an enemy <b>from behind</b> causes a burst that deals <b>half</b> of the hit's damage, "
            .. "with its weak spot or backstab bonus, to every enemy within <b>4 m</b>." },
        -- "shot" (plain row) and one "shot_<element>" per element with arrows, then "poison"
        patches = {},
    },
}
for _, p in ipairs(shot_patches) do skill.node.patches[#skill.node.patches + 1] = p end
skill.node.patches[#skill.node.patches + 1] = {
    name = "poison",
    source = "d8f3b9a5-f90a-490a-9712-91811cfd52f2", expect_id = 3031270292, expect_words = 236,
    checks = {
        { word = 188, value = 19 },            -- ecall
        { word = 190, value = 2957839994 },    -- applyDamage
        { word = 191, value = 9 },             -- brt (the hit landed) ...
        { word = 192, value = 195 },           -- ... -> @195
        { word = 195, value = 11 },            -- iconst (the debuff's arguments)
        -- Poisoner: the vanilla debuff call it skips, and what it reuses
        { word = 199, value = 4294901777 },    -- $#17 Damage (the arrow's damage setup)
        { word = 201, value = 4294901766 },    -- $#6 ForEach::otherRootEntity (the debuff's target)
        { word = 204, value = 19 },            -- ecall ...
        { word = 206, value = 2448624422 },    -- ... applyBuff (0x91f30b26)
        { word = 208, value = 29 },            -- dself: where Poisoner goes instead
    },
    vars = burst.vars(poison_row, MARK, poison_vars),   -- the poison row, Poisoner's variables
    -- $#37 = ForEach::otherEntity, $#13 = ForEach::position
    insert = { at = 195, code = poison_code },
    retarget_templates = {
        { guid = "6069e484-a4dc-44ec-a452-3403ee1c5dd1", name = "Projectile_Player_ArrowT2_CopperPoison" },
        { guid = "aa330833-f1cf-4406-80f3-b3c1445a1e79", name = "Projectile_Player_ArrowT3_BronzePoison" },
        { guid = "3b2ac436-2389-446d-8569-eaced92282ff", name = "Projectile_Player_ArrowT4_IronPoison" },
        { guid = "48d7815a-3a24-42cc-9cc2-364944349955", name = "Projectile_Player_ArrowT5_SteelPoison" },
        { guid = "81fc3ec4-8f9b-4372-a084-8a2937d01f1b", name = "Projectile_Player_ArrowT6_SteelGoldPoison" },
        { guid = "2de5d806-d3cc-40f7-8626-419e6b3778df", name = "Projectile_Player_ArrowT7_SteelCelestiumPoison" },
    },
}

-- Point Blank / Artillery (lib/arrow_range_code.lua) live in the same arrow program copies: one template runs one
-- program, so their distance code is spliced into these patches, not into copies of their own.
local range = require("lib.arrow_range_code")
for _, p in ipairs(skill.node.patches) do
    -- every copy of c0a8231a ("shot", "shot_<element>") takes the regular arrows' splice
    if p.name:match("^shot") then range.add(p, "shot") elseif p.name == "poison" then range.add(p, "poison") end
end

return skill
