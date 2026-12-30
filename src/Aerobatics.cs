// Aerobatics (slug glider_turn, 3 levels): an owner's glider turns faster: yaw, pitch and roll rates +10 % per level.
// How (the core DLL's glider_turn.cpp in C#): the system actor_rotation looks up the glider item while an actor glides and
// reads only its three turn rates (the item's equipment gliderConfig: yaw / pitch / roll degrees per second at item +0x4D4 /
// +0x4D8 / +0x4DC) through the returned pointer. A mid hook right after that lookup (`flameborn-skills/GliderItemReturn`,
// our sigdb fragment, client and server) swaps rax for a per-thread copy of the item's first 0x740 bytes with the three rates
// scaled. The shared item is never written; nothing else reads the copy.
// Whose glide: the system context is actor_rotation's first argument, in its home slot [rbp+0x1670] (same frame on both exes);
// its current entity = the world's entity table (world +0x838) at the context's index (+8), 16 bytes an entry, as the game's
// own getter reads it (core, IDA 2026-12-02; ASSUMED alike on the server exe, the frame matched). Every read goes through
// Memory.TryRead (an unreadable pointer leaves the glide vanilla, never a crash).
// Owners: on the server or host our ownership table (per player); on a joined client the local player, from ClientSkills (the
// client predicts its own glide: both sides scale it alike).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): with no owner
// anywhere, one volatile read per gliding actor update.
// Docs: docs/flameborn-skills/skills/glider-turn.md; docs/flameborn-skills/kiln-port.md "Batch 10"; docs/data/sigdb-fragment.md
namespace FlamebornSkills;

using System.Runtime.InteropServices;
using Kiln;

internal static unsafe class Aerobatics
{
    private const float PerLevel = 0.10f;
    private const int Copy = 0x740;
    private const int Yaw = 0x4D4, Pitch = 0x4D8, Roll = 0x4DC;
    private const int ContextSlot = 0x1670, EntityTable = 0x838;
    private const int ClientEvery = 60;   // steps between reads of the local player's level

    // entity value -> factor; replaced whole (the game's worker threads read it without a lock)
    private static volatile Dictionary<uint, float> _factors = new();
    private static volatile bool _any;
    private static float _localFactor = 1f;   // a joined client's local player
    private static uint _local;
    [ThreadStatic] private static byte* t_copy;
    private static int _step;
    private static Logger? _log;
    private static int _logged;

    public static void Load(Logger log)
    {
        _log = log;
        if (!Capabilities.Is("kiln.hooks")) { log.Info("aerobatics: off: " + Capabilities.Why("kiln.hooks")); return; }
        var hooks = new HookGroup("aerobatics", "glider hook installed", log);
        if (!hooks.Mid("flameborn-skills/GliderItemReturn", OnReturn)) return;
        hooks.Commit();
        OwnedNodes.Watch(NodeIds.GliderTurn);
        OwnedNodes.Changed += Rebuild;
    }

    // tick thread: server owners
    private static void Rebuild(EntityId player)
    {
        var next = new Dictionary<uint, float>(_factors);
        int level = OwnedNodes.Level(player, NodeIds.GliderTurn);
        if (level > 0) next[player.Value] = 1f + PerLevel * level; else next.Remove(player.Value);
        _factors = next;
        _any = next.Count > 0 || _localFactor != 1f;
    }

    // tick thread: a joined client's local player (on a host the server table has them)
    public static void OnTick(in TickInfo t)
    {
        if (++_step % ClientEvery != 0) return;
        float f = 1f;
        uint local = 0;
        try
        {
            if (ClientSkills.Available && Client.LocalPlayer is var lp && !lp.IsNone)
            {
                local = lp.Value;
                int level = LocalSkills.Level(NodeIds.GliderTurn);
                if (level > 0) f = 1f + PerLevel * level;
            }
        }
        catch (KilnUnavailableException) { }
        if (f == _localFactor && local == _local) return;
        _localFactor = f; _local = local;
        _any = _factors.Count > 0 || f != 1f;
        if (_logged++ < 10) _log?.Info($"aerobatics: local player {local}: turn x{f:0.00}");
    }

    // game worker thread, right after the glider item lookup: rax = the item
    private static void OnReturn(ref Registers r)
    {
        if (!_any || r.Rax == 0) return;
        if (!Memory.TryRead<nuint>((nuint)(r.Rbp + ContextSlot), out var ctx) || ctx == 0) return;
        if (!Memory.TryRead<uint>(ctx + 8, out var index) || index == 0) return;
        if (!Memory.TryRead<nuint>(ctx, out var world) || world == 0) return;
        if (!Memory.TryRead<nuint>(world + EntityTable, out var table) || table == 0) return;
        if (!Memory.TryRead<uint>(table + 16 * (nuint)(index - 1), out var entity) || entity == 0) return;
        if (!_factors.TryGetValue(entity, out var f))
        {
            if (entity != _local || _localFactor == 1f) return;
            f = _localFactor;
        }
        if (t_copy == null) t_copy = (byte*)NativeMemory.AlignedAlloc(Copy, 16);   // one per game thread, kept
        Buffer.MemoryCopy((void*)r.Rax, t_copy, Copy, Copy);
        *(float*)(t_copy + Yaw) *= f;
        *(float*)(t_copy + Pitch) *= f;
        *(float*)(t_copy + Roll) *= f;
        r.Rax = (nuint)t_copy;
    }
}
