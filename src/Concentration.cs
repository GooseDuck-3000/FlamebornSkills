// Concentration (slug persistent_caster, Mage): a staff cast that is cancelled before the shot keeps its progress for 5 s;
// the next charge with the same staff and spell starts that far in. A shot forgets it; kept progress is not used up by a
// charge that is cancelled again (the next cancel replaces it: its progress counts from the kept part).
// How, on Kiln's spell events (staffs only, as the core):
//   * SpellEvents.OnCastStart (game job thread): an owner's new charge; within 5 s of a cancel with the same staff and spell,
//     ChargeTime -= the kept progress (the core moved the state's start back by it: the same). The charge is remembered.
//   * SpellEvents.OnCastReady: the charge reached the shot: forget it and the kept progress.
//   * a cancel has no event: the tick reads the owner's Ecs.NetworkRangedWeapon while a charge is open. Every state change
//     stamps stateStartTime with the game's clock, so the charge's own start and the start of the state it left to (Aim or
//     Holster) give the progress exactly: min(left - started + kept, chargeDuration).
// The player's client predicts the charge with its own number; the server's decides (Kiln's docs): the shortened charge may
// look full length on a joined client until the server's shot (ASSUMED small; the core's hook was server-side too).
// Staffs only: a charge is measured only while the state is that staff charge (weaponType 1, the same stateStartTime), so a
// bow drawn after a swap never counts.
// Server and host only. Reads only while an owner has a charge open.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
// Docs: docs/flameborn-skills/skills/persistent-caster.md; docs/flameborn-skills/kiln-port.md "Batch 10"
namespace FlamebornSkills;

using Kiln;

internal static class Concentration
{
    private const long KeepMs = 5000;
    private const int Every = 4;   // steps between reads while a charge is open
    private const int LogCap = 50;
    private const int StaffType = 1;   // ranged_weapon::WeaponType of a staff (the core's check)

    private sealed class State
    {
        public bool Open;            // a charge started and has not reached the shot
        public ItemId Staff, Spell;  // of the open charge, and of the kept progress
        public long KeptNs;          // progress the open charge started with
        public long StartNs;         // the open charge's stateStartTime (0 until the tick has read it)
        public long ChargeNs;        // its chargeDuration as the game stored it
        public long SavedNs;         // kept progress of the last cancel
        public long SavedAtMs;
        public ItemId SavedStaff, SavedSpell;
    }

    private static readonly Dictionary<EntityId, State> States = new();   // lock: the job threads write it
    private static volatile HashSet<EntityId> _owners = new();
    private static Logger? _log;
    private static int _logged, _step;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.PersistentCaster);
        OwnedNodes.Changed += p =>
        {
            var next = new HashSet<EntityId>(_owners);
            if (OwnedNodes.Level(p, NodeIds.PersistentCaster) > 0) next.Add(p); else { next.Remove(p); Forget(p); }
            _owners = next;
        };
        try
        {
            SpellEvents.OnCastStart(OnStart);
            SpellEvents.OnCastReady(OnReady);
        }
        catch (KilnUnavailableException ex) { log.Info("concentration: off: " + ex.Message); }
    }

    public static void Forget(EntityId player) { lock (States) States.Remove(player); }

    // game job thread
    private static void OnStart(ref SpellCastStartEvent e)
    {
        if (e.IsChanneling || !_owners.Contains(e.Caster)) return;
        long kept = 0;
        lock (States)
        {
            if (!States.TryGetValue(e.Caster, out var s)) States[e.Caster] = s = new State();
            if (s.SavedNs > 0 && Environment.TickCount64 - s.SavedAtMs < KeepMs && s.SavedStaff == e.Staff && s.SavedSpell == e.Spell)
                kept = s.SavedNs;
            s.Open = true; s.Staff = e.Staff; s.Spell = e.Spell; s.StartNs = 0; s.ChargeNs = 0;
            kept = Math.Min(kept, e.ChargeTime.Ticks * 100);
            s.KeptNs = kept;
        }
        if (kept > 0)
        {
            e.ChargeTime -= TimeSpan.FromTicks(kept / 100);
            Note($"concentration: player {e.Caster.Value} resumes a charge {kept / 1_000_000} ms in");
        }
    }

    // game job thread
    private static void OnReady(ref SpellCastReadyEvent e)
    {
        lock (States)
            if (States.TryGetValue(e.Caster, out var s)) { s.Open = false; s.SavedNs = 0; }
    }

    // tick thread: find the cancels
    public static void OnTick(in TickInfo t)
    {
        if (++_step % Every != 0) return;
        lock (States)
        {
            foreach (var (player, s) in States)
            {
                if (!s.Open) continue;
                Ecs.NetworkRangedWeapon rw;
                try { if (!Ecs.TryGet(player, out rw)) continue; }
                catch (KilnUnavailableException) { return; }
                long at = rw.stateStartTime.value;
                bool staff = (int)rw.weaponParameters.weaponType == StaffType;
                if (rw.currentState == Ecs.RangedWeapon_State.AimAndCharge)
                {
                    if (s.StartNs == 0)
                    {
                        if (!staff) { s.Open = false; continue; }   // not the staff's charge
                        s.StartNs = at; s.ChargeNs = rw.weaponParameters.chargeDuration.value;
                    }
                    // another charge than the one opened (a bow swapped in between two reads): never measured as it
                    else if (at != s.StartNs || !staff) s.Open = false;
                    continue;
                }
                if (rw.currentState is Ecs.RangedWeapon_State.Fire or Ecs.RangedWeapon_State.FireEaseOut)
                {
                    s.Open = false; s.SavedNs = 0;   // shot (the ready event normally said so first)
                    continue;
                }
                s.Open = false;
                if (s.StartNs == 0 || at <= s.StartNs) continue;   // never seen charging: nothing measured
                // the charge's stored duration is the shortened one: the full charge is it plus what it started with
                long progress = Math.Min(at - s.StartNs + s.KeptNs, s.ChargeNs + s.KeptNs);
                s.SavedNs = progress;
                s.SavedAtMs = Environment.TickCount64;
                s.SavedStaff = s.Staff; s.SavedSpell = s.Spell;
                Note($"concentration: player {player.Value} cancelled a charge at {progress / 1_000_000} ms: kept 5 s");
            }
        }
    }

    private static void Note(string line)
    {
        if (Interlocked.Increment(ref _logged) > LogCap) return;
        _log?.Info(line);
    }
}
