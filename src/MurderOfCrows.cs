// Murder of Crows: when an owner enters combat (the game's InCombat state: from the first attack of
// an enemy that is after them), one crow per skill level appears above them and fights for them until the
// fight is over or it is killed.
//   * the crow: our copy of the wild raven (murder_of_crows:crow, skills/murder_of_crows.lua), spawned at the player's level. Its
//     ImpactHierarchy names the player only as permissionCheckId, as the game leaves it on Rat King's rats: the player sees its damage
//     numbers, yet each crow is its own root, so its hits do not count as the player's for on-hit skills;
//   * attacks: its own arsenal (the raven's with bigger hit boxes), given here: Pets.OnSpawned serves only what the game's programs spawn;
//   * targets: at the start the enemies whose target is the player, one per crow in turn; then Kiln's guard order adds whoever
//     hurts the player and whatever the player hits, and brings the crows along (a teleport beyond 30 m);
//   * one flock per player and fight: crows that die are not replaced before the next one. No other cooldown;
//   * the end: OnTick removes the flock once nobody has fought for GraceMs. "Fighting" is the player's InCombat, or a living enemy near
//     them that is after them or a crow: InCombat ends when no enemy is after the player, also when the crows drew them all away
//     (ASSUMED). A crow's own AI state is no sign of a fight (it stays in Combat with no target after one). The grace time keeps a short gap in InCombat from bringing a fresh flock. The crows have no LifeTime; Transient: never saved with the world.
// Server or host only: the state event also comes on a joined client, where nothing is owned (OwnedNodes) and nothing happens.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): one compare per player
// state change; one creature scan per flock; while a flock lives, one clock read a step and
// a look at its player every CheckMs, with a scan for enemies only while the player is out of combat.
// Docs: docs/flameborn-skills/skills/murder-of-crows.md
namespace FlamebornSkills;

using System.Runtime.InteropServices;
using Kiln;

internal static class MurderOfCrows
{
    // keen::ecs::ImpactHierarchy, 16 bytes
    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct Hierarchy(uint Parent, uint Root, uint Weapon, uint Permission);

    // written out: the ids of the generated data
    internal static readonly Guid Crow = new("1bca0cc3-c5a2-434a-82d8-2e512e3ca5d8");
    private static readonly Guid SummonVfx = new("9852b802-6210-4122-82f6-d2bf5e0c277a");   // the one the crows leave with
    private const int MaxCrows = 3;
    private const long GraceMs = 5_000, CheckMs = 250;
    private const double Height = 2.0, Spread = 1.2;     // metres above and around the player: low enough for most rooms
    private const double ScanRadius = 30;                // metres: the enemies to send them at
    private const double FoeRadius = 40;                 // metres around the player: the crows' 30 m and a bit
    private const float Threat = 2000;                   // as Kiln's guard order gives
    private const int LogCap = 200;

    private sealed class Flock(List<EntityId> crows, long now)
    {
        public readonly List<EntityId> Crows = crows;
        public readonly long Since = now;
        public long LastFight = now;
    }

