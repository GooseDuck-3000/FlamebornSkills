// Levitation (slug feather_fall, its first name; Mage): Bee Sting for staves. While its owner is airborne and charging or firing a staff
// spell, the fall is slowed: gravity x0.025 for 1.5 s, then fading back to normal over 4 s; landing starts it anew. It costs
// 10 Mana a second; without Mana it ends until landing (the Mana that regenerates would switch it on and off).
// Each spell fired while it is active lifts the player a little, and casting no longer stops them in the air.
// How: vanilla's Bee Sting is the engine's program airwolf_skill, which writes StaticGravityModifier (gravity's factor)
// each step, for a bow only. A wrap after it (Kiln.Systems) applies the same formula for a staff:
//   * the server world decides the fall; the tick thread then takes the Mana in whole points (Attributes.TryAdd) and keeps
//     Bee Sting's own buff on the player while the skill is active: its cloud at the feet and its sound, which the game
//     shows to everybody (a hidden buff of 0.25 s, so it ends by itself);
//   * the prediction storage (WorldKind.Prediction) does the same fall for the local player on their own screen, so the
//     server never has to correct it.
// StaticGravityModifier is written unmarked: the game neither saves nor sends it, and Kiln turns the stage off when a marked
// write (the typed properties) is refused.
// The lift and the movement: a second wrap, around the game's movement step (locomotion_execution), in both worlds:
//   * a staff spell's sequence sets the movement factors to 0 when it fires (0.4 s in), so the game brakes the player to a
//     stop in the air until the animation ends. The stage redoes the game's own air control from the speed before the step
//     with the factors at 1: towards the move input, at most a jump's air speed, or their own up to MaxAirSpeed.
//     It holds while the skill is active and TailMs after it (the rest of the cast animation), only in the state Falling, so
//     gliding, hooks and climbing stay the game's;
//   * the lift is Bee Sting's: its bow shots make an "Airwolf" jump of 0.4 m at 0.4 s, which staff spells do not have. The
//     speed is set directly: that jump would also cap the air speed at 2.5 m/s.
// Fall damage: each lifting spell starts the fall anew, as Bee Sting's shots do (ResetFallDamageEvent). The game's start height
// (DynamicFallDamage) is closed to Kiln's wraps, so the server's movement stage keeps the highest point since the last
// spell, and EntityFallEvent (server) redoes the game's formula from there: (distance - start) / (lethal - start) of the
// maximum health. It only ever lowers the damage.
// Velocity is written unmarked: the game's own step has marked it already.
// The game's program writes the factor 1 before every After stage, so nothing has to be put back.
// The time counts from the first slowed step until landing, also while not casting (vanilla's airwolfTimer does the same):
// casting again in the same fall never renews it. Aiming alone does not count (vanilla's bow: it does).
// Staffs only: a wand has no charge state of its own to read here.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): no wrap until
// somebody owns the node; a non-owner costs one set lookup a step (the movement wrap: one dictionary lookup, players only).
// Docs: docs/flameborn-skills/skills/feather-fall.md
namespace FlamebornSkills;

using System.Collections.Concurrent;
using Kiln;

internal static class FeatherFall
{
    // vanilla Bee Sting's numbers (airwolf_skill)
    private const float Reduction = 0.975f;       // of gravity, at full strength
    private const float FullSeconds = 1.5f;
    private const float FadePerSecond = 0.25f;    // gone 4 s after the full part
    private const float ManaPerSecond = 10f;

    private const uint HoverBuff = 2088937429;    // Bee Sting's effect: activation burst, then a loop at the feet
    private static readonly TimeSpan HoverTime = TimeSpan.FromSeconds(0.4);
    private const int HoverEveryMs = 200;         // renewed before it runs out

    private const float LiftSpeed = 2.8f;         // m/s upward: 0.4 m, Bee Sting's jump
    private const int LiftDelayMs = 400;          // from the start of the shot: when the spell leaves the staff
    private const float AirSpeed = 6.5f;          // the game's air speed after a jump ...
    private const float MaxAirSpeed = 7.5f;       // cap for a faster start (balance; the game gives a sprint jump 9.5)
    private const float AirAcceleration = 13f;    // the game's own, m/s per second
    private const float AirBraking = 14.9f;       // without move input
    private const int TailMs = 1500;

    // one player's flight, written by the airwolf_skill stage and used by the movement stages
    private sealed class Flight
    {
        public bool Firing, LiftDue, ResetDue, Captured;
        public long FiredAt, MoveUntil;
        public float TopSpeed = AirSpeed, X, Z;
    }

