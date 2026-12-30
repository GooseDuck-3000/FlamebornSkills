// Pet turn (Wolf, Boar and Tiger Companion, and Rat King's rats): out of combat, a moving companion's body faces where it moves. Without it the
// pet slides sideways when the player sprints away at an angle (its yaw stays 20-47 deg off its velocity while the body
// turns at 76-168 deg/s; VERIFIED in the core's probe). Together with the locomotion edits of the pet templates (the
// accelerations, steering and follow gears in the skill files) this is what keeps the companions from sliding.
// How: a mid hook at actor_rotation's loop tail, on its call to the next entity (sigdb `flameborn-skills/PetTurnSite`): the
// system has just updated the current entity there. rcx is the system's context (entity index at +8, the world at +0, its
// entity table at world +0x838, 16 bytes an entity), rdx the iterator (velocity float3* at +0x88, Actor* at +0x90, the
// CurrentTransform write handle at +0xC0). For a pet that is not dead, in combat or aggroed (the game's state test, Kiln's
// `combat/ActorStateTest`: flags 7, 24, 23) and moves faster than 1 m/s across the ground, the yaw turns towards atan2(vx, vz)
// at up to 540 deg/s (a cap, so a sharp change of direction never snaps the body round) and is written as a pure yaw
// quaternion through the game's own write accessor (sigdb `flameborn-skills/TransformWriteHandle`, the call's target that
// actor_rotation itself uses on the same handle), so the transform is marked changed as the game does it.
// The pets are Pets.cs's (server or host: the game simulates them there). A joined client runs no AI, so nothing here.
// The hook lives only while a companion or rat does: installed when the first appears (Update, from Pets.cs's half-second
// tick), taken out 60 s after the last is gone (so Rat King's 20 s rats do not install it over and over). The loop otherwise
// calls into our code for every turning creature, about 3,300 times a second. Kiln keeps its jump once placed and runs an
// empty chain then (Kiln docs, hooks.md), so after the first summon the idle cost is Kiln's stub alone, not ours.
// Rat King's rats get the turn only (a list of their own: the hit-root and health-bar fixes ask IsPet, companions only);
// Pets.cs adds each at its spawn and takes it out when it is gone or its 20 s are up.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): no hook while
// no pet or rat lives (60 s after the last); with one, per turning creature one entity id read and a compare against at
// most 8 pet and 16 rat ids.
// Docs: docs/flameborn-skills/skills/wolf-companion.md (Pet turn), docs/data/sigdb-fragment.md
namespace FlamebornSkills;

using System.Diagnostics;
using Kiln;

internal static unsafe class PetTurn
{
    private const int Slots = 8;                 // pets alive at once (one a player)
    private const int RatSlots = 16;             // Rat King's rats alive at once (up to 4 a player)
    private const float MinSpeedSq = 1.0f;       // 1 m/s across the ground
    private const float MaxYawRate = 540f * MathF.PI / 180f;
    private const byte FlagDead = 7, FlagHasAggro = 23, FlagInCombat = 24;
    private const int LogCap = 60;

    // the pets: entity ids (0 = free); written on the tick thread, read in the hook
    private static readonly uint[] Pet = new uint[Slots];
    private static volatile int _count;
    // per slot, the hook's own: the yaw it last wrote and when
    private static readonly float[] SlewYaw = new float[Slots + RatSlots];
    private static readonly long[] SlewAt = new long[Slots + RatSlots];
    private static readonly uint[] SlewPet = new uint[Slots + RatSlots];
    // the rats: entity ids (0 = free), written on the tick thread, read in the hook
    private static readonly uint[] Rat = new uint[RatSlots];
    private static volatile int _rats;

    private static delegate* unmanaged<byte*, byte, byte> _stateTest;
    private static delegate* unmanaged<byte*, byte*> _writeHandle;
    private static Logger? _log;
    private static HookGroup? _hooks;
    private static bool _ready, _off;   // the symbols resolved; a refusal turns the turn off for the session
    private static long _idleSince;
    private static int _installs;
    private const long KeepMs = 60_000;
    private static bool _debug;
    private static int _lines, _tick;

    public static void Load(Logger log)
    {
        _log = log;
        _debug = false;   // true: a line every 30 aligned frames (development)
        if (!Capabilities.Is("kiln.hooks"))
        {
            log.Warn("pet turn: off: kiln.hooks is unavailable; companions may slide");
            return;
        }
        if (!Symbols.TryGet("flameborn-skills/TransformWriteHandle", out nuint write) ||
            !Symbols.TryGet("combat/ActorStateTest", out nuint test))
        {
            log.Warn("pet turn: off: TransformWriteHandle or combat/ActorStateTest did not resolve; companions may slide");
            return;
        }
        _stateTest = (delegate* unmanaged<byte*, byte, byte>)test;
        _writeHandle = (delegate* unmanaged<byte*, byte*>)write;
        if (!Symbols.TryGet("flameborn-skills/PetTurnSite", out _))
        {
            log.Warn("pet turn: off: flameborn-skills/PetTurnSite did not resolve on this game build; companions may slide");
            return;
        }
        _ready = true;
    }

    /// <summary>Tick thread, about every 0.5 s (Pets.cs, server or host): the hook in while a pet or rat lives.</summary>
    public static void Update()
    {
        if (!_ready || _off) return;
        if (_hooks is { Failed: true }) { _off = true; _hooks = null; _log?.Warn("pet turn: companions may slide"); return; }
        if (_count > 0 || _rats > 0)
        {
            _idleSince = 0;
            if (_hooks is null) Install();
            return;
        }
        if (_hooks is null) return;
        long now = Environment.TickCount64;
        if (_idleSince == 0) { _idleSince = now; return; }
        if (now - _idleSince < KeepMs) return;
        _hooks.Release();
        _hooks = null;
        _idleSince = 0;
    }

