-- Heavy Hitter (VANILLA skill changed): two-handed melee weapons attack 12 % faster (vanilla 10 %).
-- How: the vanilla node opens the next swing's window earlier (its config only feeds the tooltip) and keeps doing so;
-- src/Speed.cs adds the missing 1.12 / 1.10 for its owners' two-handed weapons through Kiln's ActionSpeed.
-- Docs: docs/flameborn-skills/skills/v-two-handers.md
return {
    slug = "v_heavy_hitter",
    ops = { { op = "set_config", node = 3377542145, config_id = 1674724000, value = 0.12, expect = 0.1 } },
}
