// Melody of the Sun (slug night_song): playing a musical instrument at night while sheltered and warm speeds the night up as
// sleeping in a bed does: 60x with every player at it, scaled by the share of players (the game's own rule for sleepers:
// gameTimeScale = 60 x sleeping / players; the core DLL's night_song.cpp counted such a player as sleeping in it).
// How: Kiln's clock (Time.SetSpeed) instead of a hook. Four times a second at night, on the server or host: the players who
// sleep, and the owners who play an instrument (PlayerStateId.PlayingInstrument) while Sheltered and Warm; with at least one
// such owner the clock is held at 60 x count / players. Otherwise, or by day, the speed goes back to the game (its own
// sleepers then speed it up as usual). A speed someone else holds (an admin, another mod) is left alone.
// The HUD's night-skip banner ("1 / 1", "x60") counts sleepers on the client: NightBanner.cs adds the players counted here
// (Playing), so it shows for them too. A joined client does not run this count: the server sends it on our channel
// (flameborn-skills:nightsong) when it changes, and every 2 s while it is above 0 (for a player who joins meanwhile).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): with no owner
// on the server, one owner check per read.
// Docs: docs/flameborn-skills/skills/bard-skills.md; docs/flameborn-skills/kiln-port.md "Batch 10"
namespace FlamebornSkills;

using Kiln;

/// <summary>Server to clients: how many players Melody of the Sun counts now (the night-skip banner's extra sleepers).</summary>
public sealed record NightSongPlaying(byte Count) : INetMessage<NightSongPlaying>
{
    public void Encode(NetWriter w) => w.Byte(Count);
    public static NightSongPlaying Decode(ref NetReader r) => new(r.Byte());
}

internal static class NightSong
{
    private const double SleepSpeed = 60.0;
    private const int Every = 15;   // steps (60 a second): 4 reads a second

    private static double? _held;   // the speed this part holds, null: none
    private static int _step;
    private static bool _off;
    private static Logger? _log;
    private static int _logged;
    private static readonly HashSet<EntityId> _playing = new();   // owners seen playing at the last read (the start line)
    private static int _starts;

    /// <summary>The players counted as playing now (0 while this part holds no speed); read by NightBanner on the UI thread.</summary>
    public static volatile int Playing;

    private const int ResendEvery = 120;   // steps: 2 s
    private static NetChannel? _channel;
    private static int _sent;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.NightSong);
        // a joined client takes the server's count (on a host the server world's count is already in Playing)
        _channel = Network.Channel("flameborn-skills:nightsong", "1")
            .Register<NightSongPlaying>((m, _) => { if (Client.IsRemote) Playing = m.Count; }, NetDirection.ToClient);
    }

    // tick thread, where the world runs: the count to the clients on a change, and again every 2 s while above 0
    private static void Publish()
    {
        int n = Math.Min(Playing, 255);
        if (_channel is null || Client.IsRemote || (n == _sent && (n == 0 || _step % ResendEvery != 0))) return;
        _channel.SendToAll(new NightSongPlaying((byte)n));
        _sent = n;
    }

    // tick thread
    public static void OnTick(in TickInfo t)
    {
        if (_off || ++_step % Every != 0) return;
        Publish();
        if (_held == null && !OwnedNodes.Owners(NodeIds.NightSong).Any()) return;
        try
        {
            if (!Time.CanSetSpeed) { _off = true; _log?.Info("melody of the sun: off: the clock's speed cannot be held on this build"); return; }
            if (_held != null && Time.HeldSpeed != _held) { _held = null; Playing = 0; return; }   // someone else holds it now
            int players = 0, sleeping = 0, playing = 0;
            bool night = !Time.IsDay;
            foreach (var p in Players.All)
            {
                players++;
                bool owner = OwnedNodes.Level(p.Entity, NodeIds.NightSong) > 0;
                bool plays = owner && p.Is(PlayerStateId.PlayingInstrument);
                bool sheltered = plays && p.Is(PlayerStateId.Sheltered), warm = plays && p.Is(PlayerStateId.Warm);
                // one line when an owner starts playing: which of the conditions hold (capped)
                if (plays && _playing.Add(p.Entity) && _starts++ < 20)
                    _log?.Info($"melody of the sun: player {p.Entity} plays at {Time.Format(Time.OfDay)}: night {night}, " +
                               $"sheltered {sheltered}, warm {warm}");
                if (!plays) _playing.Remove(p.Entity);
                if (!night) continue;
                if (p.Is(PlayerStateId.Sleeping)) sleeping++;
                else if (plays && sheltered && warm) playing++;
            }
            double? want = playing > 0 && players > 0 ? SleepSpeed * (sleeping + playing) / players : null;
            Playing = want != null ? playing : 0;
            if (want == _held) return;
            if (_held == null && Time.HeldSpeed != null) return;   // held by someone else: leave it
            Time.SetSpeed(want);
            _held = want;
            if (_logged++ < 30) _log?.Info(want is { } w
                ? $"melody of the sun: {playing} playing, {sleeping} sleeping of {players}: night at x{w:0.#}"
                : "melody of the sun: nobody playing: the game's speed again");
        }
        catch (KilnUnavailableException ex) { _off = true; _log?.Info("melody of the sun: off: " + ex.Message); }
    }
}
