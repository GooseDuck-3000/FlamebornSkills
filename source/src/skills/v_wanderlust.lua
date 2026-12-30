-- Wanderlust (VANILLA skill, cost only): 2 skill points instead of 3. Effect, text and links stay vanilla.
-- Docs: docs/flameborn-skills/skills/v-small-changes.md
return {
    slug = "v_wanderlust",
    ops = { { op = "set_cost", node = 2670026153, cost = 2, expect = 3 } },
}
