-- Combat Medicine (Neutral node; the first tier of the bandage line)
-- A bandage keeps healing you in combat: hits no longer end it. VERIFIED.
--
-- How: a patched copy of the vanilla bandage interrupt watcher b60518e7 (buff 3849128604 is retargeted to it; the heal
-- buff 2418652641 and the bandage items stay vanilla). Vanilla, per hit event: healthChange < 0, not blocked,
-- isSameEntity(targetRootEntity, holder) -> removeBuff(heal, holder), dself. The copy adds, right before the removeBuff
-- (word 88, reached only from the target-root test's brt):
--   * IsSkillUnlocked(Combat Medicine, holder)  -> skip this hit (the heal is never ended);
--   * IsSkillUnlocked(Mend Pet, holder) and the hit's targetEntity is not the holder -> skip (a hit on the pet;
--     node-gated so vanilla behaviour stays, pet only).
--   skip = br @3, the vanilla loop's "next hit event". Without either node the copy behaves exactly as vanilla.
-- targetEntity (forEachHitEvent argument 17) is unconnected in vanilla, a one-word iconst0 at word 13: a splice connects it.
-- VERIFIED (test node "Hit Target"): hits on the player have targetEntity = the player; hits on the pet carry the player as
-- targetRootEntity and the pet as targetEntity.
-- Docs: docs/flameborn-skills/skills/combat-medicine.md
-- Built to the performance best practice (`docs/mechanics/core-architecture.md#performance-design`, 2026-11-24): flag node,
-- no program; the checks run only inside the watcher (10 s per bandage), only on a hit that would end the heal.
local VENOM_MASTERY = 2561298721
local ids = require("lib.ids")
local MEND_NODE = ids.node_guid("mend_pet")   -- Mend Pet uses id_guid
local H = 4294901760                         -- vanilla variable handles: 0xFFFF0000 + index

return {
    slug = "combat_medicine",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = VENOM_MASTERY, clone_expect = "Venom Mastery",
        id_guid = true,
        cost = 3, max_level = 0,
        name = { En_Us = "Combat Medicine" },
        description = { En_Us = "Your <b>Bandages</b> keep healing you in combat: being hit no longer interrupts them." },
        patches = {
            {
                name = "bandage_watcher",
                source = "b60518e7-1e19-402c-ba72-2151f8ae6c5f", expect_id = 593271183, expect_words = 108,
                checks = {
                    { word = 3, value = 11 },              -- iconst (loop head: next hit event)
                    { word = 13, value = 12 },             -- iconst0 (forEachHitEvent argument 17, targetEntity)
                    { word = 14, value = 11 },             -- iconst $targetRootEntity (argument 16 follows)
                    { word = 33, value = 19 },             -- ecall
                    { word = 34, value = 195435528 },      -- forEachHitEvent
                    { word = 81, value = 19 },             -- ecall
                    { word = 82, value = 3751994233 },     -- isSameEntity(targetRootEntity, holder)
                    { word = 84, value = 9 },              -- brt
                    { word = 85, value = 88 },             -- -> 88
                    { word = 88, value = 11 },             -- iconst
                    { word = 89, value = H + 5 },          -- $#5 holder (GetTarget::targetId)
                    { word = 94, value = 19 },             -- ecall
                    { word = 95, value = 3906534404 },     -- removeBuff
                },
                vars = {
                    { "tent", "ecs.EntityId" },
                    { "node", "skilltree_nodes.NodeReference", guid = "node" },
                    { "mend", "skilltree_nodes.NodeReference", guid = MEND_NODE },
                },
                splices = {
                    { at = 13, remove = 1, code = { { "iconst", "$tent" } } },
                    { at = 88, code = {
                        { "ecall", "IsSkillUnlocked", "$node", "$#5" }, { "brt", "@3" },
                        { "ecall", "IsSkillUnlocked", "$mend", "$#5" }, { "brf", "remove" },
                        { "ecall", "isSameEntity", "$tent", "$#5" }, { "brf", "@3" },
                        "remove:",
                    } },
                },
                retarget_buffs = { 3849128604 },
            },
        },
    },
}
