-- Pyromancy (Ranger node; elemental school, Fire). A hit with an eternal fire arrow (any tier), any Fire Bolt or any Fire
-- Ball puts "Scorched" on the enemy for 8 s: 0.10 of the hit's DEALT damage per second as Explosion (8 ticks, 80 % of the
-- hit; the first tick at once), rounded up, through the Flameborn Skills hit watcher (as Vile Poison), credited to the player,
-- with the vanilla body fire. Each tick also burns every other non-Scorched enemy within 2.5 m for half the tick (5 % of the
-- hit): it sets the hand-off Movement_Custom on the player and spawns the invisible burn blast "burn" (neighbour_code). A
-- Scorched enemy drops a trail of fire (the look only). An Arrow Burst from an eternal fire arrow carries Scorched to every
-- enemy it hits (the fire row of the burst grid, lib/arrow_burst_code.lua). Mixes (lib/elemental_effects.lua M.MIXES):
-- Fire + Poison explodes ("blast": 50 % of the forming hit's dealt damage as fire to every enemy within 3 m); Fire + Ice
-- puts Thermal Shock on the enemy ("fuse": 50 % slow and body flames for 3 s, then a frost explosion with 100 % of the
-- forming hit's dealt damage to every enemy within 3 m, which also applies Encrusted in Frost).
-- Docs: docs/flameborn-skills/skills/elemental-effects.md
-- All data, no DLL or Lua at runtime:
--   * node: a clone of Echoing Explosives (530860338) used as a flag; id_guid so the programs can check it. It hosts the Better
--     Skills hit watcher's buff and program (lib/hit_watcher.lua M.HOST).
--   * where it applies (lib/elemental_effects.lua M.code, element "fire"): Arrow Burst's copy "shot_fire" of c0a8231a (the three
--     eternal fire arrows) and the burst grid's fire row; here: patch "firebolt" (a copy of c0a8231a on the Fire Bolt projectile
--     cd8017eb, element code only: spells get no burst and no Point Blank / Artillery) and patch "fireball" (a copy of the
--     generic explosion 80a2448f on the 14 Fire Ball explosions, element code at word 229, as Venomancy's Acid Bite).
--   * Scorched = one record "scorched": the vanilla burning debuff 635603050 (its fire look; apply type Replace: a new hit
--     brings its own setup) running patch "scorch_tick", a copy of the poison tick f10ff30e (as Vile Poison's): always the
--     branch that credits the player (getRoot of the buff = the applier), AttackMod 1.0, each tick 0.10 of its setup rounded up
--     (lib/tick_ceil.lua; the setup = Explosion of the hit's dealt damage, handed over by the hit watcher). Its per-tick spawn
--     (SpawnEntityOnTick, vanilla: the poison puffs) is the trail template, at the enemy's feet, with copyParentFaction cleared
--     (spawned from an enemy it would take the enemy's faction).
--   * the trail: template "trail", a copy of Zone_Player_Grenade_Fire (as Consecrated Ground's), 1.5 m, 3 s, running patch
--     "trail_zone" (47746ed5), which skips its applyBuffs: the look only. The buff "trail_burn" and its program
--     "trail_burn_tick" are still built but no longer applied.
-- Icon: assets/icons/scorched.png (the user's ele_burning.png padded to 64x64).
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local ids = require("lib.ids")
local elemental = require("lib.elemental_effects")
-- the Flameborn Skills hit watcher; Pyromancy hosts its buff and program (lib/hit_watcher.lua M.HOST)
local hit_watcher = require("lib.hit_watcher")
local tick_ceil = require("lib.tick_ceil")   -- Scorched's share, rounded up

local ECHOING_EXPLOSIVES = 530860338
local BURN_BUFF = 635603050                                      -- d935a5ca, the incendiary ball's burning debuff
local BURN_PROGRAM = "c89da6d4-182a-4f49-9d4e-c1184f9d7017"
local POISON_ARROW_DEBUFF = 3610110573                           -- has the tick's SpawnEntityOnTick config (a template entry)
local POISON_TICK = "f10ff30e-bfb3-42e6-96b6-7ec1784421f0"
local TICK_SPAWN_CONFIG = 2838407102                             -- SpawnEntityOnTick
local ARROW_PROGRAM = "c0a8231a-f87f-467c-ad9d-6d4fe93ecda7"
local EXPLOSION_PROGRAM = "80a2448f-945c-45f6-8fce-9b09ed61620c"
local ZONE_PROGRAM = "47746ed5-c7ab-4835-850b-0dc02b1665b7"
local FIRE_ZONE = "db90c8c5-d23a-499f-873f-bac1db5ebbe6"         -- Zone_Player_Grenade_Fire
local MAGIC_MOD = "92f40832-6ae3-4bc2-b514-6dcc904eb25c"         -- MagicDamageMod (real GUID)
local FIRE_MOD = "2c6e590c-c3e2-4c90-b7a2-d8d81855ade4"          -- MagicDamageMod_Magical_Fire (real GUID)
local RANGED_MOD = "63262131-9a59-4766-a1be-19bd5c0e81f7"        -- RangedDamageMod (real GUID; docs/data/attributes.md); the Fire + Ice blast's formula
local INTELLIGENCE = "461946f8-b443-4dec-8dfd-3f2b63e38a60"      -- sint32, the attribute points (skills/spellblade.lua)
local DEXTERITY = "bd5f7882-499c-48c7-8494-603c38940d21"         -- sint32 (skills/elemental_lightning.lua)
local POWDER_BLAST = "3ed869e3-c65b-4751-98da-4ce3c6242bac"     -- Explosion_Player_Tool_TNT_T1, the explosive powder ball's blast
-- Fire + Poison's blast. applyDamage's canCrit (a balancing lever) for the Fire + Poison
-- blast. false: it never crits (the dealt damage already holds the triggering hit's crit); true: it rolls the player's general
-- crit chance (AoE only: no Ranged / Magic adders). docs/mechanics/hits-and-reactions.md, "Crits: chance, roll and the canCrit
-- argument"; Open issue 34.
local BLAST_CAN_CRIT = false
local BLAST_RADIUS = 3                                         -- 3 m
local BLAST_MUL_HEX = "0000003f"                                 -- 0.5f: the blast's share of the raw dealt damage the hit watcher publishes (patch "blast")
-- Blast visual: smaller than the powder ball's (less clutter). The powder ball's visual (50899bbd) has no parameter words (no
-- VfxParametersTemplateComponent), and scaling the template's transform does not change it. So the visual is the explosive
-- arrow's chain reaction visual 166a6211 (VfxComponentResource of a1954727, chase.jsonl), a smaller vanilla blast.
local POWDER_VFX = "50899bbd-9399-4387-b85b-ce4786f4af97"
local CHAIN_VFX = "166a6211-1ce4-4568-9061-8d12d2b268fc"
-- Fire + Ice's delayed blast (lib/elemental_effects.lua M.MIXES "fire_ice"): a copy of an ice bolt explosion (docs/mechanics/area-hits.md,
-- "The ice bolt's explosion": its visual and sound on destroy, 0.5 s kept), FUSE_RADIUS
-- tier 7's explosion, for the bigger visual. The visual does not grow with the tier: tiers 1-3 use 2043c00e, 4-7 the larger
-- 9c0afc1d, the same parameters within each (dumper chase)
local ICE_BOLT_7_BLAST = "49a34afa-2c18-4441-899c-b8586628b167"  -- Explosion_Player_Spell_IceBolt_7 (r 2.8, visual 9c0afc1d)
local FUSE_RADIUS = 3                                         -- 3 m
local FX_TICK_NS = 1000000000                                    -- the fuse re-applies the body flames every second
local FUSE_BASE_HEX = "0000c842"                                  -- 100.0f: the fallback formula's base (a fuse without a hit)
local FROST_SLOW_BUFF = 1599942492                                -- the frost look (Cryomancy's base)
local FROST_SLOW_PROGRAM = "7273aee2-4f34-4993-a90f-b3179f1ce26b"   -- the Frost slow (Cryomancy, Maimed)
local FLOAT_CONFIG_BUFF = 2886977219                             -- a buff whose first config is a float (typed template)
local MOVEMENT_MOD_CONFIG = 1708414365                           -- 7273aee2's MovementMod (Add on Movement_Mod)
local FUSE_SLOW = -0.5                                           -- a 50 % slow
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local ZERO_GUID = "00000000-0000-0000-0000-000000000000"
local HANDLE = 4294901760
local BASE_HEX = "00002041"                                       -- 10.0f: the flat burn per second (damage_code; the unused trail burn)
local ONE_HEX = "0000803f"                                        -- 1.0f
-- Scorched ticks 0.10 of the hit's dealt damage (8 ticks: 80 % of the hit), rounded up
local SCORCH_RATE_HEX = "cdcccc3d"                               -- 0.10f
local TRAIL_RADIUS = 1.5                                         -- 1.5 m (the grenade's 2 m)
local TRAIL_VFX_RADIUS_BITS = 1061158912                         -- 0.75 as float bits (0x3F400000), the visual's radius word (half the burn radius looks right)
-- the trail's visual, read at build time from the Gem of Meteoric Descent's own fire trail (a player item: its assets are
-- loaded; an enemy's visual such as the Ancient Construct's ea857309 shows the engine's purple placeholder sphere)
local GEM_TRAIL = "5f8755f3-f632-4060-94dd-0329b8dba8f7"   -- Zone_Player_WeaponGem_MeteoricDescent_Trail
local TRAIL_NS = 3 * 1000000000                                   -- one patch lasts 3 s (one spawned per tick, 1 s)
local TRAIL_GUID = ids.guid_for("elemental_fire:trail:template")
local TRAIL_BURN_GUID = ids.guid_for("elemental_fire:trail_burn:buff")

local FIRE = assert(elemental.by_name("fire"), "elemental_fire: no fire element")
local SCORCHED = FIRE.debuff

-- fetch the two mods of `root` and write base x magic x fire into `out` (a float variable)
local function damage_code(out, root)
    return {
        { "ecall", "fetchAttribute", "$mdm", "$mdmattr", root }, { "pop" },
        { "ecall", "fetchAttribute", "$fdm", "$fdmattr", root }, { "pop" },
        { "ecall", "mul", out, "$mulop", "$base", "$mdm" }, { "pop" },
        { "ecall", "mul", out, "$mulop", out, "$fdm" }, { "pop" },
    }
end
-- A program's config values resolve up its
-- impact hierarchy, and the Fire Ball explosion above Scorched has the same config ids for the damage setup and the weapon category,
-- so our ticks took ITS setup (102 fire x 0.5 = 51) and its staff category (and an arrow's lightning slot: the one 21 Fire+Lightning
-- tick; trail ticks of 51 instead of 5). So each tick writes its whole setup: the 13 float slots from `first` (Cut ... Explosion), all 0 but Fire (`fire`).
-- Thermal Shock's fallback formula (a flat base that scales, the bonuses added once): out = base x (1 + 0.05 x (INT + DEX)) x (1 + (Magic - 1) + (Ranged - 1)
-- + (Fire - 1)), read from `root` (the player). One Fire stat sits in all three families (docs/mechanics/hits-and-reactions.md,
-- "One element stat, three copies"), so it is read once (the Magic copy); the hit's category is AoE alone, so the game adds
-- nothing on top. Rangers raise it with DEX and Ranged damage, mages with INT and Magic damage.
local function thermal_damage_code(out, root)
    return {
        { "ecall", "fetchAttribute", "$int", "$intattr", root }, { "pop" },
        { "ecall", "fetchAttribute", "$dex", "$dexattr", root }, { "pop" },
        { "ecall", "fetchAttribute", "$mdm", "$mdmattr", root }, { "pop" },
        { "ecall", "fetchAttribute", "$rdm", "$rdmattr", root }, { "pop" },
        { "ecall", "fetchAttribute", "$fdm", "$fdmattr", root }, { "pop" },
        -- stat factor sf = 1 + 0.05 x INT + 0.05 x DEX
        { "ecall", "mul", "$sf", "$mulop", "$int", "$perpt" }, { "pop" },
        { "ecall", "mul", "$t", "$mulop", "$dex", "$perpt" }, { "pop" },
        { "ecall", "add", "$sf", "$addop", "$sf", "$t" }, { "pop" },
        { "ecall", "add", "$sf", "$addop", "$sf", "$one" }, { "pop" },
        -- bonus factor bf = Magic + Ranged + Fire - 2
        { "ecall", "add", "$bf", "$addop", "$mdm", "$rdm" }, { "pop" },
        { "ecall", "add", "$bf", "$addop", "$bf", "$fdm" }, { "pop" },
        { "ecall", "add", "$bf", "$subop", "$bf", "$two" }, { "pop" },
        { "ecall", "mul", out, "$mulop", "$base", "$sf" }, { "pop" },
        { "ecall", "mul", out, "$mulop", out, "$bf" }, { "pop" },
    }
end
-- `flat`: Fire = $base alone, no mods read (a hit with the Magic category lets the game add them); a function instead gives
-- the Fire slot its own formula (thermal_damage_code, the Fire + Ice blast).
local function own_setup_code(first, fire, root, flat)
    local c = {}
    for v = first, first + 12 do
        if v ~= fire then c[#c + 1] = { "gload", "$zero" }; c[#c + 1] = { "gstore", "$#" .. v } end
    end
    if type(flat) == "function" then   -- an own formula (the Fire + Ice blast, thermal_damage_code)
        for _, x in ipairs(flat("$#" .. fire, root)) do c[#c + 1] = x end
        return c
    end
    if flat then
        c[#c + 1] = { "gload", "$base" }; c[#c + 1] = { "gstore", "$#" .. fire }
        return c
    end
    for _, x in ipairs(damage_code("$#" .. fire, root)) do c[#c + 1] = x end
    return c
end
-- The body fire (without it a Scorched enemy shows no flames). The vanilla burn (c89da6d4, words
-- 90-163) applies one of three size buffs by the enemy's size tag, for its tick time + 50 ms, every tick; Scorched's tick does the
-- same (GUIDs from c89da6d4's data, variables 6-11), for 1.1 s (one tick + margin).
local SIZE_FX = {
    { tag = "bace9b1a-67bc-4fbb-aa3d-52228667f66d", fx = "d2e5af98-7e40-4c3e-b526-08fe1c8b7221" },   -- Small -> Small_BurnVFX
    { tag = "09735339-4997-4adf-b66f-8d20624e62da", fx = "38cbfaa4-fa5a-4b61-ab66-384ce8750543" },   -- Medium
    { tag = "c3679233-f9a5-4228-8c89-6b88a13a017a", fx = "d83736ee-55e0-43f0-8299-be99faa6bdce" },   -- Large
}
local BODY_FX_NS = 1100000000
local function body_fx_vars()
    local v = { { "fx_t", "Time", ns = BODY_FX_NS } }
    for i, s in ipairs(SIZE_FX) do
        v[#v + 1] = { "fx_tag" .. i, "ecs.EntityTagReference", guid = s.tag }
        v[#v + 1] = { "fx_buff" .. i, "BuffTypeReference", guid = s.fx }
    end
    return v
end
-- `pre`: a label prefix, so the code can run twice in one program (default "fx")
local function body_fx_code(target, pre)
    pre = pre or "fx"
    local c = {}
    for i in ipairs(SIZE_FX) do
        c[#c + 1] = { "ecall", "hasEntityTag", target, "$fx_tag" .. i }
        c[#c + 1] = { "brf", pre .. "_n" .. i }
        c[#c + 1] = { "ecall", "applyBuff", "$fx_buff" .. i, target, "_", "_", "$fx_t" }
        c[#c + 1] = { "pop" }
        c[#c + 1] = { "br", pre .. "_done" }
        c[#c + 1] = pre .. "_n" .. i .. ":"
    end
    c[#c + 1] = pre .. "_done:"
    return c
end
local function damage_vars()
    return {
        { "zero", "float32" },
        { "base", "float32", hex = BASE_HEX },
        { "mdmattr", "AttributeReference", guid = MAGIC_MOD },
        { "fdmattr", "AttributeReference", guid = FIRE_MOD },
        { "mdm", "float32" },
        { "fdm", "float32" },
        { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },   -- 2 = Mul
    }
end
local function concat(...)
    local out = {}
    for _, t in ipairs({ ... }) do for _, x in ipairs(t) do out[#out + 1] = x end end
    return out
end

-- Scorched's burn as a blast. Each tick, after its own damage, it SETS the
-- hand-off `Movement_Custom` on the player (BURN_SLOT; the native setAttribute: the last write wins, so burning enemies never add
-- their values up, docs/mechanics/buffs-and-attributes.md Research log 2026-12-11) to half the tick (5 % of the hit), rounded
-- up, and spawns template "burn" at its enemy: an invisible 2.5 m blast (patch "burn_blast") that reads the hand-off and hits
-- every enemy in it that is not Scorched (the burning one included) as an Other hit (the hit watcher ignores it). The hit watcher
-- keeps `Movement_Flee` (the spread, the Fire + Poison blast): separate mailboxes. Left: two ticks within the blast's read delay
-- (later than one frame, docs/mechanics/impact-programs.md) share the latest value.
-- Not a range query from the tick: it missed enemies and burned the Scorched one through its body parts (open issue 35).
local BURN_RADIUS = 2.5                                          -- 2.5 m
local NEIGHBOUR_SHARE_HEX = "0000003f"                           -- 0.5f of the tick: 5 % of the hit
local BURN_SLOT = "612d5342-7474-2d72-666e-7660f9000ee2"         -- Movement_Custom (constructed GUID; 0 on the player, unused)
-- Thermal Shock's hand-off (fuse_boom -> fuse_blast): FishingEndurance_Multiplier (constructed GUID; 0 on the
-- player, no game data names it; docs/mechanics/buffs-and-attributes.md Research log 2026-12-12). Its own mailbox: no cross-talk
-- with the burn (BURN_SLOT) or the hit watcher (Movement_Flee).
local FUSE_SLOT = "612d5342-7474-2d72-666e-766bad009431"
local BURN_TEMPLATE = ids.guid_for("elemental_fire:burn:template")
local function neighbour_vars()
    return {
        { "nshare", "float32", hex = NEIGHBOUR_SHARE_HEX },
        { "nf", "float32" }, { "ni", "sint32" }, { "nval", "float32" },
        { "nslot", "AttributeReference", guid = BURN_SLOT },
        { "ntr", "WorldTransform" },
        { "ntpl", "ecs.TemplateReference", guid = BURN_TEMPLATE },
        { "nfac", "bool", u8 = 1 }, { "nlvl", "bool", u8 = 1 }, { "ndesp", "bool", u8 = 0 },
        { "nbrk", "bool", u8 = 0 },   -- hierarchy kept: the blast's root is the player (it reads the hand-off there)
    }
end
-- after the tick's own damage; uses tick_ceil's $c17 (this tick's Explosion) and its helper variables
local function neighbour_code()
    return {
        -- nothing to share (a Scorched without a setup): no blast
        { "ecall", "equal", "$cltop", "$c17", "$cone" }, { "brt", "nb_done" },
        -- ni = ceil(c17 x 0.5), as a float for the hand-off
        { "ecall", "mul", "$nf", "$cmulop", "$c17", "$nshare" }, { "pop" },
        { "ecall", "add", "$ni", "$caddop", "$nf", "$czero" }, { "pop" },
        { "ecall", "equal", "$cltop", "$ni", "$nf" }, { "brf", "nb_whole" },
        { "ecall", "add", "$ni", "$caddop", "$ni", "$cone" }, { "pop" },
        "nb_whole:",
        { "ecall", "add", "$nval", "$caddop", "$ni", "$czero" }, { "pop" },
        { "ecall", "setAttribute", "$nslot", "$#2", "$nval" }, { "pop" },
        { "ecall", "getTransform", "$ntr", "_", "$#0" }, { "pop" },
        { "ecall", "spawnEntity", "_", "$nbrk", "$ndesp", "$nlvl", "$nfac", "$ntpl", "$ntr", "_", "_", "_", "_", "_", "_" },
        { "pop" },
        "nb_done:",
    }
end

return {
    slug = "elemental_fire",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = ECHOING_EXPLOSIVES, clone_expect = "Echoing Explosives",
        id_guid = true,
        cost = 2, max_level = 0,
        name = { En_Us = "Pyromancy" },
        description = { En_Us = "Pyromancy makes your <b>Eternal Fire Arrows</b> and the <b>Fire Bolt</b> and <b>Fire "
            .. "Ball</b> spells apply <b>Scorched</b> for 8 seconds: the enemy takes <b>10%%</b> of the hit's damage as fire "
            .. "every second, and the flames spread <b>5%%</b> a second to enemies within <b>2.5 m</b>. An <b>Arrow "
            .. "Burst</b> from an Eternal Fire Arrow scorches every enemy it hits.\n\n"
            .. "With the matching skill, Scorched combines with the other elemental debuffs:\n\n"
            .. "<b>Vile Poison</b> (Venomancy): the enemy <b>explodes</b> for <b>50%%</b> of the hit's damage to every enemy "
            .. "within <b>3 m</b>.\n\n"
            .. "<b>Encrusted in Frost</b> (Cryomancy): <b>Thermal Shock</b>: the enemy is <b>50%%</b> slower, and after "
            .. "<b>3 seconds</b> a frost blast deals <b>100%%</b> of the hit's damage to every enemy within <b>3 m</b> and "
            .. "encrusts them in frost.\n\n"
            .. "<b>Electrified</b> (Electromancy): the enemy is <b>ionized</b>: it pulls every enemy within <b>3 m</b> "
            .. "toward it for 6 seconds." },
        -- keeps the Flameborn Skills hit watcher on the player (Fire + Poison's blast; lib/hit_watcher.lua); otherwise the
        -- node is a flag
        program = hit_watcher.node_program(),
        programs = {
            -- the Flameborn Skills hit watcher's program (hosted here, lib/hit_watcher.lua)
            hit_watcher.program(),
            {
                -- the fuse (Fire + Ice). Waits M.FUSE_WAIT_NS, then spawns the blast at the enemy and idles until
                -- the buff ends (3.25 s). Built like Electromancy's drain test (getLockedTarget, the ltime wait: VERIFIED in a buff
                -- program). The spawn as the mixes' (lib/elemental_effects.lua): hierarchy kept (root = the
                -- player, who applied the fuse), but copyParentFaction OFF: the parent is a buff on an enemy
                -- (docs/mechanics/templates-and-summons.md, "Spawning from a debuff on an enemy"); the blast patch hits
                -- enemies only. ASSUMED (first use): a buff program's spawnEntity; the blast without a faction.
                name = "fuse_tick",
                template = PROGRAM_STRUCT,
                source = {
                    vars = concat({
                        { "self", "ecs.EntityId" },
                        { "e", "ecs.EntityId" },
                        { "ttype", "ecs.TargetType" },
                        { "wait", "Time", ns = elemental.FUSE_WAIT_NS },
                        { "next", "Time" },
                        { "xpos", "float3" },
                        { "brk", "bool", u8 = 0 },    -- breakImpactHierarchy: no (root = the player)
                        { "desp", "bool", u8 = 0 },   -- addDespawnLink
                        { "lvl", "bool", u8 = 1 },    -- copyParentLevel
                        { "fac", "bool", u8 = 0 },    -- copyParentFaction: no (the parent sits on an enemy)
                        { "tmpl", "ecs.TemplateReference", guid = elemental.FUSE_BLAST },
                        { "fxtick", "Time", ns = FX_TICK_NS },
                        { "fxnext", "Time" },
                        -- the hidden charge (fuse_dmg) detonates instead when the hit watcher applied it
                        { "charge", "BuffTypeReference", guid = elemental.FUSE_DMG },
                    }, body_fx_vars()),
                    -- Scorched's body fire (the vanilla burn's size buffs) on the fused enemy, as Scorched does it (VERIFIED
                    -- there): 1.1 s every second (one application of 3.25 s is not seen; ASSUMED: one application plays a short burst)
                    code = concat({
                        { "ecall", "getSelf", "$self" }, { "pop" },
                        { "ecall", "getLockedTarget", "$e", "$ttype", "$self" }, { "pop" },
                        { "ltime" }, { "gload", "$wait" }, { "iadd" }, { "gstore", "$next" },
                        "flame:",
                    }, body_fx_code("$e"), {
                        { "ltime" }, { "gload", "$fxtick" }, { "iadd" }, { "gstore", "$fxnext" },
                        "fuse:",
                        { "rvm" },
                        { "gload", "$next" }, { "ltime" }, { "ileq" }, { "brt", "boom" },
                        { "gload", "$fxnext" }, { "ltime" }, { "ileq" }, { "brt", "flame" },
                        { "br", "fuse" },
                        "boom:",
                        -- a fuse formed by a hit carries the charge, which spawns the blast with the hit's damage; only a
                        -- fuse without one (the frozen ground) spawns its own (the stat formula, fuse_blast's fallback)
                        { "ecall", "hasBuff", "$charge", "$e" }, { "brt", "done" },
                        { "ecall", "getTransform", "_", "$xpos", "$e" }, { "pop" },
                        { "ecall", "spawnEntity", "_", "$brk", "$desp", "$lvl", "$fac", "$tmpl", "_", "$xpos",
                            "_", "_", "_", "_", "_" }, { "pop" },
                        "done:",
                        { "rvm" },
                        { "br", "done" },
                        { "halt" },
                    }),
                    shutdown = { { "halt" } },
                },
            },
            {
                -- a program that does nothing, for a copy that only shows (Electromancy's "zap": the powder ball's 80a2448f would
                -- hit and dig its crater)
                name = "visual_idle",
                template = PROGRAM_STRUCT,
                source = {
                    vars = { { "self", "ecs.EntityId" } },
                    code = { "idle:", { "rvm" }, { "br", "idle" }, { "halt" } },
                    shutdown = { { "halt" } },
                },
            },
        },
        patches = {
            {
                -- Scorched's ticks: the vanilla poison tick, always crediting the player, a share of the hit's dealt damage
                -- each tick; its per-tick spawn drops the trail at the enemy's feet
                name = "scorch_tick",
                source = POISON_TICK, expect_id = 492488320, expect_words = 196,
                checks = {
                    { word = 0, value = 22 }, { word = 1, value = HANDLE + 28 },       -- gload $WaitTime2: the wait before a tick
                    { word = 7, value = 9 }, { word = 8, value = 12 },                 -- brt @12 (the deadline passed)
                    { word = 12, value = 27 },                                         -- pop (the deadline)
                    { word = 29, value = 11 }, { word = 30, value = HANDLE + 0 },      -- iconst $#0 GetDefaultTarget (the enemy)
                    { word = 60, value = 12 },                                         -- iconst0: spawnEntity's arguments start
                    { word = 67, value = 11 }, { word = 68, value = HANDLE + 27 },     -- iconst $#27 GetSlot::transform (where)
                    { word = 69, value = 11 }, { word = 70, value = HANDLE + 26 },     -- iconst $#26 SpawnEntityOnTick
                    { word = 80, value = 19 },                                         -- ecall spawnEntity
                    { word = 84, value = 11 }, { word = 85, value = HANDLE + 2 },      -- iconst $#2 getRoot (the applier)
                    { word = 97, value = 9 }, { word = 98, value = 103 },              -- brt L103 (Venom Mastery owned)
                    { word = 99, value = 8 }, { word = 100, value = 149 },             -- br L149 (not owned)
                    { word = 103, value = 12 },
                    { word = 116, value = 11 }, { word = 117, value = HANDLE + 4 },    -- iconst $#4 Damage
                    { word = 127, value = 11 }, { word = 128, value = HANDLE + 19 },   -- iconst $AttackMod_Skill (2.0)
                    { word = 140, value = 19 }, { word = 142, value = 2957839994 },    -- ecall applyDamage
                    { word = 145, value = 8 }, { word = 146, value = 0 },              -- br L0: the next wait
                },
                vars = concat({
                    { "one", "float32", hex = ONE_HEX },
                    { "started", "bool" }, { "yes", "bool", u8 = 1 },   -- the first tick at once
                    { "feet", "WorldTransform" },
                    -- the share of the hit's dealt damage per tick (lib/tick_ceil.lua reads `rate`)
                    { "rate", "float32", hex = SCORCH_RATE_HEX },
                }, tick_ceil.vars(), body_fx_vars(), neighbour_vars()),   -- the neighbour burn
                set_data = {
                    -- no weapon category (the poison tick's is the explosive arrow's chain blast; cleared, as Maim's Rend)
                    { offset = 160, expect = "8e9132383ed0c8439230eb35bc366107", hex = "00000000000000000000000000000000" },
                    -- copyParentFaction off: the trail keeps its own faction, not the enemy's
                    -- (docs/mechanics/templates-and-summons.md "Spawning from a debuff on an enemy")
                    { offset = 480, expect = "01", hex = "00" },
                },
                replace = {
                    { word = 68, value = "$feet" },  -- spawn at the enemy's transform (its feet), not at its body slot 2
                    { word = 100, value = 103 },     -- always the branch with attacker = getRoot (the player)
                    { word = 128, value = "$one" },  -- AttackMod 1.0 (the player branch's vanilla 2.0)
                },
                splices = {
                    -- the first tick comes at once (not after a 1 s delay): the first pass skips the wait
                    -- (words 0-11 push the deadline and loop until it; word 12 pops it, so a 0 is pushed in its place); every
                    -- later pass (br @0 at word 145) waits as vanilla
                    { at = 0, code = {
                        { "gload", "$started" }, { "brt", "wait" },
                        { "gload", "$yes" }, { "gstore", "$started" },
                        { "iconst0" }, { "br", "@12" },
                        "wait:",
                    } },
                    { at = 60, code = { { "ecall", "getTransform", "$feet", "_", "$#0" }, { "pop" } } },
                    -- every tick 0.10 of the buff's setup (Explosion = the hit's dealt damage, from the hit watcher), rounded up
                    -- (lib/tick_ceil.lua, as Vile Poison's). The watcher hands the setup over: applied without one, the slots would
                    -- resolve up the hierarchy (a Fire Ball's)
                    { at = 103, code = concat(body_fx_code("$#0"), tick_ceil.code()) },
                    -- after the tick's damage (word 145 = br @0, the next wait): the neighbour burn (the hand-off and the burn blast)
                    { at = 145, code = neighbour_code() },
                },
            },
            {
                -- Thermal Shock at 100 % of the hit, the fuse kept: the program
                -- of the hidden "fuse_dmg" buff, a copy of the poison tick f10ff30e only for its variables: Explosion $#17 overlays
                -- the buff's setup (lib/tick_ceil.lua; the hit watcher's value, negative). The whole vanilla code is skipped (the
                -- splice at word 0 never falls through). 3 s after the buff starts: FUSE_SLOT on the player (getRoot) := |$#17|
                -- (setAttribute: the last write wins), then the blast "fuse_blast" at the enemy, as "fuse_tick" spawns it
                -- (which then skips its own: it sees this buff). 0.5 s later the hand-off is cleared if it still holds
                -- this fuse's value (a later fuse's stays); not when the enemy died meanwhile (its buffs go): then the value stands
                -- until the next fuse (ASSUMED harmless: the fishing minigame only).
                name = "fuse_boom",
                source = POISON_TICK, expect_id = 492488320, expect_words = 196,
                checks = {
                    { word = 0, value = 22 }, { word = 1, value = HANDLE + 28 },       -- gload $WaitTime2: the program's start
                    { word = 116, value = 11 }, { word = 117, value = HANDLE + 4 },    -- iconst $#4 Damage (the setup $#17 overlays)
                    { word = 145, value = 8 }, { word = 146, value = 0 },              -- br L0
                },
                vars = {
                    { "self", "ecs.EntityId" }, { "e", "ecs.EntityId" }, { "ttype", "ecs.TargetType" }, { "root", "ecs.EntityId" },
                    { "wait", "Time", ns = elemental.FUSE_WAIT_NS },
                    { "hold", "Time", ns = 500000000 },
                    { "next", "Time" },
                    { "xpos", "float3" },
                    { "brk", "bool", u8 = 0 }, { "desp", "bool", u8 = 0 }, { "lvl", "bool", u8 = 1 }, { "fac", "bool", u8 = 0 },
                    { "tmpl", "ecs.TemplateReference", guid = elemental.FUSE_BLAST },
                    { "slot", "AttributeReference", guid = FUSE_SLOT },
                    { "nval", "float32" }, { "cur", "float32" }, { "zero", "float32" },
                    { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },
                    { "subop", "impact_nodes.ValuesMathOperator", u8 = 1 },
                    { "eqop", "impact_nodes.ValuesCompareOperator", u8 = 0 },
                    { "ltop", "impact_nodes.ValuesCompareOperator", u8 = 1 },
                },
                splices = { { at = 0, code = {
                    { "ecall", "getSelf", "$self" }, { "pop" },
                    { "ecall", "getLockedTarget", "$e", "$ttype", "$self" }, { "pop" },
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    { "ltime" }, { "gload", "$wait" }, { "iadd" }, { "gstore", "$next" },
                    "fb_wait:",
                    { "rvm" },
                    { "gload", "$next" }, { "ltime" }, { "ileq" }, { "brt", "fb_boom" },
                    { "br", "fb_wait" },
                    "fb_boom:",
                    -- nval = |Explosion|, as a float
                    { "ecall", "add", "$nval", "$addop", "$#17", "$zero" }, { "pop" },
                    { "ecall", "equal", "$ltop", "$nval", "$zero" }, { "brf", "fb_pos" },
                    { "ecall", "add", "$nval", "$subop", "$zero", "$nval" }, { "pop" },
                    "fb_pos:",
                    { "ecall", "setAttribute", "$slot", "$root", "$nval" }, { "pop" },
                    { "ecall", "getTransform", "_", "$xpos", "$e" }, { "pop" },
                    { "ecall", "spawnEntity", "_", "$brk", "$desp", "$lvl", "$fac", "$tmpl", "_", "$xpos",
                        "_", "_", "_", "_", "_" }, { "pop" },
                    { "ltime" }, { "gload", "$hold" }, { "iadd" }, { "gstore", "$next" },
                    "fb_hold:",
                    { "rvm" },
                    { "gload", "$next" }, { "ltime" }, { "ileq" }, { "brt", "fb_clear" },
                    { "br", "fb_hold" },
                    "fb_clear:",
                    { "ecall", "fetchAttribute", "$cur", "$slot", "$root" }, { "pop" },
                    { "ecall", "equal", "$eqop", "$cur", "$nval" }, { "brf", "fb_idle" },
                    { "ecall", "setAttribute", "$slot", "$root", "$zero" }, { "pop" },
                    "fb_idle:",
                    { "rvm" },
                    { "br", "fb_idle" },
                } } },
            },
            {
                -- Scorched's burn (template "burn", spawned by "scorch_tick" with the hierarchy kept, root = the
                -- player). A copy of 80a2448f as Static Poison's spread and the hand-off test blast (VERIFIED there): once after
                -- getRoot, Damage1 $#13..$#24 = 0 and Explosion $#25 = the hand-off (Movement_Custom on $#29, set by the tick);
                -- per collision: alive enemies that are NOT Scorched (the burning one too) take it. The hit: category Other (as a
                -- tick: the hit watcher skips it, so it spreads nothing and leaves no marker), AttackMod 1, no crit (word 177), no
                -- weapon category (the echo's would play the chain blast), no scale attribute, no push, no reaction (0, ASSUMED
                -- none); after a landed hit the body fire, then past the debuff paths (@229).
                name = "burn_blast",
                source = EXPLOSION_PROGRAM, expect_id = 2048003816, expect_words = 291,
                checks = {
                    { word = 13, value = 11 }, { word = 14, value = HANDLE + 29 },    -- iconst $#29 GetRoot::entityId
                    { word = 18, value = 27 },                                          -- pop (getRoot's result)
                    { word = 172, value = 12 },                                         -- iconst0 (applyDamage's arguments)
                    { word = 177, value = 12 },                                         -- iconst0: canCrit not given
                    { word = 183, value = 11 }, { word = 184, value = HANDLE + 31 },  -- iconst $#31 WeaponCategory
                    { word = 185, value = 11 }, { word = 186, value = HANDLE + 50 },  -- iconst $#50 AttackCategory
                    { word = 189, value = 11 }, { word = 190, value = HANDLE + 43 },  -- iconst $#43 hitReactionType
                    { word = 191, value = 11 }, { word = 192, value = HANDLE + 44 },  -- iconst $#44 PushBackStrength
                    { word = 193, value = 11 }, { word = 194, value = HANDLE + 49 },  -- iconst $#49 DamageScaleAttribute
                    { word = 202, value = 11 }, { word = 203, value = HANDLE + 45 },  -- iconst $#45 AttackMod
                    { word = 210, value = 11 }, { word = 211, value = HANDLE + 26 },  -- iconst $#26 otherEntity
                    { word = 216, value = 19 }, { word = 218, value = 2957839994 },     -- ecall applyDamage
                    { word = 219, value = 9 }, { word = 220, value = 223 },             -- brt L223 (the hit landed)
                    { word = 221, value = 8 }, { word = 222, value = 112 },             -- br @112: the next collision
                    { word = 229, value = 8 }, { word = 230, value = 221 },             -- br L221 (after the debuff paths)
                },
                vars = concat({
                    { "slot", "AttributeReference", guid = BURN_SLOT },
                    { "got", "float32" },
                    { "one", "float32", hex = ONE_HEX },
                    { "zero", "float32" },
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
                    { "cat", "impact.AttackCategoryMask", u8 = 0x10 },     -- Other: a damage-over-time hit
                    { "nocrit", "bool", u8 = 0 },
                    { "nocat", "WeaponCategoryReference" },
                    { "noattr", "AttributeReference", guid = ZERO_GUID },
                    { "nopush", "impact.PushBackForce", u8 = 0 },
                    { "noreact", "impact.HitReactionType", u8 = 0 },
                    { "dead", "actor.StateFlag", u8 = 7 },
                    { "enemy", "FactionMask", hex = "7ce6" },
                    { "scorched", "BuffTypeReference", guid = SCORCHED },
                }, body_fx_vars()),
                replace = {
                    { word = 184, value = "$nocat" }, { word = 186, value = "$cat" }, { word = 190, value = "$noreact" },
                    { word = 192, value = "$nopush" }, { word = 194, value = "$noattr" }, { word = 203, value = "$one" },
                    { word = 211, value = "$#8" },
                },
                insert = { at = 19, code = (function()
                    local c = {}
                    for v = 13, 24 do c[#c + 1] = { "gload", "$zero" }; c[#c + 1] = { "gstore", "$#" .. v } end
                    c[#c + 1] = { "ecall", "fetchAttribute", "$got", "$slot", "$#29" }; c[#c + 1] = { "pop" }
                    c[#c + 1] = { "ecall", "mul", "$#25", "$mulop", "$got", "$one" }; c[#c + 1] = { "pop" }
                    return c
                end)() },
                splices = {
                    { at = 172, code = {
                        { "ecall", "isInState", "$dead", "$#8" }, { "brt", "@221" },
                        { "ecall", "hasFaction", "$enemy", "$#8", "_" }, { "brf", "@221" },
                        { "ecall", "hasBuff", "$scorched", "$#8" }, { "brt", "@221" },
                    } },
                    { at = 177, remove = 1, code = { { "iconst", "$nocrit" } } },
                    { at = 223, code = concat(body_fx_code("$#8"), { { "br", "@229" } }) },
                },
            },
            {
                -- Fire Bolt (all 8 tiers place one projectile, cd8017eb, running the regular arrow program): Scorched on the landed,
                -- unblocked hit; nothing else (no burst, no range factor)
                name = "firebolt",
                source = ARROW_PROGRAM, expect_id = 102728174, expect_words = 223,
                checks = {
                    { word = 180, value = 19 }, { word = 182, value = 2957839994 },  -- ecall applyDamage
                    { word = 183, value = 9 }, { word = 184, value = 187 },          -- brt @187 (the hit landed)
                    { word = 187, value = 22 }, { word = 188, value = HANDLE + 5 },  -- gload $#5 ApplyDamage::wasBlocked
                    { word = 54, value = 12 },                                       -- iconst0 (ForEach otherRootEntity slot, unused)
                    { word = 55, value = 11 }, { word = 56, value = HANDLE + 4 },    -- iconst $#4 ForEach::otherEntity
                    { word = 57, value = 19 },                                       -- ecall (the collision loop)
                },
                vars = concat({ { "oroot", "ecs.EntityId" } }, elemental.vars(FIRE)),
                -- the collision loop's otherRootEntity slot -> $oroot, the struck enemy (as Arrow Burst's shot_patch)
                splices = {
                    { at = 54, remove = 1, code = { { "iconst", "$oroot" } } },
                    { at = 187, code = concat(
                        { { "gload", "$#5" }, { "brt", "fb_skip" } },
                        elemental.code(FIRE, { target = "$oroot", root = "$#32", done = "el_done" }),
                        { "fb_skip:" }) },
                },
                retarget_templates = {
                    { guid = "cd8017eb-ba0b-4176-8bca-d12aeb7380a3", name = "Projectile_Player_Staff_Firebolt_1" },
                },
            },
            {
                -- Fire Ball: all 14 explosions (7 tiers, each with its _on_Water twin) run the generic explosion; per enemy a
                -- landed hit reaches, after the vanilla debuffs (none here), every path returns through word 229
                -- (docs/mechanics/area-hits.md "Per enemy, word by word")
                name = "fireball",
                source = EXPLOSION_PROGRAM, expect_id = 2048003816, expect_words = 291,
                checks = {
                    { word = 212, value = 11 }, { word = 213, value = HANDLE + 29 },   -- iconst $#29 GetRoot (the caster)
                    { word = 216, value = 19 }, { word = 218, value = 2957839994 },    -- ecall applyDamage
                    { word = 219, value = 9 }, { word = 220, value = 223 },            -- brt L223 (the hit landed)
                    { word = 229, value = 8 }, { word = 230, value = 221 },            -- br L221 (next collision): our code goes before
                },
                vars = elemental.vars(FIRE),
                splices = { { at = 229, code = elemental.code(FIRE, { target = "$#8", root = "$#29", done = "el_done" }) } },
                retarget_templates = {
                    { guid = "31e7c423-2c04-44ef-81ff-584d72fe6c28", name = "Explosion_Player_Spell_Fireball_1" },
                    { guid = "a1e0abd8-972a-4730-8440-b2d1d3048be1", name = "Explosion_Player_Spell_Fireball_1_on_Water" },
                    { guid = "72a6e13c-1a1e-41e5-a704-6654965d9839", name = "Explosion_Player_Spell_Fireball_2" },
                    { guid = "dbdaea09-7deb-40fc-99ec-5477789a8a4c", name = "Explosion_Player_Spell_Fireball_2_on_Water" },
                    { guid = "589db36a-7257-4496-8d88-3a9808219b3b", name = "Explosion_Player_Spell_Fireball_3" },
                    { guid = "e151697f-6504-4ca6-97cf-286340448d08", name = "Explosion_Player_Spell_Fireball_3_on_Water" },
                    { guid = "de8f838d-9b68-4b0c-8c71-f82325111b4a", name = "Explosion_Player_Spell_Fireball_4" },
                    { guid = "f5fc407c-f0f7-4741-8b2f-8df9dc9482ee", name = "Explosion_Player_Spell_Fireball_4_on_Water" },
                    { guid = "96c84ee7-167e-47d0-bc21-f854a38e199b", name = "Explosion_Player_Spell_Fireball_5" },
                    { guid = "b9ac4b52-10df-4d05-a8f6-36d7d068b2e9", name = "Explosion_Player_Spell_Fireball_5_on_Water" },
                    { guid = "659d9806-529e-4c4c-aee7-dc7bfbba7d01", name = "Explosion_Player_Spell_Fireball_6" },
                    { guid = "c62e1d6e-a928-48c0-aa73-9e91d55cddfe", name = "Explosion_Player_Spell_Fireball_6_on_Water" },
                    { guid = "e10c447f-0b79-46ec-86cd-c86f7105a104", name = "Explosion_Player_Spell_Fireball_7" },
                    { guid = "1942c903-871d-4129-b64e-343a0ab8fb75", name = "Explosion_Player_Spell_Fireball_7_on_Water" },
                },
            },
            {
                -- the trail's zone (47746ed5, as Consecrated Ground's and the acid ground's): the look only. Its vanilla code
                -- burned: once per zone the damage from the root's mods, every 0.48 s per collision the applyBuffs (Debuff2 =
                -- trail_burn with the DamageSetup $#2), enemies only, not a Scorched one
                name = "trail_zone",
                source = ZONE_PROGRAM, expect_id = 1498937540, expect_words = 85,
                checks = {
                    { word = 0, value = 11 },                                          -- iconst (OnEvent): the loop start
                    { word = 55, value = 8 }, { word = 56, value = 0 },                -- br L0 (after the wait)
                    { word = 58, value = 12 },                                         -- iconst0: the first applyBuff's arguments
                    { word = 62, value = 11 }, { word = 63, value = HANDLE + 1 },      -- iconst $#1 otherRootEntity
                    { word = 66, value = 19 }, { word = 68, value = 2448624422 },      -- ecall applyBuff
                    { word = 72, value = 11 }, { word = 73, value = HANDLE + 2 },      -- iconst $#2 DamageSetup
                    { word = 76, value = 11 }, { word = 77, value = HANDLE + 0 },      -- iconst $#0 Debuff2
                    { word = 78, value = 19 }, { word = 80, value = 2448624422 },      -- ecall applyBuff
                    { word = 82, value = 8 }, { word = 83, value = 22 },               -- br L22 (next collision)
                },
                vars = concat({
                    { "root", "ecs.EntityId" }, { "init", "bool" }, { "yes", "bool", u8 = 1 },
                    { "enemy", "FactionMask", hex = "7ce6" },                         -- Faction_AllEnemies
                    { "scorched", "BuffTypeReference", guid = SCORCHED },
                }, damage_vars()),
                -- the patches are the look only; the burn comes from Scorched's tick (neighbour_code, 2.5 m, 5 % of the hit).
                -- Every collision skips the applyBuffs ("trail_burn" is unused)
                splices = {
                    { at = 58, code = { { "br", "@82" } } },
                },
            },
            {
                -- the burn's hits carry
                -- the incendiary ball's weapon category (variable 14, data offset 224, config 4138887474, not on the buff record:
                -- the data value 9af5aad2..., the grenade item's weaponCategoryReference), so each tick played the bomb's impact
                -- effect (the firebomb explosion, as Rend's ticks did with the chain blast's). Cleared; the ground flames (the zone's
                -- VFX) and the body flames (the BurnVFX buffs this program applies by enemy size) stay.
                name = "trail_burn_tick",
                source = BURN_PROGRAM, expect_id = 1925649267, expect_words = 265,
                checks = {
                    { word = 176, value = 10 }, { word = 177, value = 182 },          -- brf @182: the tick's start (getTransform)
                    { word = 182, value = 11 }, { word = 183, value = HANDLE + 1 },    -- iconst $#1 GetDefaultTarget
                    { word = 202, value = 11 }, { word = 203, value = HANDLE + 14 },   -- iconst $#14 WeaponCategory (the hit's)
                    { word = 205, value = 11 }, { word = 206, value = HANDLE + 19 },   -- iconst $#19 DamageSetup
                    { word = 216, value = 11 }, { word = 217, value = HANDLE + 16 },   -- iconst $#16 AttackMod
                    { word = 229, value = 19 },                                        -- ecall applyDamage
                },
                set_data = {
                    { offset = 224, expect = "d2aaf59af6bf5a4b885d546fee56b343", hex = "00000000000000000000000000000000" },
                },
                -- config values resolve up the hierarchy (a Fire Ball above gave its setup and staff category), so
                -- the hit takes our own variables: no category, AttackMod 0.5, and a setup written each tick (Fire = 10 x the
                -- root's mods, the rest 0; the root = the player, as the zone's)
                vars = concat({
                    { "root", "ecs.EntityId" },
                    { "nocat", "WeaponCategoryReference" },
                    { "half", "float32", hex = "0000003f" },
                }, damage_vars()),
                replace = {
                    { word = 203, value = "$nocat" },
                    { word = 217, value = "$half" },
                },
                splices = { { at = 182, code = concat(
                    { { "ecall", "getRoot", "$root" }, { "pop" } },
                    own_setup_code(20, 23, "$root")) } },
            },
            -- Fire + Poison's explosion (lib/elemental_effects.lua M.MIXES "fire_poison"), built as an Arrow Burst cell
            -- (lib/arrow_burst_code.lua M.patches, VERIFIED there): a copy of the echo's 80a2448f that hits roots ($#8, no skill
            -- shot), skips the dead, every enemy in BLAST_RADIUS, the exploding one included; the damage comes from the hit watcher
            -- (below). There is no poison damage attribute (docs/data/attributes.md), so poison does not scale it.
            {
                name = "blast",
                source = EXPLOSION_PROGRAM, expect_id = 2048003816, expect_words = 291,
                checks = {
                    { word = 13, value = 11 }, { word = 14, value = HANDLE + 29 },    -- iconst $#29 GetRoot::entityId
                    { word = 18, value = 27 },                                          -- pop (getRoot's result)
                    { word = 185, value = 11 }, { word = 186, value = HANDLE + 50 },  -- iconst $#50 AttackCategory
                    { word = 202, value = 11 }, { word = 203, value = HANDLE + 45 },  -- iconst $#45 AttackMod
                    { word = 210, value = 11 }, { word = 211, value = HANDLE + 26 },  -- iconst $#26 otherEntity
                    { word = 216, value = 19 }, { word = 218, value = 2957839994 },     -- ecall applyDamage
                    { word = 172, value = 12 },                                         -- iconst0 (applyDamage's arguments)
                    { word = 221, value = 8 }, { word = 222, value = 112 },             -- br @112: the next collision
                    { word = 177, value = 12 },                                         -- iconst0: canCrit not given
                },
                -- the damage from the Flameborn Skills hit watcher (lib/hit_watcher.lua): spawned
                -- from the watcher buff (root = the player), it has no hit's setup; Damage1 ($#13-$#25) is written here, Fire
                -- ($#16) = the hand-off on the root (0.5 x the dealt damage of the hit that formed the mix), all else 0. Area hit
                -- alone (0x20) at AttackMod 1: the dealt damage already holds every bonus, so the game adds none (an
                -- inherited setup would miss the hit's bonuses). Fire, not Explosion: each enemy's own fire resistance applies.
                vars = {
                    { "cat", "impact.AttackCategoryMask", u8 = 0x20 },
                    { "one", "float32", hex = ONE_HEX },
                    { "zero", "float32" },
                    { "slot", "AttributeReference", guid = hit_watcher.SLOT },
                    { "bmul", "float32", hex = BLAST_MUL_HEX },   -- 0.5 of the published dealt damage
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
                    { "dead", "actor.StateFlag", u8 = 7 },
                    { "enemy", "FactionMask", hex = "7ce6" },             -- Faction_AllEnemies
                    -- applyDamage's canCrit (BLAST_CAN_CRIT), given explicitly at word 177 (vanilla: not given)
                    { "cancrit", "bool", u8 = BLAST_CAN_CRIT and 1 or 0 },
                },
                replace = { { word = 211, value = "$#8" }, { word = 186, value = "$cat" }, { word = 203, value = "$one" } },
                insert = { at = 19, code = own_setup_code(13, 16, "$#29", function(out, root)
                    return {
                        { "ecall", "fetchAttribute", out, "$slot", root }, { "pop" },
                        { "ecall", "mul", out, "$mulop", out, "$bmul" }, { "pop" },   -- the share here
                    }
                end) },
                splices = {
                    { at = 172, code = {
                        { "ecall", "isInState", "$dead", "$#8" }, { "brt", "@221" },
                        { "ecall", "hasFaction", "$enemy", "$#8", "_" }, { "brf", "@221" },
                    } },
                    -- canCrit (applyDamage pushes its arguments last first: 177 = canCrit, an iconst0 = not given)
                    { at = 177, remove = 1, code = { { "iconst", "$cancrit" } } },
                },
            },
            {
                -- Fire + Ice's delayed blast, run by template "fuse_blast". The same cell as
                -- "blast" (root target $#8, skip the dead), but its damage is its own: spawned from a buff, it cannot take the
                -- triggering hit's setup (config values resolve up the hierarchy), so it writes Damage1 ($#13-$#25; chase_programs.jsonl
                -- 80a2448f variables): the hand-off or the fallback formula (below), all else 0. AttackMod 1.0; AoE alone; enemies only (the blast has no faction of its own, ASSUMED).
                name = "fuse_blast",
                source = EXPLOSION_PROGRAM, expect_id = 2048003816, expect_words = 291,
                checks = {
                    { word = 13, value = 11 }, { word = 14, value = HANDLE + 29 },    -- iconst $#29 GetRoot::entityId
                    { word = 18, value = 27 },                                          -- pop (getRoot's result)
                    { word = 185, value = 11 }, { word = 186, value = HANDLE + 50 },  -- iconst $#50 AttackCategory
                    { word = 202, value = 11 }, { word = 203, value = HANDLE + 45 },  -- iconst $#45 AttackMod
                    { word = 210, value = 11 }, { word = 211, value = HANDLE + 26 },  -- iconst $#26 otherEntity
                    { word = 216, value = 19 }, { word = 218, value = 2957839994 },     -- ecall applyDamage
                    { word = 172, value = 12 },                                         -- iconst0 (applyDamage's arguments)
                    { word = 221, value = 8 }, { word = 222, value = 112 },             -- br @112: the next collision
                },
                vars = {
                    -- AoE alone: the bonuses are in the damage already (no Magic family added by the game)
                    { "cat", "impact.AttackCategoryMask", u8 = 0x20 },
                    { "one", "float32", hex = ONE_HEX },
                    { "two", "float32", hex = "00000040" },
                    { "zero", "float32" },
                    { "base", "float32", hex = FUSE_BASE_HEX },
                    { "mdmattr", "AttributeReference", guid = MAGIC_MOD },
                    { "fdmattr", "AttributeReference", guid = FIRE_MOD },
                    { "rdmattr", "AttributeReference", guid = RANGED_MOD },
                    { "intattr", "AttributeReference", guid = INTELLIGENCE },
                    { "dexattr", "AttributeReference", guid = DEXTERITY },
                    { "mdm", "float32", hex = ONE_HEX },   -- 1.0 if a read fails
                    { "fdm", "float32", hex = ONE_HEX },
                    { "rdm", "float32", hex = ONE_HEX },
                    { "int", "sint32" }, { "dex", "sint32" },   -- attribute points; 0 if a read fails
                    { "perpt", "float32", hex = "cdcc4c3d" },  -- 0.05 per point
                    { "sf", "float32" }, { "bf", "float32" }, { "t", "float32" },
                    { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },
                    { "subop", "impact_nodes.ValuesMathOperator", u8 = 1 },
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
                    { "dead", "actor.StateFlag", u8 = 7 },
                    -- the hand-off
                    { "slot", "AttributeReference", guid = FUSE_SLOT },
                    { "got", "float32" },
                    { "ltop", "impact_nodes.ValuesCompareOperator", u8 = 1 },
                    { "enemy", "FactionMask", hex = "7ce6" },             -- Faction_AllEnemies
                },
                replace = { { word = 211, value = "$#8" }, { word = 186, value = "$cat" }, { word = 203, value = "$one" } },
                -- the damage: the hand-off FUSE_SLOT (set by fuse_boom from the forming
                -- hit's dealt damage) as Explosion $#25, every other slot 0; when it is 0 (a fuse without a hit: the frozen ground),
                -- the fallback formula: 100 x stats x bonuses, added once (thermal_damage_code; the game's Magic family would add
                -- (Magic - 1) + (Fire - 1) itself with a Magic category, docs/mechanics/hits-and-reactions.md, "The attacker's damage
                -- mods are chosen by attack category"; OBSERVED IDA)
                insert = { at = 19, code = concat({
                    { "ecall", "fetchAttribute", "$got", "$slot", "$#29" }, { "pop" },
                    { "ecall", "equal", "$ltop", "$zero", "$got" }, { "brf", "fb_formula" },
                }, (function()
                    local c = {}
                    for v = 13, 24 do c[#c + 1] = { "gload", "$zero" }; c[#c + 1] = { "gstore", "$#" .. v } end
                    return c
                end)(), {
                    { "ecall", "mul", "$#25", "$mulop", "$got", "$one" }, { "pop" },
                    { "br", "fb_set" },
                    "fb_formula:",
                }, own_setup_code(13, 16, "$#29", thermal_damage_code), { "fb_set:" }) },
                splices = { { at = 172, code = {
                    { "ecall", "isInState", "$dead", "$#8" }, { "brt", "@221" },
                    { "ecall", "hasFaction", "$enemy", "$#8", "_" }, { "brf", "@221" },
                } } },
            },
        },
        templates = {
            -- Scorched's burn (patch "burn_blast"): the explosive arrow's chain blast as Static Poison's spread
            -- (skills/elemental_lightning.lua "spread", invisible there, VERIFIED), radius 2.5 m, no visual of its own (the
            -- body fire on the hit enemies is the look)
            { name = "burn", source = "a1954727-5a20-470b-894f-77fee5bf32f2",
                expect_name = "Explosion_Player_Arrow_Explosive_SKILL_Secondary_ChainReaction", program_patch = "burn_blast",
                set = {
                    { component = "keen::ecs::ColliderResourceComponent",
                        path = "colliders[1].dataArray[1].value.shape.radius", value = BURN_RADIUS },
                    { component = "keen::ecs::VfxComponentResource", path = "vfx", value = ZERO_GUID, optional = true },
                } },
            { name = "trail", source = FIRE_ZONE, expect_name = "Zone_Player_Grenade_Fire", program_patch = "trail_zone",
                set = concat({
                    { component = "keen::ecs::ColliderResourceComponent",
                        path = "colliders[1].dataArray[1].value.shape.radius", value = TRAIL_RADIUS },
                    -- the grenade ground's one visual (5a451665) opens with the bomb's burst (the template has no other spawn:
                    -- dumper), so the visual and its 16 parameter words come from the gem's fire trail
                    { component = "keen::ecs::VfxComponentResource", field = "vfx", value_from = { template = GEM_TRAIL } },
                }, (function()
                    local s = {}
                    for i = 1, 16 do
                        s[#s + 1] = { component = "keen::ecs::VfxParametersTemplateComponent",
                            path = "parameters.data[" .. i .. "]", value_from = { template = GEM_TRAIL } }
                    end
                    return s
                end)(), {
                    -- the gem's full-size flame overpowers the look: the gem's word 2 = 4.0 matches its collider radius 4 (the grenade visual's radius was word 16, a
                    -- different layout; ASSUMED: word 2 is this visual's radius); ours burns in 1.5 m, so the visual shrinks to
                    -- match (float bits: 1.5 = 0x3FC00000)
                    { component = "keen::ecs::VfxParametersTemplateComponent", path = "parameters.data[2]",
                        expect = 1082130432, value = TRAIL_VFX_RADIUS_BITS, optional = true },
                    -- no sound (it thunks at every tick): the grenade
                    -- ground's sound container 082576d6 is the grenade hitting the ground; the gem trail has none. Empty
                    -- reference (ASSUMED harmless, as the empty visual of Splinter Shot's burst)
                    { component = "keen::ecs::AudioResourceComponent", path = "soundContainer",
                        expect = "082576d6-9cc7-451c-86da-2467c229c54b",
                        value = "00000000-0000-0000-0000-000000000000", optional = true },
                    { component = "keen::ecs::LifeTime", path = "lifeTime.value", value = TRAIL_NS },
                    -- Debuff2 (cfg 1125128021, the first simple config) -> our burn
                    { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[1].value.value",
                        value = TRAIL_BURN_GUID },
                }) },
            -- Fire + Poison's explosion (elemental.BLAST = this copy's GUID): the look of the explosive powder ball, our own
            -- parameters. A copy of the powder ball's blast
            -- Explosion_Player_Tool_TNT_T1 (3ed869e3; it runs 80a2448f too, docs/mechanics/area-hits.md), its visual 50899bbd,
            -- sound e04775a1 and explosion hit material kept. Its own configs hold no damage setup, AttackMod or weapon category
            -- (those come down the hierarchy: the triggering hit's; our patch sets AttackMod). Radius BLAST_RADIUS. Its terrain
            -- crater (config 4138173901 = Terraform_Explosion_TNT_T1 1ddb5ab5) is cleared: no crater at every blast in a fight.
            { name = "blast", source = POWDER_BLAST, expect_name = "Explosion_Player_Tool_TNT_T1", program_patch = "blast",
                set = {
                    { component = "keen::ecs::ColliderResourceComponent",
                        path = "colliders[1].dataArray[1].value.shape.radius", value = BLAST_RADIUS },
                    { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[3].value.value",
                        expect = "1ddb5ab5-d732-4fe3-94dd-30ffbd51c14c", value = "00000000-0000-0000-0000-000000000000",
                        optional = true },
                    -- the chain reaction's smaller visual (optional: a failed write keeps the powder ball's)
                    { component = "keen::ecs::VfxComponentResource", path = "vfx",
                        expect = POWDER_VFX, value = CHAIN_VFX, optional = true },
                } },
            -- Fire + Ice's delayed blast (elemental.FUSE_BLAST), a copy of TIER 7's ice bolt explosion, for its larger visual
            -- 9c0afc1d with its own parameters (program 80a2448f): its visual, its sound on destroy and its 0.5 s kept; radius
            -- FUSE_RADIUS; its weapon category and its frozen ground (f2f3d3c3) cleared (dumper chase; configs: frost debuff
            -- b5bacef9, weapon category, frozen ground).
            { name = "fuse_blast", source = ICE_BOLT_7_BLAST, expect_name = "Explosion_Player_Spell_IceBolt_7",
                program_patch = "fuse_blast",
                set = {
                    { component = "keen::ecs::ColliderResourceComponent",
                        path = "colliders[1].dataArray[1].value.shape.radius", value = FUSE_RADIUS },
                    -- DebuffType (config 1524311620): tier 7's frost debuff b5bacef9 -> Cryomancy's Encrusted in Frost on the
                    -- hit enemies. 80a2448f applies it to each enemy a landed hit reaches, blocked or not (DebuffCanBeBlocked
                    -- unset; docs/mechanics/area-hits.md "Per enemy, word by word"); a direct apply, not a hit, so no mix runs
                    { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[1].value.value",
                        expect = "b5bacef9-0fa7-4cca-b729-7aa97a749264", value = ids.guid_for("elemental_ice:encrusted:buff") },
                    { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[2].value.value",
                        expect = "15ab545f-a83d-4a59-b3d5-a65b0fba0614", value = ZERO_GUID, optional = true },
                    { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[3].value.value",
                        expect = "f2f3d3c3-7f05-4a28-bec2-7d4a816814f8", value = ZERO_GUID, optional = true },
                } },
            -- Thermal Shock's look is the frost blast alone (fire-half looks were tried: docs/flameborn-skills/skills/elemental-effects.md).
        },
        extra_buffs = {
            -- the element blocker (lib/elemental_effects.lua M.BLOCK; GUID "elemental_fire:mix_block:buff"),
            -- a hidden 0.3 s marker made like Arrow Burst's struck-target marker (lib/arrow_burst_code.lua M.marker_buff)
            (function()
                local b = require("lib.arrow_burst_code").marker_buff()
                b.name = "mix_block"
                b.name_text = "Element blocker"
                b.description = "An elemental combination just went off here; no element lands for a moment."
                b.lifetime_ns = elemental.BLOCK_NS
                return b
            end)(),
            -- the Flameborn Skills hit watcher's buff (hidden, on the player; lib/hit_watcher.lua)
            hit_watcher.extra_buff(),
            -- Fire + Poison's "blast pending" marker (lib/elemental_effects.lua M.FP_PENDING), hidden, 0.5 s, made
            -- like the blocker; the hit watcher uses it up and spawns the blast
            (function()
                local b = require("lib.arrow_burst_code").marker_buff()
                b.name = "fp_pending"
                b.name_text = "Blast pending"
                b.description = "Fire and poison just met here; the blast follows the hit."
                b.lifetime_ns = elemental.PENDING_NS
                return b
            end)(),
            {
                name = "scorched",   -- lib/elemental_effects.lua `debuff`
                base_id = BURN_BUFF,
                effects_from = "base",        -- the burning look on the enemy
                slot = "Debuff",
                -- a new hit brings its own setup (the base's ResetTime would keep the first hit's amount while refreshed;
                -- Replace restarts the program, so each hit also ticks at once)
                apply_type = "Replace",
                name_text = "Scorched",
                description = "Takes fire damage every second and leaves a trail of fire.",
                lifetime_ns = elemental.FIRE_NS,
                hide_duration = false,
                saved = false,
                program_own = "scorch_tick",
                -- the tick's spawn: the trail (a template entry, taken from the poison arrow debuff and pointed at ours)
                configs = { { from_buff = POISON_ARROW_DEBUFF, same = true, config_id = TICK_SPAWN_CONFIG, value = TRAIL_GUID } },
                icon_file = "assets/icons/scorched.png", icon_width = 64, icon_height = 64,
                color = 4294967295,
            },
            -- Scorched's "burn pending" marker (lib/elemental_effects.lua fire `pending`), hidden, 0.5 s, made like
            -- Static Poison's sp_pending; the hit watcher uses it up and applies Scorched from the hit's dealt damage
            (function()
                local b = require("lib.arrow_burst_code").marker_buff()
                b.name = "scorch_pending"
                b.name_text = "Scorched pending"
                b.description = "Fire just landed here; the burn follows the hit."
                b.lifetime_ns = elemental.PENDING_NS
                return b
            end)(),
            {
                -- Fire + Ice's fuse, Thermal Shock (lib/elemental_effects.lua M.MIXES "fire_ice", its marker):
                -- the burning look plus the frost look (effects_also, as Frozen Poison's two looks), 3.25 s, its own program
                -- "fuse_tick"
                name = "fuse",
                base_id = BURN_BUFF,
                effects_from = "base",
                effects_also = { FROST_SLOW_BUFF },
                slot = "Debuff",
                name_text = "Thermal Shock",
                description = "Fire and ice collide: explodes in 3 seconds, dealing the damage of the hit that lit it to everything around it.",
                lifetime_ns = elemental.FUSE_NS,
                hide_duration = false,
                saved = false,
                program_own = "fuse_tick",
                configs = {},
                -- the user's icon thermal_shock.png (64x64)
                icon_file = "assets/icons/thermal_shock.png", icon_width = 64, icon_height = 64,
                color = 4294967295,
            },
            {
                -- the 50 % slow: a buff runs one program and the
                -- fuse's is the timer, so the slow is a second, hidden record applied with it (lib/elemental_effects.lua mix
                -- "fire_ice" buffs): the Frost slow (as Cryomancy's Encrusted) at -0.5, as long as the fuse
                name = "fuse_slow",
                base_id = FROST_SLOW_BUFF,
                slot = "Debuff",
                name_text = "Thermal Shock (slow)",
                description = "Movement speed reduced by 50 percent.",
                lifetime_ns = elemental.FUSE_NS,
                hidden = true,
                saved = false,
                impact = FROST_SLOW_PROGRAM,
                configs = { { from_buff = FLOAT_CONFIG_BUFF, config_id = MOVEMENT_MOD_CONFIG, value = FUSE_SLOW } },
            },
            -- Thermal Shock's "damage pending" marker (lib/elemental_effects.lua M.FUSE_PENDING), as scorch_pending
            (function()
                local b = require("lib.arrow_burst_code").marker_buff()
                b.name = "fuse_pending"
                b.name_text = "Thermal Shock pending"
                b.description = "Fire and ice just met here; the fuse takes the hit's damage."
                b.lifetime_ns = elemental.PENDING_NS
                return b
            end)(),
            {
                -- the hit watcher applies this with Explosion =
                -- the forming hit's dealt damage (lib/elemental_effects.lua M.FUSE_DMG). Hidden; its program "fuse_boom" (a copy of
                -- the poison tick, which reads the setup) detonates at 3 s; it lives 0.5 s longer to clear its hand-off.
                name = "fuse_dmg",
                base_id = BURN_BUFF,
                slot = "Debuff",
                apply_type = "Replace",
                name_text = "Thermal Shock (charge)",
                description = "The fuse's damage.",
                lifetime_ns = elemental.FUSE_DMG_NS,
                hidden = true,
                saved = false,
                program_own = "fuse_boom",
                configs = {},
            },
            {
                name = "trail_burn",   -- GUID TRAIL_BURN_GUID; Consecrated Ground's burn with its own copy
                base_id = BURN_BUFF, slot = "Debuff", hidden = false, saved = false,
                name_text = "Burning Trail",
                description = "Burning in a trail of fire.",
                lifetime_ns = 600000000,             -- the zone renews it every 0.48 s: it ends right after the enemy leaves
                apply_type = "ResetTime",
                program_own = "trail_burn_tick",     -- the vanilla burn program without its weapon category
                configs = {
                    { from_buff = BURN_BUFF, same = true, config_id = 2236524794, value = 0.5 },        -- attack mod (0.3)
                    { from_buff = BURN_BUFF, same = true, config_id = 4151193096 },                     -- 50 ms (kept)
                    { from_buff = BURN_BUFF, same = true, config_id = 3793439602, time_ns = 500000000 }, -- tick (333 ms)
                    { from_buff = BURN_BUFF, same = true, config_id = 1183047874 },                     -- buff 11ba3313 (kept)
                },
            },
        },
    },
}
