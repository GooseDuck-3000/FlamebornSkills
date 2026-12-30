-- Swiftshot Sustenance (VANILLA skill changed; Ranger node): kills with a dagger can spawn the Stamina Orb too (vanilla: bow
-- only). Chance and orb stay vanilla.
-- How: the node runs a copy of its program 382b5381 whose weapon mask has the dagger bit as well.
-- Docs: docs/flameborn-skills/skills/v-small-changes.md
local SWIFTSHOT = 1222197801

return {
    slug = "v_swiftshot_sustenance",
    ops = {
        { op = "detach_text", node = SWIFTSHOT, field = "description", texts = { En_Us =
            "Defeating an enemy with a Bow or Dagger has a <b>%k</b> chance to spawn a Stamina Orb. \n\n"
            .. "Gathering an Orb restores <b>10%%</b> of the respective resource. " } },
        { op = "detach_text", node = SWIFTSHOT, field = "per_level", texts = { En_Us = "<b>%k</b> chance per level" } },
        { op = "vanilla_build", slug = "v_swiftshot_sustenance", node = SWIFTSHOT,
            node_program_patch = "kill",
            patches = {
                { name = "kill", source = "382b5381-dca3-4ab5-9dd0-d6a724693fb1", expect_id = 2327091135, expect_words = 136,
                    -- WeaponCheck::allowedCategories: 0x0010 (RangedBow, bit 4) -> 0x2010 (and Dagger, bit 13)
                    set_data = { { offset = 320, expect = "1000", hex = "1020" } } },
            } },
    },
}
