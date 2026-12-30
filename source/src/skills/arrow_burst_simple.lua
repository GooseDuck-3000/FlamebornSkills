-- Splinter Shot (Ranger node; slug arrow_burst_simple): the precursor of Arrow Burst. A skill shot (a hit on a weak spot)
-- or a backstab (the shooter behind the enemy) with a SIMPLE arrow bursts at the point of impact: every enemy within 4 m,
-- the target included, takes half of the hit's damage with its weak-spot or backstab multiplier. Simple = the regular, non-elemental arrows: Wooden, Flint, Scrap, Copper, Bronze,
-- Fossilized Bone (Ivory), Iron, Steel, Golden Steel, Obsidian, Moonstone, Celestium, and every arrow that fires the bone
-- projectile (Bone, Blunt, Bone Eternal: one shared template, Projectile_Player_ArrowT2_Bone). Arrow Burst (bought behind
-- this node) adds the elemental and poison arrows.
-- Docs: docs/flameborn-skills/skills/arrow-burst.md
-- Built as data, no scan, no Lua, no DLL; nothing runs until an arrow lands:
--   * node: a clone of Echoing Explosives (530860338), a flag; id_guid so the patched programs can check it.
--   * the burst grid (shared: Arrow Burst's patches spawn it too), lib/arrow_burst_code.lua: per tier (weak spot x1.5 / x2 /
--     x3, backstab) a copy of the vanilla echo (4 m sphere, no visual) running its own copy of 80a2448f: hits the enemy's
--     root as Ranged + AoE (no skill shot, no backstab) for 0.5 x tier x the shooter's DamageModSkillShot or
--     DamageModBackstab.
--   * patch "shot": the regular arrow program c0a8231a, as Arrow Burst's (insert at the landed hit, word 187), on the
--     simple arrow projectiles.
--   * patch "bone": the bone arrow program d7cd3251 (226 words). It drops applyDamage's result (`pop` @199) and goes on to the
--     next collision (bone arrows pierce, ASSUMED); the burst code goes right after that pop (word 200, nothing jumps there):
--     node owned -> weak spot or backstab -> spawnEntity(burst at $#1). No "not blocked" check here.
-- The burst code (weak spot or backstab) is shared with Arrow Burst: lib/arrow_burst_code.lua.
-- Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local burst = require("lib.arrow_burst_code")

local ECHOING_EXPLOSIVES = 530860338
-- The burst grid's templates are this skill's (lib/arrow_burst_code.lua M.templates); the simple arrows use row "plain".
local function plain(tier) return "template:" .. burst.cell("plain", tier) end

-- c0a8231a: not blocked ($#5 ApplyDamage::wasBlocked), then the burst code; $#32 GetRoot is also applyDamage's attacker
local shot_code = { { "gload", "$#5" }, { "brt", "skip" } }
for _, c in ipairs(burst.code("$#4", "$oroot", "$#27", "$#32", "$#32")) do shot_code[#shot_code + 1] = c end

local skill = {
    slug = "arrow_burst_simple",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = ECHOING_EXPLOSIVES, clone_expect = "Echoing Explosives",
        id_guid = true,
        cost = 3, max_level = 0,
        name = { En_Us = "Splinter Shot" },
        description = { En_Us = "Hitting a <b>weak spot</b> or shooting an enemy <b>from behind</b> with a <b>simple arrow</b> "
            .. "(wood, flint, scrap, bone, metal, obsidian, moonstone or celestium) causes a burst that deals <b>half</b> of the hit's damage, with its weak spot or backstab bonus, to every enemy within <b>4 m</b>." },
        -- the burst grid (one template per tier, lib/arrow_burst_code.lua)
        templates = burst.templates(),
        -- the primary-target marker (lib/arrow_burst_code.lua M.marker_buff): the splinters spare the struck enemy
        extra_buffs = { burst.marker_buff() },
        patches = {
            {
                name = "shot",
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
                vars = burst.vars(plain, burst.MARK_GUID, { { "oroot", "ecs.EntityId" } }),
                -- the collision loop's otherRootEntity slot (word 54, `iconst0`: unused) -> $oroot, the struck
                -- enemy's owner, for the backstab angle
                splices = { { at = 54, remove = 1, code = { { "iconst", "$oroot" } } } },
                -- $#4 = ForEach::otherEntity, $#5 = ApplyDamage::wasBlocked, $#27 = ForEach::position, $#32 = root
                insert = { at = 187, code = shot_code },
                retarget_templates = {
                    { guid = "f07f76d9-8059-401a-96fa-8e5b1bbc2238", name = "Projectile_Player_ArrowT0_Wood" },
                    { guid = "4889ec57-b0cc-44b2-8e39-9270266d571d", name = "Projectile_Player_ArrowT1_Flint" },
                    { guid = "ca6956d0-9b3a-4a10-9766-8d2c6011830d", name = "Projectile_Player_ArrowT1_Scrap" },
                    { guid = "eb0b849c-b469-4669-9de5-f059f1854f39", name = "Projectile_Player_ArrowT2_Copper" },
                    { guid = "7253dd65-ceac-4479-8513-c44a1c19d72a", name = "Projectile_Player_ArrowT3_Bronze" },
                    { guid = "b646ca54-34ed-4ff1-8323-cd9d0fecc261", name = "Projectile_Player_ArrowT3_Ivory" },
                    { guid = "26083719-8a89-4e7f-8166-fedf7b7fbe5b", name = "Projectile_Player_ArrowT4_Iron" },
                    -- Steel and Golden Steel arrows share this one
                    { guid = "7acf2535-540c-4818-9933-f3f628dc4211", name = "Projectile_Player_ArrowT5_Steel" },
                    -- Obsidian and Moonstone arrows share this one
                    { guid = "ef27b638-34e6-4ba5-8908-6088f7bb4f49", name = "Projectile_Player_ArrowT5_Obsidian" },
                    { guid = "7c40f530-90ef-4056-8fbd-8508dedff152", name = "Projectile_Player_ArrowT7_SteelCelestium" },
                },
            },
            {
                name = "bone",
                source = "d7cd3251-d0fc-4078-9512-381799650f0b", expect_id = 2069680828, expect_words = 226,
                checks = {
                    { word = 196, value = 19 },            -- ecall
                    { word = 198, value = 2957839994 },    -- applyDamage
                    { word = 199, value = 27 },            -- pop (its result)
                    { word = 200, value = 8 },             -- br ...
                    { word = 201, value = 109 },           -- ... -> @109 (next collision)
                    { word = 52, value = 12 },             -- iconst0 (ForEach otherRootEntity slot, unused)
                    { word = 53, value = 11 },             -- iconst ...
                    { word = 54, value = 4294901781 },     -- ... $#21 ForEach::otherEntity
                    { word = 55, value = 19 },             -- ecall (the collision loop 0xd0a532b0)
                },
                vars = burst.vars(plain, burst.MARK_GUID, { { "oroot", "ecs.EntityId" } }),
                -- the collision loop's otherRootEntity slot (word 52, `iconst0`: unused) -> $oroot (backstab angle)
                splices = { { at = 52, remove = 1, code = { { "iconst", "$oroot" } } } },
                -- $#21 = ForEach::otherEntity, $#1 = ForEach::position, $#17 = GetRoot::entityId
                insert = { at = 200, code = burst.code("$#21", "$oroot", "$#1", "$#17", "$#17") },   -- $#17 GetRoot = applyDamage's attacker
                retarget_templates = {
                    -- Bone (T2-T6), Blunt (T7) and Bone Eternal (T6, T7) arrows all fire this one
                    { guid = "e51ee4b6-13bc-4a9c-9642-518c4ec04130", name = "Projectile_Player_ArrowT2_Bone" },
                },
            },
        },
    },
}

-- Point Blank / Artillery (lib/arrow_range_code.lua; their splinter part is in the burst grid) live in the same arrow program copies: one template runs one
-- program, so their distance code is spliced into these patches, not into copies of their own.
local range = require("lib.arrow_range_code")
for _, p in ipairs(skill.node.patches) do
    if p.name == "shot" or p.name == "bone" then range.add(p, p.name) end
end

-- the burst grid's program copies (one per template, lib/arrow_burst_code.lua M.patches)
for _, p in ipairs(burst.patches()) do skill.node.patches[#skill.node.patches + 1] = p end

return skill
