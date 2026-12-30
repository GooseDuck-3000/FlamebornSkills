-- Conjuration: Totems (Mage node, 3 levels): the player's own Fire, Ice and Lightning Totems deal 7 / 14 / 21 % more
-- damage and last 3 / 4 / 5 s longer (2 s, and 1 s per level).
--
-- How: a flag node (no program of its own). src/ConjurationTotems.cs does both on the server when a totem of an owner appears, and
-- holds the numbers. The spells' own tooltips keep the vanilla values.
-- Docs: docs/flameborn-skills/skills/conjuration-totems.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620

return {
    slug = "conjuration_totems",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        id_guid = true,
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        cost = 2, max_level = 3,
        name = { En_Us = "Conjuration: Totems" },
        -- %k = the value at the current level; the 2 is the base
        description = { En_Us = "Your <b>Totems</b> deal <b>%k</b> more damage and last <b>(2 + %k)</b> seconds longer." },
        per_level = { En_Us = "<b>+7%%</b> damage, <b>+1</b> second" },
        tooltip_values = { 0.07, 1 },   -- per level; the effects: src/ConjurationTotems.cs
    },
}
