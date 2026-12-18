-- PREGAME data: the shockwave that hits every enemy, shared by Barbarian Shout (skills/barbarian_shout.lua) and the vanilla
-- Shockwave fix (skills/v_shockwave.lua). VERIFIED: every enemy in the 4 m sphere, each once, exact stamina loss.
--
-- Two parts:
--   * M.blast: the program of the shockwave entity, a patched 80a2448f (the generic explosion). It reads the collision stream
--     every frame for WINDOW_NS (the vanilla shockwave program 19b143a8 reads one batch and destroys itself, so it mostly hits one
--     enemy) and puts a hidden debuff on each living enemy ROOT that does not have it. Its own applyDamage is never reached.
--   * M.hit_program: the debuff's program: the stamina loss, then the hit of 19b143a8 (LongStun at 0 stamina, else a light reaction;
--     push-back Big; no damage; cannot be blocked). The debuff is also the "already hit" mark: a second body part of the same
--     enemy only renews it (ResetTime), and its program does not start again.
-- The entity must be spawned with breakImpactHierarchy 0: its root, and with it the hit's attacker, is then the player.
-- The hits cannot set off the vanilla Shockwave again: its trigger (48531bb8) wants a parry, or a block broken by a melee
-- weapon category; these hits are unblockable and of the category Skill.
-- Docs: docs/mechanics/area-hits.md
local M = {}

M.TEMPLATE = "3b874eb5-bae2-4b6d-a63e-17bdd35b11c4"        -- vanilla, sphere 4 m, LifeTime 3 s
M.TEMPLATE_NAME = "Explosion_Player_Skill_Shockwave"
M.VANILLA_PROGRAM = "19b143a8-24a1-415c-ae15-bc7484d27dba"
M.PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"  -- struct template only (Silent Stride's program)
M.WINDOW_NS = 400000000                                    -- 0.4 s of collisions

local EXPLOSION = "80a2448f-945c-45f6-8fce-9b09ed61620c"
local DEBUFF_BASE = 3284170290                             -- Blood Magic's cooldown record: a plain Debuff
local STRENGTH = "6e45319c-b82d-45b3-84d8-119e61f4c46b"
local STAMINA = "0a0eabad-6094-4ba2-8dc5-614d500d0a34"
local DEXTERITY = "bd5f7882-499c-48c7-8494-603c38940d21"
local SKILL_CATEGORY = "1fb46153-86da-4098-83c1-c4b03cd916af"

