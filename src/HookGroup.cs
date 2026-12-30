// A part's hooks of ours, installed together: Kiln installs a hook at the next safe tick (HookHandle.State Pending, then
// Installed or Refused), so a part's "installed" line is written only once every hook of the group is in, and a group with a
// refused hook (or one that threw) is taken out whole, so no part runs half its hooks (Hook Dash with its gate but not its
// attach would offer "pull yourself" and then attach as vanilla). A part may also take its group out itself (Release) and
// make a new one later: Pet turn's hook lives only while a companion or rat does.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): work only while a group waits for Kiln's install.
// Docs: docs/flameborn-skills/kiln-port.md "Batch 11" (review)
namespace FlamebornSkills;

using Kiln;

internal sealed class HookGroup
{
    private static readonly List<HookGroup> Waiting = new();

    private readonly string _name;
    private readonly string? _done;
    private readonly Logger _log;
    private readonly List<(string Site, HookHandle Handle)> _hooks = new();
    private bool _failed;

    /// <param name="name">the part, as its log lines start ("hook dash")</param>
    /// <param name="done">the line once every hook is in ("hook targeting and attach hooks installed"); null: no line</param>
    public HookGroup(string name, string? done, Logger log)
    {
        _name = name;
        _done = done;
        _log = log;
    }

    /// <summary>True once every hook of the group is installed (false while pending, and after a refusal).</summary>
    public bool Active { get; private set; }

    /// <summary>A hook was refused or threw: the group is out (its "off" line written).</summary>
    public bool Failed => _failed;

    /// <summary>Tick thread: the part takes its hooks out (no line); pending ones too.</summary>
    public void Release()
    {
        Waiting.Remove(this);
        Remove();
    }

    /// <summary>A mid hook at a symbol of our fragment or of Kiln's sigdb. False (and the group off) when it cannot be.</summary>
    public bool Mid(string symbol, MidHandler handler)
    {
        if (_failed) return false;
        try
        {
            if (!Symbols.TryGet(symbol, out nuint at)) return Fail($"{symbol} did not resolve on this game build");
            _hooks.Add((symbol, Hooks.Mid(at, handler)));
            return true;
        }
        catch (Exception e) { return Fail($"{symbol}: {e.Message}"); }
    }

    /// <summary>All hooks asked for: the result is logged when Kiln has answered for each.</summary>
    public void Commit()
    {
        if (!_failed) Waiting.Add(this);
    }

    private bool Fail(string why)
    {
        _failed = true;
        Remove();
        _log.Warn($"{_name}: off: {why}");
        return false;
    }

    private void Remove()
    {
        foreach (var (_, h) in _hooks)
        {
            try { h.Dispose(); } catch (Exception) { }
        }
        _hooks.Clear();
        Active = false;
    }

    // tick thread: the groups still waiting for Kiln
    public static void OnTick(in TickInfo t)
    {
        for (int i = Waiting.Count - 1; i >= 0; i--)
        {
            var g = Waiting[i];
            bool pending = false;
            string? refused = null;
            foreach (var (site, h) in g._hooks)
            {
                var state = h.State;
                if (state == HookRegistrationState.Pending) pending = true;
                else if (state != HookRegistrationState.Installed) refused ??= $"{site}: {state} ({h.Reason})";
            }
            if (refused is null && pending) continue;
            Waiting.RemoveAt(i);
            if (refused is not null) g.Fail(refused);
            else { g.Active = true; if (g._done is not null) g._log.Info($"{g._name}: {g._done}"); }
        }
    }
}
