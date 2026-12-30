// Skill-gated attack copies: a player who owns the node plays our copy of a vanilla attack instead of the vanilla one, everyone
// else plays vanilla. Today: Evasive Strike (slug evasion_lunge), the five melee evasion attacks with forward root motion x2.5
// (vanilla 1.5) and the target warp's maxScale 1.5 (vanilla 2.5). The copies are Kiln sequence clones (content/sequences.json);
// the table of copies is generated from the core's gated_sequences (src/Generated/SequenceSwaps.g.cs).
//
// How: the game starts every sequence on an actor in one function (our fragment `flameborn-skills/SequenceStart`, just after
// its prologue): r9 = the start context, [r9+0] the actor's entity id, [r9+0x10] the sequence id it will play (FNV-1a-32 of
// the GUID; the function looks the sequence up by it next). New triggers and combo follow-ups both pass there, so one id
// rewrite covers every path into the attack (VERIFIED with the sequence probe for daggers, sword, mace, hammer). The game calls
// it several times per action (server world, prediction, a presentation program): each call gets the same answer, since it
// depends only on the entity and its owned nodes.
// The table (entity, vanilla id) -> copy id is rebuilt on the tick thread when a player's nodes change (OwnedNodes) and holds
// only copies Kiln has registered (Content.Sequences: an id the game cannot find must never reach it). The hook runs on the
// game's parallel worker slices: it reads the current table (one immutable dictionary, swapped whole) and allocates nothing.
// Two more uses (Kick, src/KickLaunch.cs): the starts of one copy can be noted (Note: which player started it, when; a ring of
// 32 slots the hook writes without allocating), and a swap can be armed for one entity for a while (Arm: an enemy's launch
// reaction plays our copy), kept in a second immutable table the tick thread rebuilds when one is armed or runs out.
// Joined clients: OwnedNodes is filled from the server world, which a joined client does not run, so there the local player's
// own nodes come from Kiln's view of the client's tree (LocalSkills: ClientSkills, read once a second) under the client world's id of the
// local player (Client.LocalPlayer): its own attacks play the copy, as the server's do. Other players' attacks on a joined
// client keep the vanilla sequence (ClientSkills sees only the local player; ASSUMED only their animation differs, the body's
// movement comes from the server; multiplayer test). Dedicated server: the same
// function in the server exe (our fragment's server entry), the table from the server world as on a host.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): an empty table
// (nobody owns a copy's node) costs one read per sequence start; the table changes only with a player's nodes.
// Docs: docs/flameborn-skills/skills/evasion-lunge.md, docs/mechanics/skill-gating.md "The one sequence start"; docs/data/sigdb-fragment.md
namespace FlamebornSkills;

using System.Collections.Frozen;
using Kiln;

internal static unsafe class SequenceSwap
{
    private static volatile FrozenDictionary<ulong, uint> _table = FrozenDictionary<ulong, uint>.Empty;
    private static volatile FrozenDictionary<ulong, uint> _timed = FrozenDictionary<ulong, uint>.Empty;
    private static readonly Dictionary<ulong, (uint To, long Until)> Timed = new();   // tick thread
    private static uint _noteCopy;                                  // a copy whose starts are noted (0: none)
    private static readonly uint[] NotedEntity = new uint[32];
    private static readonly long[] NotedAt = new long[32];
    private static int _noted;
    private static readonly HashSet<Guid> Registered = new();   // copies Kiln was seen to hold (tick thread)
    private static readonly HashSet<Guid> Reported = new();     // copies already reported missing
    private static Logger? _log;
    private static bool _on;
    private static int _swapped;
    private static uint _local;                                  // the local player in the client world (0: none)
    private static readonly HashSet<uint> LocalNodes = new();    // the swap nodes the local player owns there (tick thread)
    private static readonly uint[] SwapNodes = SequenceSwaps.All.Select(s => s.Node).Distinct().ToArray();

    public static void Load(Logger log)
    {
        _log = log;
        if (SequenceSwaps.All.Length == 0) return;
        foreach (var s in SequenceSwaps.All) OwnedNodes.Watch(s.Node);
        if (!Capabilities.Is("kiln.hooks")) { log.Warn("sequence swap: off: " + Capabilities.Why("kiln.hooks")); return; }
        var hooks = new HookGroup("sequence swap", $"hook installed, {SequenceSwaps.All.Length} attack copies", log);
        if (!hooks.Mid("flameborn-skills/SequenceStart", OnStart)) return;
        hooks.Commit();
        _on = true;
        OwnedNodes.Changed += _ => Rebuild();
    }

    // tick thread: once a second until every copy is registered (content is applied at world start), so an owner who joined
    // before that gets the swap without a node change
    public static void OnTick(in TickInfo t)
    {
        if (!_on) return;
        if (Volatile.Read(ref _swapped) > 0 && Interlocked.Exchange(ref _swapped, -1) > 0) _log?.Info("sequence swap: first start swapped");
        if (Timed.Count > 0 && t.Step % 10 == 0) Prune(Environment.TickCount64);
        if (t.Step % 60 != 0) return;
        if (ReadLocal() || Registered.Count != SequenceSwaps.All.Length) Rebuild();
    }