    private static readonly Dictionary<EntityId, Flock> Flocks = new();   // tick thread
    private static long _nextCheck;
    private static Logger? _log;
    private static int _logged;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.MurderOfCrows);
        Events.On<PlayerStateChangedEvent>(OnState);
    }

    // tick thread
    private static void OnState(PlayerStateChangedEvent e)
    {
        if (!e.Entered || e.State != PlayerStateId.InCombat || Client.IsRemote) return;
        int level = OwnedNodes.Level(e.Player.Entity, NodeIds.MurderOfCrows);
        if (level == 0 || Flocks.ContainsKey(e.Player.Entity)) return;
        try { Summon(e.Player, Math.Min(level, MaxCrows)); }
        catch (Exception ex) { Note($"crows: not summoned for player {e.Player.Entity}: {ex.Message}"); }
    }

    private static void Summon(Player player, int count)
    {
        var owner = player.Entity;
        if (player.Position is not { } at) { Note($"crows: player {owner} has no position"); return; }
        int level = Math.Max(1, (int)Convert.ToDouble(AttributeValues.Read(owner, GameAttributes.Level)?.Value ?? 1));
        var foes = new List<EntityId>();
        foreach (var id in Creatures.Near(at, ScanRadius, CreatureKind.Enemy))
        {
            try { if (Creatures.Of(id).Target == owner) foes.Add(id); }
            catch (Exception ex) when (ex is KeyNotFoundException or NotSupportedException) { }   // gone, or no enemy AI
            if (foes.Count == count) break;              // nearest first
        }

        var crows = new List<EntityId>(count);
        for (int i = 0; i < count; i++)
        {
            double turn = 2 * Math.PI * i / count;
            var spot = new WorldPosition(at.X + Spread * Math.Sin(turn), at.Y + Height, at.Z + Spread * Math.Cos(turn));
            var r = Spawn.TryEntity(Crow, spot, (float)(turn * 180 / Math.PI), new SpawnOptions
            {
                Level = level, Flags = SpawnFlags.Transient,
                Components = [SpawnComponent.Of("ImpactHierarchy", new Hierarchy(0, 0, 0, owner.Value))],   // the owner's client draws its numbers
            });
            if (!r.Ok) { Note($"crows: crow refused: {r.Reason} (code {r.Code})"); continue; }
            crows.Add(r.Entity.Id);
            _ = Spawn.TryEntity(SummonVfx, spot, 0, new SpawnOptions { Flags = SpawnFlags.NoTrack | SpawnFlags.Transient });
        }
        if (crows.Count == 0) return;                    // the next fight tries again
        Flocks[owner] = new Flock(crows, Environment.TickCount64);   // before the orders: one that fails leaves no stray crow
        int armed = 0;
        for (int i = 0; i < crows.Count; i++)
        {
            try { if (Pets.GiveArsenal(crows[i], Crow)) armed++; }
            catch (Exception ex) { Note($"crows: crow {crows[i]} keeps the wild attacks: {ex.Message}"); }
            try
            {
                var command = Creatures.Of(crows[i]).Command;
                command.Guard(owner);
                if (foes.Count > 0) command.Attack(foes[i % foes.Count], Threat);
            }
            catch (Exception ex) { Note($"crows: crow {crows[i]} got no orders: {ex.Message}"); }
        }
        Note($"crows: player {owner} entered combat: {crows.Count} of {count} crows at level {level} ({string.Join(", ", crows)}), {foes.Count} enemies after the player, {armed} with the big hit boxes");
    }

    // tick thread
    public static void OnTick(in TickInfo _)
    {
        if (Flocks.Count == 0) return;
        long now = Environment.TickCount64;
        if (now < _nextCheck) return;
        _nextCheck = now + CheckMs;
        List<EntityId>? over = null;
        foreach (var (owner, flock) in Flocks)
        {
            if (InCombat(owner) || HasFoe(owner, flock)) flock.LastFight = now;
            else if (now - flock.LastFight >= GraceMs) (over ??= new()).Add(owner);
        }
        if (over is null) return;
        foreach (var owner in over) End(owner, "the fight is over");
    }

    private static bool InCombat(EntityId player)
    {
        try { return Players.Find(player) is { IsInCombat: true }; }
        catch (KilnUnavailableException) { return false; }
    }

    // an enemy keeps the fight going without the player's InCombat: alive, near the player and after them or a living crow
    private static bool HasFoe(EntityId player, Flock flock)
    {
        try
        {
            if (Players.Find(player)?.Position is not { } at) return false;
            var prey = flock.Crows.FindAll(c => Spawn.Inspect(c)?.Template == Crow);   // the id may belong to another entity by now
            prey.Add(player);
            foreach (var id in Creatures.Near(at, FoeRadius, CreatureKind.Enemy))
            {
                try
                {
                    var foe = Creatures.Of(id);
                    if (foe.State != EnemyState.Dead && prey.Contains(foe.Target) && !flock.Crows.Contains(id)) return true;
                }
                catch (Exception ex) when (ex is KeyNotFoundException or NotSupportedException) { }   // gone, or no enemy AI
            }
        }
        catch (KilnUnavailableException) { }
        return false;
    }

    /// <summary>The player left (tick thread): their crows go too.</summary>
    public static void Forget(EntityId player) => End(player, "the player left");

    private static void End(EntityId owner, string why)
    {
        if (!Flocks.Remove(owner, out var flock)) return;
        int removed = 0;
        try
        {
            foreach (var crow in flock.Crows)            // the id may belong to another entity by now
            {
                if (Spawn.Inspect(crow)?.Template != Crow) continue;
                var at = World.Position(crow);
                if (!Spawn.Destroy(crow)) continue;
                removed++;
                // the template's SpawnEntityOnDestroy does not play on this route, so the effect is spawned here
                if (at is { } spot) _ = Spawn.TryEntity(SummonVfx, spot, 0, new SpawnOptions { Flags = SpawnFlags.NoTrack | SpawnFlags.Transient });
            }
        }
        catch (KilnUnavailableException) { }             // the world is closing: they are never saved
        Note($"crows: flock of player {owner} over after {(Environment.TickCount64 - flock.Since) / 1000} s ({why}): {removed} of {flock.Crows.Count} still there, removed");
    }

    private static void Note(string line)
    {
        if (_logged >= LogCap) return;
        _logged++;
        _log?.Info(line);
    }
}
