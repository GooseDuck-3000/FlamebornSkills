// Standing Melody (slug standing_melody, test build only): the upper body states the standing instrument copies play
// (source/src/skills/standing_melody.lua; src/SequenceSwap.cs swaps the copies in for owners), and the way back to rest. In OnBoot Kiln
// adds the states to the player's animation graph, placed like the wand's heavy cast: over the arms, neck and head, while the legs do
// what the body does. The clips are the game's own seated clips, named by GUID, so nothing is cooked. A loop clip plays once per start
// (Loop = false); its Speed makes it 0.5 s longer than the sequence's loop that starts it again.
// An upper body state ends only with its clip, not with the sequence: after an early end the arms would play on for up to 6 s. So the
// server plays the copy `rest` when a standing play has ended and nothing else runs, and also when the item in hand changes during one
// (a weapon switch does not end the sequence by itself): its state is a 0.15 s idle clip that takes the arms' place and leaves.
// Kiln serves a mod's player states only with "clients": "mod" in kiln.mod.json: tools/build.py writes that for the test build.
// The sequences name the states by GUID (UUIDv5 of the mod and the name): Load compares them and says what the merge did.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): the tick does nothing
// unless an owner plays or has just stopped.
// Docs: docs/flameborn-skills/skills/standing-melody.md, docs/mechanics/attack-speed-and-animation.md "Instruments"
namespace FlamebornSkills;

using Kiln;

internal static class StandingMelody
{
    private const string Mod = "flameborn-skills", Like = "SM_Wand_Overlay/Attack_Magic_Wand_Heavy";
    private static readonly (string Name, Guid Clip, Guid State, float Speed, float BlendIn)[] States =
    {
        ("lute-loop", new("6dbc55f5-fea8-465d-9b66-f89019f55476"), new("7ba401e4-e5e6-5f92-8147-dae136b69019"), 0.95f, 0.3f),
        ("lute-end", new("9dbd433c-e149-4547-8f9e-1ebf72c5abc4"), new("485d8a0f-4cb3-599e-9e4a-7e40035d196f"), 1f, 0.3f),
        ("flute-loop", new("e802e538-b2f8-4f4a-a907-8779444025fa"), new("49e15202-c449-51de-8085-3e9285e0a52c"), 1.08f, 0.3f),
        ("flute-end", new("75b7f122-5364-4d40-be8a-67d904504099"), new("9f7977f3-8b0c-5237-8615-4e4a76a9cf83"), 1f, 0.3f),
        ("drum-loop", new("6a06d32c-f4db-4e34-9813-b309f3876260"), new("f8437eb5-14e8-5078-a755-7d6da46c6496"), 1.08f, 0.3f),
        ("drum-end", new("d869fe3f-c001-43f9-84ee-fbd754d4d5ae"), new("730eb5e9-80a2-5de2-b25e-13570350df06"), 1f, 0.3f),
        ("hangdrum-loop", new("18b3d750-4e48-4633-94a7-ecc5c82e99a3"), new("c66bf59e-7152-5fa5-8d13-23a7e15e7ca4"), 0.81f, 0.3f),
        ("hangdrum-end", new("1a457f09-5bc9-4ab1-8af2-74de5bd9670b"), new("8105e28b-25da-5989-811b-a52df34e64c2"), 1f, 0.3f),
        ("harp-loop", new("1fd6ec8b-7d37-4519-a83f-c01b9a5017e4"), new("34b47d06-1f81-5275-a552-31677f481678"), 1.07f, 0.3f),
        ("harp-end", new("db405a76-de5c-4c53-89c4-a9e6265bdd3e"), new("052c4c89-bbe5-5e99-a606-d297a7c65197"), 1f, 0.3f),
        ("rest", new("dfce565d-b089-4104-a888-6f08a40f2e5a"), new("6dd4100a-6920-570f-9cc1-adeb7bcadda4"), 44f, 0.1f),   // the idle clip, 6.65 s
    };
    // the copy standing_melody:rest; written out, because the normal build has no such copy and still compiles this file
    private static readonly Guid RestCopy = new("b8d24654-d42f-41dd-8ab1-37e25b9c0c8b");
    private const long SettleMs = 500;       // the item in hand is compared from here on: the start may still change it
    private const long GiveUpMs = 6000;      // the longest loop clip: after that the arms are at rest by themselves

