-- Melody of the Sun (Neutral node; slug night_song)
-- Playing a musical instrument at night while sheltered and warm (qualifying for Rested) speeds up the night just like
-- sleeping in a bed (60x solo, scaled by player count in co-op).
-- How:
--   * Flag node (no Impact program).
--   * Lua (ingame/bard.lua) reports node ownership to the DLL (night_song.configure) on change only.
--   * DLL (native/src/night_song.cpp): 1-site hook on has_state_flag(actor, Sleeping) at RVA 0x34D7A9 inside
--     server_nighttime_skip; when enabled, counts PlayingInstrument (10) + Sheltered (8) + Warm (16) as sleeping for
--     the night speed-up only (never modifies Actor state flags).
-- The slug keeps the working name "Night Song": the node id is derived from it, so it never changes.
-- Docs: docs/flameborn-skills/skills/bard-skills.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local VENOM_MASTERY = 2561298721   -- flag node (no vanilla program)

return {
    slug = "night_song",
    node = {
        class = "Neutral",
        type = "ActiveSkill",
        clone_of = VENOM_MASTERY, clone_expect = "Venom Mastery",
        icon_files = {
            -- docs/flameborn-skills/icons/icon-r05-c03.md: 110x110 centered extra-fuzzy INT-blue / inactive gray pair (v3, >=5 px padding)
            active = { file = "assets/icons/icon_r05_c03_blue_110_v3.png", width = 110, height = 110 },
            inactive = { file = "assets/icons/icon_r05_c03_gray_110_v3.png", width = 110, height = 110 },
        },
        cost = 3, max_level = 0,
        name = { En_Us = "Melody of the Sun" },
        description = { En_Us = "Playing a musical instrument at <b>night</b> while <b>sheltered</b> and <b>warm</b> "
            .. "accelerates the passage of night just like sleeping in a bed." },
    },
}
