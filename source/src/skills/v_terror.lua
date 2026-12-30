-- Terror (VANILLA skill changed; value only): a critical spell hit stuns with 15 % chance per level (vanilla 20 %).
-- The node's program 4ec84d72 reads the chance from the node's config, which the tooltip shows too.
-- Docs: docs/flameborn-skills/skills/v-small-changes.md
local TERROR = 2900625199

return {
    slug = "v_terror",
    ops = {
        { op = "set_config", node = TERROR, config_id = 3726022082, scale_factor = 0.15, expect = 0.2 },
    },
}
