-- Wingfoot (VANILLA skill Ranger, renamed). Effect and cost stay vanilla; the other texts are
-- repeated word for word, because an edited node shows only the texts its edit gives.
-- Docs: docs/flameborn-skills/skills/v-small-changes.md
local RANGER = 521283386

return {
    slug = "v_ranger",
    ops = {
        { op = "detach_text", node = RANGER, field = "name", texts = { En_Us = "Wingfoot" } },
        { op = "detach_text", node = RANGER, field = "description", texts = { En_Us =
            "Increases your Dexterity and Endurance attributes by <b>%k</b>.\n\nBase Stamina Regeneration is increased by <b>%k</b>." } },
        { op = "detach_text", node = RANGER, field = "per_level", texts = { En_Us =
            "<b>%k</b> Dexterity and Endurance per level.\n<b>%k</b> Stamina Regeneration per level." } },
    },
}
