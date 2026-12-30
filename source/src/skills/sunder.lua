-- Sunder (Warrior node; mace specialization). One-handed maces and two-handed hammers:
--   * heavy attacks and Crash Down break armor: "Sundered", +25 % physical damage taken for 6 s (a copy of the vanilla Expose Weakness
--     debuff with our icon; a separate buff, so it stacks with the dagger version and never replaces it);
--   * hits on a stunned enemy (stamina 0): "Crushed", +35 % physical damage taken for 5 s (a copy of the Breach debuff);
--   * bosses lose 25 % more stamina while a mace is hitting them (a hidden watcher debuff).
-- VERIFIED. Values: balancing pass. Docs: docs/flameborn-skills/skills/sunder.md
--
-- All data, no DLL or Lua at runtime. Node program, every frame over the hit events: the player's hit, not parried or
-- immune, weapon category type OneHandClub, TwoHandClub or TwoHandHammer (mask 0x0302), target root is an enemy.
-- Blocked hits skip the two debuffs but count for the boss bonus.
-- Boss bonus: the hit event's staminaChange is only set on blocked hits (it never fires on normal heavy hits); heavy
-- hits drain stamina inside their attack programs, which cannot be retargeted (sequence edits break the startup save).
-- So each mace hit on a boss (re)applies a hidden debuff (WATCH_LIFE_NS). Its program compares the boss's stamina every frame
-- and removes 25 % of any drop. Limits: the first hit of an engagement gets no bonus (the watcher starts after it), and
-- other stamina damage inside the window counts too.
-- Stun: stamina taken to 0 by changeAttributeValue only sets Exhausted, no stun animation (VERIFIED). When our extra
-- empties the pool, the watcher deals a 0-damage LongStun hit with the player as attacker, as the Barbarian Shout
-- does. VERIFIED: the boss plays its stun. getRoot in this debuff is the player, since the
-- player's node program applies it (as vanilla poison debuffs; the Shout needed the DLL only because it applied its
-- debuff through the enemy's ApplyBuffEvent). No DLL needed.
-- Versatile Combatant (skills/versatile_combatant.lua): with that node owned, a sword or axe primer on the player is
-- consumed by a mace hit (not blocked), which then applies Sundered on any attack and Crushed without the stun; each such mace hit gives the mace primer.
local hitcat = require("lib.hit_category")
local REBOUND = 2166505620
local ids = require("lib.ids")   -- Versatile Combatant's node and primer GUIDs
local EXPOSE_WEAKNESS_DEBUFF = 2249433406
local EXPOSE_WEAKNESS_PROGRAM = "f447bac3-4249-4868-9a98-9d583ba468a1"   -- +SusceptabilityValue on Physical, default 0.25
local BREACH_DEBUFF = 151277887
local BREACH_PROGRAM = "cbb5ff34-05e9-43c3-b31b-92f01196a893"            -- same, default 1.0
local SUSCEPTIBILITY_CONFIG = 3238450052
local FLOAT_CONFIG_BUFF = 2886977219
local STAMINA = "0a0eabad-6094-4ba2-8dc5-614d500d0a34"
local STAMINA_MAX = "15ce3c3b-155a-4f33-926e-4466a3710eb0"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local MACE_MASK = "0203"           -- raw bytes of 0x0302: OneHandClub (bit 1), TwoHandClub (8), TwoHandHammer (9)
local ENEMY_MASK = "7ce6"          -- Faction_AllEnemies, raw bytes as in vanilla 4abf7534
local HEAVY_ATTACK = 29            -- keen::actor::StateFlag
-- Crash Down (one- and two-handed maces) counts as heavy: a grounded hit within 0.3 s
-- of being airborne. Crash Down cannot be told apart at the hit (docs/mechanics/impact-programs.md, Pitfalls; Poisoned Talons used
-- 0.3 s, VERIFIED). Side effect: any mace hit within 0.3 s of landing counts.
local CRASH_WINDOW_NS = 300000000
local SUNDER_LIFE_NS = 6 * 1000000000   -- 6 s
local CRUSH_LIFE_NS = 5 * 1000000000    -- 5 s at +35 % (longer and milder than 3 s at +50 %: big maces wind up)
-- 30 s (test value): long enough for a boss's stamina to refill between two
-- heavy hits while the watcher runs. Balancing pass: back to a short window (other stamina damage inside it counts too).
local WATCH_LIFE_NS = 30 * 1000000000
local HIDDEN_DEBUFF_BASE = 3284170290   -- a Debuff-slot record, as the Shout's hidden debuff
local DEXTERITY = "bd5f7882-499c-48c7-8494-603c38940d21"
-- The Shout's shockwave weapon category: not a mace, so the stun hit does not run this node's own hit logic again.
local STUN_WEAPON_CATEGORY = "1fb46153-86da-4098-83c1-c4b03cd916af"

