// Sidestep (Ranger node): every dodge roll gives one stack of Flurry.
// How: Kiln's SequenceStartedEvent names each roll as it starts (the plain roll and Strategic Maneuver's). For an owner of Sidestep and Flurry
// the server puts Flurry's hidden marker buff "sidestep" (0.3 s) on the player; Flurry's own program (skills/flurry.lua) gives a stack
// each time the marker appears. The state flag Dodging cannot do this: it stays on between chained rolls (0.65 s apart, VERIFIED).
//   * Blink is another sequence: no stack. The glider landing is not one of the two rolls either (ASSUMED).
//   * The marker must be gone before the next roll, or that roll is not seen as new.
// Server or host only. Work only when a sequence starts.
// Test builds log each roll and each change of the stacks (kiln.log, "sidestep:").
// Docs: docs/flameborn-skills/skills/sidestep.md
namespace FlamebornSkills;

using Kiln;

internal static class Sidestep
{
    private const long WatchMs = 5000;
    private const int LogCap = 400;
    private static readonly uint Roll = Abilities.IdOf(new Guid("01ff63b6-56f4-483b-bf86-64639a062265"));
    private static readonly uint ManeuverRoll = Abilities.IdOf(new Guid("0faebb3c-f89d-411e-9a73-ecb9ec53c954"));   // Strategic Maneuver
    private static readonly uint[] Tiers =
    {
        BuffIds.FlurryTier1, BuffIds.FlurryTier2, BuffIds.FlurryTier3, BuffIds.FlurryTier4, BuffIds.FlurryTier5,
        BuffIds.FlurryTier6, BuffIds.FlurryTier7, BuffIds.FlurryTier8, BuffIds.FlurryTier9, BuffIds.FlurryTier10,
    };

    private sealed class Seen { public int Stacks, Rolls; public long LastRoll, Until; }

    private static readonly Dictionary<EntityId, Seen> Watched = new();   // test builds only
    private static Logger? _log;
    private static int _logged;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.Sidestep);
        OwnedNodes.Watch(NodeIds.Flurry);
    }

    // tick thread
    public static void OnSequence(SequenceStartedEvent e)
    {
        if (_log is null || (e.Sequence != Roll && e.Sequence != ManeuverRoll) || Client.IsRemote) return;
        if (OwnedNodes.Level(e.Actor, NodeIds.Sidestep) == 0 || OwnedNodes.Level(e.Actor, NodeIds.Flurry) == 0) return;
        try
        {
            Abilities.ApplyBuff(e.Actor, BuffGuids.FlurrySidestep, null, e.Actor).ContinueWith(t =>
            {
                if (t.IsFaulted) Note($"no stack for player {e.Actor}: {t.Exception?.GetBaseException().Message}");
            });
        }
        catch (KilnUnavailableException ex) { Note($"no stack for player {e.Actor}: {ex.Message}"); }
        if (BuildKind.Test) LogRoll(e.Actor, e.Sequence == ManeuverRoll);
    }

    private static void LogRoll(EntityId player, bool maneuver)
    {
        if (!Watched.TryGetValue(player, out var s)) Watched[player] = s = new Seen();
        long now = Environment.TickCount64;
        string gap = s.LastRoll == 0 ? "" : $", {now - s.LastRoll} ms after the last";
        s.LastRoll = now;
        s.Until = now + WatchMs;
        Note($"player {player} roll {++s.Rolls}{(maneuver ? " (Strategic Maneuver)" : "")}{gap}; stacks {s.Stacks}");
    }

    // tick thread; test builds only: the stacks for 5 s after a roll
    public static void OnTick(in TickInfo _)
    {
        if (Watched.Count == 0) return;
        try
        {
            long now = Environment.TickCount64;
            foreach (var (player, s) in Watched)
            {
                if (now > s.Until) continue;
                int stacks = 0;
                foreach (var b in Abilities.BuffsOf(player)) stacks = Math.Max(stacks, Array.IndexOf(Tiers, b.Id) + 1);
                if (stacks == s.Stacks) continue;
                Note($"player {player} stacks {s.Stacks} -> {stacks}");
                s.Stacks = stacks;
            }
        }
        catch (KilnUnavailableException) { }
    }

    public static void Forget(EntityId player) => Watched.Remove(player);

    private static void Note(string line)
    {
        if (Interlocked.Increment(ref _logged) <= LogCap) _log?.Info("sidestep: " + line);
    }
}