-- The entity's program (a build/impact_patch.lua spec). `debuff` = the debuff's GUID; `life_ns` = its lifetime, longer than
-- WINDOW_NS, or an enemy is hit twice by one shockwave.
function M.blast(name, debuff, life_ns)
    assert(life_ns > M.WINDOW_NS, "shockwave: the debuff must outlive the collision window")
    return {
        name = name, source = EXPLOSION, expect_id = 2048003816, expect_words = 291,
        checks = {
            { word = 18, value = 27 },                              -- pop (getRoot's result)
            { word = 69, value = 11 }, { word = 75, value = 1172043064 },   -- OnEvent: this frame's collision stream
            { word = 109, value = 12 }, { word = 112, value = 11 },   -- index = 0; the next collision
            { word = 125, value = 11 }, { word = 126, value = 4294901768 },   -- $#8 otherRootEntity is an output
            { word = 132, value = 9 }, { word = 133, value = 172 },   -- a collision -> @172
            { word = 134, value = 22 },                             -- none left: gload PostWaitTime
            { word = 172, value = 12 },                             -- applyDamage's first argument
        },
        -- PostWaitTime 0.15 s -> 3 s: the program destroys its entity after it, which would cut the visual short
        -- (the template's own LifeTime is 3 s)
        set_data = { { offset = 560, expect = "80d1f00800000000", ns = 3000000000 } },
        vars = {
            { "stop", "Time" },
            { "window", "Time", ns = M.WINDOW_NS },
            { "shouted", "BuffTypeReference", guid = debuff },
            { "life", "Time", ns = life_ns },
            { "enemy", "FactionMask", hex = "7ce6" },               -- Faction_AllEnemies
            { "dead", "actor.StateFlag", u8 = 7 },
        },
        splices = {
            { at = 19, code = { { "ltime" }, { "gload", "$window" }, { "iadd" }, { "gstore", "$stop" } } },
            -- stream empty: next frame's collisions until the window ends
            { at = 134, code = {
                { "ltime" }, { "gload", "$stop" }, { "ilt" }, { "brf", "done" },
                { "rvm" }, { "br", "@69" },
                "done:",
            } },
            { at = 172, code = {
                { "ecall", "hasFaction", "$enemy", "$#8", "_" }, { "brf", "skip" },
                { "ecall", "isInState", "$dead", "$#8" }, { "brt", "skip" },
                { "ecall", "hasBuff", "$shouted", "$#8" }, { "brt", "skip" },
                { "ecall", "applyBuff", "$shouted", "$#8", "_", "_", "$life" }, { "pop" },
                "skip:",
                { "br", "@112" },
            } },
        },
    }
end

-- The hidden debuff (an `extra_buffs` entry) running the program `program_own`.
function M.debuff(name, name_text, description, program_own, life_ns)
    return {
        name = name, base_id = DEBUFF_BASE, slot = "Debuff", name_text = name_text, description = description,
        lifetime_ns = life_ns, hidden = true, saved = false, program_own = program_own, configs = {},
    }
end

-- applyDamage as in 19b143a8, with the given hit reaction variable.
local function hit(reaction)
    return { "ecall", "applyDamage", "_", "$root", "$e", "$epos", "$nrm", "$hdir", "$amod", "_", "_", "_", "_",
        "$dexattr", "$push", reaction, "$dmg", "$acat", "$wcat", "$mat", "_", "$cbb", "_", "_", "_", "_", "_" }
end

-- The debuff's program (a `programs` entry), run on the debuff's holder with attacker = getRoot = the player.
-- loss = { vars, code }: code that leaves the stamina loss in $sum (sint32); $str holds the player's Strength, $root the player.
function M.hit_program(name, loss)
    local vars = {
        { "e", "ecs.EntityId" },                                -- the enemy (buff target)
        { "root", "ecs.EntityId" },                             -- the player (the buff's root)
        { "epos", "float3" },
        { "nrm", "float3" },
        { "str", "sint32" },
        { "strattr", "AttributeReference", guid = STRENGTH },
        { "sum", "sint32" },
        { "subop", "impact_nodes.ValuesMathOperator", u8 = 1 },  -- Sub
        { "scratch", "sint32" },
        { "stamattr", "AttributeReference", guid = STAMINA },
        { "stam", "sint32" },
        { "eqop", "impact_nodes.ValuesCompareOperator", u8 = 0 },
        { "zero", "float32" },
        { "hdir", "impact.MajorDirection", u8 = 1 },             -- SourceTarget
        { "amod", "float32", u32 = 0x3F800000 },                 -- 1.0
        { "dexattr", "AttributeReference", guid = DEXTERITY },
        { "push", "impact.PushBackForce", u8 = 3 },              -- Big
        { "light", "impact.HitReactionType", u8 = 2 },
        { "stun", "impact.HitReactionType", u8 = 6 },            -- LongStun
        { "dmg", "impact.DamageSetup" },                         -- all 0
        { "acat", "impact.AttackCategoryMask", u8 = 0x20 },     -- AoE
        { "wcat", "WeaponCategoryReference", guid = SKILL_CATEGORY },
        { "mat", "MaterialFeedbackId", u32 = 1386548180 },
        { "cbb", "bool", u8 = 0 },                               -- cannot be blocked
    }
    for _, v in ipairs(loss.vars) do vars[#vars + 1] = v end
    local code = {
        { "ecall", "getBuffTarget", "$e" }, { "pop" },
        { "ecall", "getRoot", "$root" }, { "pop" },
        { "ecall", "getTransform", "_", "$epos", "$e" }, { "pop" },
        { "ecall", "fetchAttribute", "$str", "$strattr", "$root" }, { "pop" },
    }
    for _, c in ipairs(loss.code) do code[#code + 1] = c end
    for _, c in ipairs({
        { "ecall", "changeAttributeValue", "$stamattr", "$subop", "$scratch", "$e", "_", "$sum" },
        { "pop" },
        { "ecall", "fetchAttribute", "$stam", "$stamattr", "$e" }, { "pop" },
        { "ecall", "equal", "$eqop", "$stam", "$zero" }, { "brt", "stunned" },
        hit("$light"), { "pop" },
        { "br", "idle" },
        "stunned:",
        hit("$stun"), { "pop" },
        "idle:",   -- until the debuff ends (its lifetime)
        { "rvm" }, { "br", "idle" },
        { "halt" },
    }) do code[#code + 1] = c end
    return { name = name, template = M.PROGRAM_STRUCT, source = { vars = vars, code = code, shutdown = { { "halt" } } } }
end

return M
