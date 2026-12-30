-- Snowwalker (Ranger node, Survivor group, 3 levels)
-- Snow slows you down 25 % less per level (75 % at level 3). Its own node, not part of Marshwalker: one node per terrain, so later terrain effects
-- can get their own.
-- How: the program in lib/terrain_counter.lua (shared with Marshwalker): every 100 ms, the terrain buff the player has
-- -> a counter on Movement_Mod. Nothing vanilla is touched.
-- Snow = 3436267369 (shown in game as "Frost Slow"): a terrain buff (slot TerrainDebuff), not the enemy frost slow
-- (1599942492, slot Debuff); VERIFIED on snow (probe: Movement_Mod 0.5). 49248981: ASSUMED snow too (program 0e8e8bf3,
-- the same icon). Both GUIDs constructed with docs/tools/fnv-preimage.ps1.
-- Docs: docs/flameborn-skills/skills/snowwalker.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
local terrain = require("lib.terrain_counter")

-- { buff id (comment only), GUID }
local TERRAIN = {
    { 3436267369, "612d5342-7474-2d72-666e-765d0e012977" },   -- snow, "Frost Slow" (program c67a76e0, -0.5)
    { 49248981,   "612d5342-7474-2d72-666e-76b36d005f2b" },   -- program 0e8e8bf3, -0.5, snow icon (ASSUMED snow)
}

return {
    slug = "snowwalker",
    node = {
        class = "Ranger",   -- Survivor
        type = "PassiveSkill",
        clone_of = terrain.REBOUND, clone_expect = "Rebound",
        cost = 1, max_level = 3,
        name = { En_Us = "Snowwalker" },
        description = { En_Us = "Snow slows you down <b>%k</b> less." },
        per_level = { En_Us = "<b>%k</b> less slowdown" },
        configs = terrain.configs(),
        program = terrain.program(TERRAIN),
    },
}
