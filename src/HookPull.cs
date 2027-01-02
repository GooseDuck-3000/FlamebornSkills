// Hook Dash and Grabbing Hook: how the pull itself runs (HookDash.cs decides its direction).
//   * Hook Dash, on an enemy only it makes hookable: the player lands LowerBy metres lower (an ordinary enemy's hook point is
//     1 m above its root) and leaves after 0.1 s instead of 0.3 s. Large enemies stay vanilla.
//   * Grabbing Hook: the hook grabs after 0.1 s instead of 0.2 s, the enemy arrives in 1 / PullSpeed of the time, on the same path
//     to the same point. The throw keeps its vanilla length: the player's hook animation lasts as long as the throw.
//   * Grabbing Hook: once the enemy has arrived it is rooted for 2 s (a copy of the debuff of the spell Entangle, vines included:
//     skills/grabbing_hook.lua). Applied after the pull, so the root cannot hold the enemy back on its way.
// How, on the server only (a joined client does not start hooks itself: it shows the server's):
//   * a wrap around hook_shot_enter_exit: in the step a hook starts (HookShot's state becomes Update) the stage changes the
//     player's own HookShot. Pull yourself: hookPullActorTargetOffset (the game flies to the anchor + this offset, copied at the
//     start) and triggerTime (the game waits until 0.3 s after it). Pull the target: the sequence to play, in ActorInput and in
//     HookShot (the pull runs only while both agree), becomes our copy with the earlier grab (skills/grabbing_hook.lua);
//   * the enemy moves by its HookPullImpulse: speed x duration along an S-curve. A wrap after hook_pull_impulse notes a new
//     one and the tick thread writes it once: speed x PullSpeed, duration / PullSpeed, the start moved so that the part
//     already flown stays the same (a raw write: only the game's next steps read it).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design): wrapped only once somebody
// owns a node; per player and step one compare, per pulled enemy one dictionary lookup.
// Docs: docs/flameborn-skills/skills/hook-dash.md, docs/flameborn-skills/skills/grabbing-hook.md, docs/mechanics/hookshot.md
namespace FlamebornSkills;

using System.Collections.Concurrent;
using Kiln;

internal static class HookPull
{
    private const float LowerBy = 0.8f;                 // metres
    private const long SkipWaitNs = 200_000_000;        // of the game's 0.3 s
    private const double PullSpeed = 1.5;
    // grabbing_hook:throw (skills/grabbing_hook.lua); written out
    private static readonly Guid Throw = new("287d7761-fd7f-47fe-bb3c-564f9a941a0c");
    // grabbing_hook:rooted (the same file), written out for the same reason
    private static readonly Guid Rooted = new("86ebcafe-8dac-439f-b5e4-2e803fd218e9");
    private const long GrabMs = 3000;                   // a throw and its pull take under 2 s
    private const int MaxTries = 30, LogCap = 60;

    private static volatile uint _throwId;              // the copy's sequence id once Kiln holds it, else 0 (vanilla throw)

    private static volatile float _stepSeconds;

    // server: per pulled enemy the end time of the impulse seen or written, and how many steps it has run
    private static readonly ConcurrentDictionary<uint, (long End, int Steps, bool Done)> Pulls = new();

    // server: players whose last throw was Grabbing Hook's, and when it started
    private static readonly ConcurrentDictionary<uint, long> Grabbers = new();

    // tick thread: pulled enemies that have not arrived yet, with the seconds left and who pulls
    private static readonly List<(EntityId Enemy, EntityId Player, float Left)> Arriving = new();

    private static bool _startDone, _pullDone;
    private static int _startTries, _pullTries, _step, _logged;
    private static Logger? _log;

    public static void Load(Logger log) => _log = log;

    // tick thread
    public static void OnTick(in TickInfo t)
    {
        _stepSeconds = (float)t.ClockDeltaTime.TotalSeconds;
        if (Arriving.Count > 0) Root();
        if (!Pulls.IsEmpty) Hasten();
        if (++_step % 60 != 0) return;
        bool grabbing = OwnedNodes.Owners(NodeIds.GrabbingHook).Any();
        if (_throwId == 0 && grabbing && SequenceSwap.Present(Throw, "grabbing_hook:throw"))
            _throwId = ReleaseEvent.SequenceIdOf(Throw);
        if (!_startDone && (grabbing || OwnedNodes.Owners(NodeIds.HookDash).Any()))
            _startDone = Try("wrap of hook_shot_enter_exit", WrapStart, ref _startTries);
        if (!_pullDone && grabbing)
            _pullDone = Try("wrap of hook_pull_impulse", WrapPull, ref _pullTries);
    }

    // each: null when made, else why not
    private static string? WrapStart()
    {
        var made = Systems.Wrap<Ecs.Programs.HookShotEnterExit>(new WrapOptions());
        if (made is not { Ok: true, Wrap: { } w }) return made.Reason ?? "no reason given";
        w.AroundEach<bool>(
            (in Ecs.Programs.HookShotEnterExit v) => v.View.Read<Ecs.HookShot>("HookShot").hookShotState == Ecs.HookShotState.Update,
            (ref Ecs.Programs.HookShotEnterExit v, in bool pulling) => { if (!pulling) OnStart(ref v); });
        return null;
    }

    private static string? WrapPull()
    {
        var made = Systems.Wrap<Ecs.Programs.HookPullImpulse>(new WrapOptions());
        if (made is not { Ok: true, Wrap: { } w }) return made.Reason ?? "no reason given";
        w.AfterEach(OnPull);
        return null;
    }

