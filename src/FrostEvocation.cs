// Frost Evocation (slug frost_evocation, Mage, 3 levels; test build only): an Ice Bolt that damages an enemy primes it for 8 s; the same
// player's next Ice Bolt on it shatters: that hit deals 50 / 75 / 100 % more damage and uses the primer up. So every second bolt shatters.
//   * A primer is an entry in a table here, per player and enemy: no buff, nothing to see, and no other player's bolt uses it up.
//   * The hit: Combat.OnDamageCalculated knows an Ice Bolt by its ammunition, the Magic category and its Ice damage (leaves out other effects
//     that carry the spell along) and raises Amount when a primer is there. It is the bolt's own hit: one number, real damage.
//   * What the hit did is settled in its EntityDamagedEvent on the tick thread: a primer that was there is used up, else one is set. A hit
//     that takes no health (blocked, immune) does neither. One bolt reports a weak spot and its creature: the ImpactId counts once.
//   * A shatter plays the larger ice explosion on the enemy.
// Server or host only. Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): work only for
// a hit of an owner's Ice Bolt; the tick clears old entries once a second while there are any.
// Docs: docs/flameborn-skills/skills/frost-evocation.md
namespace FlamebornSkills;

using System.Collections.Concurrent;
using Kiln;

internal static class FrostEvocation
{
    private static readonly double[] Bonus = { 0, 0.50, 0.75, 1.00 };   // per level; also in the node's text (skills/frost_evocation.toml)
    private const long PrimerMs = 8_000;
    private const long ImpactKeepMs = 3_000;     // a noted hit whose damage event never came
    private const uint MagicCategory = 1u << 2;
    private const int LogCap = 300;

    private static readonly VfxId Effect = VfxId.Game("VFX_Spell_Icicle_Explosion");
    // Ammo_T1, T2, T5, T7_Spell_Ice_Bolt and the Eternal T1, T3, T6, T7
    private static readonly HashSet<uint> Bolts = new()
        { 3169292847, 2728050036, 1533278840, 780965247, 1390932160, 521600917, 2029595221, 1144190206 };

    /// <summary>What the last Ice Bolt of a player did to an enemy: left a primer (Ready), or used one up. One object per player and enemy,
    /// filed under the creature and every weak spot hit so far.</summary>
    private sealed class Primer
    {
        public volatile bool Ready;
        public uint Impact;
        public long Until;
    }

    // read by worker threads: replaced whole or concurrent; written on the tick thread, but for Impacts
    private static volatile Dictionary<EntityId, int> _owners = new();       // player -> node level
    private static readonly ConcurrentDictionary<(EntityId Player, EntityId Enemy), Primer> Primers = new();
    private static readonly ConcurrentDictionary<uint, long> Impacts = new();   // ImpactId of an owner's Ice Bolt -> until
    private static Logger? _log;
    private static int _logged, _step;

    public static void Load(Logger log)
    {
        _log = log;
        if (!BuildKind.Test) return;             // the node exists only in the test build
        if (!Capabilities.Is("combat.damage_calc"))
        {
            log.Info($"frost evocation: off: {Capabilities.Why("combat.damage_calc")}");
            return;
        }
        OwnedNodes.Watch(NodeIds.FrostEvocation);
        OwnedNodes.Changed += OnOwnedChanged;
        Combat.OnDamageCalculated(OnCalculated);
    }

    // tick thread
    private static void OnOwnedChanged(EntityId player) => SetOwner(player, Math.Min(3, OwnedNodes.Level(player, NodeIds.FrostEvocation)));

    private static void SetOwner(EntityId player, int level)
    {
        var next = new Dictionary<EntityId, int>(_owners);
        if (level > 0) next[player] = level; else next.Remove(player);
        _owners = next;
        if (level > 0) return;
        foreach (var key in Primers.Keys) if (key.Player == player) Primers.TryRemove(key, out _);
    }

    // server worker thread, inside the step: keep it short
    private static void OnCalculated(ref DamageCalculation c)
    {
        if (!c.IsPlayerAttacker || c.IsHealing || c.IsBlocked || c.TargetImmune || c.Amount <= 0 || c.ImpactId == 0) return;
        if (!Bolts.Contains(c.Ammunition.Value) || !_owners.TryGetValue(c.Attacker, out int level)) return;
        if ((c.AttackCategoryMask & MagicCategory) == 0 || c.Base.Ice <= 0) return;
        long now = Environment.TickCount64;
        Impacts[c.ImpactId] = now + ImpactKeepMs;
        bool shatter = Primers.TryGetValue((c.Attacker, c.Target), out var primer) && primer.Ready && now < primer.Until && primer.Impact != c.ImpactId;
        if (shatter) c.Amount = Math.Max(1, (int)Math.Round(c.Amount * (1 + Bonus[level]), MidpointRounding.AwayFromZero));
        Note($"player {c.Attacker}: Ice Bolt {c.Source} (impact {c.ImpactId}, program {c.ProgramId}) on {c.Target}: {c.GameAmount} -> {c.Amount}{(shatter ? $" SHATTER (level {level})" : "")}");
    }

    // tick thread
    public static void OnDamaged(EntityDamagedEvent e)
    {
        if (e.Amount <= 0 || e.IsPlayer || Impacts.IsEmpty || !Impacts.ContainsKey(e.ImpactId) || !_owners.ContainsKey(e.Attacker)) return;
        var enemy = e.RootTarget.IsNone ? e.Target : e.RootTarget;
        long now = Environment.TickCount64;
        if (!Primers.TryGetValue((e.Attacker, enemy), out var primer))
        {
            if (!Cleave.Hostile(enemy)) return;
            Primers[(e.Attacker, enemy)] = primer = new Primer();
        }
        Primers[(e.Attacker, e.Target)] = primer;            // a weak spot: the next hit may name either
        if (primer.Impact == e.ImpactId) return;             // the same bolt's event for the other part
        bool shattered = primer.Ready && now < primer.Until;
        primer.Impact = e.ImpactId;
        primer.Until = now + PrimerMs;
        primer.Ready = !shattered;
        Note($"player {e.Attacker}: enemy {enemy} {(shattered ? "shattered, primer used" : "primed")}");
        if (!shattered) return;
        try { Vfx.PlayOn(Effect, enemy, lifetime: TimeSpan.FromSeconds(2)); }
        catch (KilnUnavailableException ex) { Note("no shatter effect: " + ex.Message); }
    }

    // tick thread
    public static void OnTick(in TickInfo _)
    {
        if ((Primers.IsEmpty && Impacts.IsEmpty) || ++_step % 60 != 0) return;
        long now = Environment.TickCount64;
        foreach (var kv in Primers) if (now > kv.Value.Until) Primers.TryRemove(kv.Key, out Primer? _);
        foreach (var kv in Impacts) if (now > kv.Value) Impacts.TryRemove(kv.Key, out long _);
    }

    public static void Forget(EntityId player) => SetOwner(player, 0);

    private static void Note(string text)
    {
        if (Interlocked.Increment(ref _logged) <= LogCap) _log?.Info("frost evocation: " + text);
    }
}
