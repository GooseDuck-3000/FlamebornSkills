// Concentration's look (slug persistent_caster): the reticle's charge circle of a resumed staff charge starts where the
// cancelled one left off, as the charge itself does on the server (Concentration.cs).
// Why: a changed charge time is the server's; the casting player's game predicts its charge with its own numbers (Kiln's
// spell event docs), so the circle started empty and the shot came early. How: a wrap of server_player_ranged_weapon in the
// client's prediction storage (Kiln WorldKind.Prediction: the client re-runs that server program for its own character),
// on the local player only. It keeps the same record as the server, from the predicted NetworkRangedWeapon: a charge's
// start, its full length (staffs only: weaponType 1), and at a cancel (any state but the shot) its progress, min(left - start, full), for 5 s with that
// staff and spell. A new charge of the same staff and spell within 5 s gets stateStartTime moved back by that progress and
// chargeDuration set to the full length: the circle draws (now - start) / length from where it left off, and ends when the
// server's shortened charge does (start - kept + full = start + shortened). Written again in every prediction step while it
// differs (the server's state can put the game's values back). Client only; it changes only this player's own view.
// Kiln marks prediction wraps as not yet run in a real game (ASSUMED until the test; the result goes to the Kiln team).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): a non-owner
// costs one flag check per prediction step of the local player.
// Docs: docs/flameborn-skills/skills/persistent-caster.md; docs/flameborn-skills/kiln-port.md "Batch 10"
namespace FlamebornSkills;

using Kiln;

internal static class ConcentrationLook
{
    private const long KeepMs = 5000;
    private const int LogCap = 30;
    private const int StaffType = 1;   // ranged_weapon::WeaponType of a staff

    private static volatile bool _owns;      // the local player owns Concentration (tick thread writes)
    private static volatile uint _local;     // the local player's entity id
    private static bool _wrapped, _gaveUp;
    private static int _tries, _step;
    private static Logger? _log;
    private static int _logged;

    // main thread (the prediction storage steps serially there)
    private static bool _charging, _staffCharge;
    private static long _origStart, _start, _full, _kept;
    private static uint _staff, _spell;
    private static long _savedNs, _savedFull, _savedAtMs;
    private static uint _savedStaff, _savedSpell;

    public static void Load(Logger log)
    {
        _log = log;
        if (Client.IsDedicatedServer) return;
        OwnedNodes.Watch(NodeIds.PersistentCaster);   // the host's own tree
    }

    // tick thread: the owner flag once a second; the wrap once a client world runs
    public static void OnTick(in TickInfo t)
    {
        if (Client.IsDedicatedServer || _gaveUp || ++_step % 60 != 0) return;
        try
        {
            var lp = Client.LocalPlayer;
            _local = lp.IsNone ? 0 : lp.Value;
            _owns = !lp.IsNone && (Client.IsRemote
                ? LocalSkills.Level(NodeIds.PersistentCaster) > 0
                : OwnedNodes.Level(lp, NodeIds.PersistentCaster) > 0);
            if (_wrapped || !_owns) return;
            if (!Capabilities.Is(Systems.PredictionCapability))
            {
                _gaveUp = true;
                _log?.Info("concentration look: off: " + Capabilities.Why(Systems.PredictionCapability));
                return;
            }
            var made = Systems.Wrap<Ecs.Programs.ServerPlayerRangedWeapon>(new WrapOptions { World = WorldKind.Prediction });
            if (made is { Ok: true, Wrap: { } w })
            {
                w.AfterEach(OnPredicted);
                _wrapped = true;
                _log?.Info("concentration look: prediction wrap of server_player_ranged_weapon made");
            }
            else if (++_tries >= 30) { _gaveUp = true; _log?.Info("concentration look: off: " + made.Reason); }
        }
        catch (Exception ex) when (ex is KilnUnavailableException or ArgumentException)
        {
            _gaveUp = true;
            _log?.Info("concentration look: off: " + ex.Message);
        }
    }

    // main thread, after the game's prediction step of one entity
    private static void OnPredicted(ref Ecs.Programs.ServerPlayerRangedWeapon v)
    {
        if (!_owns || v.Entity.Value != _local) return;
        ref var rw = ref v.NetworkRangedWeapon;
        long at = rw.stateStartTime.value;
        var state = rw.currentState;
        if (state == Ecs.RangedWeapon_State.AimAndCharge)
        {
            if (!_charging || (at != _origStart && at != _start))
            {
                // a new charge (or the server's own start for it): resume a kept one of the same staff and spell
                _charging = true; _origStart = at;
                _staff = rw.weaponInstance.itemId.value; _spell = rw.ammunitionItemId.value;
                _staffCharge = (int)rw.weaponParameters.weaponType == StaffType;   // a bow's draw is never kept or resumed
                bool resume = _staffCharge && _savedNs > 0 && Environment.TickCount64 - _savedAtMs < KeepMs
                              && _savedStaff == _staff && _savedSpell == _spell;
                _full = resume ? _savedFull : rw.weaponParameters.chargeDuration.value;
                _kept = resume ? Math.Min(_savedNs, _full) : 0;
                _start = at - _kept;
                if (_kept > 0 && _logged++ < LogCap)
                    _log?.Info($"concentration look: the circle resumes {_kept / 1_000_000} ms into {_full / 1_000_000} ms");
            }
            if (_kept > 0)
            {
                if (rw.stateStartTime.value != _start) rw.stateStartTime.value = _start;
                if (rw.weaponParameters.chargeDuration.value != _full) rw.weaponParameters.chargeDuration.value = _full;
            }
            return;
        }
        if (!_charging) return;
        _charging = false;
        if (state is Ecs.RangedWeapon_State.Fire or Ecs.RangedWeapon_State.FireEaseOut) { _savedNs = 0; return; }
        if (!_staffCharge || at <= _start) return;   // a bow, or never measured
        _savedNs = Math.Min(at - _start, _full);
        _savedFull = _full;
        _savedAtMs = Environment.TickCount64;
        _savedStaff = _staff; _savedSpell = _spell;
    }
}
