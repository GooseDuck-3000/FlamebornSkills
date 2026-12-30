-- Mend Pet (Neutral node, behind the companions)
-- When the player uses a bandage on themselves, their companion heals too.
--
-- How: the vanilla bandage applies two buffs (docs/flameborn-skills/skills/wolf-companion.md "Bandages"): the heal 2418652641 (10 s, every
-- second Health_Max x HealPercentage, the % supplied by the item) and a hidden watcher 3849128604 that removes the heal
-- on an unblocked hit. Neither is put on the pet. Instead the pet's own program (lib/pets.lua, "mend") notices the heal
-- buff appearing on the player and heals itself for 10 s, every second
--     Health_Max x min(4 % + 0.1 % per player level, 8 %)   (level 40 and up: 8 %, the T7 bandage)
-- so nothing can interrupt it. A flag node (Venom Mastery clone, id_guid) that the pet's program checks.
-- Docs: docs/flameborn-skills/skills/wolf-companion.md
local VENOM_MASTERY = 2561298721
return {
    slug = "mend_pet",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = VENOM_MASTERY, clone_expect = "Venom Mastery",
        id_guid = true,
        cost = 2, max_level = 0,
        name = { En_Us = "Mend Pet" },
        description = { En_Us = "When you use a <b>Bandage</b> on yourself, your <b>Companion</b> is mended too: it "
            .. "regains <b>4%%</b> of its health every second for 10 seconds, <b>+0.1%%</b> per level of yours (at most "
            .. "<b>8%%</b>). Its healing is not interrupted by hits." },
    },
}
