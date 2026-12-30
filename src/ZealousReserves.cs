// Zealotry (internal name: Zealous Reserves): the parry value of each owner's shield, for the native ShieldMana (src/Natives.cs) that
// the node's program asks with its share (source/src/skills/zealous_reserves.lua applies the Mana).
// A shield counts at half of its parry value, a ward in full; the item's name tells them apart, as in src/OffHand.cs.
// Read from the item in the shield slot, twice a second, for owners only: the player's own parry attribute follows
// what is in hand, so it would change with the staff out.
// Server or host only: that is where the programs run. Written on the tick thread, read from the programs' threads.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
// Docs: docs/flameborn-skills/skills/zealous-reserves.md
namespace FlamebornSkills;

using System.Collections.Concurrent;
using Kiln;

internal static class ZealousReserves
{
    private const int Every = 30;   // steps (60 a second)
    private const string ParryFactor = "impactValues.0x735fbce8";   // ParryProficiency_Base

    private const float ShieldShare = 0.5f;   // of the ward's bonus

    private static readonly ConcurrentDictionary<EntityId, float> Parries = new();   // the parry value that counts
    private static readonly Dictionary<uint, double> Factors = new();   // item id -> parry factor
    private static Logger? _log;
    private static string _failed = "";

    /// <summary>The maximum Mana the player's ward or shield gives at this share of the parry value that counts, rounded; 0 without the node or a shield. Any thread.</summary>
    public static int ManaOf(EntityId player, float share) => (int)(ParryOf(player) * share + 0.5f);

    private static float ParryOf(EntityId player) => Parries.TryGetValue(player, out float parry) ? parry : 0;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.ZealousReserves);
        OwnedNodes.Changed += player => { if (OwnedNodes.Level(player, NodeIds.ZealousReserves) == 0) Forget(player); };
    }

    public static void OnTick(in TickInfo t)
    {
        if (t.Step % Every != 0) return;
        foreach (var player in OwnedNodes.Owners(NodeIds.ZealousReserves))
        {
            try { Read(player); }
            catch (Exception ex) when (ex is KilnUnavailableException or KeyNotFoundException or ArgumentException or InvalidOperationException)
            {
                if (_failed != ex.Message) _log?.Info($"zealotry: shield not read, the last amount stays: {_failed = ex.Message}");
            }
        }
    }

    public static void Forget(EntityId player) => Parries.TryRemove(player, out _);

    private static void Read(EntityId player)
    {
        var item = Items.Equipped(player, EquipmentSlot.Shield);
        int level = 0, parry = 0;
        float counts = 0;
        string name = "none";
        if (!item.IsNone && Items.Get(item.Item) is { } info)
        {
            name = info.Name;
            if (Items.GearOf(item) is not { } gear) return;   // between two states: next time
            level = gear.Level;
            parry = Parry(level, FactorOf(info));
            counts = name.StartsWith("Ward_", StringComparison.Ordinal) ? parry : parry * ShieldShare;
        }
        if (ParryOf(player) == counts) return;
        Parries[player] = counts;
        if (BuildKind.Test) _log?.Info($"zealotry: player {player}: {name} level {level}, parry {parry}, counts {counts}; node level {OwnedNodes.Level(player, NodeIds.ZealousReserves)}, max Mana per level +{ManaOf(player, 0.1f)} / {ManaOf(player, 0.2f)} / {ManaOf(player, 0.3f)}");
    }

    private static double FactorOf(ItemInfo info)
    {
        if (Factors.TryGetValue(info.Id.Value, out double f)) return f;
        if (Content.ItemData.Get(info.Name) is not { } data) throw new KeyNotFoundException($"no item data for {info.Name}");
        return Factors[info.Id.Value] = data.GetNumber(ParryFactor);
    }

    // The game's parry value of an item at the default enemy Stamina setting (client 27093864, 0x140E98650;
    // docs/mechanics/hits-and-reactions.md "Parry value of an item"): 35 % of the Stamina an enemy of the item's level has, times the
    // item's parry factor. The tooltip also multiplies by the world's enemy Stamina setting; left out, so the setting does not change Mana.
    internal static int Parry(int level, double factor)
    {
        float l = level, grow = l * 0.01f + 1;
        int curve = Math.Max(1, (int)(1.08f * (int)(1.5f * l + 10) * grow * grow * grow * grow * 1.6f * (l / 100 * 5 + 5)));
        int stamina = (int)(10f / 50 * curve + 0.5f);
        return (int)(stamina * (float)factor * 0.35f + 0.5f);
    }
}
