// Sequence probe (debug, client and host only, off by default): logs the action sequences actors start, to test the one
// sequence start as the per-player swap point for our gated attack copies (Dagger Lunge, Evasive Strike, Crash Down: Impact).
// It changes nothing.
//
// Where: the game starts every sequence on an actor in one function (our fragment `flameborn-skills/SequenceStart`, just after
// its prologue): r9 = the start context, [r9+0] the actor's entity id (the game itself tests 1..1023 there, the player range),
// [r9+0x10] the sequence id it will play (FNV-1a-32 of the sequence GUID), [r9+0x28] a u16 the game compares with 0x15 and
// 0x19 (ASSUMED the trigger type). Its return address ([rsp+58h]: 3 pushes and sub rsp,40h) tells the caller apart: a new
// trigger (actor_simulation_start's trigger path) or a combo follow-up (the follow-up slot loop). OBSERVED by disassembly of
// client 189a2b13..., not yet seen in game.
//
// What is logged, at most LogCap lines: every start of one of the watched vanilla sequences (the three skills' bases and
// the windows that lead into them) and of our copies (SequenceSwap), and the other starts of the entity that last started a watched one (its whole chain).
// The hook runs on the game's parallel worker slices: it only claims a ring slot (Interlocked) and copies four numbers; the
// tick thread writes the lines.
// Setting: debug.LogSequenceStarts (client config), read at load: a change applies at the next start.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): debug, off by default: nothing installed or read unless its setting is on.
// Docs: docs/mechanics/skill-gating.md "The one sequence start"; docs/data/sigdb-fragment.md
namespace FlamebornSkills;

using System.Collections.Frozen;
using Kiln;

[Personal("only writes lines to your own kiln.log")]
public sealed class DebugSettings
{
    [Comment("Debug: log the action sequences you and others start (attacks, dodges, combos) to kiln.log. Changes nothing in game."),
     RequiresRestart]
    public bool LogSequenceStarts { get; set; }
}

internal static unsafe class SequenceProbe
{
    private const int Ring = 512;          // a power of two
    private const int LogCap = 400;
    private const int ReturnSlot = 0x58;

    private struct Start
    {
        public long Ready;                 // the claim number + 1 once written (0 = empty)
        public uint Entity, Sequence;
        public ushort Trigger;
        public long Return;
    }

    private static readonly Start[] Starts = new Start[Ring];
    private static long _claimed;          // next claim number
    private static long _read;             // next to write to the log (tick thread)
    private static long _dropped;
    private static int _logged;
    private static volatile uint _follow;  // the entity that last started a watched sequence (0 = none yet)
    private static nuint _site;
    private static Logger? _log;
    private static FrozenDictionary<uint, string> _watched = FrozenDictionary<uint, string>.Empty;

    // the vanilla sequences the three skills copy, and the ones that lead into them (GUIDs from the core's skill files)
    private static readonly (string Guid, string Name)[] Watch =
    {
        ("c1f2877e-5e00-4544-8fdf-50bc843ed34a", "Heavy_Daggers_1_HitFlee (Dagger Lunge)"),
        ("8a3ff9c3-df1c-4627-8dac-7e4296b59fd1", "Double_Daggers01 (light, Heavy window)"),
        ("68a2a847-e512-4f0f-9419-0178aa6f9eaa", "DodgeAttack_Sword (Evasive Strike)"),
        ("5fd35fdb-e852-4745-8c15-7c3353240730", "DodgeAttack_Mace (Evasive Strike)"),
        ("fb000073-9651-4733-a182-5bede739d3a8", "DodgeAttack_Daggers (Evasive Strike)"),
        ("ffde435c-5ad0-4634-b0fd-59452e8b3c6a", "DodgeAttack_Greatsword (Evasive Strike)"),
        ("d3bb886b-62a4-489d-9370-176893cd4ab1", "DodgeAttack_Hammer (Evasive Strike)"),
        ("e15e4cf9-4bd5-46c6-b79d-3778e108b218", "CrashDown_Greatsword (Crash Down: Impact)"),
        ("52e9156c-937e-4e7a-b21b-5a90a8788ceb", "CrashDown_Hammer (Crash Down: Impact)"),
        ("41e77e47-dbf4-4e3c-b7e7-a731ece45cd7", "CrashDown_Daggers (Crash Down: Impact)"),
        ("22850529-ae7e-4c83-86b7-c14ac13b62b7", "SlashUp_GreatSword (leads to Crash Down)"),
        ("95957675-8825-40b4-83b9-5b6b350630ad", "SlashUp_Hammer (leads to Crash Down)"),
        ("8b4fff26-4ec6-412d-8330-05a27d24620d", "SlashUp_Daggers_new (leads to Crash Down)"),
    };