    // true when there is nothing left to try: wrapped, or given up
    private static bool Try(string what, Func<string?> make, ref int tries)
    {
        string? why;
        try
        {
            why = make();
            if (why == null) { _log?.Info($"hook pull: {what} made"); return true; }
            if (++tries < MaxTries) return false;   // the world may not run yet
        }
        catch (Exception ex) when (ex is KilnUnavailableException or ArgumentException) { why = ex.Message; }
        _log?.Warn($"hook pull: {what}: off: {why}");
        return true;
    }

    // a game job thread: a player's hook may have started in this step
    private static void OnStart(ref Ecs.Programs.HookShotEnterExit v)
    {
        var now = v.View.Read<Ecs.HookShot>("HookShot");
        if (now.hookShotState != Ecs.HookShotState.Update) return;
        var decided = HookDash.Thrown(now.anchorEntityId);
        if (now.hookShotType == Ecs.HookShotType.PullSelf && decided == HookDash.Decision.Dash)
        {
            ref var hook = ref v.View.WriteUnmarked<Ecs.HookShot>("HookShot");
            hook.hookPullActorTargetOffset.y -= LowerBy;
            hook.triggerTime.value -= SkipWaitNs;
            Note($"player {v.Entity.Value} dashes {LowerBy:0.0} m lower");
        }
        else if (now.hookShotType == Ecs.HookShotType.PullTarget && decided == HookDash.Decision.Grab)
        {
            Grabbers[v.Entity.Value] = Environment.TickCount64;
            if (_throwId == 0) return;
            v.View.WriteUnmarked<Ecs.HookShot>("HookShot").sequenceResourceId = _throwId;
            v.View.WriteUnmarked<Ecs.ActorInput>("ActorInput").triggerContext.sequenceRuntimeId.sequenceId = _throwId;
            Note($"player {v.Entity.Value} throws, grab at 0.1 s");
        }
        else Grabbers.TryRemove(v.Entity.Value, out _);   // a vanilla pull: no speed-up, no root
    }

    // a game job thread, after the game moved a pulled enemy
    private static void OnPull(ref Ecs.Programs.HookPullImpulse v)
    {
        uint id = v.Entity.Value;
        long end = v.View.Read<Ecs.HookPullImpulse>("HookPullImpulse").impulseData.endTime.value;
        if (Pulls.TryGetValue(id, out var p) && p.End == end)
        {
            if (!p.Done) Pulls[id] = (end, p.Steps + 1, false);
        }
        else Pulls[id] = (end, 1, false);
    }

    // tick thread, before the step: speeds up each new pull of a Grabbing Hook throw, once
    private static void Hasten()
    {
        foreach (var (id, p) in Pulls)
        {
            if (p.Done) continue;
            var enemy = new EntityId(id);
            if (!World.TryRead<Ecs.HookPullImpulse>(enemy, "HookPullImpulse", out var pull)) { Pulls.TryRemove(id, out _); continue; }
            if (pull.impulseData.endTime.value != p.End) continue;   // a newer pull: the stage notes it
            Pulls[id] = (p.End, p.Steps, true);
            uint player = pull.pullingEntityId;
            if (!Grabbers.TryGetValue(player, out long thrown) || Environment.TickCount64 - thrown > GrabMs) continue;
            ref var impulse = ref pull.impulseData;
            long start = impulse.startTime.value, duration = p.End - start;
            long flown = Math.Min((long)(p.Steps * _stepSeconds * 1e9), duration);
            Arrives(enemy, new EntityId(player), Math.Max(0, duration - flown) / PullSpeed * 1e-9);
            if (duration <= 0 || flown >= duration) continue;
            long shorter = (long)(duration / PullSpeed);
            impulse.startTime.value = start + (long)(flown * (1 - 1 / PullSpeed));
            impulse.endTime.value = impulse.startTime.value + shorter;
            impulse.impulse.x *= (float)PullSpeed;
            impulse.impulse.y *= (float)PullSpeed;
            impulse.impulse.z *= (float)PullSpeed;
            Pulls[id] = (impulse.endTime.value, p.Steps, true);
            bool written = World.WriteRaw(enemy, "HookPullImpulse", 0, pull);
            Note($"player {player} pulls {id} in {shorter * 1e-9:0.00} s instead of {duration * 1e-9:0.00} s{(written ? "" : ": NOT written")}");
        }
        if (Pulls.Count > 256) Pulls.Clear();
    }

    private static void Arrives(EntityId enemy, EntityId player, double seconds)
    {
        Arriving.RemoveAll(a => a.Enemy == enemy);   // pulled again before it arrived: the newer pull counts
        Arriving.Add((enemy, player, (float)seconds));
    }

    // tick thread: roots each enemy whose pull is over
    private static void Root()
    {
        for (int i = Arriving.Count - 1; i >= 0; i--)
        {
            var (enemy, player, left) = Arriving[i];
            left -= _stepSeconds;
            if (left > 0) { Arriving[i] = (enemy, player, left); continue; }
            Arriving.RemoveAt(i);
            try
            {
                Abilities.ApplyBuff(enemy, Rooted, null, player).ContinueWith(t => Note(t.IsFaulted
                    ? $"{enemy.Value} NOT rooted: {t.Exception?.GetBaseException().Message}"
                    : $"player {player.Value} roots {enemy.Value}"));
            }
            catch (KilnUnavailableException ex) { Note($"{enemy.Value} NOT rooted: {ex.Message}"); }
        }
    }

    private static void Note(string what)
    {
        if (Interlocked.Increment(ref _logged) <= LogCap) _log?.Info("hook pull: " + what);
    }
}
