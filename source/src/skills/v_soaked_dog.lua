-- Soaked Dog (VANILLA skill, cost only): 2 skill points instead of 3. Effect, text and links stay vanilla.
-- Docs: docs/flameborn-skills/skills/v-small-changes.md
return {
    slug = "v_soaked_dog",
    ops = { { op = "set_cost", node = 4023524580, cost = 2, expect = 3 } },
}
