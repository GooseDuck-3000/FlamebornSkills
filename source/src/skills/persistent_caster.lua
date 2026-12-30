-- Concentration (Mage node; slug persistent_caster)
-- A staff cast cancelled before it fires keeps its progress for 5 s. Staves only: bows draw in 0.6-1 s, staves cast for
-- 4 s and more.
-- How: a flag node; the DLL does the work (native/src/persistent_caster.cpp); Lua only reports ownership
-- (ingame/persistent_caster.lua). The slug keeps the working name: the node id is derived from it, so it never changes.
-- Docs: docs/flameborn-skills/skills/persistent-caster.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local REBOUND = 2166505620

return {
    slug = "persistent_caster",
    node = {
        class = "Mage",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        id_guid = true,
        cost = 3, max_level = 0,
        name = { En_Us = "Concentration" },
        description = { En_Us = "When you cancel a <b>staff</b> spell before it fires, you keep your casting progress "
            .. "for <b>5</b> seconds." },
    },
}