    public static void Load(Logger log)
    {
        if (Client.IsDedicatedServer) return;   // the fragment entry is client-only for now
        if (!Config.Register<DebugSettings>(ConfigKind.Client, "debug").Value.LogSequenceStarts) return;
        _log = log;
        if (!Capabilities.Is("kiln.hooks")) { log.Warn("sequence probe: off: " + Capabilities.Why("kiln.hooks")); return; }
        var ids = new Dictionary<uint, string>();
        foreach (var (g, n) in Watch) ids[ReleaseEvent.SequenceIdOf(Guid.Parse(g))] = n;
        foreach (var c in SequenceSwaps.All) ids[ReleaseEvent.SequenceIdOf(c.Copy)] = "our copy " + c.Name;
        _watched = ids.ToFrozenDictionary();
        if (!Symbols.TryGet("flameborn-skills/SequenceStart", out _site))
        {
            log.Warn("sequence probe: off: flameborn-skills/SequenceStart did not resolve on this game build");
            return;
        }
        var hooks = new HookGroup("sequence probe", $"hook installed, logging up to {LogCap} sequence starts", log);
        if (hooks.Mid("flameborn-skills/SequenceStart", OnStart)) hooks.Commit();
    }

    // game worker threads, at every sequence start on any actor (server world and client prediction)
    private static void OnStart(ref Registers r)
    {
        if (Volatile.Read(ref _logged) >= LogCap) return;
        byte* ctx = (byte*)r.R9;
        if (ctx == null) return;
        uint seq = *(uint*)(ctx + 0x10);
        if (seq == 0) return;   // the game returns at once
        uint entity = *(uint*)ctx;
        if (_watched.ContainsKey(seq)) _follow = entity;
        else if (entity != _follow) return;
        // claim only a free slot (the tick thread frees them in order), so every claimed number is written
        long n;
        do
        {
            n = Volatile.Read(ref _claimed);
            if (n - Volatile.Read(ref _read) >= Ring) { Interlocked.Increment(ref _dropped); return; }   // the tick thread is behind
        } while (Interlocked.CompareExchange(ref _claimed, n + 1, n) != n);
        ref var s = ref Starts[n & (Ring - 1)];
        s.Entity = entity;
        s.Sequence = seq;
        s.Trigger = *(ushort*)(ctx + 0x28);
        s.Return = (long)*(ulong*)(r.Rsp + ReturnSlot);
        Volatile.Write(ref s.Ready, n + 1);
    }

    // tick thread
    public static void OnTick(in TickInfo t)
    {
        if (_log is null) return;
        uint local = Client.LocalPlayer.Value;
        long read = Volatile.Read(ref _read);
        while (true)
        {
            ref var s = ref Starts[read & (Ring - 1)];
            if (Volatile.Read(ref s.Ready) != read + 1) break;   // not written yet (a worker is in the middle of it)
            Write(s, local);
            Volatile.Write(ref s.Ready, 0);
            Volatile.Write(ref _read, ++read);
        }
        long dropped = Interlocked.Exchange(ref _dropped, 0);
        if (dropped > 0) _log.Warn($"sequence probe: {dropped} starts dropped (ring full)");
    }

    private static void Write(in Start s, uint local)
    {
        if (Interlocked.Increment(ref _logged) > LogCap) return;
        long delta = s.Return - (long)_site;
        string via = delta switch
        {
            -0xCC8 => "new trigger",     // 0x21b01b - 0x21bce3 (client 189a2b13...)
            +0xCCB => "combo follow-up", // 0x21c9ae - 0x21bce3
            _ => $"caller site{(delta < 0 ? "-" : "+")}0x{Math.Abs(delta):X}",
        };
        string name = _watched.TryGetValue(s.Sequence, out var n) ? n : "-";
        string who = s.Entity == local && local != 0 ? " (you)" : s.Entity is >= 1 and <= 1023 ? " (a player)" : "";
        _log!.Info($"sequence probe: entity {s.Entity}{who} starts {s.Sequence} 0x{s.Sequence:X8} {name}, via {via}, " +
                   $"trigger {s.Trigger}");
        if (_logged == LogCap) _log.Info($"sequence probe: {LogCap} lines written, quiet until the next game start");
    }
}