-- applyDamage as the Barbarian Shout's "shouted" program (vanilla 19b143a8 L144 / L189): attacker = the player.
local function stun_hit()
    return { "ecall", "applyDamage", "_", "$root", "$e", "$epos", "$nrm", "$hdir", "$amod", "_", "_", "_", "_",
        "$dexattr", "$push", "$stun", "$dmg", "$acat", "$wcat", "$mat", "_", "$cbb", "_", "_", "_", "_", "_" }
end

-- forEachHitEvent with the slots we read (25 arguments; docs/flameborn-skills/skills/momentum.md has the table).
local function hit_event()
    local slots = { [0] = "$parried", [1] = "$blocked", [5] = "$immune", [12] = "$wcat", [14] = "$hroot", [16] = "$troot",
        [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end

return {
    slug = "sunder",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 0,
        name = { En_Us = "Sunder" },
        description = { En_Us = "<b>Heavy attacks</b> and <b>Crash Down</b> with <b>Maces</b> and <b>Hammers</b> break armor: the enemy takes "
            .. "<b>25%%</b> more physical damage for 6 seconds.\n\nHitting a <b>stunned</b> enemy makes it take "
            .. "<b>35%%</b> more physical damage for 5 seconds.\n\nYour hits deal <b>25%%</b> more stamina damage to "
            .. "<b>bosses</b>." },
        programs = {
            {
                name = "stamina_watch",
                template = PROGRAM_STRUCT,
                source = {
                    vars = {
                        { "self", "ecs.EntityId" },
                        { "e", "ecs.EntityId" },
                        { "root", "ecs.EntityId" },             -- the player (the node program applied this debuff)
                        { "ttype", "ecs.TargetType" },          -- 0: as the vanilla debuffs find their target
                        -- The stun hit: the Barbarian Shout's hit values (19b143a8), damage 0, no push-back,
                        -- reaction LongStun. docs/mechanics/hits-and-reactions.md#hit-enemies-with-the-player-as-attacker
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
                        { "stamattr", "AttributeReference", guid = STAMINA },
                        { "prev", "sint32" }, { "cur", "sint32" }, { "drop", "sint32" },
                        { "ltop", "impact_nodes.ValuesCompareOperator", u8 = 1 },
                        { "eqop", "impact_nodes.ValuesCompareOperator", u8 = 0 },
                        { "zero", "float32" },
                        { "subop", "impact_nodes.ValuesMathOperator", u8 = 1 },
                        { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
                        { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },
                        { "quarter", "float32", hex = "0000803e" },
                        { "half", "float32", hex = "0000003f" },
                        { "mag", "float32" },
                        { "extra", "sint32" },
                        { "scratch", "sint32" },
                    },
                    code = {
                        { "ecall", "getSelf", "$self" }, { "pop" },
                        { "ecall", "getLockedTarget", "$e", "$ttype", "$self" }, { "pop" },
                        { "ecall", "getRoot", "$root" }, { "pop" },
                        { "ecall", "fetchAttribute", "$prev", "$stamattr", "$e" }, { "pop" },
                        "watch:",
                        { "rvm" },
                        { "ecall", "fetchAttribute", "$cur", "$stamattr", "$e" }, { "pop" },
                        { "ecall", "equal", "$ltop", "$cur", "$prev" }, { "brf", "keep" },
                        -- The drop itself emptied the pool: the game's own hit chose the stun; add nothing.
                        { "ecall", "equal", "$eqop", "$cur", "$zero" }, { "brt", "keep" },
                        { "ecall", "add", "$drop", "$subop", "$prev", "$cur" }, { "pop" },
                        { "ecall", "mul", "$mag", "$mulop", "$drop", "$quarter" }, { "pop" },
                        { "ecall", "add", "$extra", "$addop", "$mag", "$half" }, { "pop" },
                        { "ecall", "equal", "$eqop", "$extra", "$zero" }, { "brt", "keep" },
                        { "ecall", "changeAttributeValue", "$stamattr", "$subop", "$scratch", "$e", "_", "$extra" },
                        { "pop" },
                        -- read again, so our own change is not counted as a new drop
                        { "ecall", "fetchAttribute", "$cur", "$stamattr", "$e" }, { "pop" },
                        -- Our extra emptied the pool: stamina at 0 alone only sets Exhausted, no stun animation
                        -- (VERIFIED). The stun is a hit reaction, so deal the Shout's 0-damage LongStun hit.
                        { "ecall", "equal", "$eqop", "$cur", "$zero" }, { "brf", "keep" },
                        { "ecall", "getTransform", "_", "$epos", "$e" }, { "pop" },
                        stun_hit(), { "pop" },
                        "keep:",
                        { "gload", "$cur" }, { "gstore", "$prev" },
                        { "br", "watch" },
                        { "halt" },
                    },
                    shutdown = { { "halt" } },
                },
            },
        },
        extra_buffs = {
            {
                name = "watch",
                base_id = HIDDEN_DEBUFF_BASE,
                slot = "Debuff",
                name_text = "Sundering",
                description = "Loses more stamina.",
                lifetime_ns = WATCH_LIFE_NS,
                hidden = true,
                saved = false,
                program_own = "stamina_watch",
                configs = {},
            },
            {
                name = "sundered",
                base_id = EXPOSE_WEAKNESS_DEBUFF,
                slot = "Debuff",
                name_text = "Sundered",
                description = "Armor broken: takes 25 percent more physical damage.",
                lifetime_ns = SUNDER_LIFE_NS,
                hide_duration = false,
                saved = false,
                impact = EXPOSE_WEAKNESS_PROGRAM,
                configs = {},                 -- the program's default is +0.25
                -- a cracked shield (assets/icons/4046202.png, 512 px, black), scaled to the vanilla debuff
                -- art height (53 px, y 5..57) and filled white FFFFFF, alpha kept (GIMP, cubic; docs/mechanics/icons.md)
                icon_file = "assets/icons/sunder.png", icon_width = 64, icon_height = 64,
                color = 4294967295,
            },
            {
                name = "crushed",
                base_id = BREACH_DEBUFF,
                slot = "Debuff",
                name_text = "Crushed",
                description = "Takes 35 percent more physical damage.",
                lifetime_ns = CRUSH_LIFE_NS,
                hide_duration = false,
                saved = false,
                impact = BREACH_PROGRAM,
                configs = { { from_buff = FLOAT_CONFIG_BUFF, config_id = SUSCEPTIBILITY_CONFIG, value = 0.35 } },
                icon_file = "assets/icons/crushed.png", icon_width = 64, icon_height = 64,
                color = 4294967295,
            },
        },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "hroot", "ecs.EntityId" },
                    { "troot", "ecs.EntityId" },
                    { "wcat", "WeaponCategoryReference" }, hitcat.var("wcat"),
                    { "parried", "bool" }, { "blocked", "bool" }, { "immune", "bool" },
                    { "hidx", "uint32" }, { "htick", "uint32" },
                    { "mask", "WeaponCategoryTypeMask", hex = MACE_MASK },
                    { "enemy", "FactionMask", hex = ENEMY_MASK },
                    { "heavy", "actor.StateFlag", u8 = HEAVY_ATTACK },
                    -- Crash Down counts as heavy (its hit is plain Melee and Grounded; airborne window as Quick Roll)
                    { "grounded", "actor.StateFlag", u8 = 0 },
                    { "lastair", "Time" },                     -- last frame spent airborne
                    { "airwin", "Time", ns = CRASH_WINDOW_NS },
                    { "sundered", "BuffTypeReference", guid = "buff:sundered" },
                    { "slife", "Time", ns = SUNDER_LIFE_NS },
                    { "crushed", "BuffTypeReference", guid = "buff:crushed" },
                    { "clife", "Time", ns = CRUSH_LIFE_NS },
                    { "stamattr", "AttributeReference", guid = STAMINA },
                    { "smaxattr", "AttributeReference", guid = STAMINA_MAX },
                    { "stam", "sint32" }, { "smax", "sint32" },
                    { "eqop", "impact_nodes.ValuesCompareOperator", u8 = 0 },
                    { "zero", "float32" },
                    { "bosstag", "ecs.EntityTagReference", guid = "boss_tag" },
                    { "watch", "BuffTypeReference", guid = "buff:watch" },
                    { "wlife", "Time", ns = WATCH_LIFE_NS },
                    -- Versatile Combatant (node, the sword + axe primers it consumes, the mace primer it gives)
                    { "vc", "skilltree_nodes.NodeReference", guid = ids.node_guid("versatile_combatant") },
                    { "prim1", "BuffTypeReference", guid = ids.guid_for("versatile_combatant:primer_sword:buff") },
                    { "prim2", "BuffTypeReference", guid = ids.guid_for("versatile_combatant:primer_axe:buff") },
                    { "primown", "BuffTypeReference", guid = ids.guid_for("versatile_combatant:primer_mace:buff") },
                    { "plife", "Time", ns = 5000000000 },   -- 5 s (skills/versatile_combatant.lua PRIMER_NS)
                    { "primed", "bool" },
                    { "gone", "bool" },
                },
                code = {
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    -- remember the last frame spent airborne (Crash Down lands Grounded)
                    { "ecall", "isInState", "$grounded", "$root" }, { "brt", "onground" },
                    { "ltime" }, { "gstore", "$lastair" },
                    "onground:",
                    { "iconst0" }, { "gstore", "$hidx" },
                    "next:",
                    hitcat.clear[1], hitcat.clear[2],   -- a hit without a weapon is no weapon hit
                    hit_event(), { "brf", "idle" },
                    { "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "next" },
                    { "gload", "$parried" }, { "brt", "next" },
                    { "gload", "$immune" }, { "brt", "next" },
                    { "ecall", "hasWeaponCategoryType", "$mask", "$wcat" }, { "brf", "next" },
                    { "ecall", "hasFaction", "$enemy", "$troot", "_" }, { "brf", "next" },
                    { "gload", "$blocked" }, { "brt", "boss" },
                    -- Versatile Combatant (skills/versatile_combatant.lua): a sword or axe primer on the player
                    -- -> consumed, Sundered on any attack; then the mace primer for the other two
                    { "iconst0" }, { "gstore", "$primed" },
                    { "ecall", "IsSkillUnlocked", "$vc", "$root" }, { "brf", "armor" },
                    { "ecall", "hasBuff", "$prim1", "$root" }, { "brt", "consume" },
                    { "ecall", "hasBuff", "$prim2", "$root" }, { "brf", "own" },
                    "consume:",
                    { "ecall", "removeBuff", "$gone", "$prim1", "$root" }, { "pop" },
                    { "ecall", "removeBuff", "$gone", "$prim2", "$root" }, { "pop" },
                    { "iconst1" }, { "gstore", "$primed" },
                    "own:",
                    { "ecall", "applyBuff", "$primown", "$root", "_", "_", "$plife" }, { "pop" },
                    -- Armor break on heavy attacks (or a primed hit)
                    "armor:",
                    { "gload", "$primed" }, { "brt", "sunder" },
                    { "ecall", "isInState", "$heavy", "$root" }, { "brf", "crash" },
                    { "br", "sunder" },
                    -- Crash Down = a grounded hit within CRASH_WINDOW_NS of being airborne (lastair + window > now)
                    "crash:",
                    { "ecall", "isInState", "$grounded", "$root" }, { "brf", "stunned" },
                    { "gload", "$lastair" }, { "gload", "$airwin" }, { "iadd" }, { "ltime" }, { "ileq" },
                    { "brt", "stunned" },
                    "sunder:",
                    { "ecall", "applyBuff", "$sundered", "$troot", "_", "_", "$slife" }, { "pop" },
                    -- Stunned = stamina 0 on an enemy that has a stamina pool (43 templates have none)
                    "stunned:",
                    -- a primed hit (Versatile Combatant) crushes without the stun test
                    { "gload", "$primed" }, { "brt", "crush" },
                    { "ecall", "fetchAttribute", "$smax", "$smaxattr", "$troot" }, { "pop" },
                    { "ecall", "equal", "$eqop", "$smax", "$zero" }, { "brt", "boss" },
                    { "ecall", "fetchAttribute", "$stam", "$stamattr", "$troot" }, { "pop" },
                    { "ecall", "equal", "$eqop", "$stam", "$zero" }, { "brf", "boss" },
                    "crush:",
                    { "ecall", "applyBuff", "$crushed", "$troot", "_", "_", "$clife" }, { "pop" },
                    -- Bosses: start or renew the stamina watcher
                    "boss:",
                    { "ecall", "hasEntityTag", "$troot", "$bosstag" }, { "brf", "next" },
                    { "ecall", "applyBuff", "$watch", "$troot", "_", "_", "$wlife" }, { "pop" },
                    { "br", "next" },
                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" },
                },
                shutdown = { { "halt" } },
            },
        },
    },
}
