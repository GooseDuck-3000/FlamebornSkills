-- Electromancy (Neutral node; elemental school, Lightning) and its mixes Static Poison (Lightning + Poison), Static Shell
-- (Lightning + Ice) and Ionized (Lightning + Fire).
-- Electrified: Eternal Voltaic Arrows (the arrow's own hit and its Splinter Shot / Arrow Burst, skills/arrow_burst.lua) and
-- every Chain Lightning variant (patch "chain_shock") put a debuff on the enemy that takes 3 % of its max stamina every
-- second for 8 s, x the player's factor 1 + 0.05 x (INT + DEX), at least 1 point. It takes the last point too and then
-- deals Sunder's 0-damage LongStun hit (stamina at 0 alone only sets a silent Exhausted; docs/mechanics/hits-and-reactions.md);
-- an enemy already at 0 is left alone. A lightning flash plays on it every 0.5 s. These are the ONLY Electrified sources,
-- each behind the node check. VERIFIED (drain, stun).
-- Static Poison (lib/elemental_effects.lua M.MIXES "static_poison"): Electrified landing on a Vile-Poisoned enemy, or Vile
-- Poison on an Electrified one, removes that debuff (and Vile Poison's hidden parts) and applies Static Poison for 10 s:
--   * "static" (visible, the vanilla poison look, icon static_poison.png): the same drain program at 4 % a second;
--   * "static_dot" (hidden): a copy of Vile Poison's tick, 0.2 of the hit's dealt damage per tick (200 %), once a second,
--     with the poison arrow's tufts and a small lightning flash; the ticks come from the forming hit's dealt damage through
--     the Flameborn Skills hit watcher (lib/hit_watcher.lua, marker "sp_pending");
--   * spread: any landed hit of the player on a Static-Poisoned enemy spawns the spread blast there (the hit watcher,
--     lib/hit_watcher.lua; template "spread", a copy of the echo a1954727, 4 m, running "static_spread"), which gives Static Poison to every living enemy
--     in it that has none yet. VERIFIED.
-- Static Shell (M.MIXES "static_shell"): the shooter gets a one-hit shield: the next hit they take deals no physical or
-- magical damage (poison and explosion still get through). VERIFIED.
-- Ionized (M.MIXES "ionized"): the wand special attack's lightning implosion at the enemy pulls every enemy within 3 m
-- toward it for 6 s (12 gentle pulls, 1 lightning damage each).
-- The node's own program idles (it stays, so the cloned Rebound's own program does not run); the node keeps the hit watcher
-- through the other elements.
-- Docs: docs/flameborn-skills/skills/elemental-effects.md
local ids = require("lib.ids")
local elemental = require("lib.elemental_effects")

local REBOUND = 2166505620
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local STAMINA = "0a0eabad-6094-4ba2-8dc5-614d500d0a34"
local STAMINA_MAX = "15ce3c3b-155a-4f33-926e-4466a3710eb0"
local ENEMY_MASK = "7ce6"                     -- Faction_AllEnemies, raw bytes as in vanilla 4abf7534
local HIDDEN_DEBUFF_BASE = 3284170290         -- a Debuff-slot record (Sunder's watcher)
local TICK_NS = 1000000000                    -- every second
local ZAP_NS = 500000000                      -- Electrified's flash every 0.5 s, twice the drain
local DRAIN_PCT_HEX = "8fc2f53c"              -- 0.03f: 3 % of max stamina per tick, x the player's factor
local STATIC_PCT_HEX = "0ad7233d"             -- 0.04f: Static Poison (Electrified's + 1 point)
local INTELLIGENCE = "461946f8-b443-4dec-8dfd-3f2b63e38a60"     -- sint32, the attribute points (skills/spellblade.lua)
-- The drain takes the last point and stuns with Sunder's hit (skills/sunder.lua stun_hit, VERIFIED there):
-- stamina at 0 alone only sets a silent Exhausted (docs/mechanics/hits-and-reactions.md), the stun is a hit reaction.
local DEXTERITY = "bd5f7882-499c-48c7-8494-603c38940d21"
local STUN_WEAPON_CATEGORY = "1fb46153-86da-4098-83c1-c4b03cd916af"   -- the Shout's shockwave (as Sunder)
local function stun_hit()
    return { "ecall", "applyDamage", "_", "$root", "$e", "$epos", "$nrm", "$hdir", "$amod", "_", "_", "_", "_",
        "$dexattr", "$push", "$stun", "$dmg", "$acat", "$wcat", "$mat", "_", "$cbb", "_", "_", "_", "_", "_" }
end

-- Static Poison
local POISON_ARROW_DEBUFF = 3610110573        -- vanilla T2 poison arrow debuff: the poison look, the tick's tuft visual config
local POISON_BUFF = 1598185391                -- the Venomous Blades poison debuff (runs f10ff30e), as Vile Poison's ticks
local POISON_TICK = "f10ff30e-bfb3-42e6-96b6-7ec1784421f0"
local TICK_VISUAL_CONFIG = 2838407102         -- SpawnEntityOnTick: the poison arrow's tufts a9f5a040
local EXPLOSION_PROGRAM = "80a2448f-945c-45f6-8fce-9b09ed61620c"
local ECHO_TEMPLATE = "a1954727-5a20-470b-894f-77fee5bf32f2"   -- the explosive arrow's chain blast (4 m sphere; the burst cells' base)
-- The lightning flash: Chain Lightning's charge visual (the cast sequence's hand visual 1542d660 (Attack_Player_Staff_FixedAnim_ChainLightning, a VfxNotifierEvent at 0.88 s on HandR, parameter
-- word 1 = 1; shared by Lightning Ball, the Lightning Totem and the wand heavies: ASSUMED the parameter picks the element)),
-- shown by template "zap" (a copy of the powder ball's blast running nothing, as Thermal Shock's "fuse_powder").
local ZAP_VFX = ids.guid_for("elemental_lightning:zap:template")
local CHARGE_VFX = "1542d660-76ec-46d5-80f3-815f5fd8a995"
local POWDER_BLAST = "3ed869e3-c65b-4751-98da-4ce3c6242bac"   -- Explosion_Player_Tool_TNT_T1
local POWDER_VFX = "50899bbd-9399-4387-b85b-ce4786f4af97"
-- Ionized (Lightning + Fire), the wand special attack's implosion (template "ionized")
local WAND_IMPLOSION = "c44b699c-fe47-4b04-b627-d57b68661fce"   -- Explosion_Player_SpecialAbility_Wand_Implosion_Lightning
local IMPLOSION_PROGRAM = "10dd2d55-2821-423f-a47c-2daba18f5cfe"   -- the implosion's program (patch "ionized_hit")
local IONIZED_NS = 6000000000                 -- the pull lasts 6 s (the wand's: 2 s)
local IONIZED_RADIUS = 3.0                    -- reach 3 m (the wand's: 2 m and 2.6 m)
local HANDLE = 4294901760
local STATIC_RATE_HEX = "cdcc4c3e"            -- 0.2 of the hit's dealt damage per tick: 200 % over 10 s at one tick a second
local SPREAD_RADIUS = 4.0                     -- the spread blast's reach
local ZERO_GUID = "00000000-0000-0000-0000-000000000000"
-- Chain Lightning
local CHAIN_STAMINA_PROGRAM = "1704a6f1-a0a9-4c84-b31c-a95365b4d742"   -- Player_Spell_ChainLightningT2/T5_ApplyStaminaDamage
local DAMAGE_CONFIG = 1921402148              -- an attack's Damage setup (c0a8231a's $#6 "Damage::value")

-- Direct GUIDs: "buff:<name>" is not resolved in a node's patches (docs/mechanics/impact-programs.md Pitfalls)
local function buff_guid(name) return ids.guid_for("elemental_lightning:" .. name .. ":buff") end
local STATIC_GUID = buff_guid("static")
local STATIC_DOT_GUID = buff_guid("static_dot")

-- Static Shell, the Lightning + Ice mix (lib/elemental_effects.lua M.MIXES "static_shell"): the
-- shooter gets a one-hit shield. Built as the vanilla Gem of Armoring's "Shielded" buff (4140593728, "You resist any damage",
-- program 12ed39f7: applyAttributeValue Mul 0 on the two attributes below, reverted at shutdown; OBSERVED, dumper
-- gem_programs.jsonl), which is also the record's base: its icon and its chest visual (whileApplied 1c040a5b).
local SHIELDED_BUFF = 4140593728
-- The damage-taken attributes the shield multiplies by 0 (real GUIDs, docs/data/attributes.md). The gem's two, as the gem:
-- poison and explosion (the two types in neither group; ASSUMED: fire, ice, lightning and fog follow Magical_Base) go
-- through on purpose, so poison ticks hurt while the shield waits for a real hit (not blanket damage immunity). Their
-- attributes, if ever wanted: Poison 96f041eb-8611-4664-a826-0262abc52e58, Explosion 8a9fd51c-f562-4562-bc67-5cc870489a2c.
local SHIELD_ATTRS = {
    { site = "sp", guid = "9e147516-5765-4c3a-9e75-7405ffee7e9e" },   -- DamageSusceptibility_Physical
    { site = "sm", guid = "7db690ee-6a37-4221-9516-bc8994f1db03" },   -- DamageSusceptibility_Magical_Base (from 12ed39f7)
}
local STATIC_SHELL_GUID = buff_guid("static_shell")
-- (its own join: the file's concat is declared further down, out of reach of these functions)
local function join(...)
    local out = {}
    for _, t in ipairs({ ... }) do for _, x in ipairs(t) do out[#out + 1] = x end end
    return out
end

-- The shield's program (on the player, the holder): every SHIELD_ATTRS attribute x 0 at once; then each frame, a hit whose
-- direct target is the holder (not the wolf: targetEntity, slot 17), not from the holder itself (slot 14), not a damage-over-time
-- tick (attack category Other, slot 11: poison ticks would use it up at once), not parried, and not blocked
-- unless the block broke, removes the buff; the shutdown reverts them (as 12ed39f7). The hit itself is the shielded one: the
-- attributes are still x 0 when it lands, the event comes after. VERIFIED: the hit shows
-- "Ineffective", no damage, the stagger stays, the buff goes. Ticks that do not use it up are absorbed while it lasts.
local function shield_hit_event()
    local slots = { [0] = "$parry", [1] = "$blocked", [2] = "$broken", [11] = "$acat", [14] = "$hroot", [17] = "$tgt",
        [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end
-- applyAttributeValue / revertApplyAttributeValue on every shield attribute, one call site each
local function shield_changes(fn)
    local out = {}
    for _, a in ipairs(SHIELD_ATTRS) do
        out[#out + 1] = { "ecall", fn, "$" .. a.site .. "attr", "$mulop", "$" .. a.site .. "store", "$" .. a.site .. "sign",
            "$e", "_", "$zero", site = a.site }
        out[#out + 1] = { "pop" }
    end
    return out
end
local function shield_vars()
    local v = {
        { "self", "ecs.EntityId" },
        { "e", "ecs.EntityId" },
        { "ttype", "ecs.TargetType" },
        { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },   -- Mul, as 12ed39f7's ApplyChange::operation
        { "zero", "float32" },
        { "parry", "bool" }, { "blocked", "bool" }, { "broken", "bool" },
        { "acat", "impact.AttackCategoryMask" },
        { "other", "impact.AttackCategoryMask", u8 = 0x10 },     -- Other: damage-over-time ticks (Cleave's check)
        { "all", "bool" },
        { "hroot", "ecs.EntityId" }, { "tgt", "ecs.EntityId" },
        { "hidx", "uint32" }, { "htick", "uint32" },
        { "shield", "BuffTypeReference", guid = STATIC_SHELL_GUID },
    }
    for _, a in ipairs(SHIELD_ATTRS) do
        v[#v + 1] = { a.site .. "attr", "AttributeReference", guid = a.guid }
        v[#v + 1] = { a.site .. "store", "float32" }
        v[#v + 1] = { a.site .. "sign", "bool" }
    end
    return v
end
local function shield_program()
    return {
        name = "static_shell_shield",
        template = PROGRAM_STRUCT,
        source = {
            vars = shield_vars(),
            code = join(
                {
                    { "ecall", "getSelf", "$self" }, { "pop" },
                    { "ecall", "getLockedTarget", "$e", "$ttype", "$self" }, { "pop" },
                },
                shield_changes("applyAttributeValue"),
                {
                    "frame:",
                    { "iconst0" }, { "gstore", "$hidx" },
                    "hnext:",
                    shield_hit_event(), { "brf", "idle" },
                    { "ecall", "isSameEntity", "$tgt", "$e" }, { "brf", "hnext" },
                    { "ecall", "isSameEntity", "$hroot", "$e" }, { "brt", "hnext" },   -- the holder's own (self-damage)
                    -- a damage-over-time tick (attack category Other) does not use it up
                    { "ecall", "hasAttackCategory", "$other", "$all", "$acat" }, { "brt", "hnext" },
                    { "gload", "$parry" }, { "brt", "hnext" },
                    { "gload", "$blocked" }, { "brf", "take" },
                    { "gload", "$broken" }, { "brf", "hnext" },
                    "take:",
                    -- used up: the buff goes, its shutdown reverts the attributes
                    { "ecall", "removeBuff", "_", "$shield", "$e" }, { "pop" },
                    "spent:",
                    { "rvm" }, { "br", "spent" },
                    "idle:",
                    { "rvm" }, { "br", "frame" },
                    { "halt" },
                }
            ),
            shutdown = join(shield_changes("revertApplyAttributeValue"), { { "halt" } }),
        },
    }
end

local LIGHTNING = assert(elemental.by_name("lightning"), "elemental_lightning: no lightning element")

local function concat(...)
    local out = {}
    for _, t in ipairs({ ... }) do for _, x in ipairs(t) do out[#out + 1] = x end end
    return out
end

-- the ticks rounded up per damage type (lib/tick_ceil.lua, shared with Vile Poison)
local tick_ceil = require("lib.tick_ceil")
local ceil_vars, ceil_code = tick_ceil.vars, tick_ceil.code

-- The tick's lightning visual at the enemy ($#0), lifted 1 m (as Cleave's mark; at the feet it hides). Used at each tick
-- and once at the start. `target`: the enemy's variable (default $#0, the poison tick's; Electrified's drain passes "$e").
local function zap_code(target)
    return {
        { "ecall", "getTransform", "$etr", "$xpos", target or "$#0" }, { "pop" },
        { "ecall", "applyOffset", "$ztr", "$etr", "$lift", "_", "_" }, { "pop" },
        { "ecall", "spawnEntity", "_", "$brk", "$zdesp", "$lvl", "$fac", "$zap", "$ztr", "_", "_", "_", "_", "_", "_" }, { "pop" },
    }
end

-- The stamina drain program of a debuff: `pct_hex` of the holder's max stamina every second, x the player's factor, at
-- least 1, the last point too (then the stun hit). Electrified ("drain_tick", 3 %) and Static Poison ("static_drain", 4 %).
-- `zap`: Static Poison's lightning flash without the tufts (template "zap", zap_code) at the enemy when the debuff starts
-- and every 0.5 s after, on its own timer. Electrified's drain only: Static Poison's stamina part runs this program too, and its
-- static_tick already flashes.
local function drain_program(name, pct_hex, zap)
    local p = {
        name = name,
        template = PROGRAM_STRUCT,
        source = {
            vars = {
                { "self", "ecs.EntityId" },
                { "e", "ecs.EntityId" },
                { "ttype", "ecs.TargetType" },          -- 0: as the vanilla debuffs find their target
                { "stamattr", "AttributeReference", guid = STAMINA },
                { "smaxattr", "AttributeReference", guid = STAMINA_MAX },
                { "cur", "sint32" }, { "smax", "sint32" }, { "amt", "sint32" }, { "scratch", "sint32" },
                { "mag", "float32" },
                { "pct", "float32", hex = pct_hex },
                { "zero", "float32" },
                { "half", "float32", hex = "0000003f" },   -- 0.5: round to nearest
                { "one", "float32", hex = "0000803f" },
                { "two", "float32", hex = "00000040" },
                { "ltop", "impact_nodes.ValuesCompareOperator", u8 = 1 },
                { "eqop", "impact_nodes.ValuesCompareOperator", u8 = 0 },
                { "subop", "impact_nodes.ValuesMathOperator", u8 = 1 },
                { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
                { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },
                -- the player's factor
                { "root", "ecs.EntityId" },
                { "intattr", "AttributeReference", guid = INTELLIGENCE },
                { "int", "sint32" },                                -- attribute points (as Spellblade)
                { "dex", "sint32" },                                -- Dexterity points ($dexattr below)
                { "fd", "float32" },
                { "f", "float32" },
                { "perint", "float32", hex = "cdcc4c3d" },          -- 0.05 per point
                { "period", "Time", ns = TICK_NS },
                { "next", "Time" },
                -- the stun hit (Sunder's values: damage 0, no push-back, LongStun)
                { "epos", "float3" },
                { "nrm", "float3" },
                { "hdir", "impact.MajorDirection", u8 = 1 },             -- SourceTarget
                { "amod", "float32", u32 = 0x3F800000 },                 -- 1.0
                { "dexattr", "AttributeReference", guid = DEXTERITY },
                { "push", "impact.PushBackForce", u8 = 0 },              -- None
                { "stun", "impact.HitReactionType", u8 = 6 },            -- LongStun
                { "dmg", "impact.DamageSetup" },                         -- all 0
                { "acat", "impact.AttackCategoryMask", u8 = 0x20 },     -- AoE
                { "wcat", "WeaponCategoryReference", guid = STUN_WEAPON_CATEGORY },
                { "mat", "MaterialFeedbackId", u32 = 1386548180 },
                { "cbb", "bool", u8 = 0 },                               -- cannot be blocked
            },
            code = {
                { "ecall", "getSelf", "$self" }, { "pop" },
                { "ecall", "getLockedTarget", "$e", "$ttype", "$self" }, { "pop" },
                -- first tick one period after the debuff starts
                "arm:",
                { "ltime" }, { "gload", "$period" }, { "iadd" }, { "gstore", "$next" },
                "wait:",
                { "rvm" },
                { "gload", "$next" }, { "ltime" }, { "ileq" }, { "brf", "wait" },
                -- no stamina pool (43 templates): nothing to drain
                { "ecall", "fetchAttribute", "$smax", "$smaxattr", "$e" }, { "pop" },
                { "ecall", "equal", "$eqop", "$smax", "$zero" }, { "brt", "arm" },
                -- already at 0 (stunned or Exhausted): leave it, no stun every second
                { "ecall", "fetchAttribute", "$cur", "$stamattr", "$e" }, { "pop" },
                { "ecall", "equal", "$ltop", "$cur", "$one" }, { "brt", "arm" },
                -- amt = round(max x pct), at least 1
                { "ecall", "mul", "$mag", "$mulop", "$smax", "$pct" }, { "pop" },
                -- f = 1 + 0.05 x INT + 0.05 x DEX, read from the root (the player: the node program applied this debuff, as
                -- Sunder's watcher). A failed read keeps the default 0 points.
                { "ecall", "getRoot", "$root" }, { "pop" },
                { "ecall", "fetchAttribute", "$int", "$intattr", "$root" }, { "pop" },
                { "ecall", "fetchAttribute", "$dex", "$dexattr", "$root" }, { "pop" },
                { "ecall", "mul", "$f", "$mulop", "$int", "$perint" }, { "pop" },
                { "ecall", "mul", "$fd", "$mulop", "$dex", "$perint" }, { "pop" },
                { "ecall", "add", "$f", "$addop", "$f", "$fd" }, { "pop" },
                { "ecall", "add", "$f", "$addop", "$f", "$one" }, { "pop" },
                { "ecall", "mul", "$mag", "$mulop", "$mag", "$f" }, { "pop" },
                { "ecall", "add", "$amt", "$addop", "$mag", "$half" }, { "pop" },
                { "ecall", "equal", "$ltop", "$amt", "$one" }, { "brf", "cap" },
                { "ecall", "add", "$amt", "$addop", "$one", "$zero" }, { "pop" },
                -- at most what is left (amt < cur, else amt = cur: the last point too)
                "cap:",
                { "ecall", "equal", "$ltop", "$amt", "$cur" }, { "brt", "drain" },
                { "ecall", "add", "$amt", "$addop", "$cur", "$zero" }, { "pop" },
                "drain:",
                { "ecall", "changeAttributeValue", "$stamattr", "$subop", "$scratch", "$e", "_", "$amt" },
                { "pop" },
                -- emptied: the stun hit (a real hit with LongStun, the player as attacker)
                { "ecall", "fetchAttribute", "$cur", "$stamattr", "$e" }, { "pop" },
                { "ecall", "equal", "$ltop", "$cur", "$one" }, { "brf", "arm" },
                { "ecall", "getTransform", "_", "$epos", "$e" }, { "pop" },
                stun_hit(), { "pop" },
                { "br", "arm" },
                { "halt" },
            },
            shutdown = { { "halt" } },
        },
    }
    if zap then
        local v, code = p.source.vars, p.source.code
        for _, x in ipairs({
            { "xpos", "float3" },
            { "brk", "bool", u8 = 0 },    -- breakImpactHierarchy: no (as static_tick)
            { "lvl", "bool", u8 = 1 },    -- copyParentLevel
            { "fac", "bool", u8 = 0 },    -- copyParentFaction: no (the parent sits on an enemy)
            { "zap", "ecs.TemplateReference", guid = ZAP_VFX },
            { "zdesp", "bool", u8 = 1 },  -- despawn-linked to this buff (as static_tick)
            { "etr", "WorldTransform" },
            { "ztr", "WorldTransform" },
            { "lift", "float3", hex = "000000000000803f00000000" },   -- (0, 1, 0): feet to body
        }) do v[#v + 1] = x end
        v[#v + 1] = { "zperiod", "Time", ns = ZAP_NS }
        v[#v + 1] = { "znext", "Time" }
        -- the flash has its own timer (twice the drain's rate) in the same program, so it starts and ends with the debuff.
        -- At the start (after the target is found): one flash, znext = now + ZAP_NS.
        -- In the wait loop (after its rvm, before the drain's own check): flash when znext is due, then znext = now + ZAP_NS.
        -- The drain's timing and code are unchanged; every path back to "arm" re-enters the same wait loop.
        local function flash(out)
            for _, z in ipairs(zap_code("$e")) do out[#out + 1] = z end
            out[#out + 1] = { "ltime" }; out[#out + 1] = { "gload", "$zperiod" }; out[#out + 1] = { "iadd" }
            out[#out + 1] = { "gstore", "$znext" }
        end
        local out = {}
        for i, ins in ipairs(code) do
            out[#out + 1] = ins
            local prev = code[i - 1]
            if type(ins) == "table" and ins[1] == "pop" and type(prev) == "table" and prev[2] == "getLockedTarget" then
                flash(out)
            elseif type(ins) == "table" and ins[1] == "rvm" and prev == "wait:" then
                out[#out + 1] = { "gload", "$znext" }; out[#out + 1] = { "ltime" }; out[#out + 1] = { "ileq" }
                out[#out + 1] = { "brf", "z_skip" }
                flash(out)
                out[#out + 1] = "z_skip:"
            end
        end
        p.source.code = out
    end
    return p
end

return {
    -- Every GUID and id derives from the slug (node, buffs, templates, programs): renaming it drops bought points.
    slug = "elemental_lightning",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        id_guid = true,           -- the element table's Lightning node (lib/elemental_effects.lua)
        cost = 2, max_level = 0,
        name = { En_Us = "Electromancy" },
        description = { En_Us = "Electromancy makes your <b>Eternal Voltaic Arrows</b> and the <b>Chain Lightning</b> "
            .. "spell apply <b>Electrified</b> for 8 seconds: the enemy loses <b>3%%</b> of its max stamina every second "
            .. "(+5%% per DEX and INT), and emptying it <b>stuns</b> the enemy. An <b>Arrow Burst</b> "
            .. "from a Voltaic Arrow electrifies every enemy it hits.\n\n"
            .. "With the matching skill, Electrified combines with the other elemental debuffs:\n\n"
            .. "<b>Vile Poison</b> (Venomancy): <b>Static Poison</b> for 10 seconds: <b>20%%</b> of the hit's damage as "
            .. "poison every second and <b>4%%</b> stamina loss; your hits spread it to every enemy within <b>4 m</b>.\n\n"
            .. "<b>Encrusted in Frost</b> (Cryomancy): you gain <b>Static Shell</b>: the next hit you take deals no physical "
            .. "or magical damage.\n\n"
            .. "<b>Scorched</b> (Pyromancy): the enemy is <b>ionized</b>: it pulls every enemy within <b>3 m</b> toward it "
            .. "for 6 seconds." },
        programs = {
            drain_program("drain_tick", DRAIN_PCT_HEX, true),   -- with the lightning flash
            drain_program("static_drain", STATIC_PCT_HEX),   -- Static Poison's stamina part
            shield_program(),                                -- Static Shell's one-hit shield
        },
        patches = {
            {
                -- Ionized deals 1 damage per pull ("Ineffective" on 0-damage hits clutters combat): the implosion's program 10dd2d55 (template "ionized") with its own damage setup: 1 Lightning
                -- instead of $#17 Damage::value (which resolves down the hierarchy to the triggering hit's setup). The template's
                -- AttackMod goes back to 1.0, so each pull deals 1 before the player's and the enemy's modifiers (ASSUMED: shown
                -- as 1; a lightning-resistant enemy may round to 0 and show "Ineffective" again).
                name = "ionized_hit",
                source = IMPLOSION_PROGRAM, expect_id = 1156490684, expect_words = 169,
                checks = {
                    { word = 109, value = 11 }, { word = 110, value = HANDLE + 17 },   -- iconst $#17 Damage::value
                    { word = 123, value = 11 }, { word = 124, value = HANDLE + 6 },    -- iconst $#6 AttackMod::value
                    { word = 136, value = 19 }, { word = 138, value = 2957839994 },    -- ecall applyDamage
                },
                vars = {
                    -- impact.DamageSetup, 13 x 4 bytes (Cut, Pierce, Blunt, Fire, Ice, Fog, Lightning, Healing, Poison, Wood,
                    -- Stone, Metal, Explosion; 10dd2d55's $#18-$#30 offsets): Lightning (+24) = 1.0
                    { "onedmg", "impact.DamageSetup", hex = string.rep("00", 24) .. "0000803f" .. string.rep("00", 24) },
                },
                replace = {
                    { word = 110, value = "$onedmg" },
                },
            },
            {
                -- every Chain Lightning variant (T2 lvl 10
                -- Eternal and lvl 12; T5 lvl 28 Eternal; T7 lvl 45 Eternal and lvl 47; dumper ammo.jsonl) spawns one of two vanilla
                -- templates on each enemy it reaches, both running 1704a6f1 (20 + 1.5 x INT stamina damage, a stun hit at 0). Our
                -- copy applies Lightning (M.code: the node owned, an enemy, the element blocker) right after the program found the
                -- enemy (word 30: $#6 = GetEntityParent::hitEntityId, $#8 = GetRoot, the caster), before its own early halt on an
                -- enemy without stamina. Its damage setup (for Static Poison's ticks): the spell's Damage config 1921402148 (the
                -- arrows' $#6), read through the hierarchy (ASSUMED: the template sits under the spell's attack; zero ticks on a
                -- Chain-Lightning-made Static Poison would mean it does not).
                name = "chain_shock",
                source = CHAIN_STAMINA_PROGRAM, expect_id = 1448223417, expect_words = 212,
                checks = {
                    { word = 26, value = 19 },                                     -- ecall getEntityParent
                    { word = 29, value = 27 },                                     -- pop
                    { word = 30, value = 11 }, { word = 31, value = HANDLE + 5 },  -- iconst $#5 GetLokcedTarget::targetId
                    { word = 0, value = 11 }, { word = 1, value = HANDLE + 8 },     -- iconst $#8 GetRoot::entityId
                    { word = 24, value = 11 }, { word = 25, value = HANDLE + 6 },  -- iconst $#6 GetEntityParent::hitEntityId
                },
                vars = concat({ { "cdmg", "impact.DamageSetup", config = DAMAGE_CONFIG } }, elemental.vars(LIGHTNING)),
                splices = { { at = 30, code = elemental.code(LIGHTNING,
                    { target = "$#6", root = "$#8", damage = "$cdmg", done = "el_done" }) } },
                retarget_templates = {
                    { guid = "9ffd6c8a-d937-4be9-8d57-81461e3a3236", name = "Player_Spell_ChainLightningT2_ApplyStaminaDamage" },
                    { guid = "fb5e883d-0afe-4f1a-8bb4-1861274651f3", name = "Player_Spell_ChainLightningT5_ApplyStaminaDamage" },
                },
            },
            {
                -- Static Poison's damage over time, a copy of Vile Poison's tick (skills/elemental_poison.lua "vile_tick"): always
                -- the branch that credits the player, STATIC_RATE_HEX of the damage setup per tick, every 1 s (the vanilla wait; the
                -- buff has no wait config), no weapon category. At each tick (word 103, before its damage): a small lightning visual
                -- at the enemy (also once when the buff starts); each tick's amounts are that share rounded up per damage type
                -- (ceil_code), dealt at AttackMod 1.0.
                name = "static_tick",
                source = POISON_TICK, expect_id = 492488320, expect_words = 196,
                checks = {
                    { word = 0, value = 22 }, { word = 1, value = HANDLE + 28 },   -- gload $WaitTime2 (1 s): the tick loop's wait
                    { word = 29, value = 11 }, { word = 30, value = HANDLE + 0 }, -- iconst $#0 GetDefaultTarget (the enemy)
                    { word = 14, value = HANDLE + 29 }, { word = 20, value = HANDLE + 29 },   -- getSelf -> $#29 (also copied at word 0)
                    { word = 22, value = HANDLE + 32 }, { word = 24, value = HANDLE + 0 },    -- getLockedTarget($#0, type $#32, $#29)
                    { word = 97, value = 9 }, { word = 98, value = 103 },        -- brt L103 (Venom Mastery owned)
                    { word = 99, value = 8 }, { word = 100, value = 149 },       -- br L149 (not owned)
                    { word = 103, value = 12 },
                    { word = 127, value = 11 }, { word = 128, value = HANDLE + 19 },   -- iconst $AttackMod_Skill
                    { word = 140, value = 19 }, { word = 142, value = 2957839994 },    -- ecall applyDamage
                    { word = 145, value = 8 }, { word = 146, value = 0 },              -- br L0: the next wait
                },
                vars = concat({
                    { "rate", "float32", hex = STATIC_RATE_HEX },
                    { "xpos", "float3" },
                    { "brk", "bool", u8 = 0 },    -- breakImpactHierarchy: no (root = the player)
                    { "lvl", "bool", u8 = 1 },    -- copyParentLevel
                    { "fac", "bool", u8 = 0 },    -- copyParentFaction: no (the parent sits on an enemy; the patch checks enemies)
                    { "zap", "ecs.TemplateReference", guid = ZAP_VFX },
                    -- the visual: despawn-linked to this buff (its dumped data shows no LifeTime; ASSUMED: the link ends it with the buff)
                    { "zdesp", "bool", u8 = 1 },
                    { "etr", "WorldTransform" },
                    { "ztr", "WorldTransform" },
                    { "lift", "float3", hex = "000000000000803f00000000" },   -- (0, 1, 0): feet to body (Cleave's LIFT)
                    -- AttackMod 1.0 (the share is in the rounded amounts, ceil_code)
                    { "full", "float32", hex = "0000803f" },
                    -- the zap once when the buff starts (word 0 is also the loop's return point)
                    { "zfirst", "bool" },
                }, ceil_vars()),
                set_data = {
                    -- the tick's weapon category: the explosive arrow's chain blast (its small explosion; cleared, as Maim's Rend)
                    { offset = 160, expect = "8e9132383ed0c8439230eb35bc366107", hex = "00000000000000000000000000000000" },
                },
                replace = {
                    { word = 100, value = 103 },     -- always the branch with attacker = getRoot (the player)
                    { word = 128, value = "$full" }, -- 1.0, the share rounded up is in the amounts
                },
                splices = {
                    -- the first application plays the flash (feedback when many enemies get it at once): before the first wait, once (the loop's `br L0` comes back here), find the
                    -- enemy as words 13-28 do (getSelf, getLockedTarget) and spawn the zap
                    { at = 0, code = concat({
                        { "gload", "$zfirst" }, { "brt", "z_done" },
                        { "iconst1" }, { "gstore", "$zfirst" },
                        { "ecall", "getSelf", "$#29" }, { "pop" },
                        { "ecall", "getLockedTarget", "$#0", "$#32", "$#29" }, { "pop" },
                    }, zap_code(), { "z_done:" }) },
                    { at = 103, code = concat(zap_code(), ceil_code()) },
                },
            },
            {
                -- the spread (template "spread"), built as the Fire + Ice blast cell (skills/elemental_fire.lua
                -- "fuse_blast"): each collision's root ($#8), living, an enemy, without Static Poison yet -> Static Poison
                -- (look + drain, and the ticks from the hand-off below; spawned by a tick buff, Damage1 and config 2962365552 would be
                -- empty: the targets tick 0, a buff's damage reaches no child); never damage (straight to the next collision, @221).
                name = "static_spread",
                source = EXPLOSION_PROGRAM, expect_id = 2048003816, expect_words = 291,
                checks = {
                    { word = 13, value = 11 }, { word = 14, value = HANDLE + 29 },    -- iconst $#29 GetRoot::entityId
                    { word = 18, value = 27 },                                          -- pop (getRoot's result): the insert point
                    { word = 210, value = 11 }, { word = 211, value = HANDLE + 26 },  -- iconst $#26 otherEntity
                    { word = 216, value = 19 }, { word = 218, value = 2957839994 },     -- ecall applyDamage
                    { word = 172, value = 12 },                                         -- iconst0 (applyDamage's arguments)
                    { word = 221, value = 8 }, { word = 222, value = 112 },             -- br @112: the next collision
                },
                -- Static Poison from the dealt damage, as Explosion: spawned by the Flameborn Skills
                -- hit watcher (lib/hit_watcher.lua; root = the player), not by the hit's program, so there is no hit setup; once
                -- after getRoot it reads the dealt damage from the hand-off (fetchAttribute on $#29) and builds the targets' setup:
                -- Explosion = that damage
                vars = {
                    { "slot", "AttributeReference", guid = require("lib.hit_watcher").SLOT },
                    { "got", "float32" }, { "gi", "sint32" },
                    { "one", "float32", hex = "0000803f" },
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
                    { "sset", "impact.DamageSetup" },
                    { "dead", "actor.StateFlag", u8 = 7 },
                    { "enemy", "FactionMask", hex = ENEMY_MASK },
                    { "static", "BuffTypeReference", guid = STATIC_GUID },
                    { "sdot", "BuffTypeReference", guid = STATIC_DOT_GUID },
                    { "slife", "Time", ns = elemental.STATIC_NS },
                    { "dlife", "Time", ns = elemental.STATIC_TICK_NS },
                },
                insert = { at = 19, code = {
                    { "ecall", "fetchAttribute", "$got", "$slot", "$#29" }, { "pop" },
                    { "ecall", "mul", "$gi", "$mulop", "$got", "$one" }, { "pop" },   -- float -> the integer Explosion slot
                    { "ecall", "createDamageSetup", "$sset", "_", "_", "_", "_", "_", "_", "_", "_", "_", "_", "_", "_", "$gi" }, { "pop" },
                } },
                splices = { { at = 172, code = {
                    { "ecall", "isInState", "$dead", "$#8" }, { "brt", "@221" },
                    { "ecall", "hasFaction", "$enemy", "$#8", "_" }, { "brf", "@221" },
                    { "ecall", "hasBuff", "$static", "$#8" }, { "brt", "@221" },
                    { "ecall", "applyBuff", "$static", "$#8", "_", "_", "$slife" }, { "pop" },
                    { "ecall", "applyBuff", "$sdot", "$#8", "$sset", "_", "$dlife" }, { "pop" },
                    { "br", "@221" },
                } } },
            },
        },
        templates = {
            -- Static Poison's spread (lib/elemental_effects.lua M.SPREAD), a copy of the echo (as the Arrow Burst
            -- cells): SPREAD_RADIUS, no visual
            { name = "spread", source = ECHO_TEMPLATE,
                expect_name = "Explosion_Player_Arrow_Explosive_SKILL_Secondary_ChainReaction",
                program_patch = "static_spread",
                set = {
                    { component = "keen::ecs::ColliderResourceComponent",
                        path = "colliders[1].dataArray[1].value.shape.radius", value = SPREAD_RADIUS },
                    { component = "keen::ecs::VfxComponentResource", path = "vfx", value = ZERO_GUID, optional = true },
                } },
            -- Ionized's pull (lib/elemental_effects.lua M.IONIZED, mix "ionized"), a copy of the wand
            -- special attack's Lightning implosion, its own program 10dd2d55 kept: every 0.5 s (its Interval default) for its 2 s
            -- life it hits each enemy of its root in its collider (2 m; a second collider 2.6 m) with push-back PullNormal (-8,
            -- toward its centre), hit reaction Medium; its visual 05cb2c93 and sounds kept (dumper chase, OBSERVED;
            -- docs/mechanics/hits-and-reactions.md "A pull is a negative push-back"). Its configs (simple, in order): ignoreConcec,
            -- NoiseRange 7.2, PushBackStrength, hitReactionType, AttackMod 0.75, AttackCategory, WeaponCategory 13ebbbb7 (the
            -- wand's), CanBeBlocked. No damage setup of its own: spawned with the hit's hierarchy (the mixes' spawn) it would take the
            -- triggering hit's, so the program gets its own 1-damage setup (patch "ionized_hit").
            { name = "ionized", source = WAND_IMPLOSION, expect_name = "Explosion_Player_SpecialAbility_Wand_Implosion_Lightning",
                program_patch = "ionized_hit",   -- 1 lightning damage per pull
                set = {
                    -- AttackMod 1.0 (with 0: no damage, "Ineffective" on every pull)
                    { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[5].value.value",
                        expect = 0.75, value = 1.0 },
                    -- half the pull, for 6 s (the pull VERIFIED): PushBackStrength (config 3) PullNormal (-8) -> PullSmall (-5), the nearest
                    -- to half (the enum has no -4; docs/data/enums.md). Written by its name, the first enum write of a template
                    -- set: optional, so a refused write logs "not set" and keeps PullNormal.
                    { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[3].value.value",
                        expect = "PullNormal", value = "PullSmall", optional = true },
                    -- life 2 s -> 6 s: 12 pulls at its 0.5 s interval (the visual is the entity's own: ASSUMED it keeps playing)
                    { component = "keen::ecs::LifeTime", path = "lifeTime.value", value = IONIZED_NS },
                    -- hitReactionType (config 4) Medium -> Light, so 12 pulls
                    -- do not stagger-lock the group (the reaction and the push are separate values of the hit;
                    -- docs/mechanics/hits-and-reactions.md). By name, optional, as PushBackStrength above.
                    { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[4].value.value",
                        expect = "Medium", value = "Light", optional = true },
                    -- reach 3 m: both spheres of its one collider (2 m and
                    -- 2.6 m, both checkAgainst Combat; which one the program's hits use is not known) -> 3 m
                    { component = "keen::ecs::ColliderResourceComponent",
                        path = "colliders[1].dataArray[1].value.shape.radius", value = IONIZED_RADIUS },
                    { component = "keen::ecs::ColliderResourceComponent",
                        path = "colliders[1].dataArray[2].value.shape.radius", value = IONIZED_RADIUS },
                } },
            -- the tick's lightning flash, Chain Lightning's charge visual on a copy of the powder ball's blast that
            -- runs nothing (Thermal Shock's "fuse_powder", VERIFIED there); its sound cleared (one bang a second), the visual's
            -- parameter word 1 = 1 as the cast sequence plays it (optional: the copy may have no parameter component)
            { name = "zap", source = POWDER_BLAST, expect_name = "Explosion_Player_Tool_TNT_T1",
                program = ids.guid_for("elemental_fire:visual_idle"),
                set = {
                    { component = "keen::ecs::VfxComponentResource", path = "vfx",
                        expect = POWDER_VFX, value = CHARGE_VFX, optional = true },
                    { component = "keen::ecs::VfxParametersTemplateComponent", path = "parameters.data[1]",
                        value = 1, optional = true },
                    { component = "keen::ecs::AudioResourceComponent", path = "soundContainer",
                        value = ZERO_GUID, optional = true },
                } },
        },
        extra_buffs = {
            {
                name = "drain",   -- lib/elemental_effects.lua Lightning `debuff` (what the Static Poison mix looks for)
                base_id = HIDDEN_DEBUFF_BASE,
                slot = "Debuff",
                -- shown, with the user's electrified.png (64x64)
                name_text = "Electrified",
                description = "Loses stamina every second.",
                lifetime_ns = elemental.ELECTRIFIED_NS,
                hidden = false,
                hide_duration = false,
                saved = false,
                program_own = "drain_tick",
                configs = {},
                icon_file = "assets/icons/electrified.png", icon_width = 64, icon_height = 64,
                color = 4294967295,           -- white: no tint; the status row skips a buff with color 0
            },
            {
                -- Static Poison (the mix marker), the vanilla poison look, the 4 % drain
                name = "static",
                base_id = POISON_ARROW_DEBUFF,
                effects_from = "base",        -- the poison look on the enemy
                slot = "Debuff",
                name_text = "Static Poison",
                description = "Takes poison damage and loses stamina every second; hitting it spreads it to enemies nearby.",
                lifetime_ns = elemental.STATIC_NS,
                hide_duration = false,
                saved = false,
                program_own = "static_drain",
                configs = {},
                icon_file = "assets/icons/static_poison.png", icon_width = 64, icon_height = 64,
                color = 4294967295,
            },
            {
                -- Static Poison's ticks (and spread), as Vile Poison's "vile_dot"
                name = "static_dot",
                base_id = POISON_BUFF,
                slot = "Debuff",
                hidden = true,
                apply_type = "Replace",       -- a new hit brings its own damage setup
                name_text = "Static Poison (damage)",
                description = "Takes poison damage every second.",
                lifetime_ns = elemental.STATIC_TICK_NS,
                saved = false,
                program_own = "static_tick",
                -- the damage arrives through applyBuff; the tick spawns the poison arrow's tufts
                configs = { { from_buff = POISON_ARROW_DEBUFF, same = true, config_id = TICK_VISUAL_CONFIG } },
            },
            -- Static Poison's "ticks pending" marker (lib/elemental_effects.lua M.SP_PENDING), hidden, 0.5 s, made like
            -- the element blocker; the hit watcher uses it up and applies the ticks from the forming hit's dealt damage
            (function()
                local b = require("lib.arrow_burst_code").marker_buff()
                b.name = "sp_pending"
                b.name_text = "Static Poison pending"
                b.description = "Lightning and poison just met here; the ticks follow the hit."
                b.lifetime_ns = elemental.PENDING_NS
                return b
            end)(),
            {
                -- Static Shell (lib/elemental_effects.lua "static_shell", `to_root`: on the player). Base: the Gem of
                -- Armoring's "Shielded" (its icon and chest visual); our own program. One at a time (ResetTime: a new
                -- Static Shell while one is on only renews it), no time limit shown (24 h, the countdown hidden), not saved,
                -- gone on death (default)
                name = "static_shell",
                base_id = SHIELDED_BUFF,
                effects_from = "base",
                -- the chest visual's three colour words (Shielded: 0xFF9EE1FF, 0xFF1572FF, 0xFFFF3434; word 4 = 0.2 kept), written

                -- 0xAABBGGRR (VERIFIED; docs/mechanics/buffs-and-attributes.md): #RRGGBB is 0xFF BB GG RR. Word 3 colours a periodic

                -- pulse of the whole effect. White, #9188cf (0xFFCF8891), #77cee6 (0xFFE6CE77).
                effects_params = { [1] = { [1] = 0xFFFFFFFF, [2] = 0xFFCF8891, [3] = 0xFFE6CE77 } },
                slot = "Buff",
                name_text = "Static Shell",
                description = "The next hit you take deals no physical or magical damage. Poison still gets through.",
                lifetime_ns = elemental.SHIELD_NS,
                apply_type = "ResetTime",
                hide_duration = true,
                saved = false,
                program_own = "static_shell_shield",
                configs = {},
            },
        },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                -- idles: the spread runs in the hits' own programs
                vars = {},
                code = { "idle:", { "rvm" }, { "br", "idle" }, { "halt" } },
                shutdown = { { "halt" } },
            },
        },
    },
}
