-- Barbarian's Path (VANILLA skill changed; Warrior node): +5 % damage per level with every two-handed melee weapon,
-- greatswords included (vanilla: axes, clubs and hammers; greatswords had Titan Edge, skills/v_titan_edge.lua).
-- How: our program (lib/level_attributes.lua) raises both weapon damage attributes by the node's value; the vanilla one
-- raises the one attribute its config names.
-- Docs: docs/flameborn-skills/skills/v-two-handers.md
local level_attributes = require("lib.level_attributes")
local BARBARIANS_PATH = 1173687821

return {
    slug = "v_barbarians_path",
    ops = {
        { op = "detach_text", node = BARBARIANS_PATH, field = "description", texts = { En_Us =
            "Damage with Two-Handed Axes, Clubs, Hammers and Greatswords is increased by <b>%k</b>." } },
        { op = "detach_text", node = BARBARIANS_PATH, field = "per_level", texts = { En_Us = "<b>%k</b> damage per level" } },
        { op = "vanilla_build", slug = "v_barbarians_path", node = BARBARIANS_PATH,
            program = level_attributes.program({ attributes = {
                { guid = "9dc579ef-427c-4fe2-a1b2-9b511e3946d7", factor = 1 },   -- WeaponCategoryDamageMod_TwoHand
                { guid = "d593b4af-abee-44d6-85c6-402f44a784f1", factor = 1 },   -- WeaponCategoryDamageMod_GreatSword
            } }) },
    },
}