    private sealed class Play { public long Since; public long Ended; public string? Held; public bool Waited; }
    private static readonly Dictionary<EntityId, Play> Plays = new();      // tick thread
    private static readonly HashSet<uint> Copies = new();
    private static Logger? _log;

    // boot thread, before the game reads its data
    public static void Boot(Logger log)
    {
        if (!BuildKind.Test) return;             // the node exists only in the test build
        foreach (var s in States)
        {
            var made = PlayerAnimStates.Define(new(s.Name, s.Clip.ToString(), Like) { BlendIn = s.BlendIn, Loop = false, Speed = s.Speed });
            if (made.Status == PlayerAnimStateStatus.Refused) log.Warn($"standing melody: state {s.Name} refused: {made.Reason}");
        }
    }

    public static void Load(Logger log)
    {
        if (!BuildKind.Test) return;
        _log = log;
        foreach (var s in States)
        {
            var guid = PlayerAnimStates.GuidOf(Mod, s.Name);
            if (guid != s.State) log.Error($"standing melody: state {s.Name} is {guid}, the sequence names {s.State}");
            var info = PlayerAnimStates.Find(Mod, s.Name);
            log.Info($"standing melody: state {s.Name}: {(info is null ? "not known to Kiln" : $"{info.Status} in {info.Machine} {info.Reason}")}");
        }
        foreach (var s in SequenceSwaps.All)
            if (s.Name.StartsWith("standing_melody:", StringComparison.Ordinal)) Copies.Add(ReleaseEvent.SequenceIdOf(s.Copy));
        Events.On<SequenceEndedEvent>(OnEnded);
    }

    // from FlamebornSkillsMod.OnSequence
    public static void OnSequence(SequenceStartedEvent e)
    {
        if (Copies.Count == 0 || Client.IsRemote || !Copies.Contains(e.Sequence)) return;   // a joined client cannot start sequences
        Plays[e.Actor] = new Play { Since = Environment.TickCount64 };
        _log?.Info($"standing melody: player {e.Actor} plays");
    }

    private static void OnEnded(SequenceEndedEvent e)
    {
        if (!Copies.Contains(e.Sequence) || !Plays.TryGetValue(e.Actor, out var p) || p.Ended != 0) return;
        p.Ended = Environment.TickCount64;
        _log?.Info($"standing melody: player {e.Actor} stopped after {(p.Ended - p.Since) / 1000.0:0.0} s");
    }

    public static void OnTick(in TickInfo t)
    {
        if (Plays.Count == 0) return;
        var now = Environment.TickCount64;
        foreach (var (player, p) in Plays.ToArray())
        {
            try
            {
                if (p.Ended == 0) { Watch(player, p, now); continue; }
                if (now - p.Ended > GiveUpMs) { Plays.Remove(player); continue; }
                var runs = Abilities.SequenceOf(player);
                if (runs is null) { Plays.Remove(player); continue; }
                if (runs.Value.Item1 != 0)                 // an attack, a dodge: it moves the arms itself; look again when it is over
                {
                    if (!p.Waited) _log?.Info($"standing melody: player {player}: sequence 0x{runs.Value.Item1:x8} runs, waiting");
                    p.Waited = true;
                    continue;
                }
                Rest(player, SequenceOptions.Queue, "stopped");
            }
            catch (KilnUnavailableException ex) { Plays.Remove(player); _log?.Info("standing melody: no way back to rest: " + ex.Message); }
        }
    }

    // while the music plays: another item in hand ends it
    private static void Watch(EntityId player, Play p, long now)
    {
        if (now - p.Since < SettleMs) return;
        if (Players.Find(player) is not { } who) { Plays.Remove(player); return; }
        var item = who.HeldItem;
        var held = item.IsNone ? "" : item.Name;
        p.Held ??= held;
        if (held != p.Held) Rest(player, SequenceOptions.Default, $"{p.Held} -> {held}");
    }

    private static void Rest(EntityId player, SequenceOptions how, string why)
    {
        var r = Abilities.TryPlaySequence(player, RestCopy, how);
        _log?.Info($"standing melody: player {player} to rest ({why}): {r}");
        if (r != SequencePlayResult.Busy) Plays.Remove(player);      // busy: again next step
    }

    public static void Forget(EntityId player) => Plays.Remove(player);
}
