// Rapid Blink (Mage node): each shortened Blink costs 10 Mana, on top of Blink's Stamina.
//   * Cost: when a player starts our copy (Kiln's SequenceStartedEvent), the server takes the Mana (Attributes.TryAdd).
//     Mana Cost perks do not change it.
//   * Not enough Mana: the next Blink is the vanilla one, free of Mana. SequenceSwap leaves such a player out of its table (Short), so
//     the dodge never fails. The server decides for every owner, a joined client reads its own player's Mana for its prediction;
//     near the limit the two can differ for a moment, and the server's answer holds. Mana that cannot be read counts as enough.
// Test builds log each payment ("blink mana:").
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design): one Mana read per owner and
// step; the swap table changes only when somebody crosses the limit.
// Docs: docs/flameborn-skills/skills/rapid-blink.md
namespace FlamebornSkills;

using Kiln;

internal static class BlinkMana
{
    private const int Cost = 10;
    private const int LogCap = 200;

    private static readonly HashSet<EntityId> Low = new();    // owners with less than the cost (tick thread)
    private static readonly HashSet<EntityId> Now = new();
    private static uint _node, _copy;                         // 0: Rapid Blink is not in this build
    private static bool _warned;
    private static int _logged;
    private static Logger? _log;

    public static void Load(Logger log)
    {
        _log = log;
        foreach (var s in SequenceSwaps.All)
            if (s.Name == "rapid_blink:blink") (_node, _copy) = (s.Node, ReleaseEvent.SequenceIdOf(s.Copy));
    }

    /// <summary>Whether this player lacks the Mana for this node's copy (tick thread).</summary>
    public static bool Short(uint node, EntityId player) => node == _node && Low.Contains(player);

    // tick thread, before SequenceSwap
    public static void OnTick(in TickInfo _)
    {
        if (_node == 0) return;
        Now.Clear();
        try
        {
            if (!Client.IsRemote)
            {
                foreach (var player in OwnedNodes.Owners(_node)) Read(player);
            }
            else if (LocalSkills.Level(_node) > 0) Read(Client.LocalPlayer);
        }
        catch (KilnUnavailableException) { }
        if (Now.SetEquals(Low)) return;
        Low.Clear();
        Low.UnionWith(Now);
        SequenceSwap.Rebuild(quiet: true);
    }

    private static void Read(EntityId player)
    {
        if (!player.IsNone && Attributes.Get(player, GameAttribute.Mana) is { Current: < Cost }) Now.Add(player);
    }

    // tick thread
    public static void OnSequence(SequenceStartedEvent e)
    {
        if (_copy == 0 || e.Sequence != _copy || Client.IsRemote) return;
        if (!Attributes.TryAdd(e.Actor, GameAttribute.Mana, -Cost, out var mana))
        {
            if (!_warned) _log?.Warn("blink mana: the Mana could not be taken");
            _warned = true;
        }
        else if (BuildKind.Test && Interlocked.Increment(ref _logged) <= LogCap)
            _log?.Info($"blink mana: player {e.Actor} paid {Cost}, {mana.Current:0} left");
    }
}
