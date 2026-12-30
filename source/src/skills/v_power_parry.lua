-- Power Parry (VANILLA skill, text only): says what the node does. Vanilla: "Your Parry Power is increased by %k", but the
-- Parry shown on the shield does not change (nor anything that reads it, such as Consecrated Ground). The node raises
-- ParryProficiency_Multiplier, which counts for the stamina a parry takes from the enemy, i.e. its Stun Bar.
-- The node, its values and its program stay vanilla.
-- Docs: docs/flameborn-skills/skills/v-power-parry.md
local POWER_PARRY = 2193423673

return {
    slug = "v_power_parry",
    ops = {
        -- the parts after the first sentence are vanilla's
        { op = "detach_text", node = POWER_PARRY, field = "description", texts = { En_Us =
            "Your parries fill the enemy's <i>Stun Bar</i> by <b>%k</b> more. The Parry value of your equipment stays the same.\n\n"
            .. "<b>Parry</b>\nYou can block when equipped with any Melee weapon, Ward, or Shield. A well-timed block will "
            .. "<b>parry</b> the attack and fill up the enemy's <i>Stun Bar</i>.\n"
            .. "Wait to see a <b>flash</b> on the enemy or projectile to perform a parry.\n\n<b>Overpower</b> \n"
            .. "Attacking blocking enemies or parrying their attacks fills their <i>Stun Bar</i> until they become "
            .. "<b>overpowered</b>.\n<b>Overpowered</b> enemies are open for Merciless Attacks." } },
        { op = "detach_text", node = POWER_PARRY, field = "per_level", texts = { En_Us =
            "<b>%k</b> more <i>Stun Bar</i> fill per parry and level" } },
    },
}