    private static readonly ConcurrentDictionary<uint, Flight> Flights = new();   // server
    private static readonly Flight LocalFlight = new();                           // prediction (main thread only)

    // server: the highest point (metres) since the last spell of this flight, and when it landed (ms, 0: in the air)
    private static readonly ConcurrentDictionary<uint, (double Top, long LandedAt)> Falls = new();
    // the player's fall limits (metres): template data, which only the game's own fall step reads (World.TryRead finds nothing);
    // a stage before that step keeps them, the game's defaults until then
    private static volatile float _fallStart = 8f, _fallLethal = 16f;
    private const int LandedWindowMs = 1000;      // Kiln raises the fall event a step or two after the landing
    private const double MetresPerUnit = 1.0 / 4294967296.0;   // WorldPosition is 32.32 fixed point
    private static EventSubscription? _fallSub;
    private static int _fallsLogged;

    private const int MaxTries = 30;
    private const int LogCap = 20;

    private static volatile HashSet<uint> _owners = new();   // server world: owners' entity ids (tick thread replaces it)
    private static volatile uint _local;                     // the local player when they own the node, else 0
    private static volatile float _stepSeconds;              // game time of the running step

    private static readonly ConcurrentDictionary<uint, long> Since = new();   // server: first slowed step of this fall (ms)
    private static readonly ConcurrentDictionary<uint, bool> Acting = new();  // server: active in the last step
    private static readonly ConcurrentDictionary<uint, float> Owed = new();   // server: Mana still to take (below one point: kept)
    private static readonly ConcurrentDictionary<uint, bool> Dry = new();     // server: out of Mana in this fall
    private static readonly Dictionary<uint, long> Hover = new();             // tick thread: when the buff was last renewed
    private static volatile bool _localDry;                                   // the local player has run out in this fall
    private static bool _hoverWarned, _manaWarned;
    private static long _localSince;                                          // prediction: the same (main thread only)

