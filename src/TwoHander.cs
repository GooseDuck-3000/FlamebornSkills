// Which players hold a two-handed melee weapon (greatsword, two-handed axe, club or hammer), for the native HoldsTwoHander
// (src/Natives.cs; Titan Edge). Read 4 times a second, for Titan Edge owners only.
// Server or host only: that is where the programs' hits count.
// Written on the tick thread, read from the programs' threads.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
// Docs: docs/flameborn-skills/skills/v-two-handers.md
namespace FlamebornSkills;

using System.Collections.Concurrent;
using Kiln;

internal static class TwoHander
{
    public static readonly string[] Categories = { "GreatSword", "TwoHandAxe", "TwoHandClub", "TwoHandHammer" };

    private const uint TitanEdge = 2489448655;   // vanilla node
    private const int Every = 15;                // steps (60 a second): 4 reads a second

    private static readonly ConcurrentDictionary<EntityId, bool> Holding = new();

    public static bool IsHeld(EntityId player) => Holding.ContainsKey(player);

    public static bool IsTwoHanded(string category) => Array.Exists(Categories, c => c.Equals(category, StringComparison.OrdinalIgnoreCase));

    public static void Load()
    {
        OwnedNodes.Watch(TitanEdge);
        OwnedNodes.Changed += player => { if (OwnedNodes.Level(player, TitanEdge) == 0) Forget(player); };
    }

    public static void OnTick(in TickInfo t)
    {
        if (t.Step % Every != 0 || !OwnedNodes.Owners(TitanEdge).Any()) return;
        try
        {
            foreach (var p in Players.All)
            {
                if (OwnedNodes.Level(p.Entity, TitanEdge) == 0) continue;
                var held = p.HeldItem;
                if (!held.IsNone && IsTwoHanded(ActionSpeed.WeaponCategoryOf(new ItemId(held.Id))?.Name ?? "")) Holding[p.Entity] = true;
                else Forget(p.Entity);
            }
        }
        catch (KilnUnavailableException) { }   // kiln.players off: what was read last stays
    }

    public static void Forget(EntityId player) => Holding.TryRemove(player, out _);
}
