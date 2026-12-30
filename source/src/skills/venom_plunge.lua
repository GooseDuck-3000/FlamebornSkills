-- Crash Down: Talons (Neutral node, behind Venomous Blades; 1 level, 3 points; docs call it Poisoned Talons; slug venom_plunge, kept so the node id stays)
-- The landing hit of Crash Down with Daggers always poisons. VERIFIED.
-- Built as data (docs/mechanics/impact-programs.md#how-to).
--
-- Why "primed": the hit itself cannot be told apart. VERIFIED in game by diagnostic
-- builds of the perk patch:
--   * the patched perk program runs (check off -> every dagger hit poisoned, Crash Down too);
--   * attack category: Crash Down is plain Melee (AoE 0x20 and any of 0x5E both missed it);
--   * state at the hit: not-Grounded caught light air attacks only; Jumping/Falling caught nothing new.
--     Crash Down counts as Grounded at impact, with no jump state.
-- Programs only get hit/collision/parry/in-range events, nothing for "attack started". So the node runs its own
-- program (like Veil of Night) that polls every 50 ms: while NOT Grounded it applies the hidden "Poisoned Talons"
-- buff (0.3 s, renewed), so the buff ends 0.3 s after landing. The patched perk program guarantees poison on
-- dagger hits while the attacker has that buff AND is Grounded: the landing hit (Crash Down counts as Grounded at
-- impact); light attacks in the air (not Grounded) keep the normal chance. Every enemy in the landing blast is
-- poisoned (the buff runs out, it is not consumed per hit). Side effect: a ground hit within 0.3 s of any landing.
-- VERIFIED: with "primed while airborne" Crash Down always poisoned. HeavyAttack is NOT usable: "airborne AND
-- HeavyAttack" never primed.
--
-- Perk patch: copy of 4abf7534 (the seven Perk_OnDamage_Dealt_Debuff_Poisoned_T* perks; daggers only, chance
-- roll -> applyBuff). Splice at word 111 (after the damage setup, before the Venomous Blades chance branch):
--   if IsSkillUnlocked(this node, attacker) and hasBuff(primed, attacker): applyBuff exactly as the Venomous
--   Blades branch does (BuffType $#20, target $#2, damage $#22), then next hit (L89).
-- The perks are retargeted to the copy. Without the poison perk on the dagger nothing runs (like vanilla).
-- Docs: docs/flameborn-skills/skills/poisoned-talons.md
local VENOMOUS_BLADES = 1985702775
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local HANDLE = 4294901760   -- 0xFFFF0000 + variable index
local PRIMED_NS = 300000000   -- 0.3 s: renewed every 50 ms while airborne, so it ends 0.3 s after landing
return {
    slug = "venom_plunge",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = VENOMOUS_BLADES, clone_expect = "Venomous Blades",
        id_guid = true,
        cost = 3, max_level = 0,
        name = { En_Us = "Crash Down: Talons" },
        description = { En_Us = "<b>Crash Down</b> with Daggers always poisons the enemies it hits "
            .. "when using Daggers with the <b>Venomous Blades</b> perk." },
        -- Indicator only: Veil of Night's proven setup (Nemesis's program with both values 0).
        buff = {
            base_id = 3819962759,
            name = "Poisoned Talons",
            description = "Your Dagger hits poison every time.",
            lifetime_ns = PRIMED_NS,
            hidden = true,   -- no indicator needed
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        },
        program = {
            template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Silent Stride's)
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "buff", "BuffTypeReference", guid = "buff" },
                    { "life", "Time", ns = PRIMED_NS },
                    { "wait", "Time", ns = 50000000 },
                    { "was", "bool" },
                    { "grounded", "actor.StateFlag", u8 = 0 },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    { "ecall", "isInState", "$grounded", "$root" }, { "brt", "wait" },
                    { "ecall", "applyBuff", "$buff", "$root", "_", "_", "$life" }, { "pop" },
                    "wait:",
                    { "gload", "$wait" }, { "ltime" }, { "iadd" },
                    "tick:",
                    { "dup" }, { "ltime" }, { "ileq" }, { "brt", "go" }, { "rvm" }, { "br", "tick" },
                    "go:",
                    { "pop" },
                    { "br", "loop" },
                    { "halt" },
                },
                shutdown = {
                    { "ecall", "removeBuff", "$was", "$buff", "$root" }, { "pop" },
                    { "halt" },
                },
            },
        },
        patches = {
            {
                name = "poison_perk",
                source = "4abf7534-ad1c-45f3-9ba7-adbe812ea3bf", expect_id = 688310404, expect_words = 190,
                checks = {
                    { word = 89, value = 8 }, { word = 90, value = 77 },            -- L89: br L77 (next hit)
                    { word = 111, value = 11 }, { word = 112, value = HANDLE + 0 }, -- iconst $0 rootEntity
                    { word = 115, value = 19 }, { word = 117, value = 0x4b131213 }, -- IsSkillUnlocked (Venomous Blades)
                    { word = 154, value = 11 }, { word = 155, value = HANDLE + 22 },-- damage $22 (skill branch)
                    { word = 158, value = 11 }, { word = 159, value = HANDLE + 20 },-- BuffType $20
                    { word = 160, value = 19 }, { word = 162, value = 0x91f30b26 }, -- applyBuff
                },
                vars = {
                    { "node", "skilltree_nodes.NodeReference", guid = "node" },
                    { "primed", "BuffTypeReference", guid = "buff" },
                    { "grounded", "actor.StateFlag", u8 = 0 },
                },
                splices = {
                    { at = 111, code = {
                        { "ecall", "IsSkillUnlocked", "$node", "$#0" }, { "brf", "skip" },
                        { "ecall", "hasBuff", "$primed", "$#0" }, { "brf", "skip" },
                        { "ecall", "isInState", "$grounded", "$#0" }, { "brf", "skip" },   -- landing hits only
                        { "ecall", "applyBuff", "$#20", "$#2", "$#22", "_", "_" }, { "pop" },
                        { "br", "@89" },
                        "skip:",
                    } },
                },
                retarget_perks = {
                    "f2c7c6ff-3a01-489a-a9a5-3a85a396dd9a",   -- T1
                    "10b7b337-1c62-407e-9ea7-3c8c56078d9c",   -- T2
                    "e6a05fa9-ee3f-4ee3-a993-21089a3ad22f",   -- T3
                    "b8472dec-beac-431f-9454-e6802d7baab6",   -- T4
                    "cd229204-5569-4f0b-ac6a-a43a54e7b19f",   -- T5
                    "63cf67dd-256e-4236-988d-27eab33c4dae",   -- T6
                    "a6f9436e-9b11-4787-835e-ed6f9e2cf0cb",   -- T7
                },
            },
        },
    },
}
