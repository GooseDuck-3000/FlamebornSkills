// Cleave (slug cleave, Warrior; sword specialization): every real sword or greatsword hit has one roll: 10 % it strikes the two
// closest other living enemies within 5 m of the hit, 15 % the closest one (25 % in all). They take the same damage (the
// health the struck enemy lost) and a light stagger; with nobody near, nothing happens.
// Versatile Combatant (slug versatile_combatant): while that node is owned too and an axe or mace primer is on the player, a
// sword hit strikes the two closest for sure. The primers themselves are data: the node programs of Cleave, Maim and Sunder
// give and remove them on their weapon's hits (skills/cleave.lua, maim.lua, sunder.lua, versatile_combatant.lua).
// How:
//   * Combat.OnDamageCalculated (server worker thread): a player owner's hit with a sword (the hit's Weapon, its weapon
//     category OneHandSword / GreatSword: the names hold "Sword") notes the swing (ImpactId); blocked and immune hits do not.
//   * EntityDamagedEvent (tick thread): a noted swing's damage on an enemy (the game's own hit, health lost) is one real hit;
//     the first event per swing and enemy counts (weak spots report their own events). The roll; Creatures.Near at the hit
//     point, nearest first, skipping the struck enemy, the players' side and the dead; Combat.Damage with the same amount from
//     the player (kill credit), a light stagger; Vfx.PlayOn the gem of retaliation's hit effect on each.
//   * Our own hits come back as Origin Kiln and never roll again.
//   * The primers, from BuffGainedEvent / BuffEndedEvent: the Cleave node program removes them in the step of the sword hit,
//     before Kiln posts its damage event, so a primer that ended within PrimerGraceMs still counts (ASSUMED enough).
// Server and host only (combat events run there).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): the owner table
// is rebuilt on ownership changes; a hit of anyone else costs one table lookup.
// Docs: docs/flameborn-skills/skills/cleave.md, docs/flameborn-skills/skills/versatile-combatant.md; docs/flameborn-skills/kiln-port.md "Batch 9"
namespace FlamebornSkills;

using System.Collections.Concurrent;
using Kiln;

internal static class Cleave
{
    private const double ChanceOne = 0.15;   // also in the node text
    private const double ChanceTwo = 0.10;
    private const double Radius = 5.0;      // metres around the hit
    private const int LogCap = 200;
    private const long SwingKeepMs = 3000;  // a noted swing whose damage event never came
    private const long PrimerGraceMs = 500;

    private static readonly VfxId Effect = VfxId.Game("VFX_WeaponGem_GemOfRetaliation_OnHit");

    // owners: player -> Versatile Combatant owned too; replaced whole (the worker thread reads it without a lock)
    private static volatile Dictionary<EntityId, bool> _owners = new();
    private static readonly ConcurrentDictionary<uint, long> Swings = new();   // ImpactId -> when noted
    private static readonly HashSet<(uint, EntityId)> Counted = new();
    private static ulong _countedStep;
    private static readonly Random Rng = new();
    // per player: axe / mace primers on now, and when the last one ended (tick thread)
    private static readonly Dictionary<EntityId, (int On, long EndedMs)> Primers = new();
    private static Logger? _log;
    private static int _logged;
    private static bool _on;
    private static int _step;

    public static void Load(Logger log)
    {
        _log = log;
        if (!Capabilities.Is("combat.damage_calc"))
        {
            log.Info("cleave: off: " + Capabilities.Why("combat.damage_calc"));
            return;
        }
        OwnedNodes.Watch(NodeIds.Cleave);
        OwnedNodes.Watch(NodeIds.VersatileCombatant);
        OwnedNodes.Changed += Rebuild;
        try
        {
            Combat.OnDamageCalculated(OnCalculated);
            _on = true;
        }
        catch (KilnUnavailableException ex) { log.Info("cleave: off: " + ex.Message); }
    }

    // tick thread
    private static void Rebuild(EntityId player)
    {
        var next = new Dictionary<EntityId, bool>(_owners);
        if (OwnedNodes.Level(player, NodeIds.Cleave) > 0)
            next[player] = OwnedNodes.Level(player, NodeIds.VersatileCombatant) > 0;
        else next.Remove(player);
        _owners = next;
    }

