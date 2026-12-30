-- Venomancy (Ranger node; elemental school, Poison). Every poison arrow (all tiers) puts "Vile Poison" on the enemy
-- instead of the vanilla tier poison: the enemy takes 15 % more physical damage and poison damage over time for 8 s. An
-- Arrow Burst from a poison arrow carries it to every enemy the burst hits (the struck one included).
-- **Acid Bite** (all three tiers place one explosion, 982bacd3) applies Vile Poison too, with its cone and its acid
-- ground, and its vanilla poison gives way to Vile Poison's ticks; spells get no burst. Acid Bite keeps its own +25 %
-- physical damage taken, and **only the highest applies**: while that debuff is on an enemy, Vile Poison's and Frozen
-- Poison's physical part is off (not applied, and removed when Acid Bite lands after it); the look, the mix and the ticks
-- stay. The part does not come back when Acid Bite's debuff ends first (a gap, accepted).
-- **Mix with Ice** (Encrusted in Frost, skills/elemental_ice.lua): Vile Poison landing on an Encrusted enemy, or Encrusted
-- landing on a Vile-Poisoned one, removes that debuff and applies "Frozen Poison" for 10 s instead: movement -70 %, +25 %
-- physical damage taken, and the poison's ticks twice as often. While Frozen Poison lasts, neither element applies to that
-- enemy.
-- Values: Vile +15 % physical damage taken, ticks of 0.12 of the hit's dealt damage once a second (8 ticks, 96 %); Frozen
-- +25 % (tied with Acid Bite's 25 %: bow/melee and staff/melee builds on par), ticks of 0.1 every 0.5 s (20 ticks, 200 %).
-- Docs: docs/flameborn-skills/skills/elemental-effects.md
-- All data, no DLL or Lua at runtime:
--   * node: a clone of Echoing Explosives (530860338) used as a flag; id_guid so the programs can check it.
--   * where it applies (lib/elemental_effects.lua M.code): the poison arrow copy "poison" of skills/arrow_burst.lua (then the
--     vanilla debuff is skipped), the poison row of the burst grid (lib/arrow_burst_code.lua) and patches "acid" (the cone) and
--     "acid_ground" (the ground) below.
--   * Vile Poison = three records: "vile" (visible: the look, what the mix looks for; Sundered's program f447bac3 at 0),
--     "vile_weak" (hidden: f447bac3 at +0.15, DamageSusceptibility_Physical, as Sunder) and "vile_dot" (hidden; the damage): a
--     patched copy of the vanilla poison tick f10ff30e as Maim's Rend, always the branch that credits the player (getRoot of the
--     buff = the shooter), the damage = the setup handed to applyBuff, a share of it per tick (TICK_HEX / FROZEN_TICK_HEX),
--     every 1 s, or every 0.5 s while the enemy has Frozen Poison. That setup is Explosion = the hit's DEALT damage (not the
--     arrow's damage setup, which misses the hit's bonuses): the element (and Frozen Poison formed by poison) leaves a hidden
--     marker ("vile_pending" / "frozen_pending"), and the Flameborn Skills hit watcher (lib/hit_watcher.lua) applies vile_dot
--     from the hit (the Static Poison pattern).
--   * Frozen Poison = "frozen" (visible; a copy of the vanilla Frost slow, MovementMod -0.7) and "frozen_weak" (hidden; f447bac3 at
--     +0.25); its damage is vile_dot at twice the rate.
-- Icons: assets/icons/vile_poison.png, freezing_poison.png (the user's, 64x64, transparent pixels RGB 0).
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local elemental = require("lib.elemental_effects")
local tick_ceil = require("lib.tick_ceil")   -- the tick's share rounded up (vile_tick)

local function concat(...)
    local out = {}
    for _, t in ipairs({ ... }) do for _, x in ipairs(t) do out[#out + 1] = x end end
    return out
end

local ECHOING_EXPLOSIVES = 530860338
local POISON_ARROW_DEBUFF = 3610110573                          -- vanilla T2 poison arrow debuff (Debuff slot, poison look, 5 s)
local POISON_BUFF = 1598185391                                  -- the Venomous Blades poison debuff (runs f10ff30e)
local POISON_TICK = "f10ff30e-bfb3-42e6-96b6-7ec1784421f0"
local FROST_SLOW_BUFF = 1599942492
local FROST_SLOW_PROGRAM = "7273aee2-4f34-4993-a90f-b3179f1ce26b"
local MOVEMENT_MOD_CONFIG = 1708414365
local HIDDEN_DEBUFF_BASE = 3284170290                           -- a Debuff-slot record (skills/sunder.lua)
local EXPOSE_WEAKNESS_PROGRAM = "f447bac3-4249-4868-9a98-9d583ba468a1"   -- Sundered's: getLockedTarget -> Add on Physical
local FLOAT_CONFIG_BUFF = 2886977219
local SUSCEPTIBILITY_CONFIG = 3238450052                         -- f447bac3's value (default 0.25)
local TICK_VISUAL_CONFIG = 2838407102                           -- SpawnEntityOnTick: the poison arrow's tick a9f5a040
local EXPLOSION_PROGRAM = "80a2448f-945c-45f6-8fce-9b09ed61620c" -- the generic explosion (lib/arrow_burst_code.lua)
local HANDLE = 4294901760
local VILE_TAKEN, FROZEN_TAKEN, FROZEN_SLOW = 0.15, 0.25, -0.7
-- Vile Poison: 0.12 per tick, 8 ticks (8 s), 96 %
local TICK_HEX = "8fc2f53d"                                     -- 0.12 of the hit's dealt damage per tick
-- Frozen Poison: 0.1 per tick, twice as fast: 20 ticks (0.5 ... 10 s) = 200 % (the first wait is 0.5 s under Frozen Poison)
local FROZEN_TICK_HEX = "cdcccc3d"                              -- 0.1 of the hit's dealt damage per tick
local TICK_NS, TICK_FROZEN_NS = 1000000000, 500000000           -- 1 tick per second, 2 under Frozen Poison

-- Sundered's program on the enemy: + `value` on DamageSusceptibility_Physical while the buff lasts (0: no effect)
local function taken(value)
    return { { from_buff = FLOAT_CONFIG_BUFF, config_id = SUSCEPTIBILITY_CONFIG, value = value } }
end

local POISON = assert(elemental.by_name("poison"), "elemental_poison: no poison element")

return {
    slug = "elemental_poison",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = ECHOING_EXPLOSIVES, clone_expect = "Echoing Explosives",
        id_guid = true,
        cost = 2, max_level = 0,
        name = { En_Us = "Venomancy" },
        description = { En_Us = "Venomancy makes your <b>Poison Arrows</b> and the <b>Acid Bite</b> spell (its cone and its "
            .. "acid ground) apply <b>Vile Poison</b> for 8 seconds: the enemy takes <b>15%%</b> more physical damage and "
            .. "<b>12%%</b> of the hit's damage as poison every second. An <b>Arrow Burst</b> from a Poison Arrow poisons every "
            .. "enemy it hits. Acid Bite's own weakness does not stack with it: the highest applies.\n\n"
            .. "With the matching skill, Vile Poison combines with the other elemental debuffs:\n\n"
            .. "<b>Scorched</b> (Pyromancy): the enemy <b>explodes</b> for <b>50%%</b> of the hit's damage to every enemy "
            .. "within <b>3 m</b>.\n\n"
            .. "<b>Encrusted in Frost</b> (Cryomancy): <b>Frozen Poison</b> for 10 seconds: <b>70%%</b> slower (instead of "
            .. "50%%), <b>25%%</b> more physical damage taken, and the poison ticks <b>twice as fast</b>.\n\n"
            .. "<b>Electrified</b> (Electromancy): <b>Static Poison</b> for 10 seconds: <b>20%%</b> of the hit's damage as "
            .. "poison every second and <b>4%%</b> stamina loss; your hits spread it to every enemy within <b>4 m</b>." },
        -- keeps the Flameborn Skills hit watcher on the player (Fire + Poison's blast; lib/hit_watcher.lua); otherwise the node is
        -- a flag
        program = require("lib.hit_watcher").node_program(),
        patches = {
            {
                -- Vile Poison's damage over time: the vanilla poison tick, always crediting the player, a share of the damage setup
                -- per tick (rounded up per damage type, lib/tick_ceil.lua, at AttackMod 1.0: AttackMod does not scale the integer
                -- Explosion slot the hit watcher fills); the wait between ticks is 1 s, or 0.5 s while the enemy has Frozen Poison
                name = "vile_tick",
                source = POISON_TICK, expect_id = 492488320, expect_words = 196,
                checks = {
                    { word = 0, value = 22 }, { word = 1, value = HANDLE + 28 },   -- gload $WaitTime2 (1 s): the tick loop's wait
                    { word = 29, value = 11 }, { word = 30, value = HANDLE + 0 }, -- iconst $#0 GetDefaultTarget (the enemy)
                    { word = 97, value = 9 }, { word = 98, value = 103 },        -- brt L103 (Venom Mastery owned)
                    { word = 99, value = 8 }, { word = 100, value = 149 },       -- br L149 (not owned)
                    { word = 103, value = 12 },
                    { word = 22, value = HANDLE + 32 }, { word = 24, value = HANDLE + 0 },    -- getLockedTarget($#0, type $#32, $#29)
                    { word = 127, value = 11 }, { word = 128, value = HANDLE + 19 },   -- iconst $AttackMod_Skill
                    { word = 140, value = 19 }, { word = 142, value = 2957839994 },    -- ecall applyDamage
                    { word = 145, value = 8 }, { word = 146, value = 0 },              -- br L0: the next wait
                },
                vars = concat({
                    { "rate", "float32", hex = TICK_HEX },
                    -- the share by state; the one the cached amounts were worked out with (tick_ceil caches per buff)
                    { "vrate", "float32", hex = TICK_HEX }, { "frate", "float32", hex = FROZEN_TICK_HEX }, { "ruse", "float32" },
                    { "reqop", "impact_nodes.ValuesCompareOperator", u8 = 0 },
                    { "full", "float32", hex = "0000803f" },   -- AttackMod 1.0 (the share is in the amounts)
                    -- the next wait (gload'ed at word 0 as vanilla loads WaitTime2; Catch Breath waits on a Time the same way)
                    { "wt", "Time", ns = TICK_NS },
                    { "fast", "Time", ns = TICK_FROZEN_NS },
                    -- the direct GUID: "buff:<name>" is not resolved in a node's patches ("bad GUID buff:frozen", no ticks;
                    -- docs/mechanics/impact-programs.md Pitfalls)
                    { "frozen", "BuffTypeReference", guid = elemental.MIXES[1].marker },
                    { "ffirst", "bool" },   -- the first wait chosen (the splice at word 0)
                }, tick_ceil.vars()),
                set_data = {
                    -- the tick's weapon category: the explosive arrow's chain blast (its small explosion; cleared, as Maim's Rend)
                    { offset = 160, expect = "8e9132383ed0c8439230eb35bc366107", hex = "00000000000000000000000000000000" },
                },
                replace = {
                    { word = 1, value = "$wt" },     -- the wait the tick before chose (the first one: 1 s)
                    { word = 100, value = 103 },     -- always the branch with attacker = getRoot (the shooter)
                    { word = 128, value = "$full" }, -- 1.0 (the share is in the amounts)
                },
                -- Frozen Poison doubles the tick rate: each tick picks the next wait,
                -- then the share of each damage type, rounded up (lib/tick_ceil.lua)
                splices = {
                    -- the first wait is 0.5 s
                    -- when the enemy already has Frozen Poison as the ticks start (ice first, then poison), so 20 ticks land in
                    -- the 10.25 s (0.5 ... 10 s) instead of 19 (1 ... 10 s): 200 %. Once (the loop's `br L0` comes back here); the enemy
                    -- found as words 13-28 do (getSelf, getLockedTarget), as Static Poison's static_tick does. ASSUMED: the
                    -- Frozen Poison buff is on before the hit watcher applies these ticks (if not: 19 ticks).
                    { at = 0, code = {
                        { "gload", "$ffirst" }, { "brt", "f_done" },
                        { "iconst1" }, { "gstore", "$ffirst" },
                        { "ecall", "getSelf", "$#29" }, { "pop" },
                        { "ecall", "getLockedTarget", "$#0", "$#32", "$#29" }, { "pop" },
                        { "ecall", "hasBuff", "$frozen", "$#0" }, { "brf", "f_done" },
                        { "gload", "$fast" }, { "gstore", "$wt" },
                        "f_done:",
                    } },
                    { at = 103, code = concat({
                    { "ecall", "hasBuff", "$frozen", "$#0" }, { "brf", "slow" },
                    { "gload", "$fast" }, { "gstore", "$wt" }, { "gload", "$frate" }, { "gstore", "$rate" }, { "br", "tick" },
                    "slow:", { "gload", "$#28" }, { "gstore", "$wt" }, { "gload", "$vrate" }, { "gstore", "$rate" },
                    "tick:",
                    -- a new share (Frozen Poison formed or ended) -> the amounts worked out anew (tick_ceil's $cset)
                    { "ecall", "equal", "$reqop", "$rate", "$ruse" }, { "brt", "rkeep" },
                    { "iconst0" }, { "gstore", "$cset" }, { "gload", "$rate" }, { "gstore", "$ruse" },
                    "rkeep:",
                }, tick_ceil.code()) },
                },
            },
            {
                -- Acid Bite as a Poison source. Its explosion (982bacd3, every tier) runs the generic
                -- explosion 80a2448f; per enemy hit, after the damage, the vanilla code applies Acid Bite's debuffs (words 264-288,
                -- unblockable: DebuffCanBeBlocked is not set) and returns through word 229 to the next collision. Vile Poison goes
                -- there, so Acid Bite's own debuff is already on the enemy: our physical part is cleared and not applied
                -- ("only the highest applies"); the mix as from an arrow.
                -- Acid Bite's vanilla poison (DebuffType1 = buff 904537743, flat ticks
                -- credited to the enemy; docs/mechanics/ammunition.md) is skipped when the node is owned (splices at 250 and 276:
                -- both apply paths), and Vile Poison's ticks start from the cone's damage setup ($#12 Damage1: the hit that logged
                -- Poison 68).
                name = "acid",
                source = EXPLOSION_PROGRAM, expect_id = 2048003816, expect_words = 291,
                checks = {
                    { word = 212, value = 11 }, { word = 213, value = HANDLE + 29 },   -- iconst $#29 GetRoot (the attacker: the caster)
                    { word = 216, value = 19 }, { word = 218, value = 2957839994 },    -- ecall applyDamage
                    { word = 219, value = 9 }, { word = 220, value = 223 },            -- brt L223 (the hit landed)
                    { word = 229, value = 8 }, { word = 230, value = 221 },            -- br L221 (next collision): our code goes before
                    { word = 250, value = 11 }, { word = 251, value = HANDLE + 28 },   -- iconst $DebuffDuration1 (blocked path) ...
                    { word = 256, value = 11 }, { word = 257, value = HANDLE + 27 },   -- ... $DebuffType1 ...
                    { word = 258, value = 19 }, { word = 260, value = 2448624422 },    -- ... applyBuff
                    { word = 262, value = 8 }, { word = 263, value = 235 },            -- br L235 (after it)
                    { word = 268, value = 11 }, { word = 269, value = HANDLE + 8 },    -- iconst $#8 otherRootEntity (the enemy)
                    { word = 270, value = 11 }, { word = 271, value = HANDLE + 6 },    -- iconst $#6 DebuffType (Acid Bite's)
                    { word = 272, value = 19 }, { word = 274, value = 2448624422 },    -- ecall applyBuff
                    { word = 276, value = 11 }, { word = 277, value = HANDLE + 28 },   -- iconst $DebuffDuration1 (unblockable path) ...
                    { word = 282, value = 11 }, { word = 283, value = HANDLE + 27 },   -- ... $DebuffType1 ...
                    { word = 284, value = 19 }, { word = 286, value = 2448624422 },    -- ... applyBuff
                    { word = 288, value = 8 }, { word = 289, value = 229 },            -- br L229
                },
                vars = elemental.vars(POISON),
                splices = {
                    -- owned: skip the vanilla poison (DebuffType1) on either path
                    { at = 250, code = { { "ecall", "IsSkillUnlocked", "$el_node", "$#29" }, { "brt", "@262" } } },
                    { at = 229, code = elemental.code(POISON, {
                        target = "$#8", root = "$#29", damage = "$#12", done = "el_done", clear = true,
                    }) },
                    { at = 276, code = { { "ecall", "IsSkillUnlocked", "$el_node", "$#29" }, { "brt", "@288" } } },
                },
                retarget_templates = {
                    { guid = "982bacd3-c9af-4a7e-98d9-ca06c480114e", name = "Explosion_Player_Spell_AcidCone" },
                },
            },
            {
                -- Acid Bite's ground is a Venomancy source too. The cast (sequence 37914bad, all three tiers) fires
                -- 5 Projectile_Player_Spell_AcidCone_ZoneSpawner (bcedc7ee, 0.5 s), each dropping Zone_Player_Spell_AcidCone
                -- (0ac6006c; 0.8 m, 4 s) every 2 m. The zone runs 47746ed5: every 0.1 s, per non-friendly root in it,
                -- applyBuff(Acid Bite's +25 %, word 58) then applyBuff(the vanilla poison 904537743, words 70-81); no damage.
                -- Here: the node is checked once per zone (cached; not owned = one gload per loop); owned -> instead of the vanilla
                -- poison, Vile Poison (clear: Acid Bite's debuff just landed; dot_once: the ticks only when none run, else the
                -- 0.1 s re-application would restart them forever). The ticks take the zone's DamageSetup (`no_hit`: the
                -- zone deals no hit, so these ticks do not go through the hit watcher: the setup, not dealt damage; the cone does)
                -- ($#2, config 2962365552, not set on the template: ASSUMED inherited from the cast, as the burst's Damage1; zero
                -- ticks would show it).
                name = "acid_ground",
                source = "47746ed5-c7ab-4835-850b-0dc02b1665b7", expect_id = 1498937540, expect_words = 85,
                checks = {
                    { word = 0, value = 11 },                                          -- iconst (OnEvent): the loop start
                    { word = 55, value = 8 }, { word = 56, value = 0 },                -- br L0 (after the 0.1 s wait)
                    { word = 58, value = 12 },
                    { word = 62, value = 11 }, { word = 63, value = HANDLE + 1 },      -- iconst $#1 otherRootEntity
                    { word = 64, value = 11 }, { word = 65, value = HANDLE + 18 },     -- iconst $#18 DebuffType (Acid Bite's)
                    { word = 66, value = 19 }, { word = 68, value = 2448624422 },      -- ecall applyBuff
                    { word = 70, value = 12 },
                    { word = 72, value = 11 }, { word = 73, value = HANDLE + 2 },      -- iconst $#2 DamageSetup
                    { word = 76, value = 11 }, { word = 77, value = HANDLE + 0 },      -- iconst $#0 Debuff2 (the vanilla poison)
                    { word = 78, value = 19 }, { word = 80, value = 2448624422 },      -- ecall applyBuff
                    { word = 82, value = 8 }, { word = 83, value = 22 },               -- br L22 (next collision)
                },
                vars = (function()
                    local v = { { "root", "ecs.EntityId" }, { "owned", "bool" }, { "init", "bool" }, { "yes", "bool", u8 = 1 } }
                    for _, x in ipairs(elemental.vars(POISON)) do v[#v + 1] = x end
                    return v
                end)(),
                splices = {
                    -- once per zone: is the caster's Venomancy owned? (the loop returns to word 0 every 0.1 s)
                    { at = 0, code = {
                        { "gload", "$init" }, { "brt", "go" },
                        { "ecall", "getRoot", "$root" }, { "pop" },
                        { "ecall", "IsSkillUnlocked", "$el_node", "$root" }, { "gstore", "$owned" },
                        { "gload", "$yes" }, { "gstore", "$init" },
                        "go:",
                    } },
                    -- owned: Vile Poison instead of the vanilla poison, then on to the next collision
                    { at = 70, code = (function()
                        local c = { { "gload", "$owned" }, { "brf", "vanilla" } }
                        for _, x in ipairs(elemental.code(POISON, {
                            target = "$#1", root = "$root", damage = "$#2", done = "el_done",
                            node_checked = true, clear = true, dot_once = true,
                            -- the zone deals no hit, so the hit watcher never fires: the ticks start from the zone's setup
                            -- at once (a pending marker would never be used: no ticks from the ground)
                            no_hit = true,
                        })) do c[#c + 1] = x end
                        c[#c + 1] = { "br", "@82" }
                        c[#c + 1] = "vanilla:"
                        return c
                    end)() },
                },
                retarget_templates = {
                    { guid = "0ac6006c-8b7e-430a-8bd7-0efecbf38889", name = "Zone_Player_Spell_AcidCone" },
                },
            },
        },
        extra_buffs = {
            {
                name = "vile",   -- lib/elemental_effects.lua `debuff` (what the ice mix looks for)
                base_id = POISON_ARROW_DEBUFF,
                effects_from = "base",        -- the vanilla poison look on the enemy
                slot = "Debuff",
                name_text = "Vile Poison",
                description = "Poisoned: takes 15 percent more physical damage (not with Acid Bite's weakness: the highest applies).",
                lifetime_ns = elemental.POISON_NS,
                hide_duration = false,
                saved = false,
                -- a program that does nothing (Sundered's at 0): the vanilla debuff's own would deal its tier poison
                impact = EXPOSE_WEAKNESS_PROGRAM,
                configs = taken(0),
                icon_file = "assets/icons/vile_poison.png", icon_width = 64, icon_height = 64,
                color = 4294967295,
            },
            {
                name = "vile_weak",
                base_id = HIDDEN_DEBUFF_BASE,
                slot = "Debuff",
                hidden = true,
                name_text = "Vile Poison (weakness)",
                description = "Takes 15 percent more physical damage.",
                lifetime_ns = elemental.POISON_NS,
                saved = false,
                impact = EXPOSE_WEAKNESS_PROGRAM,
                configs = taken(VILE_TAKEN),
            },
            {
                name = "vile_dot",
                base_id = POISON_BUFF,
                slot = "Debuff",
                hidden = true,
                apply_type = "Replace",       -- a new hit brings its own damage setup
                name_text = "Vile Poison (damage)",
                description = "Takes poison damage every second.",
                lifetime_ns = elemental.POISON_TICK_NS,
                saved = false,
                program_own = "vile_tick",
                -- the damage arrives through applyBuff; the tick spawns the poison arrow's tick visual
                configs = { { from_buff = POISON_ARROW_DEBUFF, same = true, config_id = TICK_VISUAL_CONFIG } },
            },
            {
                name = "frozen",   -- lib/elemental_effects.lua MIXES marker
                base_id = FROST_SLOW_BUFF,
                effects_from = "base",        -- the vanilla frost look
                -- both looks: frost and the poison arrow debuff's tufts
                effects_also = { POISON_ARROW_DEBUFF },
                slot = "Debuff",
                name_text = "Frozen Poison",
                description = "Movement speed reduced by 70 percent, takes 25 percent more physical damage, and poison damage every half second.",
                lifetime_ns = elemental.FROZEN_NS,
                hide_duration = false,
                saved = false,
                impact = FROST_SLOW_PROGRAM,
                configs = { { from_buff = FROST_SLOW_BUFF, same = true, config_id = MOVEMENT_MOD_CONFIG, value = FROZEN_SLOW } },
                -- the user's freezing_poison.png (64x64)
                icon_file = "assets/icons/freezing_poison.png", icon_width = 64, icon_height = 64,
                color = 4294967295,
            },
            {
                name = "frozen_weak",
                base_id = HIDDEN_DEBUFF_BASE,
                slot = "Debuff",
                hidden = true,
                name_text = "Frozen Poison (weakness)",
                description = "Takes 25 percent more physical damage.",
                lifetime_ns = elemental.FROZEN_NS,
                saved = false,
                impact = EXPOSE_WEAKNESS_PROGRAM,
                configs = taken(FROZEN_TAKEN),
            },
            -- the "ticks pending" markers (lib/elemental_effects.lua M.VILE_PENDING, M.FROZEN_PENDING), hidden, 0.5 s,
            -- made like Static Poison's sp_pending; the hit watcher uses one up and applies vile_dot from the hit's dealt damage
            (function()
                local b = require("lib.arrow_burst_code").marker_buff()
                b.name = "vile_pending"
                b.name_text = "Vile Poison pending"
                b.description = "Poison just landed here; the ticks follow the hit."
                b.lifetime_ns = elemental.PENDING_NS
                return b
            end)(),
            (function()
                local b = require("lib.arrow_burst_code").marker_buff()
                b.name = "frozen_pending"
                b.name_text = "Frozen Poison pending"
                b.description = "Poison and frost just met here; the ticks follow the hit."
                b.lifetime_ns = elemental.PENDING_NS
                return b
            end)(),
        },
    },
}
