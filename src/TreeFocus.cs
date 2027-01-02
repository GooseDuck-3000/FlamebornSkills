// A click on an item's skill bonus opens the skill tree at that node again (client only).
// Why: on opening, the page looks for the requested node in its own 256 entries and drops the request when it is not there. Our tree
// has more nodes than that, and Kiln's skills.page_overflow does not cover this request. Stopgap: goes away once Kiln answers it.
// How: a mid hook (sigdb TreeFocusRequest) where the page reads the request (r13 = its address, 0 = none), only on the frame the page
// opens; then Kiln's SkillTreeCanvas glides the view there. Kiln reads the page only on demand, so the first answers are "not open".
// For a node the page finds itself the glide ends where the view already is.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design): one read per opening, a check per tick.
// Docs: docs/mechanics/skill-tree.md "Pitfalls"
namespace FlamebornSkills;

using Kiln;

internal static unsafe class TreeFocus
{
    private const long GiveUpMs = 2000;

    private static Logger? _log;
    private static uint _asked;    // written on the UI thread, taken on the tick thread; 0: none
    private static uint _node;     // tick thread, as below
    private static long _until;

    public static void Load(Logger log)
    {
        if (Client.IsDedicatedServer) return;
        if (!Capabilities.Is("kiln.hooks")) { log.Warn("tree focus: off: " + Capabilities.Why("kiln.hooks")); return; }
        _log = log;
        var hooks = new HookGroup("tree focus", "an item's skill bonus opens the tree at its node", log);
        if (hooks.Mid("flameborn-skills/TreeFocusRequest", OnOpen)) hooks.Commit();
    }

    // UI thread, once when the page opens
    private static void OnOpen(ref Registers r)
    {
        uint* request = (uint*)r.R13;
        if (request != null && *request != 0) Volatile.Write(ref _asked, *request);
    }

    public static void OnTick(in TickInfo _)
    {
        if (Volatile.Read(ref _asked) != 0)
        {
            _node = Interlocked.Exchange(ref _asked, 0);
            _until = Environment.TickCount64 + GiveUpMs;
        }
        if (_node == 0) return;
        var result = SkillTreeCanvas.CenterOn(_node);
        if (!result.Ok && result.Refusal == SkillTreeCanvasRefusal.NotOpen && Environment.TickCount64 < _until) return;
        if (!result.Ok) _log?.Warn($"tree focus: node {_node}: {result.Refusal} {result.Reason}");
        else if (BuildKind.Test) _log?.Info($"tree focus: node {_node}: view moved");
        _node = 0;
    }
}
