-- Spiked Shell (Warrior node, 3 levels): an enemy whose attack you block with a shield takes 25 % of your physical armor per
-- level as blunt damage and flinches as from a normal weapon hit. Levels from item perks count too (4 = 100 %, 5 = 125 %, ...).
--
-- How (docs/flameborn-skills/skills/spiked-shell.md), all in Impact programs but the ward check:
--   * node program, every frame over the hit events (forEachHitEvent): a hit on the player themselves (targetEntity, not a
--     companion), blocked or breaking the block, not parried (a parry has its own rewards), from an enemy;
--   * with a shield: ParryProficiency_Base >= 0.75 = a shield or ward is in use, not a weapon (as Consecrated Ground), and
--     flameborn-skills.HoldsWard (src/Natives.cs) says it is no ward: no attribute tells the two apart;
--   * the damage: ArmorPoints_Physical x the node's config 168593383 (0.25 per level), handed to the debuff through applyBuff, as
--     Rend and the vanilla poison (the debuff's program reads it as config 2962365552);
--   * then the hidden 0.2 s debuff "spikes" on the attacker. Its program deals the one hit: a node program's own applyDamage ends that
--     program, a debuff applied by it has the player as root and may hit (docs/mechanics/hits-and-reactions.md, "The rule").
--     Replace: every blocked hit starts it anew, so each one is answered.
--   * the hit: Blunt damage (the enemy's blunt resistance or weakness applies), attack mod 1.0, no crit, no scaling
--     attribute, attack category AoE (alone it takes none of the melee / ranged / magic bonuses).
--     Reaction Light and push-back Normal, the values of a light weapon swing; an attack with hyperarmor against Light is not
--     interrupted, as by a weapon.
--   * no weapon category: Skill (1fb46153) makes vanilla Begone! take 30 Mana per hit, 3832918e plays a small explosion.
-- Ranged attackers are hit too, at any distance. No cooldown.
-- Docs: docs/flameborn-skills/skills/spiked-shell.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): events only, no work
-- without the node.
local REBOUND = 2166505620
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local HIDDEN_DEBUFF_BASE = 3284170290                                -- a Debuff-slot record (Sunder's watcher)
local PARRY_BASE = "1d05303a-24d0-4bc1-b7f2-d81e599de00a"            -- ParryProficiency_Base
local SHIELD_MIN = "0000403f"                                        -- 0.75: shields and wards 0.8-1.2, weapons 0.55-0.7
local ARMOR_PHYSICAL = "612d5342-7474-2d72-666e-762731004352"        -- ArmorPoints_Physical (uint32, base + adder)
local ENEMY_MASK = "7ce6"                                            -- Faction_AllEnemies, raw bytes as in vanilla 4abf7534
local BUFF_DAMAGE = 2962365552                                       -- the damage applyBuff hands to a buff's own program
local SPIKES_NS = 200000000                                          -- long enough for its one hit

-- forEachHitEvent with the slots we read (25 arguments; docs/mechanics/hits-and-reactions.md#foreachhitevent-argument-slots)
local function hit_event()
    local slots = { [0] = "$parried", [1] = "$blocked", [2] = "$broken", [14] = "$hroot", [17] = "$tgt",
        [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end

return {
    slug = "spiked_shell",
    node = {
        class = "Warrior",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        id_guid = true,
        cost = 2, max_level = 3,
        name = { En_Us = "Spiked Shell" },
        description = { En_Us = "Blocking an attack with a <b>Shield</b> deals <b>%k</b> of your <b>physical armor</b> as "
            .. "<b>blunt damage</b> to the attacker and makes it flinch." },
        per_level = { En_Us = "<b>+%k</b> of your physical armor as damage" },
        configs = {
            { config_id = 168593383, scale_factor = 0.25 },   -- 0.25 / 0.5 / 0.75, and on with bonus levels
        },
        programs = {
            {
                name = "spike_hit",
                template = PROGRAM_STRUCT,
                source = {
                    vars = {
                        { "self", "ecs.EntityId" },
                        { "e", "ecs.EntityId" },                                 -- the attacker, holder of the debuff
                        { "root", "ecs.EntityId" },                              -- the player
                        { "ttype", "ecs.TargetType" },                           -- 0: as the vanilla debuffs find their target
                        { "one", "float32", hex = "0000803f" },
                        { "dmg", "impact.DamageSetup", config = BUFF_DAMAGE },
                        { "epos", "float3" },
                        { "nrm", "float3" },
                        { "hdir", "impact.MajorDirection", u8 = 1 },             -- SourceTarget
                        { "push", "impact.PushBackForce", u8 = 2 },              -- Normal
                        { "react", "impact.HitReactionType", u8 = 2 },           -- Light
                        { "acat", "impact.AttackCategoryMask", u8 = 0x20 },      -- AoE
                        { "wcat", "WeaponCategoryReference" },                   -- none
                        { "mat", "MaterialFeedbackId", u32 = 1386548180 },       -- the Warrior Shockwave's
                        { "cbb", "bool", u8 = 0 },                               -- cannot be blocked
                        { "crit", "bool", u8 = 0 },                              -- cannot crit
                    },
                    code = {
                        { "ecall", "getSelf", "$self" }, { "pop" },
                        { "ecall", "getLockedTarget", "$e", "$ttype", "$self" }, { "pop" },
                        { "ecall", "getRoot", "$root" }, { "pop" },
                        { "ecall", "getTransform", "_", "$epos", "$e" }, { "pop" },
                        { "ecall", "applyDamage", "_", "$root", "$e", "$epos", "$nrm", "$hdir", "$one", "_", "_", "_", "_",
                            "_", "$push", "$react", "$dmg", "$acat", "$wcat", "$mat", "_", "$cbb", "$crit", "_", "_", "_", "_" },
                        { "pop" },
                        "spent:",
                        { "rvm" }, { "br", "spent" },
                        { "halt" },
                    },
                    shutdown = { { "halt" } },
                },
            },
        },
        extra_buffs = {
            {
                name = "spikes",
                base_id = HIDDEN_DEBUFF_BASE,
                slot = "Debuff",
                apply_type = "Replace",
                name_text = "Spiked Shell",
                description = "Struck by a spiked shield.",
                lifetime_ns = SPIKES_NS,
                hidden = true,
                saved = false,
                program_own = "spike_hit",
                configs = {},
            },
        },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "hroot", "ecs.EntityId" },                             -- the attacker
                    { "tgt", "ecs.EntityId" },
                    { "parried", "bool" }, { "blocked", "bool" }, { "broken", "bool" },
                    { "hidx", "uint32" }, { "htick", "uint32" },
                    { "enemy", "FactionMask", hex = ENEMY_MASK },
                    { "ppbattr", "AttributeReference", guid = PARRY_BASE },
                    { "ppb", "float32" },
                    { "shieldmin", "float32", hex = SHIELD_MIN },
                    { "armorattr", "AttributeReference", guid = ARMOR_PHYSICAL },
                    { "armor", "uint32" },
                    { "share", "float32", config = 168593383 },              -- 0.25 x level
                    { "mulop", "impact_nodes.ValuesMathOperator", u8 = 2 },
                    { "amount", "float32" },                                 -- Blunt is a float slot
                    { "dmg", "impact.DamageSetup" },
                    { "spikes", "BuffTypeReference", guid = "buff:spikes" },
                    { "life", "Time", ns = SPIKES_NS },
                },
                code = {
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    { "iconst0" }, { "gstore", "$hidx" },
                    "next:",
                    hit_event(), { "brf", "idle" },
                    { "ecall", "isSameEntity", "$tgt", "$root" }, { "brf", "next" },
                    { "gload", "$parried" }, { "brt", "next" },
                    { "gload", "$blocked" }, { "brt", "taken" },
                    { "gload", "$broken" }, { "brf", "next" },
                    "taken:",
                    { "ecall", "hasFaction", "$enemy", "$hroot", "_" }, { "brf", "next" },
                    -- a shield or ward, no weapon (positive floats compare like their bit patterns)
                    { "ecall", "fetchAttribute", "$ppb", "$ppbattr", "$root" }, { "pop" },
                    { "gload", "$shieldmin" }, { "gload", "$ppb" }, { "ileq" }, { "brf", "next" },
                    { "ecall", "flameborn-skills.HoldsWard", "$root" }, { "brt", "next" },
                    { "ecall", "fetchAttribute", "$armor", "$armorattr", "$root" }, { "pop" },
                    { "ecall", "mul", "$amount", "$mulop", "$armor", "$share" }, { "pop" },
                    { "ecall", "createDamageSetup", "$dmg", "_", "_", "$amount", "_", "_", "_", "_", "_", "_", "_", "_", "_", "_" },
                    { "pop" },
                    { "ecall", "applyBuff", "$spikes", "$hroot", "$dmg", "_", "$life" }, { "pop" },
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
