-- Fisherman's Resolve (VANILLA skill changed): +7 Fishing Endurance per level (vanilla 5) and 5 seconds more breath under
-- water per level.
-- How: our program (lib/level_attributes.lua) raises FishingEndurance_Adder by the node's value and Oxygen_MaxAdder by 5
-- per level (the player's Oxygen_Max is 30; that a point lasts a second is ASSUMED).
-- Docs: docs/flameborn-skills/skills/v-small-changes.md
local level_attributes = require("lib.level_attributes")
local FISHERMANS_RESOLVE = 3126571237
local ENDURANCE = 7

return {
    slug = "v_fishermans_resolve",
    ops = {
        { op = "set_config", node = FISHERMANS_RESOLVE, config_id = level_attributes.VALUE, scale_factor = ENDURANCE, expect = 5 },
        { op = "detach_text", node = FISHERMANS_RESOLVE, field = "description", tooltip_values = { ENDURANCE, 5 }, texts = { En_Us =
            "Increases your Fishing Endurance by <b>%k</b>.\n\nAllows for extended battles with hooked fish.\n\n"
            .. "You can hold your breath under water for <b>%k</b> more seconds." } },
        { op = "detach_text", node = FISHERMANS_RESOLVE, field = "per_level", texts = { En_Us =
            "<b>%k</b> Fishing Endurance and <b>5</b> seconds of breath per level" } },
        { op = "vanilla_build", slug = "v_fishermans_resolve", node = FISHERMANS_RESOLVE,
            program = level_attributes.program({ attributes = {
                { guid = "443d5eb2-d6bc-4539-b269-9ac35f76529e", factor = 1 },   -- FishingEndurance_Adder
                { guid = "e11444db-848e-4e34-9140-4c1b7b4015b6", steps = { 5, 10, 15 }, per_level = ENDURANCE },   -- Oxygen_MaxAdder
            } }) },
    },
}
