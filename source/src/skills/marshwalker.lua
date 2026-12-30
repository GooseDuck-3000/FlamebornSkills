-- Marshwalker (Ranger node, Survivor group, 3 levels)
-- The movement penalty of mud and tar is cut by 25 % per level (75 % at level 3). VERIFIED in mud and tar. Tar still damages over time (vanilla).
-- How: built like Fresh Air (skills/catch_breath.lua), a counter in the node's own program; nothing vanilla is touched:
--   * node: a clone of Rebound (2166505620); its attribute config (921759303) retargeted to Movement_Mod.
--   * node program (lib/terrain_counter.lua): every 100 ms: which terrain debuff does the player have (hasBuff over the
--     list below; the game has one terrain slot, BuffContainer.terrainDebuff, so at most one is active) -> the counter
--     wanted = 25 % per level of that debuff's own penalty (vanilla config 1708414365 MovementMod, Add on Movement_Mod). When it
--     changes: revert the old counter, apply the new one (Add, same attribute). Shutdown (respec, death, world exit):
--     revert.
--   * The terrain buffs' GUIDs: two are real (named in vanilla program 4903a7fc), the rest are constructed with
--     docs/tools/fnv-preimage.ps1 (FNV-1a of the GUID = the buff id; docs/mechanics/buffs-and-attributes.md).
-- Tar = 959210608 ("TarDebuff"; VERIFIED with the probe: the node lifts Movement_Mod in tar).
-- Docs: docs/flameborn-skills/skills/marshwalker.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24):
-- runs only for owners, in the game's VM, no Lua, no DLL.
local terrain = require("lib.terrain_counter")   -- the program, shared with Snowwalker

-- { buff id (comment only), GUID }; program defaults from impact_programs.jsonl
local TERRAIN = {
    { 3867433973, "e09c0103-adc1-44fe-b0d6-139f86d7a6f7" },   -- "MudDebuff" (program 1ca06dc7, -0.5; real GUID)
    { 959210608,  "f8fa0875-0064-43f6-9ec8-84e1650ef572" },   -- "TarDebuff" (program 11bd1799, -0.5; real GUID)
    { 1664823932, "612d5342-7474-2d72-666e-768c9200fed5" },   -- program 11bd1799 (tar family), -0.5
    { 2717333861, "612d5342-7474-2d72-666e-766cb101be6a" },   -- program 4903a7fc (names Mud + Tar), -0.5
    { 896544307,  "612d5342-7474-2d72-666e-76078700c5e1" },   -- program 4903a7fc, -0.5
}
-- Deep Mud = 3867433973 (VERIFIED with the probe: the node lifts Movement_Mod, back to 0.5 without it). Not countered: snow
-- (3436267369, 49248981: Snowwalker), the unnamed 4024245126 (-0.6), 960793781 (-0.5), 2633615821 (-0.3, burn), 1871530193 (hidden).

return {
    slug = "marshwalker",
    node = {
        class = "Ranger",   -- Survivor
        type = "PassiveSkill",
        clone_of = terrain.REBOUND, clone_expect = "Rebound",
        cost = 1, max_level = 3,
        name = { En_Us = "Marshwalker" },
        description = { En_Us = "Mud and tar slow you down <b>%k</b> less." },
        per_level = { En_Us = "<b>%k</b> less slowdown" },
        configs = terrain.configs(),
        program = terrain.program(TERRAIN),
    },
}