    private static void Install()
    {
        _hooks = new HookGroup("pet turn", _installs++ == 0 ? "actor_rotation hook installed (while a companion or rat lives)" : null, _log!);
        if (_hooks.Mid("flameborn-skills/PetTurnSite", OnSite)) { _hooks.Commit(); return; }
        _hooks = null;
        _off = true;
        _log?.Warn("pet turn: companions may slide");
    }

    /// <summary>Tick thread: the pets alive now (Pets.cs, on change).</summary>
    public static void Set(IReadOnlyCollection<uint> pets)
    {
        int n = 0;
        foreach (var p in pets) { if (n == Slots) break; Pet[n++] = p; }
        for (int i = n; i < Slots; i++) Pet[i] = 0;
        _count = n;
    }

    /// <summary>Tick thread: a rat of Rat King's to turn like a pet (false: every slot taken).</summary>
    public static bool AddRat(uint rat)
    {
        for (int i = 0; i < RatSlots; i++)
            if (Rat[i] == 0) { Rat[i] = rat; _rats++; return true; }
        return false;
    }

    /// <summary>Tick thread: the rat is gone (died, or its lifetime ended).</summary>
    public static void RemoveRat(uint rat)
    {
        for (int i = 0; i < RatSlots; i++)
            if (Rat[i] == rat) { Rat[i] = 0; _rats--; return; }
    }

    /// <summary>Any thread: is this entity one of the pets alive (PetRoot.cs and PetBar.cs ask in their hooks).</summary>
    public static bool IsPet(uint entity)
    {
        int count = _count;
        if (count == 0 || entity == 0) return false;
        for (int i = 0; i < count; i++) if (Pet[i] == entity) return true;
        return false;
    }

    /// <summary>Any thread: no pet alive (the hooks' first test).</summary>
    public static bool None => _count == 0;

    private static void OnSite(ref Registers r)
    {
        int count = _count, rats = _rats;
        if (count == 0 && rats == 0) return;
        byte* ctx = (byte*)r.Rcx;
        byte* iter = (byte*)r.Rdx;
        if (ctx == null || iter == null) return;
        // the current entity, as the system's own iterator holds it (the game read these pointers a moment ago)
        uint index = *(uint*)(ctx + 8);
        if (index == 0) return;
        byte* world = *(byte**)ctx;
        if (world == null) return;
        byte* table = *(byte**)(world + 0x838);
        if (table == null) return;
        uint entity = *(uint*)(table + 16ul * (index - 1));
        if (entity == 0) return;
        int slot = -1;
        for (int i = 0; i < count; i++) if (Pet[i] == entity) { slot = i; break; }
        if (slot < 0 && rats > 0)
            for (int i = 0; i < RatSlots; i++) if (Rat[i] == entity) { slot = Slots + i; break; }
        if (slot < 0) return;
        Align(iter, entity, slot);
    }

    private static void Align(byte* iter, uint entity, int slot)
    {
        byte* actor = *(byte**)(iter + 0x90);
        if (actor != null && (_stateTest(actor, FlagInCombat) != 0 || _stateTest(actor, FlagHasAggro) != 0
                              || _stateTest(actor, FlagDead) != 0)) return;
        float* vel = *(float**)(iter + 0x88);
        if (vel == null) return;
        float vx = vel[0], vz = vel[2];
        float sq = vx * vx + vz * vz;
        if (!(sq >= MinSpeedSq)) return;
        byte* ct = _writeHandle(iter + 0xC0);
        if (ct == null) return;
        float* q = (float*)(ct + 0x18);           // CurrentTransform orientation {x, y, z, w}; forward +Z, Y up
        float fx = 2f * (q[0] * q[2] + q[3] * q[1]);
        float fz = 1f - 2f * (q[0] * q[0] + q[1] * q[1]);
        float oldYaw = MathF.Atan2(fx, fz);
        float target = MathF.Atan2(vx, vz);

        long now = Stopwatch.GetTimestamp();
        float dt = 0.016f, cur = oldYaw;
        if (SlewPet[slot] == entity && SlewAt[slot] > 0)
        {
            double raw = (now - SlewAt[slot]) / (double)Stopwatch.Frequency;
            if (raw > 0 && raw < 0.25)
            {
                dt = (float)Math.Clamp(raw, 0.004, 0.1);
                cur = SlewYaw[slot];
            }
        }
        float diff = target - cur;
        while (diff > MathF.PI) diff -= 2f * MathF.PI;
        while (diff < -MathF.PI) diff += 2f * MathF.PI;
        float step = MaxYawRate * dt;
        diff = Math.Clamp(diff, -step, step);
        float yaw = cur + diff;
        SlewPet[slot] = entity;
        SlewYaw[slot] = yaw;
        SlewAt[slot] = now;

        float half = yaw * 0.5f;
        q[0] = 0f; q[1] = MathF.Sin(half); q[2] = 0f; q[3] = MathF.Cos(half);
        if (_debug && (_tick++ % 30) == 0 && _lines < LogCap)
        {
            _lines++;
            _log?.Info($"pet turn: entity {entity} speed {MathF.Sqrt(sq):0.0} yaw {oldYaw * 57.29578f:0} -> {yaw * 57.29578f:0} (target {target * 57.29578f:0}) deg");
        }
    }
}
