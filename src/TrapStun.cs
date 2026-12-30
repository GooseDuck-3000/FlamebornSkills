// Trap stun: a thrown Snap Trap also stuns an enemy whose running attack cannot be interrupted.
// Why: the trap's hit carries the reaction Boss, for which the enemy plays the stun sequence its own reaction table names (it applies the stun
// buff 0a227aab). While the running action has the ability CanShowHitReaction switched off, the game drops the reaction for good.
// How: EntityDamagedEvent opens a watch per enemy hit by the trap's program from a thrower. Each step the watch reads the action's ability
// mask; an enemy that was seen protected and is still not stunned after GameMs gets the same sequence through Abilities.TryPlaySequence,
// which ends the running action. Everything the game stuns by itself stays the game's.
// Left alone: bosses (they switch reactions off in phase changes and teleports too), enemies that are spawning or dead, and those whose table
// has no Boss sequence or only a flinch (overlay).
// Server and host only (combat events run there).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): nothing runs without a trap's hit.
// Docs: docs/flameborn-skills/skills/thrown-traps.md; docs/mechanics/hits-and-reactions.md "The chain"
namespace FlamebornSkills;

using Kiln;

internal static class TrapStun
{
    private sealed class Watch
    {
        public required EntityId Target;
        public required long Since;
        public bool Protected;           // the action refused reactions at some point since the hit
        public uint Action;              // that action
        public long BrokenAt;
    }

    private static readonly uint StunBuff = ThrownTraps.BuffId(new("0a227aab-b636-4675-81ff-5ef85e9af072"));   // "Cannot move or act"
    private const long GameMs = 80;      // the game's own stun shows within 50 ms
    private const long GiveUpMs = 400;   // Busy (another trigger waits) is tried again until then
    private const long ConfirmMs = 1000;
    private const int LogCap = 300;
    private const int BossReaction = 5, ShowsReactions = 20, DeadState = 7, SpawningState = 12;   // the game's enum numbers

    private static readonly List<Watch> Watches = new();                // tick thread
    private static (int Sequence, int State, int Active, int Mask)? _actorAt;   // Sequence -1: this build has no such fields
    private static Logger? _log;
    private static int _logged;

    public static void Load(Logger log) => _log = log;

    // tick thread
    public static void OnDamaged(EntityDamagedEvent e)
    {
        if (e.ProgramId != ThrownTraps.HitProgram || e.KillingBlow || e.Reaction != HitReaction.Boss || !ThrownTraps.IsThrower(e.Attacker)) return;
        var root = e.RootTarget.IsNone ? e.Target : e.RootTarget;
        if (!Watches.Exists(w => w.Target == root)) Watches.Add(new Watch { Target = root, Since = Environment.TickCount64 });
        // the event comes a step after the hit: look at once, the protected part may end now
        try { Look(Watches.Find(w => w.Target == root)!); }
        catch (Exception ex) { Note($"trap stun: enemy {root}: {ex.Message}"); }
    }

    // tick thread, from ThrownTraps.OnTick
    public static void OnTick()
    {
        long now = Environment.TickCount64;
        for (int i = Watches.Count - 1; i >= 0; i--)
        {
            var w = Watches[i];
            bool done;
            try { done = Step(w, now); }
            catch (Exception ex) { done = true; Note($"trap stun: enemy {w.Target}: {ex.Message}"); }   // gone, or not readable
            if (done) Watches.RemoveAt(i);
        }
    }

