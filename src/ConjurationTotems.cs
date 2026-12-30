// Conjuration: Totems (slug conjuration_totems, Mage, 3 levels): an owner's Fire, Ice and Lightning Totems deal
// 7 / 14 / 21 % more damage and last 3 / 4 / 5 s longer.
// How: Kiln's EntitySpawnedByOwnerEvent names the player behind each totem the game spawns; the level at that moment counts for the
// totem's whole life.
//   * Duration: the end in the totem's own LifeTime component is moved once, by a tracked write;
//   * Damage: Combat.OnDamageCalculated (a server worker thread) raises the finished hit. A hit is a totem's when its attacker is the
//     totem, when the chain of spawners behind its source leads to one, or when its ammunition is a totem spell of a player with a totem
//     (the game's own record gives a totem's shot the totem as its root, so the attacker alone does not settle it). The fire totem's
//     explosion at its end counts too, so a totem is remembered a little longer than it lives.
// Server or host only: the event never comes on a joined client.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): only totems of owners are
// kept; without one a hit costs one field read and a tick one count; with one, a look at each totem twice a second.
// Docs: docs/flameborn-skills/skills/conjuration-totems.md
namespace FlamebornSkills;

using System.Collections.Concurrent;
using System.Globalization;
using Kiln;

internal static class ConjurationTotems
{
    // Until: 0 while it stands, then the time its last shots and its explosion are still counted to
    private sealed record Totem(EntityId Player, Guid Template, int Level, long Since, long Until = 0);

    private const double DamagePerLevel = 0.07;  // these three also in the node text
    private const long ExtraMs = 2_000;
    private const long ExtraPerLevelMs = 1_000;
    private const long NsPerMs = 1_000_000;      // keen::Time counts nanoseconds
    private const long CheckMs = 500;
    private const long AfterMs = 5_000;          // a shot flies for 3 s at most
    private const int Hops = 6;                  // totem -> shot -> its explosion, with room to spare
    private const int LogCap = 300;

    // the placedEntity of every totem spell (docs/mechanics/templates-and-summons.md "Totems")
    private static readonly HashSet<Guid> Templates = new()
    {
        new("8edf3199-1b8f-4d84-9205-780259773393"),   // Fire T3
        new("6f8a6586-c31c-4a26-8765-601ed4a7319a"),   // Fire T5
        new("d3052538-5ed1-46ef-80aa-194524d66540"),   // Fire T7
        new("b20b2f54-85ba-4d69-a708-a1423c919d94"),   // Ice T3
        new("c9823a3d-1525-4f71-9671-16aebc168e04"),   // Ice T4
        new("3640f980-e932-4e87-bd4d-5a95c6a8ac62"),   // Ice T6
        new("e87869a8-c04d-4cdf-9783-f6288f6edb81"),   // Ice T7
        new("76c1d254-6f8b-4412-ad02-ea58621c666c"),   // Lightning T3
        new("011841e8-ce06-433b-bf33-27f0c7ca572c"),   // Lightning T6
        new("91e83bc4-b275-4976-b3c0-098d3ca01ca3"),   // Lightning T7
    };

    // the totem spells' item ids (Ammo_T*_Spell_*_Totem_*)
    private static readonly HashSet<uint> Spells = new()
    {
        2830104367, 3172618647, 3916550351,              // Fire T3, T5, T7
        632849243, 1138260679, 3960177886, 3681008420,   // Ice T3, T4, T6, T7
        4044132453, 3046388897, 3694023795,              // Lightning T3, T6, T7
    };

