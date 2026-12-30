-- Maim (Warrior node; axe specialization). Hits with any axe (one-handed or great axe):
--   * 50 % chance: "Maimed", the enemy's movement speed is halved for 8 s (a new proc renews it);
--   * always on a crit, 15 % on other hits: "Rend", a bleed that deals the hit's damage again over 5 s, one tenth every
--     0.5 s, as Explosion damage. Up to 3 bleeds at once, each with its own damage; with all three on, a new Rend replaces
--     the third.
-- VERIFIED (slow, bleed, stacks). Docs: docs/flameborn-skills/skills/maim.md
--
-- All data, no DLL or Lua at runtime:
--   * node program, every frame over the hit events: the player's hit, not parried/blocked/immune, weapon category type
--     OneHandAxe or TwoHandAxe (mask 0x0081), physical damage, target root is an enemy (0xE67C). Rend: wasCrit or the
--     vanilla randomBranchNode -> createDamageSetup(Explosion = healthChange) -> applyBuff(Rend slot, damage), exactly how
--     Venomous Blades (4abf7534) hands a hit's damage to its poison. Maimed: randomBranchNode -> applyBuff(Maimed).
--   * Maimed: a copy of the vanilla Frost slow (buff 1599942492), running the vanilla program 7273aee2 at its default of
--     -0.5 Movement_Mod.
--   * Rend: a patched copy of the vanilla poison tick f10ff30e (its wait set to 0.5 s; damage from the buff): always the
--     "attacker = player" branch (kill credit; vanilla needs Venom Mastery for it), no poison visual, no impact effect.
--     The game has no separate bleed: a damage over time is a debuff whose program calls applyDamage. The ticks are
--     Explosion damage, which no enemy resists (docs/data/enemy-stats.md), ceil(hit x 0.1) each at attack mod 1.0
--     (as Poison they met the enemy's poison susceptibility, low on many).
--   * Versatile Combatant (skills/versatile_combatant.lua): with that node owned, a sword or mace primer on the player is
--     consumed by an axe hit, which then applies Maimed and Rend for sure (no rolls, Rend without a crit); each axe hit
--     gives the axe primer.
-- Icons: assets/icons/maim.png, rend_new2.png (64x64, transparent pixels RGB 0; docs/mechanics/icons.md#how-to).
local hitcat = require("lib.hit_category")
local REBOUND = 2166505620
local ids = require("lib.ids")   -- Versatile Combatant's node and primer GUIDs
local FROST_SLOW_BUFF = 1599942492                              -- the debuff of the vanilla node Frost
local FROST_SLOW_PROGRAM = "7273aee2-4f34-4993-a90f-b3179f1ce26b"
local POISON_BUFF = 1598185391                                  -- the Venomous Blades poison debuff
local POISON_TICK = "f10ff30e-bfb3-42e6-96b6-7ec1784421f0"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local HANDLE = 4294901760
local CHANCE_HEX = "0000003f"      -- Maimed: 0.5
local REND_CHANCE_HEX = "9a99193e" -- Rend on a normal hit: 0.15 (a crit always Rends)
local REND_TICK_HEX = "cdcccc3d"   -- 0.1 of the hit per tick (computed in the tick, rounded up)
local REND_FULL_HEX = "0000803f"   -- 1.0: the tick's AttackMod (the tenth is already in the amount)
local AXE_MASK = "8100"            -- WeaponCategoryTypeMask 0x0081: OneHandAxe (bit 0), TwoHandAxe (bit 7)
local PHYSICAL_HEX = "0700"        -- DamageTypeMask Cut | Pierce | Blunt (0x0007)
-- Faction_AllEnemies: raw bytes 7c e6 (value 0xE67C), as in vanilla 4abf7534. Swapped bytes skip Vukah, Scavengers and
-- Ancients and accept players and allies.
local ENEMY_MASK = "7ce6"
local LIFETIME_NS = 8 * 1000000000          -- Maimed: 8 s
local REND_LIFETIME_NS = 5250000000    -- ticks at 0.5..5 s; the extra quarter second lets the tenth tick land
-- the vanilla tick's total over half the time: twice the tick rate
local REND_WAIT_HEX = "0065cd1d00000000"   -- Time 0.5 s (500000000 ns) for the tick wait; vanilla 00ca9a3b00000000 = 1 s

-- forEachHitEvent with the slots we read (25 arguments; docs/flameborn-skills/skills/momentum.md has the table).
local function hit_event()
    local slots = { [0] = "$parried", [1] = "$blocked", [4] = "$crit", [5] = "$immune", [12] = "$wcat", [13] = "$dtype", [14] = "$hroot",
        [16] = "$troot", [21] = "$health", [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end

-- createDamageSetup(out, Cut, Pierce, Blunt, Fire, Ice, Fog, Lightning, Healing, Poison, Wood, Stone, Metal, Explosion)
local function poison_setup()
    local args = { "ecall", "createDamageSetup", "$rdmg" }
    -- the hit's damage as Explosion (slot 13), which no enemy resists (docs/data/enemy-stats.md tally); Poison (slot 9)
    -- is resisted widely (Skeletons 0.06, Ancients 0.51, 125 of 609 enemies at half or less)
    for i = 1, 13 do args[#args + 1] = i == 13 and "$health" or "_" end
    return args
end

-- One Rend buff (three of them, "rend", "rend2", "rend3", are the stack slots; same record, same tick program)
local function rend_slot(name)
    return {
        name = name,
        base_id = POISON_BUFF,
        slot = "Debuff",
        apply_type = "Replace",       -- all three on: a new proc starts the third over with its own damage
        name_text = "Rend",
        description = "Bleeding: takes damage every half second.",
        lifetime_ns = REND_LIFETIME_NS,
        hide_duration = false,
        saved = false,
        program_own = "rend_tick",
        configs = {},                 -- the damage arrives through applyBuff
        -- the user's rend_new2.png (64x64, clean)
        icon_file = "assets/icons/rend_new2.png", icon_width = 64, icon_height = 64,
        color = 4294967295,
    }
end

return {
    slug = "maim",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 0,
        name = { En_Us = "Maim" },
        description = { En_Us = "Your <b>Axe</b> and <b>Great Axe</b> hits have a <b>50%%</b> chance to <b>Maim</b> the "
            .. "enemy, reducing its movement speed by <b>50%%</b> for 8 seconds.\n\nHits have a <b>15%%</b> chance to <b>Rend</b> "
            .. "(<b>Critical hits</b> always): the enemy bleeds for the hit's damage again over 5 seconds. Stacks up to 3 times." },
        patches = {
            {
                name = "rend_tick",
                source = POISON_TICK, expect_id = 492488320, expect_words = 196,
                checks = {
                    { word = 1, value = HANDLE + 28 },                            -- gload $WaitTime2 (set_data below)
                    { word = 59, value = 27 }, { word = 60, value = 12 },        -- pop; start of the tick's spawnEntity
                    { word = 83, value = 27 }, { word = 84, value = 11 },        -- its pop; iconst $getRoot
                    { word = 97, value = 9 }, { word = 98, value = 103 },        -- brt L103 (Venom Mastery owned)
                    { word = 99, value = 8 }, { word = 100, value = 149 },       -- br L149 (not owned)
                    { word = 103, value = 12 },
                    { word = 127, value = 11 }, { word = 128, value = HANDLE + 19 },   -- iconst $AttackMod_Skill
                    { word = 140, value = 19 }, { word = 142, value = 2957839994 },    -- ecall applyDamage
                },
                vars = {
                    { "tickmod", "float32", hex = REND_TICK_HEX },
                    -- the tick works out
                    -- ceil(|hit| x 0.1) once per bleed and deals it at AttackMod 1.0
                    { "rfull", "float32", hex = REND_FULL_HEX },
                    { "rset", "bool" },          -- the amount is worked out
                    { "rmag", "float32" },       -- |hit| x 0.1
                    { "rint", "sint32" },        -- rounded
                    -- no float copy of rint: the Damage slot is an integer, a stored float shows as
                    -- 1082130432 (the bits of 4.0); $#17 takes rint directly
                    { "rzero", "float32" },
                    { "rone", "float32", hex = "0000803f" },
                    { "rltop", "impact_nodes.ValuesCompareOperator", u8 = 1 },
                    { "raddop", "impact_nodes.ValuesMathOperator", u8 = 0 },
                    { "rsubop", "impact_nodes.ValuesMathOperator", u8 = 1 },
                    { "rmulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
                },
                -- the tick loop waits WaitTime2 (variable 28, data offset 400, config 2854198668; the loop's first
                -- word `gload` reads it, word 1) between ticks; the buff has no configs, so the data value is the one used
                set_data = {
                    { offset = 400, expect = "00ca9a3b00000000", hex = REND_WAIT_HEX },
                    -- no explosion visual on Rend's ticks: the tick's
                    -- hit carries weapon category 3832918e (the explosive arrow's chain blast; FNV 2434ADFD, seen on every Rend tick
                    -- in the damage log), whose impact effect is that explosion. Variable 18, data offset 160: cleared, no
                    -- category (ASSUMED: no impact effect; axe would trigger Maim on its own ticks, Skill would match Cleave's mark).
                    { offset = 160, expect = "8e9132383ed0c8439230eb35bc366107", hex = "00000000000000000000000000000000" },
                },
                replace = {
                    { word = 100, value = 103 },         -- always the branch with attacker = the player
                    { word = 128, value = "$rfull" },    -- 1.0 (the tenth is in the amount)
                },
                splices = {
                    { at = 60, code = { { "br", "@84" } } },   -- no poison visual on each tick
                    -- word 103 = the player branch's applyDamage setup (word 100 sends every tick here). Once per
                    -- bleed: rint = ceil(|Damage.Explosion $#17| x 0.1) (ceil whatever the float-to-int store does: t = x
                    -- stored as int, plus 1 if t < x). Every tick: $#17 = rint, dealt at AttackMod 1.0. Kept apart from $#17
                    -- because $#17 is overwritten each tick.
                    { at = 103, code = {
                        { "gload", "$rset" }, { "brt", "rend_have" },
                        { "ecall", "mul", "$rmag", "$rmulop", "$#17", "$tickmod" }, { "pop" },
                        { "ecall", "equal", "$rltop", "$rmag", "$rzero" }, { "brf", "rend_pos" },
                        { "ecall", "add", "$rmag", "$rsubop", "$rzero", "$rmag" }, { "pop" },
                        "rend_pos:",
                        { "ecall", "add", "$rint", "$raddop", "$rmag", "$rzero" }, { "pop" },
                        { "ecall", "equal", "$rltop", "$rint", "$rmag" }, { "brf", "rend_whole" },
                        { "ecall", "add", "$rint", "$raddop", "$rint", "$rone" }, { "pop" },
                        "rend_whole:",
                        { "iconst1" }, { "gstore", "$rset" },
                        "rend_have:",
                        { "gload", "$rint" }, { "gstore", "$#17" },
                    } },
                },
            },
        },
        extra_buffs = {
            {
                name = "maimed",
                base_id = FROST_SLOW_BUFF,    -- keeps the vanilla slow's record flags
                slot = "Debuff",
                name_text = "Maimed",
                description = "Movement speed reduced by 50 percent.",
                lifetime_ns = LIFETIME_NS,
                hide_duration = false,
                saved = false,
                impact = FROST_SLOW_PROGRAM,
                configs = {},                 -- the program's default MovementMod is -0.5
                icon_file = "assets/icons/maim.png", icon_width = 64, icon_height = 64,
                color = 4294967295,           -- white: no tint; the status row skips a buff with color 0
            },
            rend_slot("rend"),
            -- stackable (fast attacks proc it several times in a row): the game has no stacking apply type (BuffApplyType: Invalid, ResetTime, ReplaceAtEnd,
            -- Replace; IDA table at 0x14183C2D0), so stacks are slot buffs as Flurry's (docs/mechanics/buffs-and-attributes.md,
            -- "Stacks with their own timers"): two more copies of Rend, each its own bleed with its own damage
            rend_slot("rend2"),
            rend_slot("rend3"),
        },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "hroot", "ecs.EntityId" },
                    { "troot", "ecs.EntityId" },
                    { "wcat", "WeaponCategoryReference" }, hitcat.var("wcat"),
                    { "parried", "bool" }, { "blocked", "bool" }, { "immune", "bool" }, { "crit", "bool" },
                    { "health", "sint32" },
                    { "hidx", "uint32" }, { "htick", "uint32" },
                    { "mask", "WeaponCategoryTypeMask", hex = AXE_MASK },
                    -- the hit must carry physical damage (Cut, Pierce or Blunt; bits 0-2, docs/data/enums.md)
                    { "dtype", "DamageTypeMask" },
                    { "phys", "DamageTypeMask", hex = PHYSICAL_HEX },
                    { "anyof", "bool" },   -- 0: any of the mask's types
                    { "enemy", "FactionMask", hex = ENEMY_MASK },
                    { "chance", "float32", hex = CHANCE_HEX },
                    { "debuff", "BuffTypeReference", guid = "buff:maimed" },
                    { "life", "Time", ns = LIFETIME_NS },
                    { "rchance", "float32", hex = REND_CHANCE_HEX },   -- normal hits only (crits skip the roll)
                    { "rend", "BuffTypeReference", guid = "buff:rend" },
                    { "rend2", "BuffTypeReference", guid = "buff:rend2" },   -- stack slots
                    { "rend3", "BuffTypeReference", guid = "buff:rend3" },
                    { "rlife", "Time", ns = REND_LIFETIME_NS },
                    { "rdmg", "impact.DamageSetup" },
                    -- Versatile Combatant (node, the sword + mace primers it consumes, the axe primer it gives)
                    { "vc", "skilltree_nodes.NodeReference", guid = ids.node_guid("versatile_combatant") },
                    { "prim1", "BuffTypeReference", guid = ids.guid_for("versatile_combatant:primer_sword:buff") },
                    { "prim2", "BuffTypeReference", guid = ids.guid_for("versatile_combatant:primer_mace:buff") },
                    { "primown", "BuffTypeReference", guid = ids.guid_for("versatile_combatant:primer_axe:buff") },
                    { "plife", "Time", ns = 5000000000 },   -- 5 s (skills/versatile_combatant.lua PRIMER_NS)
                    { "primed", "bool" },
                    { "gone", "bool" },
                },
                code = {
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    { "iconst0" }, { "gstore", "$hidx" },
                    "next:",
                    hitcat.clear[1], hitcat.clear[2],   -- a hit without a weapon is no weapon hit
                    hit_event(), { "brf", "idle" },
                    { "ecall", "isSameEntity", "$hroot", "$root" }, { "brf", "next" },
                    { "gload", "$parried" }, { "brt", "next" },
                    { "gload", "$blocked" }, { "brt", "next" },
                    { "gload", "$immune" }, { "brt", "next" },
                    { "ecall", "hasWeaponCategoryType", "$mask", "$wcat" }, { "brf", "next" },
                    -- Rend's own ticks are the player's hits too, and with their category cleared they pass the axe check: each tick
                    -- would roll Rend and Maimed, and a new Rend from a tick replaces the bleed with a tenth of the tick (seen in the
                    -- damage log: shrinking bleeds, falling off early, "ineffective"). The ticks carry no physical damage (Explosion):
                    -- requiring physical damage skips them and keeps Cleave's copies (attack Other, but the axe's Cut)
                    { "ecall", "hasDamageType", "$phys", "$anyof", "$dtype" }, { "brf", "next" },
                    { "ecall", "hasFaction", "$enemy", "$troot", "_" }, { "brf", "next" },
                    -- Versatile Combatant (skills/versatile_combatant.lua): a sword or mace primer on the player
                    -- -> consumed, this hit primed (no rolls, Rend without a crit); then the axe primer for the other two
                    { "iconst0" }, { "gstore", "$primed" },
                    { "ecall", "IsSkillUnlocked", "$vc", "$root" }, { "brf", "rolls" },
                    { "ecall", "hasBuff", "$prim1", "$root" }, { "brt", "consume" },
                    { "ecall", "hasBuff", "$prim2", "$root" }, { "brf", "own" },
                    "consume:",
                    { "ecall", "removeBuff", "$gone", "$prim1", "$root" }, { "pop" },
                    { "ecall", "removeBuff", "$gone", "$prim2", "$root" }, { "pop" },
                    { "iconst1" }, { "gstore", "$primed" },
                    "own:",
                    { "ecall", "applyBuff", "$primown", "$root", "_", "_", "$plife" }, { "pop" },
                    "rolls:",
                    -- Rend: rolled on its own, before Maimed
                    { "gload", "$primed" }, { "brt", "rend" },
                    -- a crit Rends for sure, a normal hit with REND_CHANCE_HEX
                    { "gload", "$crit" }, { "brt", "rend" },
                    { "ecall", "randomBranchNode", "$rchance" }, { "brf", "slow" },
                    "rend:",
                    poison_setup(), { "pop" },
                    -- the first Rend slot not on the enemy; all three on -> the third is replaced (Replace)
                    { "ecall", "hasBuff", "$rend", "$troot" }, { "brf", "rend_apply" },
                    { "ecall", "hasBuff", "$rend2", "$troot" }, { "brf", "rend_apply2" },
                    { "ecall", "applyBuff", "$rend3", "$troot", "$rdmg", "_", "$rlife" }, { "pop" },
                    { "br", "slow" },
                    "rend_apply2:",
                    { "ecall", "applyBuff", "$rend2", "$troot", "$rdmg", "_", "$rlife" }, { "pop" },
                    { "br", "slow" },
                    "rend_apply:",
                    { "ecall", "applyBuff", "$rend", "$troot", "$rdmg", "_", "$rlife" }, { "pop" },
                    "slow:",
                    { "gload", "$primed" }, { "brt", "maim" },
                    { "ecall", "randomBranchNode", "$chance" }, { "brf", "next" },
                    "maim:",
                    { "ecall", "applyBuff", "$debuff", "$troot", "_", "_", "$life" }, { "pop" },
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
