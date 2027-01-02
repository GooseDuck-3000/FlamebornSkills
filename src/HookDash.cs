// Hook Dash and Grabbing Hook: the grappling hook's direction for their owners.
//   * Hook Dash (slug hook_dash, after Giant Slayer Hook): the hook pulls you to ANY enemy that is not flying (PullSelf), not
//     only to large ones. Flying enemies stay vanilla (Grounding Hook pulls them to you).
//   * Grabbing Hook (slug grabbing_hook, after Grounding Hook): thrown while the player blocks, the hook pulls ANY enemy to you
//     (PullTarget), large ones included. Without blocking the hook is Hook Dash's or vanilla, so both can be owned. Its block loops
//     (skills/grabbing_hook.lua) let the game offer a hook while blocking.
// How (the core DLL's hookshot.cpp in C#):
//   * the targeting function asks the skill gate (Kiln's sigdb `gameplay/GrapplePullCheck`) at its one call
//     (`gameplay/GrapplePullSite`) with (tree rcx, skills rdx, anchor type r8b, isEnemy r9b, isFlying [rsp+20h]); its effective
//     type for the offer is in its frame at [rbp+898h]; the candidate's anchor entity (for an enemy its hook-point sub-entity)
//     is edi, read from the candidate list once and kept (rdi is preserved across calls). r13d at that point is the anchor's
//     PARENT (the enemy), which the attach never names: an enemy anchor with a parent would never match. A mid hook at that
//     call: for an enemy anchor of type PullTarget or PullSelf whose targeting player owns one of the nodes (the game's
//     IsUnlocked of the node for that player's skills, Kiln's sigdb `skills/IsUnlocked`, which answers for Kiln's stored nodes
//     too): Grabbing Hook, while that player blocks ([r14+8] = the player's Actor), sets PullTarget in the slot and in r8 and asks the
//     gate as for a flying enemy (needs Grounding Hook); else Hook Dash (not for a flying enemy) sets PullSelf, which the gate
//     checks as vanilla (needs Giant Slayer Hook). The decision is remembered by player and anchor entity, anew every frame.
//   * the hook ATTACH reads the target's anchor type again (its own call; our fragment `flameborn-skills/HookAttachCall` /
//     `HookAttachReturn`, r9d = the anchor entity, al = the type): a remembered decision of that player for it in the last 10 s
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
    private const ulong BlockingState = 1UL << 2;   // keen::actor::StateFlag.Blocking

    private static delegate* unmanaged<uint, nuint, nuint, byte> _isUnlocked;
    private static readonly long[] RingEntity = new long[Ring];   // anchor entity + 1 (0 = empty)
    private static readonly byte[] RingType = new byte[Ring];     // the decided type
    private static readonly long[] RingAt = new long[Ring];
    private static readonly nuint[] RingPlayer = new nuint[Ring]; // the player's Actor, only compared
    private static readonly uint[] ThrownAt = new uint[Ring];     // per throw: the anchor, and what was decided
    private static readonly int[] ThrownHow = new int[Ring];
    private static int _next;

    [ThreadStatic] private static uint t_attachEntity;
    [ThreadStatic] private static nuint t_attachPlayer;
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
        nuint player = *(nuint*)(r.R14 + 8);
        bool flying = *(byte*)(r.Rsp + 0x20) != 0;
        if (Blocking(player) && _isUnlocked(NodeIds.GrabbingHook, r.Rdx, r.Rcx) != 0)
        {
            *(byte*)(r.Rbp + TypeSlot) = PullTarget;
            r.R8 = PullTarget;
            *(byte*)(r.Rsp + 0x20) = 1;   // gated as a flying enemy: needs Grounding Hook (a ground pull target needs a node the tree lacks)
            Remember((uint)r.Rdi, player, PullTarget);
        }
        else if (!flying && _isUnlocked(NodeIds.HookDash, r.Rdx, r.Rcx) != 0)
        {
            *(byte*)(r.Rbp + TypeSlot) = PullSelf;
            r.R8 = PullSelf;
            Remember((uint)r.Rdi, player, PullSelf);
        }
        else if (Find((uint)r.Rdi, player) is >= 0 and var i)
            Volatile.Write(ref RingAt[i], long.MinValue / 2);   // the block was let go: this hook is vanilla again
    }

    // the game's own test of a state on an actor: while a sequence plays, its masks count too (a block sets its state only there)
    private static bool Blocking(nuint actor)
    {
        if (actor == 0) return false;
        var a = (Ecs.Actor*)actor;
        var play = &a->currentAction.playbackContext;
        ulong state = *(ulong*)&a->currentState;
        if ((*(byte*)&play->state & 1) != 0) state = (state | *(ulong*)&play->setStateMask) & ~*(ulong*)&play->unsetStateMask;
        return (state & BlockingState) != 0;
    }

    // game thread, at the attach's anchor-type call, when a throw starts: r9d = the target entity, r15+10h = the player's Actor
    private static void OnAttachCall(ref Registers r)
    {
        t_attachEntity = (uint)r.R9;
        t_attachPlayer = *(nuint*)(r.R15 + 0x10);
    }

    // right after it: al = the anchor's type. What is decided here holds for the whole throw: the block may end with it
    private static void OnAttachReturn(ref Registers r)
    {
        uint entity = t_attachEntity;
        t_attachEntity = 0;
        byte type = (byte)r.Rax;
        if (entity == 0 || type == 0) return;
        int i = Find(entity, t_attachPlayer);
        if (i < 0 && (i = Find(entity, 0)) >= 0 && Interlocked.Increment(ref _logged) <= 20)   // the component moved between aiming and throwing
            _log?.Info($"hook dash: entity {entity}: this player's own decision was not found, the newest one is used");
        byte want = i < 0 ? (byte)0 : Volatile.Read(ref RingType[i]);
        var thrown = want == PullTarget ? Decision.Grab : want == PullSelf && type == PullTarget ? Decision.Dash : Decision.None;
        int k = (int)(entity % Ring);
        Volatile.Write(ref ThrownHow[k], (int)thrown);
        Volatile.Write(ref ThrownAt[k], entity);
        if (want == 0 || want == type) return;
        r.Rax = (r.Rax & ~(nuint)0xFF) | want;
        if (Interlocked.Increment(ref _logged) <= 20)
            _log?.Info($"hook dash: attach to entity {entity}: type {type} -> {(want == PullSelf ? "pull yourself" : "pull the target")}");
    }

    internal enum Decision { None, Dash, Grab }   // Dash: only where the anchor itself says "pull the target"

    /// <summary>What the last throw at this anchor does (any thread).</summary>
    internal static Decision Thrown(uint entity)
    {
        int k = (int)(entity % Ring);
        return Volatile.Read(ref ThrownAt[k]) == entity ? (Decision)Volatile.Read(ref ThrownHow[k]) : Decision.None;
    }

    private static void Remember(uint entity, nuint player, byte type)
    {
        if (entity == 0) return;
        int k = Find(entity, player);   // the same anchor every frame while aiming: refresh its entry
        if (k < 0) k = (Interlocked.Increment(ref _next) & int.MaxValue) % Ring;
        Volatile.Write(ref RingType[k], type);
        Volatile.Write(ref RingPlayer[k], player);
        Volatile.Write(ref RingAt[k], Environment.TickCount64);
        Volatile.Write(ref RingEntity[k], entity + 1L);
    }

    // the newest entry of this player (0: of anybody) and anchor from the last RememberMs, -1 when none
    private static int Find(uint entity, nuint player)
    {
        long key = entity + 1L, newest = Environment.TickCount64 - RememberMs;
        int found = -1;
        for (int i = 0; i < Ring; i++)
        {
            if (Volatile.Read(ref RingEntity[i]) != key || (player != 0 && Volatile.Read(ref RingPlayer[i]) != player)) continue;
            long at = Volatile.Read(ref RingAt[i]);
            if (at > newest) (found, newest) = (i, at);
        }
        return found;
    }
}
