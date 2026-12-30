// Which of our nodes each player owns, and at which level: one cache for every C# part, so no part reads the tree itself.
// Filled from Kiln's progression read (Progression.UnlockedNodes, tick thread) when a player joins and whenever Kiln
// reports that their tree changed (PlayerSkillsChangedEvent: their own tree screen, a respec at the Flame Altar, a Kiln
// change), and again about 1, 5 and 15 s after the join: at the join event Kiln may not have restored the character's Kiln
// nodes yet (they come from its shadow table a moment later; one run read none, and every owned-node part stayed off);
// emptied when they leave. Only the nodes some part asks about are kept (Watch), so a player who owns none of
// them costs one read per tree change and nothing else.
// Server and host only: these events come from the server world, so on a joined client the cache stays empty.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
// Docs: docs/flameborn-skills/kiln-port.md "Batch 4"
namespace FlamebornSkills;

using Kiln;

internal static class OwnedNodes
{
    private static readonly HashSet<uint> Watched = new();
    private static readonly Dictionary<EntityId, Dictionary<uint, int>> Levels = new();

    /// <summary>A player's owned watched nodes changed (joined, tree changed, left: then every level is 0).</summary>
    public static event Action<EntityId>? Changed;

    public static void Watch(uint node) => Watched.Add(node);

    // the re-reads after a join: steps (60 a second) since the join at which to read again
    private static readonly int[] Rereads = { 60, 300, 900 };
    private static readonly Dictionary<EntityId, int> SinceJoin = new();

    /// <summary>A player joined: read now and again a few times while Kiln restores their tree (tick thread).</summary>
    public static void Joined(EntityId player)
    {
        SinceJoin[player] = 0;
        Refresh(player);
    }

    // tick thread
    public static void OnTick(in TickInfo t)
    {
        if (SinceJoin.Count == 0) return;
        foreach (var player in SinceJoin.Keys.ToList())
        {
            int step = ++SinceJoin[player];
            if (Array.IndexOf(Rereads, step) >= 0) Refresh(player);
            if (step >= Rereads[^1]) SinceJoin.Remove(player);
        }
    }

    /// <summary>The level of a watched node the player owns (1 for a node without levels), 0 when not owned.</summary>
    public static int Level(EntityId player, uint node) =>
        Levels.TryGetValue(player, out var own) && own.TryGetValue(node, out var level) ? level : 0;

    public static IEnumerable<EntityId> Owners(uint node)
    {
        foreach (var (player, own) in Levels)
            if (own.ContainsKey(node)) yield return player;
    }

    public static void Refresh(EntityId player)
    {
        var own = new Dictionary<uint, int>();
        try
        {
            foreach (var n in Progression.UnlockedNodes(player))
                if (Watched.Contains(n.Id)) own[n.Id] = Math.Max(1, n.Level);
        }
        catch (KilnUnavailableException) { return; }   // kiln.progression off: keep what we knew
        if (Levels.TryGetValue(player, out var old) && Same(old, own)) return;
        if (own.Count == 0) Levels.Remove(player); else Levels[player] = own;
        Changed?.Invoke(player);
    }

    public static void Forget(EntityId player)
    {
        SinceJoin.Remove(player);
        if (Levels.Remove(player)) Changed?.Invoke(player);
    }

    private static bool Same(Dictionary<uint, int> a, Dictionary<uint, int> b)
    {
        if (a.Count != b.Count) return false;
        foreach (var (k, v) in a)
            if (!b.TryGetValue(k, out var w) || w != v) return false;
        return true;
    }
}