    // server worker thread, inside the step: keep it short
    private static void OnCalculated(ref DamageCalculation c)
    {
        if (!c.IsPlayerAttacker || c.ImpactId == 0 || c.IsBlocked || c.TargetImmune || c.IsHealing) return;
        if (!_owners.ContainsKey(c.Attacker)) return;
        var cat = ActionSpeed.WeaponCategoryOf(c.Weapon);
        if (cat is not { } w || !w.Name.Contains("Sword", StringComparison.Ordinal)) return;
        Swings[c.ImpactId] = Environment.TickCount64;
    }

    // tick thread
    public static void OnDamaged(EntityDamagedEvent e)
    {
        if (!_on || e.Origin != CombatOrigin.Game || e.Amount <= 0 || e.IsPlayer) return;
        if (!_owners.TryGetValue(e.Attacker, out var versatile)) return;
        if (!Swings.ContainsKey(e.ImpactId)) return;
        var root = e.RootTarget.IsNone ? e.Target : e.RootTarget;
        if (e.Step != _countedStep) { Counted.Clear(); _countedStep = e.Step; }
        if (!Counted.Add((e.ImpactId, root))) return;

        bool primed = versatile && HasPrimer(e.Attacker);
        int want = 2;
        if (!primed)
        {
            var roll = Rng.NextDouble();
            if (roll >= ChanceOne + ChanceTwo) return;
            want = roll < ChanceTwo ? 2 : 1;
        }

        int made = 0;
        foreach (var enemy in Creatures.Near(e.Position, Radius, CreatureKind.Enemy))
        {
            if (made == want) break;
            if (enemy == root || enemy == e.Target || !Hostile(enemy)) continue;
            try
            {
                if (!Combat.TryGetHealth(enemy, out var h) || h.Dead || h.Current <= 0) continue;
                // the result arrives after the step; a refusal shows as no damage, nothing to undo here
                _ = Combat.Damage(enemy, e.Amount, e.Attacker, new DamageOptions { Reaction = HitReaction.Light, AsGameHit = true });
            }
            catch (KilnUnavailableException) { return; }
            try { Vfx.PlayOn(Effect, enemy, lifetime: TimeSpan.FromSeconds(2)); }
            catch (KilnUnavailableException) { }
            made++;
            Note($"cleave: enemy {root.Value} hit, second hit {e.Amount} on enemy {enemy.Value} ({made} of {want}){(primed ? " (primed)" : "")}");
        }
        if (made == 0) Note($"cleave: enemy {root.Value} hit, nobody near: no second hit{(primed ? " (primed)" : "")}");
    }

    // tick thread: drop swings whose damage event never came
    public static void OnTick(in TickInfo t)
    {
        if (Swings.IsEmpty || ++_step % 60 != 0) return;
        var old = Environment.TickCount64 - SwingKeepMs;
        foreach (var kv in Swings) if (kv.Value < old) Swings.TryRemove(kv.Key, out _);
    }

    public static void Forget(EntityId player)
    {
        Primers.Remove(player);
        if (!_owners.ContainsKey(player)) return;
        var next = new Dictionary<EntityId, bool>(_owners);
        next.Remove(player);
        _owners = next;
    }

    internal static bool Hostile(EntityId enemy)
    {
        try
        {
            var f = Creatures.Of(enemy).Faction;
            return f is not (Faction.Player or Faction.PlayerAlly or Faction.AutomatedPlayer or Faction.Environment
                or Faction.None);
        }
        catch (KilnUnavailableException) { return true; }   // a faction the game names differently: as the core, any enemy AI
    }

    private static bool IsPrimer(uint buff) =>
        buff == BuffIds.VersatileCombatantPrimerAxe || buff == BuffIds.VersatileCombatantPrimerMace;

    private static bool HasPrimer(EntityId player) =>
        Primers.TryGetValue(player, out var p) && (p.On > 0 || Environment.TickCount64 - p.EndedMs < PrimerGraceMs);

    // tick thread
    public static void OnBuffGained(EntityId target, uint buff)
    {
        if (!IsPrimer(buff) || !_owners.ContainsKey(target)) return;
        Primers.TryGetValue(target, out var p);
        Primers[target] = (p.On + 1, p.EndedMs);
    }

    public static void OnBuffEnded(EntityId target, uint buff)
    {
        if (!IsPrimer(buff) || !Primers.TryGetValue(target, out var p)) return;
        Primers[target] = (Math.Max(0, p.On - 1), Environment.TickCount64);
    }

    private static void Note(string line)
    {
        if (_logged >= LogCap) return;
        _logged++;
        _log?.Info(line);
    }
}
