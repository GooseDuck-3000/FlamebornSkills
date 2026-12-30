-- Shrapnel Blast (VANILLA skill changed; Ranger node): every target an Explosive Arrow hits raises its damage by 10 %, at most
-- by 50 % (vanilla: no limit).
-- Only the text is here. The cap is in the copy of the arrow's blast program that skills/v_echoing_explosives.lua builds.
-- Docs: docs/flameborn-skills/skills/v-small-changes.md
local SHRAPNEL_BLAST = 2757603307

return {
    slug = "v_shrapnel_blast",
    ops = {
        { op = "detach_text", node = SHRAPNEL_BLAST, field = "description", texts = { En_Us =
            "Every target hit with an <b>Explosive Arrow</b> increases its damage by <b>10%%</b>, up to <b>50%%</b>." } },
    },
}
