-- But what about second 'last meal'? (Ranger node; follows Last Meal; slug full_belly, the DLL log says Full Belly)
-- Food buffs get their full duration back, and still persist through death.
--
-- How: Last Meal (2998370207) has no program and no config: the game checks the node natively. The buff apply halves the
-- food duration through a small multiplier function and turns off despawn-on-death, both when Last Meal is owned. The
-- core DLL (native/src/last_meal.cpp) replaces that multiplier: no * 0.5 when the player also owns this node (server:
-- the player the buff is for; tooltip: the local player's skill UI). This node is only the flag (a clone of Last Meal
-- itself: no program, no config). The DLL logs "Full Belly ready".
-- Docs: docs/flameborn-skills/skills/full-belly.md
local LAST_MEAL = 2998370207
return {
    slug = "full_belly",   -- NEVER change: the DLL derives the node id from it (fnv1a32("bs:node:full_belly"))
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = LAST_MEAL, clone_expect = "Last Meal",
        cost = 2, max_level = 0,
        name = { En_Us = "But what about second 'last meal'?" },
        description = { En_Us = "Requires <b>Last Meal</b>. Your Food buffs last their full duration again, and still persist through death." },
    },
}