    private static readonly ConcurrentDictionary<EntityId, Totem> Totems = new();   // written on the tick thread, read by workers
    private static Logger? _log;
    private static long _nextCheck;
    private static int _logged;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.ConjurationTotems);
        Events.On<EntitySpawnedByOwnerEvent>(OnSpawned);
        try { Combat.OnDamageCalculated(OnCalculated); }
        catch (KilnUnavailableException ex) { log.Info("totems: no extra damage: " + ex.Message); }
    }

    // tick thread
    private static void OnSpawned(EntitySpawnedByOwnerEvent e)
    {
        if (!Templates.Contains(e.Template))
        {
            if (!Totems.IsEmpty) Totems.TryRemove(e.Spawned, out _);   // the id of a gone totem, used again
            return;
        }
        if (e.OwnerPlayer.IsNone) return;
        int level = Math.Min(3, OwnedNodes.Level(e.OwnerPlayer, NodeIds.ConjurationTotems));
        if (level == 0) return;
        if (Totems.TryGetValue(e.Spawned, out var known) && known.Until == 0 && known.Template == e.Template) return;   // told twice
        Totems[e.Spawned] = new Totem(e.OwnerPlayer, e.Template, level, Environment.TickCount64);
        Extend(e.Spawned, e.OwnerPlayer, e.TemplateName, level);
    }

    private static void Extend(EntityId totem, EntityId player, string? name, int level)
    {
        long extra = (ExtraMs + ExtraPerLevelMs * level) * NsPerMs;
        long life = 0, end = 0;                  // before the change, for the log
        try
        {
            World.Update<Ecs.LifeTime>(totem, (ref Ecs.LifeTime t) =>
            {
                life = t.lifeTime.value;
                end = t.endOfLife.value;
                t.lifeTime.value = life + extra;
                if (end != 0) t.endOfLife.value = end + extra;   // 0: the game has yet to work it out from lifeTime
            }).ContinueWith(t => Note($"player {player}, level {level}: {name} {totem}: life {life / NsPerMs} ms + {extra / NsPerMs} ms"
                + $"{(end == 0 ? ", no end set yet" : "")}: {(t.IsFaulted ? t.Exception?.GetBaseException().Message : t.Result.ToString())}"));
        }
        catch (KilnUnavailableException ex) { Note($"totem {totem} NOT extended: {ex.Message}"); }
    }

    // server worker thread, inside the step: keep it short
    private static void OnCalculated(ref DamageCalculation c)
    {
        if (Totems.IsEmpty || c.IsHealing || c.IsBlocked || c.TargetImmune || c.Amount <= 0) return;
        int level = LevelOf(c.Attacker, c.Source, c.Ammunition.Value, out var by);
        if (level == 0) return;
        c.Amount = Math.Max(1, (int)Math.Round(c.Amount * (1 + DamagePerLevel * level), MidpointRounding.AwayFromZero));
        Note($"hit of {c.Source} (attacker {c.Attacker}, program {c.ProgramId}, known by {by}) on {c.Target}: {c.GameAmount} -> {c.Amount} (level {level})");
    }

    private static int LevelOf(EntityId attacker, EntityId source, uint ammunition, out string by)
    {
        by = "attacker";
        if (Totems.TryGetValue(attacker, out var totem)) return totem.Level;
        by = "spawner";
        for (int i = 0; i < Hops && !source.IsNone; i++)
        {
            if (Totems.TryGetValue(source, out totem)) return totem.Level;
            source = Spawn.SpawnerOf(source);
        }
        by = "spell";
        if (!Spells.Contains(ammunition)) return 0;
        foreach (var (_, t) in Totems) if (t.Player == attacker) return t.Level;
        return 0;
    }

    // tick thread
    public static void OnTick(in TickInfo _)
    {
        if (Totems.IsEmpty) return;
        long now = Environment.TickCount64;
        if (now < _nextCheck) return;
        _nextCheck = now + CheckMs;
        foreach (var (id, totem) in Totems)
        {
            if (totem.Until != 0)
            {
                if (now >= totem.Until) Totems.TryRemove(id, out var _);
            }
            else if (Gone(id, totem.Template))
            {
                Totems[id] = totem with { Until = now + AfterMs };
                Note($"totem {id} gone after {((now - totem.Since) / 1000.0).ToString("0.0", CultureInfo.InvariantCulture)} s");
            }
        }
    }

    private static bool Gone(EntityId id, Guid template)
    {
        try { return Spawn.Inspect(id) is not { } info || info.Template != template; }
        catch (KilnUnavailableException) { return true; }
    }

    private static void Note(string line)
    {
        if (Interlocked.Increment(ref _logged) <= LogCap) _log?.Info("totems: " + line);
    }
}