    private static bool _serverDone, _predictionDone, _serverMoveDone, _predictionMoveDone, _fallDone;   // wrapped, or given up
    private static int _serverTries, _predictionTries, _serverMoveTries, _predictionMoveTries, _fallTries, _step, _logged, _lifts;
    private static Logger? _log;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.FeatherFall);
        OwnedNodes.Changed += p =>
        {
            var next = new HashSet<uint>(_owners);
            if (OwnedNodes.Level(p, NodeIds.FeatherFall) > 0) next.Add(p.Value);
            else { next.Remove(p.Value); Forget(p.Value); Falls.TryRemove(p.Value, out _); }
            _owners = next;
            // Kiln holds fall damage for one step while anybody listens: only while somebody owns the node
            if (next.Count > 0) _fallSub ??= Events.On<EntityFallEvent>(OnFall);
            else { _fallSub?.Dispose(); _fallSub = null; }
        };
    }

    // server: on the ground again, or no owner any more
    private static void Forget(uint id)
    {
        Since.TryRemove(id, out _);
        Dry.TryRemove(id, out _);
        Owed.TryRemove(id, out _);
        Flights.TryRemove(id, out _);
    }

    // tick thread, before the game applies a landing's damage
    private static void OnFall(EntityFallEvent e)
    {
        uint id = e.Entity.Value;
        bool levitated = Falls.TryRemove(id, out var fall);
        if (!levitated || (fall.LandedAt != 0 && Environment.TickCount64 - fall.LandedAt > LandedWindowMs))   // an earlier flight's
        {
            if (Interlocked.Increment(ref _fallsLogged) <= LogCap)
                _log?.Info($"levitation: player {id} fell {e.Distance:0.0} m without a spell in this fall: damage left at {e.DamageFraction:0.00}");
            return;
        }
        double distance = Math.Max(0.0, fall.Top - e.Position.Y);
        double start = _fallStart, lethal = _fallLethal;
        if (distance >= e.Distance || e.DamageFraction <= 0f || lethal <= start)
        {
            if (Interlocked.Increment(ref _fallsLogged) <= LogCap)
                _log?.Info($"levitation: player {id} fell {e.Distance:0.0} m, {distance:0.0} m since the last spell: damage left at {e.DamageFraction:0.00}");
            return;
        }
        double share = Math.Clamp((distance - start) / (lethal - start), 0.0, 1.0);
        if (Interlocked.Increment(ref _fallsLogged) <= LogCap)
            _log?.Info($"levitation: player {id} fell {e.Distance:0.0} m, {distance:0.0} m since the last spell: damage {e.DamageFraction:0.00} -> {share:0.00} of max health (limits {start:0.#} to {lethal:0.#} m)");
        if (share <= 0.0) e.Cancel();
        else if (share < e.DamageFraction) e.Damage = (int)Math.Round(e.Damage * (share / e.DamageFraction));
    }

    // tick thread: the Mana and the effect of the players it was active for in the last step
    private static void Settle()
    {
        if (Acting.IsEmpty) return;
        long now = Environment.TickCount64;
        foreach (uint id in Acting.Keys)
        {
            Acting.TryRemove(id, out _);
            if (!Since.ContainsKey(id)) continue;
            Owed.TryGetValue(id, out float owed);
            int whole = (int)owed;
            if (whole > 0)
            {
                Owed[id] = owed - whole;
                if (!Attributes.TryAdd(new EntityId(id), GameAttribute.Mana, -whole, out var mana))
                {
                    if (!_manaWarned) { _manaWarned = true; _log?.Warn("levitation: the Mana could not be taken"); }
                }
                else if (mana.Current <= 0) Dry[id] = true;
            }
            ShowHover(id, now);
        }
    }

    // tick thread: Bee Sting's effect
    private static void ShowHover(uint id, long now)
    {
        if (Hover.TryGetValue(id, out long at) && now - at < HoverEveryMs) return;
        Hover[id] = now;
        var player = new EntityId(id);
        try
        {
            Abilities.RenewBuff(player, HoverBuff, HoverTime, player).ContinueWith(
                t => HoverFailed(t.Exception?.GetBaseException().Message), TaskContinuationOptions.OnlyOnFaulted);
        }
        catch (Exception ex) when (ex is KilnUnavailableException or ArgumentException or InvalidOperationException) { HoverFailed(ex.Message); }
    }

    // tick thread: the server's "out of Mana", for the prediction; unreadable Mana counts as enough
    private static void ReadLocalMana()
    {
        uint local = _local;
        if (local == 0 || Interlocked.Read(ref _localSince) == 0) { _localDry = false; return; }
        if (!_localDry && Attributes.Get(new EntityId(local), GameAttribute.Mana) is { Current: <= 0 }) _localDry = true;
    }

    private static void HoverFailed(string? why)
    {
        if (_hoverWarned) return;
        _hoverWarned = true;
        _log?.Warn($"levitation: no hover effect: {why}");
    }

    // tick thread: the step's length; once a second the local owner, and the wraps once somebody owns the node
    public static void OnTick(in TickInfo t)
    {
        _stepSeconds = (float)t.ClockDeltaTime.TotalSeconds;
        Settle();
        ReadLocalMana();
        if (++_step % 60 != 0) return;
        if (!_serverDone && _owners.Count > 0)
            _serverDone = TryWrap("server wrap of airwolf_skill", () => WrapSkill(new WrapOptions(), OnServer), ref _serverTries);
        if (!_fallDone && _owners.Count > 0)
            _fallDone = TryWrap("server wrap of fall_damage_calculation", WrapFall, ref _fallTries);
        if (!_serverMoveDone && _owners.Count > 0)
            _serverMoveDone = TryWrap("server wrap of locomotion_execution",
                () => WrapMovement(new WrapOptions(), BeforeMove, AfterMove), ref _serverMoveTries);
        if (Client.IsDedicatedServer) return;
        try
        {
            var lp = Client.LocalPlayer;
            bool owns = !lp.IsNone && (Client.IsRemote
                ? LocalSkills.Level(NodeIds.FeatherFall) > 0
                : OwnedNodes.Level(lp, NodeIds.FeatherFall) > 0);
            _local = owns ? lp.Value : 0;
        }
        catch (KilnUnavailableException) { _local = 0; }
        if ((_predictionDone && _predictionMoveDone) || _local == 0) return;
        if (!Capabilities.Is(Systems.PredictionCapability))
        {
            _predictionDone = _predictionMoveDone = true;
            _log?.Info("levitation: no prediction: " + Capabilities.Why(Systems.PredictionCapability));
            return;
        }
        var predicted = new WrapOptions { World = WorldKind.Prediction };
        if (!_predictionDone)
            _predictionDone = TryWrap("prediction wrap of airwolf_skill", () => WrapSkill(predicted, OnPredicted), ref _predictionTries);
        if (!_predictionMoveDone)
            _predictionMoveDone = TryWrap("prediction wrap of locomotion_execution",
                () => WrapMovement(predicted, BeforePredictedMove, AfterPredictedMove), ref _predictionMoveTries);
    }

    // each: null when made, else why not
    private static string? WrapSkill(WrapOptions options, EntityHandler<Ecs.Programs.AirwolfSkill> after)
    {
        var made = Systems.Wrap<Ecs.Programs.AirwolfSkill>(options);
        if (made is not { Ok: true, Wrap: { } w }) return made.Reason ?? "no reason given";
        w.AfterEach(after);
        return null;
    }

    private static string? WrapFall()
    {
        var made = Systems.Wrap<Ecs.Programs.FallDamageCalculation>(new WrapOptions());
        if (made is not { Ok: true, Wrap: { } w }) return made.Reason ?? "no reason given";
        w.BeforeEach((ref Ecs.Programs.FallDamageCalculation v) =>
        {
            if (Falls.IsEmpty || !Falls.ContainsKey(v.Entity.Value)) return;
            ref readonly var limits = ref v.FallDamage;
            _fallStart = limits.fallDamageStartDistance;
            _fallLethal = limits.fallDamageLethalDistance;
        });
        return null;
    }

    private static string? WrapMovement(WrapOptions options, EntityHandler<Ecs.Programs.LocomotionExecution> before,
        EntityHandler<Ecs.Programs.LocomotionExecution> after)
    {
        var made = Systems.Wrap<Ecs.Programs.LocomotionExecution>(options);
        if (made is not { Ok: true, Wrap: { } w }) return made.Reason ?? "no reason given";
        w.Untyped.WhenArchetype(new[] { "PlayerInput" }, Array.Empty<string>());   // players only
        w.BeforeEach(before);
        w.AfterEach(after);
        return null;
    }

    // true when there is nothing left to try: wrapped, or given up
    private static bool TryWrap(string what, Func<string?> make, ref int tries)
    {
        string? why;
        try
        {
            why = make();
            if (why == null)
            {
                _log?.Info($"levitation: {what} made");
                return true;
            }
            if (++tries < MaxTries) return false;   // the world may not run yet
        }
        catch (Exception ex) when (ex is KilnUnavailableException or ArgumentException) { why = ex.Message; }
        _log?.Warn($"levitation: {what}: off: {why}");
        return true;
    }

    // a game job thread, after the game's own Bee Sting step of one player
    private static void OnServer(ref Ecs.Programs.AirwolfSkill v)
    {
        uint id = v.Entity.Value;
        if (!_owners.Contains(id)) return;
        Since.TryGetValue(id, out long since);
        long before = since;
        float strength = Strength(ref v, ref since);
        if (since != before)
        {
            if (since == 0)
            {
                Forget(id);
                if (Falls.TryGetValue(id, out var fall)) Falls[id] = (fall.Top, Environment.TickCount64);
            }
            else
            {
                Since[id] = since;
                Falls.TryRemove(id, out _);
                if (Interlocked.Increment(ref _logged) <= LogCap) _log?.Info($"levitation: player {id} slows a fall");
            }
        }
        bool active = strength >= 0f && !Dry.ContainsKey(id);
        if (since != 0) Track(Flights.GetOrAdd(id, static _ => new Flight()), ref v, active, before == 0);
        if (!active) return;
        SlowFall(ref v, strength);
        Owed.TryGetValue(id, out float owed);
        Owed[id] = owed + ManaPerSecond * _stepSeconds;
        Acting[id] = true;
    }

    // main thread, after the game's prediction of the same step
    private static void OnPredicted(ref Ecs.Programs.AirwolfSkill v)
    {
        uint local = _local;
        if (local == 0 || v.Entity.Value != local) return;
        long before = _localSince;
        float strength = Strength(ref v, ref _localSince);
        bool active = strength >= 0f && !_localDry;
        if (_localSince != 0) Track(LocalFlight, ref v, active, before == 0);
        else { LocalFlight.MoveUntil = 0; LocalFlight.LiftDue = LocalFlight.Firing = false; }
        if (active) SlowFall(ref v, strength);
    }

    // after each airwolf_skill step in the air: how long to keep the player moving, and the lift of a new shot
    private static void Track(Flight f, ref Ecs.Programs.AirwolfSkill v, bool active, bool first)
    {
        long now = Environment.TickCount64;
        if (first)
        {
            var speed = v.Velocity.velocity;
            f.TopSpeed = Math.Clamp(MathF.Sqrt(speed.x * speed.x + speed.z * speed.z), AirSpeed, MaxAirSpeed);
        }
        bool firing = v.RangedWeapon.stateMachine.currentState == Ecs.RangedWeapon_State.Fire;
        if (active && firing && !f.Firing) { f.FiredAt = now; f.LiftDue = f.ResetDue = true; }
        f.Firing = firing;
        if (active) f.MoveUntil = now + TailMs;
    }

    // game job threads (server) and the main thread (prediction), around the game's movement step of one player
    private static void BeforeMove(ref Ecs.Programs.LocomotionExecution v)
    {
        if (Flights.TryGetValue(v.Entity.Value, out var f)) Capture(f, ref v);
    }

    private static void AfterMove(ref Ecs.Programs.LocomotionExecution v)
    {
        uint id = v.Entity.Value;
        if (!Flights.TryGetValue(id, out var f)) return;
        double height = v.View.Read<Ecs.CurrentTransform>("CurrentTransform").transform.position.y * MetresPerUnit;
        if (f.ResetDue) { f.ResetDue = false; Falls[id] = (height, 0); }
        else if (Falls.TryGetValue(id, out var fall) && height > fall.Top) Falls[id] = (height, fall.LandedAt);
        if (!Move(f, ref v)) return;
        if (Interlocked.Increment(ref _lifts) > LogCap) return;
        var speed = v.View.Read<Ecs.Velocity>("Velocity").velocity;
        _log?.Info($"levitation: player {id} lifted by a spell, moving at {MathF.Sqrt(speed.x * speed.x + speed.z * speed.z):0.0} of {f.TopSpeed:0.0} m/s");
    }

    private static void BeforePredictedMove(ref Ecs.Programs.LocomotionExecution v)
    {
        if (_local != 0 && v.Entity.Value == _local) Capture(LocalFlight, ref v);
    }

    private static void AfterPredictedMove(ref Ecs.Programs.LocomotionExecution v)
    {
        if (_local != 0 && v.Entity.Value == _local) Move(LocalFlight, ref v);
    }

    private static void Capture(Flight f, ref Ecs.Programs.LocomotionExecution v)
    {
        f.Captured = Environment.TickCount64 < f.MoveUntil
            && (v.View.Read<Ecs.Actor>("Actor").currentState & Ecs.Actor_StateFlagMask.Falling) != 0;
        if (!f.Captured) return;
        var speed = v.View.Read<Ecs.Velocity>("Velocity").velocity;
        f.X = speed.x;
        f.Z = speed.z;
    }

    // the game's air control as if the cast had not stopped it, and the lift; true when it lifted
    private static bool Move(Flight f, ref Ecs.Programs.LocomotionExecution v)
    {
        if (!f.Captured) return false;
        f.Captured = false;
        var input = v.View.Read<Ecs.ActorInput>("ActorInput").desiredWorldMoveInput;
        float dx = input.x * f.TopSpeed - f.X, dz = input.z * f.TopSpeed - f.Z;
        float gap = MathF.Sqrt(dx * dx + dz * dz);
        bool steering = input.x * input.x + input.z * input.z > 0.0001f;
        float change = (steering ? AirAcceleration : AirBraking) * _stepSeconds;
        float share = gap <= change ? 1f : change / gap;
        ref var velocity = ref v.View.WriteUnmarked<Ecs.Velocity>("Velocity").velocity;
        velocity.x = f.X + dx * share;
        velocity.z = f.Z + dz * share;
        if (!f.LiftDue || Environment.TickCount64 - f.FiredAt < LiftDelayMs) return false;
        f.LiftDue = false;
        velocity.y = Math.Max(velocity.y, LiftSpeed);
        return true;
    }

    private static void SlowFall(ref Ecs.Programs.AirwolfSkill v, float strength) =>
        v.View.WriteUnmarked<Ecs.StaticGravityModifier>("StaticGravityModifier").modifier = 1f - strength * Reduction;

    // How strongly this step slows the fall (0: active, but still rising), or -1 when the skill is not active.
    // `since`: the first active step of this time in the air, 0 on the ground.
    private static float Strength(ref Ecs.Programs.AirwolfSkill v, ref long since)
    {
        var state = v.Actor.currentState;
        if ((state & Ecs.Actor_StateFlagMask.Grounded) != 0) { since = 0; return -1f; }
        ref readonly var weapon = ref v.RangedWeapon.stateMachine;
        if (weapon.currentState < Ecs.RangedWeapon_State.AimAndCharge
            || weapon.weaponParameters.weaponType != Ecs.RangedWeapon_WeaponType.Staff) return -1f;
        long now = Environment.TickCount64;
        if (since == 0) since = now;
        if (v.Velocity.velocity.y >= 0f) return 0f;   // a jump keeps its height
        float fade = ((now - since) * 0.001f - FullSeconds) * FadePerSecond;
        return fade >= 1f ? -1f : 1f - Math.Max(0f, fade);
    }
}
