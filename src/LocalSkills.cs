// The local player's own skill levels on a game client, read from Kiln's view of the client's tree (ClientSkills.Unlocked)
// once a second in one place, for the parts that decide something on the player's own screen: the attack copies on a joined
// client (SequenceSwap), Full Belly's tooltip, Concentration's circle, Aerobatics' glider. A copy of plain ids and levels.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): one tree read a
// second instead of one lookup per node and part; nothing on a dedicated server.
// Docs: docs/mechanics/core-architecture.md "Measuring on Kiln"
namespace FlamebornSkills;

using Kiln;

internal static class LocalSkills
{
    private static volatile Dictionary<uint, int> _levels = new();

    /// <summary>The local player's level of the node (0: not owned, or no client tree yet). Any thread.</summary>
    public static int Level(uint node) => _levels.TryGetValue(node, out var l) ? l : 0;

    /// <summary>The local player's entity, as of the last read (None before).</summary>
    public static EntityId Player { get; private set; }

    // tick thread, before the parts that read it (registered first)
    public static void OnTick(in TickInfo t)
    {
        if (t.Step % 60 != 0 || Client.IsDedicatedServer) return;
        var next = new Dictionary<uint, int>();
        var lp = EntityId.None;
        try
        {
            lp = Client.LocalPlayer;
            if (!lp.IsNone && ClientSkills.Available)
                foreach (var n in ClientSkills.Unlocked) next[n.Id] = n.Level;
        }
        catch (KilnUnavailableException) { }
        Player = lp;
        if (!Same(next, _levels)) _levels = next;
    }

    private static bool Same(Dictionary<uint, int> a, Dictionary<uint, int> b)
    {
        if (a.Count != b.Count) return false;
        foreach (var (k, v) in a) if (!b.TryGetValue(k, out var w) || w != v) return false;
        return true;
    }
}
