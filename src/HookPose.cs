// Vanilla bug fix (docs/data/vanilla-bugs.md V12): a player who hooks an enemy from the ground shows the hook animation every time.
// For everybody, with or without our hook skills.
//   * The bug, in the player's animation graph (VERIFIED): the state Hookshot_FullBody leaves for the landing once the player is on
//     the ground and the state has run for more than 0.5 s. The engine counts that time in the state's record and does not clear
//     it when the state begins again, so time from earlier throws counts (VERIFIED) and the pose ends at once.
//     In the air the way out is closed.
//   * The fix: a mid hook where the engine begins a graph state (our sigdb AnimStateBegin: rax = the state's record, its first
//     float the seconds; rdi = the state's definition, its first number the id) clears the time of this one state. The way out
//     then opens after 0.5 s, as the graph means it, and the graph picks its own clip for the ground or the air.
// Client only: every game plays the graphs of all players it shows. The graph itself is reserved for Kiln's own service.
// A test build logs the time left over and how soon a landing follows.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design): one compare per graph state that
// begins; nothing per frame.
// Docs: docs/mechanics/hookshot.md, docs/data/vanilla-bugs.md
namespace FlamebornSkills;

using Kiln;

internal static unsafe class HookPose
{
    private const uint HookState = 4831445;        // Hookshot_FullBody in SM_Main
    private const uint LandState = 3955247905;     // Land_Additive in SM_Main
    private const int LogCap = 60;

    private static Logger? _log;
    private static long _beganAt;
    private static int _logged;

    public static void Load(Logger log)
    {
        _log = log;
        if (Client.IsDedicatedServer) return;
        if (!Capabilities.Is("kiln.hooks")) { log.Warn("hook pose: off: " + Capabilities.Why("kiln.hooks")); return; }
        var hooks = new HookGroup("hook pose", "hook animation on the ground: state hook installed", log);
        if (hooks.Mid("flameborn-skills/AnimStateBegin", OnBegin)) hooks.Commit();
    }

    // the thread that runs an actor's graph, each time one of its states begins
    private static void OnBegin(ref Registers r)
    {
        uint id = *(uint*)r.Rdi;
        if (id == HookState)
        {
            float* seconds = (float*)r.Rax;
            float left = *seconds;
            *seconds = 0f;
            if (!BuildKind.Test) return;
            Volatile.Write(ref _beganAt, Environment.TickCount64);
            Note($"the pose begins, {left:0.00} s left over from before: cleared");
        }
        else if (BuildKind.Test && id == LandState)
        {
            long began = Interlocked.Exchange(ref _beganAt, 0);
            if (began != 0) Note($"a landing begins {Environment.TickCount64 - began} ms after the pose");
        }
    }

    private static void Note(string what)
    {
        if (Interlocked.Increment(ref _logged) <= LogCap) _log?.Info("hook pose: " + what);
    }
}
