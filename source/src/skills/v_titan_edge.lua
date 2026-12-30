-- Titan Edge (VANILLA skill changed; Warrior node): with a two-handed melee weapon in hand, +1 % critical chance and +5 %
-- critical damage per level (vanilla: +5 % greatsword damage per level, now part of skills/v_barbarians_path.lua).
-- How: our program (lib/level_attributes.lua) holds both bonuses while the C# native HoldsTwoHander (src/TwoHander.cs)
-- says yes. The node's value (0.05 per level) is the critical damage; the critical chance is a fifth of it.
-- The crit chance is the melee one; critical damage has one attribute for all attacks, so an off-weapon hit (a thrown item)
-- made with the two-hander in hand gets it too.
-- Docs: docs/flameborn-skills/skills/v-two-handers.md
local level_attributes = require("lib.level_attributes")
local TITAN_EDGE = 2489448655

return {
    slug = "v_titan_edge",
    ops = {
        -- tooltip_values: per level, one for each %k; the hover card shows the value at the player's level (src/LevelTexts.cs)
        { op = "detach_text", node = TITAN_EDGE, field = "description", tooltip_values = { 0.01, 0.05 }, texts = { En_Us =
            "While you hold a Two-Handed melee weapon, your Critical Chance is increased by <b>%k</b> and your "
            .. "Critical Damage by <b>%k</b>." } },
        { op = "detach_text", node = TITAN_EDGE, field = "per_level", texts = { En_Us =
            "<b>1%%</b> Critical Chance and <b>%k</b> Critical Damage per level" } },
        { op = "vanilla_build", slug = "v_titan_edge", node = TITAN_EDGE,
            program = level_attributes.program({ gate = "flameborn-skills.HoldsTwoHander", attributes = {
                { guid = "1b61182f-9392-4e20-be07-91ee1914158e", factor = 0.2 },   -- CritChance_Adder_Melee
                { guid = "5cb226d7-1e6a-4247-8913-3fc2e88a4b60", factor = 1 },     -- CritDamageMod_Adder
            } }) },
    },
}
