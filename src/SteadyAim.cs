// Steady Aim (slug steady_aim): holding a bow at full draw raises the shot's damage by 20 % at full draw and 20 % more per
// full second held, up to +100 % (tier V after 4 s held), shown as the buffs "Steady Aim I".."V".
// Two layers, as in the core: this part decides the tier and applies its buff; the node program (skills/steady_aim.lua)
// turns the highest tier buff on the player into WeaponCategoryDamageMod_Bow + 0.2 x tier and removes the lower ones. A tier
// buff lives 0.8 s after its last renewal (applyType ResetTime), so it is still on when the arrow spawns after the release
// and takes the player's combat attributes (VERIFIED in the core: 42 -> 50 -> 83).
// The draw, from the player's replicated ranged weapon (Ecs.NetworkRangedWeapon, server world): state AimAndCharge with a
// bow (weaponParameters.weaponType); the charge is complete when the time since the state started reaches chargeDuration
// (docs/mechanics/attack-speed-and-animation.md). The time is counted here from the first read that sees this charge (the
// same stateStartTime): up to one read late, never early, as the core's Lua counted it (Kiln has no bow-draw event; its
// spell events cover staffs). Tier = 1 at full draw + whole seconds held, up to 5; renewed at every read while earned.
// Server and host only. Reads 4 times a second, only for players who own the node.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
// Docs: docs/flameborn-skills/skills/steady-aim.md; docs/flameborn-skills/kiln-port.md "Batch 9"
namespace FlamebornSkills;

using Kiln;

internal static class SteadyAim
{
    private const int Every = 15;      // steps (60 a second): 4 reads a second
    private const int MaxTier = 5;

    private static readonly Guid[] Tiers =
    {
        BuffGuids.SteadyAimTier1, BuffGuids.SteadyAimTier2, BuffGuids.SteadyAimTier3, BuffGuids.SteadyAimTier4,
        BuffGuids.SteadyAimTier5,
    };

    // per player: the charge being timed (its stateStartTime) and when this part first saw it
    private static readonly Dictionary<EntityId, (long Start, long SeenMs)> Charges = new();
    private static int _step;
    private static bool _off;
    private static Logger? _log;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.SteadyAim);
    }

    public static void Forget(EntityId player) => Charges.Remove(player);

    // tick thread
    public static void OnTick(in TickInfo t)
    {
        if (_off || ++_step % Every != 0) return;
        foreach (var player in OwnedNodes.Owners(NodeIds.SteadyAim))
        {
            Ecs.NetworkRangedWeapon rw;
            try
            {
                if (!Ecs.TryGet(player, out rw)) { Charges.Remove(player); continue; }
            }
            catch (KilnUnavailableException ex)
            {
                _off = true;
                _log?.Info("steady aim: off: " + ex.Message);
                return;
            }
            if (rw.currentState != Ecs.RangedWeapon_State.AimAndCharge
                || rw.weaponParameters.weaponType != Ecs.RangedWeapon_WeaponType.Bow)
            {
                Charges.Remove(player);
                continue;
            }
            var now = Environment.TickCount64;
            long start = (long)rw.stateStartTime.value;
            if (!Charges.TryGetValue(player, out var c) || c.Start != start) Charges[player] = c = (start, now);
            var chargeMs = (long)rw.weaponParameters.chargeDuration.value / 1_000_000;
            var heldMs = now - c.SeenMs - chargeMs;
            if (heldMs < 0) continue;                       // not fully drawn yet
            var tier = (int)Math.Min(MaxTier, 1 + heldMs / 1000);
            Abilities.ApplyBuff(player, Tiers[tier - 1], null, player);
        }
    }
}