    // tick thread, once a second: the local player's swap nodes from the client's own tree; true when they changed. Only on a
    // joined client: on a host or in single player the server world's table already holds the local player.
    private static bool ReadLocal()
    {
        uint local = 0;
        var own = new HashSet<uint>();
        try
        {
            if (Client.IsRemote && ClientSkills.Available && Client.LocalPlayer is var lp && !lp.IsNone)
            {
                local = lp.Value;
                foreach (var node in SwapNodes)
                    if (LocalSkills.Level(node) > 0) own.Add(node);
            }
        }
        catch (KilnUnavailableException) { }
        if (local == _local && own.SetEquals(LocalNodes)) return false;
        _local = local;
        LocalNodes.Clear();
        LocalNodes.UnionWith(own);
        _log?.Info($"sequence swap: joined client: local player {local} owns {own.Count} of {SwapNodes.Length} swap nodes");
        return true;
    }

    // tick thread; quiet: no log line (Rapid Blink's Mana, src/BlinkMana.cs, changes the table often)
    internal static void Rebuild(bool quiet = false)
    {
        var next = new Dictionary<ulong, uint>();
        foreach (var s in SequenceSwaps.All)
        {
            if (!Present(s.Copy, s.Name)) continue;
            uint from = ReleaseEvent.SequenceIdOf(s.Vanilla), to = ReleaseEvent.SequenceIdOf(s.Copy);
            foreach (var player in OwnedNodes.Owners(s.Node))
                if (!BlinkMana.Short(s.Node, player)) next[((ulong)player.Value << 32) | from] = to;
            if (_local != 0 && LocalNodes.Contains(s.Node) && !BlinkMana.Short(s.Node, new EntityId(_local))) next[((ulong)_local << 32) | from] = to;
        }
        if (next.Count == _table.Count && next.All(kv => _table.TryGetValue(kv.Key, out var v) && v == kv.Value)) return;
        _table = next.ToFrozenDictionary();
        if (!quiet) _log?.Info($"sequence swap: {next.Count} swaps for {next.Keys.Select(k => k >> 32).Distinct().Count()} players");
    }

    /// <summary>Whether this entity plays a copy in place of this vanilla sequence. Any thread.</summary>
    public static bool Swaps(uint entity, uint vanilla) => _table.ContainsKey(((ulong)entity << 32) | vanilla);

    /// <summary>Notes every start of this copy (one copy at a time; tick thread, at load).</summary>
    public static void Note(Guid copy) => _noteCopy = ReleaseEvent.SequenceIdOf(copy);

    /// <summary>Whether this player started the noted copy within the last ms (tick thread).</summary>
    public static bool StartedWithin(EntityId player, long ms)
    {
        var now = Environment.TickCount64;
        for (int i = 0; i < NotedEntity.Length; i++)
            if (Volatile.Read(ref NotedEntity[i]) == (uint)player.Value && now - Volatile.Read(ref NotedAt[i]) <= ms) return true;
        return false;
    }

    /// <summary>For ms from now, this entity plays `copy` in place of `vanilla` (tick thread). False when the hook is off or
    /// Kiln does not hold the copy.</summary>
    public static bool Arm(EntityId entity, Guid vanilla, Guid copy, string name, long ms)
    {
        if (!_on || !Present(copy, name)) return false;
        Timed[((ulong)entity.Value << 32) | ReleaseEvent.SequenceIdOf(vanilla)] = (ReleaseEvent.SequenceIdOf(copy), Environment.TickCount64 + ms);
        _timed = Timed.ToFrozenDictionary(kv => kv.Key, kv => kv.Value.To);
        return true;
    }

    private static void Prune(long now)
    {
        var gone = Timed.Where(kv => kv.Value.Until <= now).Select(kv => kv.Key).ToList();
        if (gone.Count == 0) return;
        foreach (var k in gone) Timed.Remove(k);
        _timed = Timed.ToFrozenDictionary(kv => kv.Key, kv => kv.Value.To);
    }

    internal static bool Present(Guid copy, string name)
    {
        if (Registered.Contains(copy)) return true;
        bool ok;
        try { ok = Content.Sequences.Get(copy) is not null && Content.Sequences.IsClone(copy); }
        catch (KilnUnavailableException) { ok = false; }
        if (ok) { Registered.Add(copy); return true; }
        if (Reported.Add(copy)) _log?.Info($"sequence swap: {name}: copy {copy} not registered yet, its attack stays vanilla");
        return false;
    }

    // game worker threads, at every sequence start on any actor
    private static void OnStart(ref Registers r)
    {
        var table = _table;
        var timed = _timed;
        if (table.Count == 0 && timed.Count == 0) return;
        byte* ctx = (byte*)r.R9;
        if (ctx == null) return;
        uint seq = *(uint*)(ctx + 0x10);
        if (seq == 0) return;
        uint entity = *(uint*)ctx;
        ulong key = ((ulong)entity << 32) | seq;
        if (!table.TryGetValue(key, out uint copy) && !timed.TryGetValue(key, out copy)) return;
        *(uint*)(ctx + 0x10) = copy;
        if (copy == _noteCopy)
        {
            int i = Interlocked.Increment(ref _noted) & (NotedEntity.Length - 1);
            Volatile.Write(ref NotedAt[i], Environment.TickCount64);
            Volatile.Write(ref NotedEntity[i], entity);
        }
        if (Volatile.Read(ref _swapped) == 0) Interlocked.CompareExchange(ref _swapped, 1, 0);
    }
}
