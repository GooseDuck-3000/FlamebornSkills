// Hook Dash and Grabbing Hook: the grappling hook's direction for their owners.
//   * Hook Dash (slug hook_dash, after Giant Slayer Hook): the hook pulls you to ANY enemy that is not flying (PullSelf), not
//     only to large ones. Flying enemies stay vanilla (Grounding Hook pulls them to you).
//   * Grabbing Hook (slug grabbing_hook, after Grounding Hook): the hook pulls ANY enemy to you (PullTarget), large ones
//     included. Hook Dash takes precedence when both are owned.
// How (the core DLL's hookshot.cpp in C#):
//   * the targeting function asks the skill gate (Kiln's sigdb `gameplay/GrapplePullCheck`) at its one call
//     (`gameplay/GrapplePullSite`) with (tree rcx, skills rdx, anchor type r8b, isEnemy r9b, isFlying [rsp+20h]); its effective
//     type for the offer is in its frame at [rbp+898h]; the candidate's anchor entity (for an enemy its hook-point sub-entity)
//     is edi, read from the candidate list once and kept (rdi is preserved across calls). r13d at that point is the anchor's
//     PARENT (the enemy), which the attach never names: an enemy anchor with a parent would never match. A mid hook at that
//     call: for an enemy anchor of type PullTarget or PullSelf whose targeting player owns one of the nodes (the game's
//     IsUnlocked of the node for that player's skills, Kiln's sigdb `skills/IsUnlocked`, which answers for Kiln's stored nodes
//     too): Hook Dash (not for a flying enemy) sets PullSelf in the slot and in r8, the gate then checks it as vanilla (needs
//     Giant Slayer Hook); Grabbing Hook sets PullTarget and asks the gate as for a flying enemy (needs Grounding Hook). The
//     decision is remembered by anchor entity, with its type.
//   * the hook ATTACH reads the target's anchor type again (its own call; our fragment `flameborn-skills/HookAttachCall` /
//     `HookAttachReturn`, r9d = the anchor entity, al = the type): a remembered decision for that entity in the last 10 s
//     replaces al, which decides who is pulled.
// The anchor is read-only template data and is never written. Both sides: the server decides, a client predicts its own
// player's targeting and attach alike (the gate's skills are that player's). The gate's registers and frame slots are the
// same in the client and the server exe (build 27410447 / 27410843).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): per hook target
// candidate, a few compares; IsUnlocked calls only for an enemy anchor of a pull type, and only while someone owns either node.
// Docs: docs/flameborn-skills/skills/hook-dash.md, docs/flameborn-skills/skills/grabbing-hook.md, docs/mechanics/hookshot.md; docs/flameborn-skills/kiln-port.md "Batch 10";
// docs/data/sigdb-fragment.md
namespace FlamebornSkills;

using Kiln;

internal static unsafe class HookDash
{
    private const byte PullTarget = 2, PullSelf = 3;
    private const int TypeSlot = 0x898;
    private const long RememberMs = 10000;
    private const int Ring = 32;

    private static delegate* unmanaged<uint, nuint, nuint, byte> _isUnlocked;
    private static readonly long[] RingEntity = new long[Ring];   // anchor entity + 1 (0 = empty)
    private static readonly byte[] RingType = new byte[Ring];     // the decided type
    private static readonly long[] RingAt = new long[Ring];
    private static readonly byte[] RingOriginal = new byte[Ring]; // the anchor's own type
    private static int _next;

    [ThreadStatic] private static uint t_attachEntity;
    private static Logger? _log;
    private static int _logged;