    // true: this enemy is done with
    private static bool Step(Watch w, long now)
    {
        bool stunned = false;
        foreach (var b in Abilities.BuffsOf(w.Target)) if (b.Id == StunBuff) { stunned = true; break; }
        if (w.BrokenAt != 0)
        {
            if (stunned) Note($"trap stun: {Name(w.Target)}: stunned {now - w.BrokenAt} ms after its attack was broken");
            else if (now - w.BrokenAt > ConfirmMs) Note($"trap stun: {Name(w.Target)}: attack broken, but NOT stunned");
            else return false;
            return true;
        }
        if (stunned) return true;                        // by the game
        if (!Look(w)) return true;
        long ms = now - w.Since;
        if (ms < GameMs) return false;
        if (!w.Protected) return true;                   // no stun for another reason: not ours to change

        if (Creatures.Of(w.Target).Template is { IsBoss: true }) { Note($"trap stun: {Name(w.Target)}: a boss, left alone (action 0x{w.Action:x8})"); return true; }
        if (StunSequence(w.Target) is not { } sequence) { Note($"trap stun: {Name(w.Target)}: has no stun for this hit"); return true; }
        var r = Abilities.TryPlaySequence(w.Target, sequence, SequenceOptions.Default);
        if (r == SequencePlayResult.Busy && ms < GiveUpMs) return false;
        Note($"trap stun: {Name(w.Target)}: action 0x{w.Action:x8} broken {ms} ms after the hit with {sequence}: {r}");
        w.BrokenAt = now;
        return r != SequencePlayResult.Started;
    }

    // the running action's protection now; false: dead, spawning or not readable
    private static bool Look(Watch w)
    {
        var at = _actorAt ??= FindActor();
        if (at.Sequence < 0 || World.ReadBytes(w.Target, "Actor") is not { } b
            || b.Length < Math.Max(Math.Max(at.Sequence, at.Mask) + 4, at.State + 8)) return false;
        ulong state = BitConverter.ToUInt64(b, at.State);
        if ((state >> DeadState & 1) != 0 || (state >> SpawningState & 1) != 0) return false;
        // the action's own mask counts only while it runs (the game's test: bit 0 of its state byte)
        if ((b[at.Active] & 1) != 0 && (BitConverter.ToUInt32(b, at.Mask) >> ShowsReactions & 1) == 0)
        {
            w.Protected = true;
            w.Action = BitConverter.ToUInt32(b, at.Sequence);
        }
        return true;
    }

    // what the enemy plays for a Boss reaction: keen::HitReactionConfig { overlay GUID, sequence GUID } per reaction
    private static Guid? StunSequence(EntityId e)
    {
        int at = Offset("keen::ecs::DynamicHitReactionBehavior", "hitReactionConfigurations"), entry = at + 32 * BossReaction;
        if (at < 0 || World.ReadBytes(e, "DynamicHitReactionBehavior") is not { } b || b.Length < entry + 32) return null;
        var overlay = new Guid(b.AsSpan(entry, 16));
        var sequence = new Guid(b.AsSpan(entry + 16, 16));
        return overlay == Guid.Empty && sequence != Guid.Empty ? sequence : null;
    }

    private static (int, int, int, int) FindActor()
    {
        const string actor = "keen::ecs::BaseActor";
        var at = (Sequence: Offset(actor, "sequenceRuntimeId", "sequenceId"), State: Offset(actor, "currentState"),
            Active: Offset(actor, "currentAction", "playbackContext", "state"), Mask: Offset(actor, "currentAction", "playbackContext", "abilityMask"));
        if (at.Sequence >= 0 && at.State >= 0 && at.Active >= 0 && at.Mask >= 0) return at;
        _log?.Info("trap stun: no such actor fields in this game build: attacks that cannot be interrupted stay so");
        return (-1, -1, -1, -1);
    }

    // a field's offset by name from the running game (layouts change between builds); -1: not there
    private static int Offset(string type, params string[] path)
    {
        int at = 0;
        var t = GameTypes.Find(type);
        foreach (var name in path)
        {
            if (t?.Resolved.Field(name) is not { } f) return -1;
            at += f.Offset;
            t = f.Type;
        }
        return at;
    }

    private static string Name(EntityId e) => $"{Creatures.Of(e).Template?.Name ?? "enemy"} ({e})";

    private static void Note(string line)
    {
        if (BuildKind.Test && ++_logged <= LogCap) _log?.Info(line);
    }
}
