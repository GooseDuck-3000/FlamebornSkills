// Launch speed of shots, per player, through Kiln's Combat.OnRelease (ReleaseEvent.SpeedScale: the launch velocity of every
// projectile of a shot's spawn event; gravity, lifetime and collisions stay the projectile's own):
//   * Far Shot (slug far_shot, 3 levels): arrows shot from a bow leave it 15 % faster per level (+45 % at level 3), so they
//     fly farther and drop less. A bow shot is the bow-shot sequence every arrow carries (ca6fdde3, the same for all 44
//     arrow items in the dump); Multi Shot's extra arrows are in it too, as the core's DLL scaled every arrow of the shot.
//   * Heater (slug long_throw, 3 levels): Explosive Powder Balls T1, T3 and T4 are thrown 15 % faster per level. A throw's
//     `Weapon` is the thrown item (Kiln's docs), told apart by the three item ids the core's DLL used.
// Kiln scales the game's own spawn, so the projectile replicates as it is: every player sees the faster shot.
// The handler runs on a worker thread inside the simulation step: it reads only an immutable table of factors per player,
// rebuilt on the tick thread when someone's owned nodes change, so a player who owns neither costs one lookup per shot.
// Server and host only (Kiln calls the handler in the server world; the owner cache is empty on a joined client).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
// Docs: docs/flameborn-skills/skills/far-shot.md, docs/flameborn-skills/skills/long-throw.md; docs/flameborn-skills/kiln-port.md "Batch 7"
namespace FlamebornSkills;

using Kiln;

internal static class Shots
{
    private const float PerLevel = 0.15f;   // the tooltips say it too (skills/far_shot.lua, skills/long_throw.lua)
    private const int MaxLevel = 3;

    // Attack_Player_Ranged_Bow_Shoot (the ammo dump: every arrow's sequences[0])
    private static readonly uint BowShot = ReleaseEvent.SequenceIdOf(new Guid("ca6fdde3-8890-42d5-bf3f-1e216a87ceec"));

    // Consumable_Grenade_Explosive_PowderBall_T1 / _T3 / _T4 (the core's native/src/far_shot.cpp)
    private static readonly HashSet<uint> PowderBalls = new() { 2283229289u, 4233298973u, 1614998716u };

    private readonly record struct Factors(float Arrow, float Powder);

    // replaced whole, never changed in place: the worker thread reads it without a lock
    private static volatile Dictionary<EntityId, Factors> _table = new();

    public static void Load(Logger log)
    {
        // combat.release off (a game build whose spawn sites Kiln's sigdb does not match): both skills stay off, the rest runs
        if (!Capabilities.Is("combat.release"))
        {
            log.Info("shots: Far Shot and Heater off: " + Capabilities.Why("combat.release"));
            return;
        }
        OwnedNodes.Watch(NodeIds.FarShot);
        OwnedNodes.Watch(NodeIds.LongThrow);
        OwnedNodes.Changed += OnOwnedChanged;
        try { Combat.OnRelease(OnRelease); }
        catch (KilnUnavailableException ex) { log.Info("shots: Far Shot and Heater off: " + ex.Message); }
    }

    private static float Factor(EntityId player, uint node) =>
        1f + PerLevel * Math.Min(MaxLevel, OwnedNodes.Level(player, node));

    // tick thread
    private static void OnOwnedChanged(EntityId player)
    {
        var next = new Dictionary<EntityId, Factors>(_table);
        var f = new Factors(Factor(player, NodeIds.FarShot), Factor(player, NodeIds.LongThrow));
        if (f.Arrow == 1f && f.Powder == 1f) next.Remove(player); else next[player] = f;
        _table = next;
    }

    // worker thread, inside the step: keep it short
    private static void OnRelease(ref ReleaseEvent e)
    {
        if (!e.IsProjectile || !_table.TryGetValue(e.Shooter, out var f)) return;
        if (f.Arrow != 1f && e.SequenceId == BowShot) e.SpeedScale *= f.Arrow;
        else if (f.Powder != 1f && PowderBalls.Contains(e.Weapon.Value)) e.SpeedScale *= f.Powder;
    }
}
