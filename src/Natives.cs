// Synchronous Impact natives our programs call (Kiln's [ImpactNative]: the build generates the registration and the
// typed entry in impact/natives.json; tools/build.py's NATIVE_DECL declares the same for its offline cook).
//
// IsBoss(target): 1 when the entity's template has the game's Boss component (Kiln's CreatureRanks; [AnyThread],
// cached per template, never throws), so modded boss clones count too. It replaces the core's own boss entity tag,
// which Kiln cannot create or add to vanilla templates; the generator turns the core's hasEntityTag(x, boss tag)
// calls into this one (tools/kiln_source.lua). Used by Venom Bane (poison ticks on bosses) and Sunder (the boss
// stamina watcher). A target Kiln cannot rank (null: a prop, a dummy, or the game's reads off) is no boss.
// HoldsWard(player): 1 when the player's off-hand slot has a ward, not a shield (src/OffHand.cs keeps it). Used by Spiked Shell.
// HoldsTwoHander(player): 1 while the player holds a two-handed melee weapon (src/TwoHander.cs keeps it). Used by Titan Edge.
// ShieldMana(out mana, player, share): this share of the parry value of the player's ward, half of it for a shield (src/ZealousReserves.cs). Used by Zealotry.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): IsBoss cached per template by Kiln (CreatureRanks), any thread.
// Docs: docs/flameborn-skills/kiln-port.md "Batch 3, rest of point 1"
using Kiln;

namespace FlamebornSkills;

public static class BossNatives
{
    [ImpactNative("IsBoss")]
    public static bool IsBoss(EntityId target) => CreatureRanks.Of(target) == CreatureRank.Boss;
}

public static class OffHandNatives
{
    [ImpactNative("HoldsWard")]
    public static bool HoldsWard(EntityId player) => OffHand.IsWard(player);
}

public static class TwoHanderNatives
{
    [ImpactNative("HoldsTwoHander")]
    public static bool HoldsTwoHander(EntityId player) => TwoHander.IsHeld(player);
}

public static class ShieldManaNatives
{
    [ImpactNative("ShieldMana")]
    public static bool ShieldMana(out int mana, EntityId player, float share)
    {
        mana = ZealousReserves.ManaOf(player, share);
        return true;
    }
}