    private static volatile bool _any;   // someone here owns Hook Dash or Grabbing Hook (tick thread writes)
    private static int _step;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.HookDash);
        OwnedNodes.Watch(NodeIds.GrabbingHook);
        if (!Capabilities.Is("kiln.hooks")) { log.Info("hook dash: off: " + Capabilities.Why("kiln.hooks")); return; }
        if (!Symbols.TryGet("skills/IsUnlocked", out nuint unlocked))
        {
            log.Warn("hook dash: off: skills/IsUnlocked did not resolve on this game build");
            return;
        }
        _isUnlocked = (delegate* unmanaged<uint, nuint, nuint, byte>)unlocked;
        // all three or none: the gate alone would offer "pull yourself" and then attach as vanilla
        var hooks = new HookGroup("hook dash", "hook targeting and attach hooks installed", log);
        if (!hooks.Mid("gameplay/GrapplePullSite", OnGate) || !hooks.Mid("flameborn-skills/HookAttachCall", OnAttachCall)
            || !hooks.Mid("flameborn-skills/HookAttachReturn", OnAttachReturn)) return;
        hooks.Commit();
    }

    // tick thread, once a second: the world's owners (server, host) or the local player's own nodes (a joined client's
    // targeting asks the gate for its own prompt)
    public static void OnTick(in TickInfo t)
    {
        if (++_step % 60 != 0) return;
        _any = OwnedNodes.Owners(NodeIds.HookDash).Any() || OwnedNodes.Owners(NodeIds.GrabbingHook).Any()
               || LocalSkills.Level(NodeIds.HookDash) > 0 || LocalSkills.Level(NodeIds.GrabbingHook) > 0;
    }

    // game thread, at the skill gate's call in the hook targeting
    private static void OnGate(ref Registers r)
    {
        if (!_any) return;   // nobody owns either: no unlock check while aiming at enemies
        byte type = (byte)r.R8;
        if ((byte)r.R9 == 0 || (type != PullTarget && type != PullSelf)) return;   // not an enemy, or not a pull anchor
        bool flying = *(byte*)(r.Rsp + 0x20) != 0;
        if (!flying && _isUnlocked(NodeIds.HookDash, r.Rdx, r.Rcx) != 0)
        {
            *(byte*)(r.Rbp + TypeSlot) = PullSelf;
            r.R8 = PullSelf;
            Remember((uint)r.Rdi, PullSelf, type);
        }
        else if (_isUnlocked(NodeIds.GrabbingHook, r.Rdx, r.Rcx) != 0)
        {
            *(byte*)(r.Rbp + TypeSlot) = PullTarget;
            r.R8 = PullTarget;
            *(byte*)(r.Rsp + 0x20) = 1;   // gated as a flying enemy: needs Grounding Hook (a ground pull target needs a node the tree lacks)
            Remember((uint)r.Rdi, PullTarget, type);
        }
    }

    // game thread, at the attach's anchor-type call: r9d = the target entity
    private static void OnAttachCall(ref Registers r) => t_attachEntity = (uint)r.R9;

    // right after it: al = the anchor's type
    private static void OnAttachReturn(ref Registers r)
    {
        uint entity = t_attachEntity;
        t_attachEntity = 0;
        byte type = (byte)r.Rax;
        if (entity == 0 || type == 0) return;
        byte want = Recall(entity);
        if (want == 0 || want == type) return;
        r.Rax = (r.Rax & ~(nuint)0xFF) | want;
        if (Interlocked.Increment(ref _logged) <= 20)
            _log?.Info($"hook dash: attach to entity {entity}: type {type} -> {(want == PullSelf ? "pull yourself" : "pull the target")}");
    }

    internal enum Decision { None, Dash, Grab }   // Dash: only where the anchor itself says "pull the target"

    /// <summary>What was decided for this anchor in the last seconds (any thread).</summary>
    internal static Decision Decided(uint entity)
    {
        long key = entity + 1L, now = Environment.TickCount64;
        for (int i = 0; i < Ring; i++)
            if (Volatile.Read(ref RingEntity[i]) == key && now - Volatile.Read(ref RingAt[i]) < RememberMs)
                return Volatile.Read(ref RingType[i]) == PullTarget ? Decision.Grab
                    : Volatile.Read(ref RingOriginal[i]) == PullTarget ? Decision.Dash : Decision.None;
        return Decision.None;
    }

    private static void Remember(uint entity, byte type, byte original)
    {
        if (entity == 0) return;
        long key = entity + 1L, now = Environment.TickCount64;
        for (int i = 0; i < Ring; i++)   // the same anchor every frame while aiming: refresh its entry
            if (Volatile.Read(ref RingEntity[i]) == key)
            {
                Volatile.Write(ref RingType[i], type);
                Volatile.Write(ref RingOriginal[i], original);
                Volatile.Write(ref RingAt[i], now);
                return;
            }
        int k = (Interlocked.Increment(ref _next) & int.MaxValue) % Ring;
        Volatile.Write(ref RingType[k], type);
        Volatile.Write(ref RingOriginal[k], original);
        Volatile.Write(ref RingAt[k], now);
        Volatile.Write(ref RingEntity[k], key);
    }

    // the type decided for this anchor entity in the last RememberMs, 0 when none
    private static byte Recall(uint entity)
    {
        long key = entity + 1L, now = Environment.TickCount64;
        for (int i = 0; i < Ring; i++)
            if (Volatile.Read(ref RingEntity[i]) == key && now - Volatile.Read(ref RingAt[i]) < RememberMs)
                return Volatile.Read(ref RingType[i]);
        return 0;
    }
}
