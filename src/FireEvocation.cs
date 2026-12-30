// Fire Evocation (slug fire_evocation, Mage, 3 levels; test build only).
// Fire Ball: a hit on an enemy gives the caster Empowered Fire for 15 s (skills/fire_evocation.lua: one buff per level, with the look and the
// movement speed). While it is on, their Fire Bolts and Fire Balls deal 10 / 15 / 20 % more fire damage and they lose 1 / 2 / 3 % of max health
// a second.
//   * The hit: Combat.OnDamageCalculated notes a Fire Ball's impact (the spell is the hit's ammunition; the Magic category leaves out burns),
//     its EntityDamagedEvent on an enemy gives the buff, once per player and tick. The hit that gives it has no bonus yet.
//   * The bonus is added to the game's percent bonuses, on the base damage: it does not multiply with them or with a crit.
//   * The burn: max health x share x DamageSusceptibility_Magical x DamageSusceptibility_Fire, taken off Health directly, never below 1. Not a hit:
//     skills that react to damage taken (Momentum) do not see it, and it shows no damage number.
// Fire Bolt: one roll per cast: 3 / 6 / 9 % two extra bolts, else 8 / 16 / 24 % one. An extra bolt deals half damage.
//   * The bolt's spawn event consumes nothing itself (the cast pays spell and Mana in PayUsageCost events, unlike a bow's arrows), so
//     ReleaseEvent.Consume does nothing here and the extras are paid by us, on the tick after the release.
//   * What the player can pay is read on the tick thread when the cast starts (SequenceStartedEvent, 0.65 s before the release): the
//     spells in the bag, the Mana and ManaCostMod. A bolt costs its item's ManaCost x ManaCostMod (Combat.OnCost reports nothing usable
//     before a player's first payment, and 0 in Creative mode).
//   * Which bolts are extra: Kiln fires the game's own bolt first, so of the bolts it then reports as spawned the later ones are
//     (ASSUMED: reported in that order). Their entity is the Source of their hits.
// Server or host only. Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): the worker
// threads read tables that hold owners only; the tick does work only for a burning player or a new cast.
// Docs: docs/flameborn-skills/skills/fire-evocation.md
namespace FlamebornSkills;

using System.Collections.Concurrent;
using Kiln;

internal static class FireEvocation
{
    // per level; also in the node and buff texts (skills/fire_evocation.lua)
    private static readonly double[] OneExtra = { 0, 0.08, 0.16, 0.24 };
    private static readonly double[] TwoExtra = { 0, 0.03, 0.06, 0.09 };
    private static readonly double[] Bonus = { 0, 0.10, 0.15, 0.20 };
    private static readonly double[] Burn = { 0, 0.01, 0.02, 0.03 };     // of max health, a second
    private const double ExtraDamage = 0.5;
    private const double MinTurn = 1, MaxTurn = 3;   // degrees off the aim, on each axis
    private const long BurnMs = 1_000;
    private const long KeepMs = 6_000;           // a bolt lives 4 s; also a noted impact
    private const uint MagicCategory = 1u << 2;
    private const int LogCap = 300;
    private static readonly TimeSpan Empowered = TimeSpan.FromSeconds(15);

    private static readonly uint BoltCast = ReleaseEvent.SequenceIdOf(new Guid("fede836f-b5de-40f3-9535-798fbd75417f"));   // every Fire Bolt
    private static readonly Guid BoltTemplate = new("cd8017eb-ba0b-4176-8bca-d12aeb7380a3");                               // every Fire Bolt
    private static readonly Dictionary<uint, int> Bolts = new()      // Ammo_T0 .. T7_Spell_Fire_Bolt (no Eternal one exists) -> ManaCost
    {
        [2401631770] = 21, [875842012] = 29, [1790474262] = 50, [3498203616] = 65,
        [2781335650] = 81, [2506485819] = 118, [2583959345] = 143, [381093769] = 158,
    };
    private static readonly HashSet<uint> Balls = new()      // Ammo_T1, T2, T5, T7_Spell_Fire_Ball and the Eternal T3, T6, T7
        { 3918049792, 1833734179, 1356876810, 83283491, 1912744772, 1334157650, 3838422264 };
    // fire_evocation:empowered1 .. 3, written out: only in the test build
    private static readonly Guid[] BuffGuid =
        { default, new("3f5a77d5-ed6a-4d9a-ae1c-cb13391413c0"), new("0c03254e-b1eb-40d1-b975-6a10aae74543"), new("357c3f93-27c2-4fcc-b7fb-0355c4053cbe") };
    private static readonly uint[] BuffId = { 0, Abilities.IdOf(BuffGuid[1]), Abilities.IdOf(BuffGuid[2]), Abilities.IdOf(BuffGuid[3]) };

    /// <summary>What a player could pay when their cast began.</summary>
    private sealed record Purse(int Mana, double CostMod, Dictionary<uint, int> Spells);
    private sealed class Volley { public int Own, Extra; public long Until; }
    private readonly record struct Bill(EntityId Player, ItemId Spell, int Own, int Extra, int Cost);

    // read by worker threads: replaced whole or concurrent
    private static volatile Dictionary<EntityId, int> _owners = new();       // player -> node level
    private static volatile Dictionary<EntityId, int> _burning = new();      // player -> level of the Empowered Fire on them
    private static readonly ConcurrentDictionary<EntityId, Purse> Purses = new();
    private static readonly ConcurrentDictionary<uint, long> BallImpacts = new();       // ImpactId -> until
    private static readonly ConcurrentDictionary<EntityId, long> ExtraBolts = new();    // bolt -> until
    private static readonly ConcurrentQueue<Bill> Bills = new();
    // tick thread only
    private static readonly Dictionary<EntityId, long> NextBurn = new();
    private static readonly Dictionary<EntityId, Queue<Volley>> Volleys = new();
    private static readonly HashSet<EntityId> Struck = new();
    private static Logger? _log;
    private static int _logged, _step;
    private static bool _on;

    public static void Load(Logger log)
    {
        _log = log;
        if (!BuildKind.Test) return;             // the node exists only in the test build
        foreach (var cap in new[] { "combat.damage_calc", "combat.release" })
        {
            if (Capabilities.Is(cap)) continue;
            log.Info($"fire evocation: off: {Capabilities.Why(cap)}");
            return;
        }
        OwnedNodes.Watch(NodeIds.FireEvocation);
        OwnedNodes.Changed += OnOwnedChanged;
        Combat.OnDamageCalculated(OnCalculated);
        Combat.OnRelease(OnRelease);
        Events.On<EntitySpawnedByOwnerEvent>(OnSpawned);
        _on = true;
    }

    // tick thread
    private static void OnOwnedChanged(EntityId player)
    {
        int level = Math.Min(3, OwnedNodes.Level(player, NodeIds.FireEvocation));
        _owners = With(_owners, player, level);
        if (_burning.TryGetValue(player, out int on) && on != level) Remove(player, on);   // respecced: the old level's buff goes
    }

    private static Dictionary<EntityId, int> With(Dictionary<EntityId, int> table, EntityId player, int level)
    {
        var next = new Dictionary<EntityId, int>(table);
        if (level > 0) next[player] = level; else next.Remove(player);
        return next;
    }

    // ---- damage (server worker thread, inside the step: keep it short) ----

    private static void OnCalculated(ref DamageCalculation c)
    {
        if (!c.IsPlayerAttacker || c.IsHealing || c.IsBlocked || c.TargetImmune || !_owners.ContainsKey(c.Attacker)) return;
        bool ball = Balls.Contains(c.Ammunition.Value);
        if (!ball && !Bolts.ContainsKey(c.Ammunition.Value)) return;
        if ((c.AttackCategoryMask & MagicCategory) == 0) return;             // a burn that carries the spell along
        double factor = 1;
        if (_burning.TryGetValue(c.Attacker, out int level) && c.HasPreTarget && c.PreTarget.Fire > 0)
            factor += Bonus[level] * c.Base.Fire / c.PreTarget.Fire;
        if (!ball && ExtraBolts.ContainsKey(c.Source)) factor *= ExtraDamage;
        if (factor != 1 && c.Amount > 0) c.Amount = Math.Max(1, (int)Math.Round(c.Amount * factor, MidpointRounding.AwayFromZero));
        if (ball && c.ImpactId != 0) BallImpacts[c.ImpactId] = Environment.TickCount64 + KeepMs;
        Note($"player {c.Attacker}: {(ball ? "Fire Ball" : "Fire Bolt")} {c.Source} on {c.Target}: {c.GameAmount} -> {c.Amount} (x{factor:0.00})");
    }

    // tick thread
    public static void OnDamaged(EntityDamagedEvent e)
    {
        if (!_on || e.Amount <= 0 || e.IsPlayer || !BallImpacts.ContainsKey(e.ImpactId) || !_owners.ContainsKey(e.Attacker)) return;
        if (Cleave.Hostile(e.RootTarget.IsNone ? e.Target : e.RootTarget)) Struck.Add(e.Attacker);   // a blast hits many: one buff
    }

    // ---- Empowered Fire (tick thread) ----

    private static void Empower(EntityId player)
    {
        if (!_owners.TryGetValue(player, out int level)) return;
        try
        {
            Abilities.ApplyBuff(player, BuffGuid[level], Empowered, player).ContinueWith(t =>
            {
                if (t.IsFaulted) Note($"player {player}: NOT empowered: {t.Exception?.GetBaseException().Message}");
            });
        }
        catch (KilnUnavailableException ex) { Note($"player {player}: NOT empowered: {ex.Message}"); }
    }

    private static void Remove(EntityId player, int level)
    {
        try { _ = Abilities.RemoveBuff(player, BuffGuid[level]); }
        catch (KilnUnavailableException) { }
    }

    public static void OnBuffGained(EntityId target, uint buff)
    {
        int level = Array.IndexOf(BuffId, buff);
        if (level <= 0) return;
        _burning = With(_burning, target, level);
        NextBurn[target] = Environment.TickCount64 + BurnMs;
        Note($"player {target}: Empowered Fire {level} on");
    }

    public static void OnBuffEnded(EntityId target, uint buff)
    {
        int level = Array.IndexOf(BuffId, buff);
        if (level <= 0 || !_burning.TryGetValue(target, out int on) || on != level) return;
        _burning = With(_burning, target, 0);
        NextBurn.Remove(target);
        Note($"player {target}: Empowered Fire {level} ended");
    }

    private static void BurnTick(EntityId player, int level)
    {
        if (Attributes.Get(player, GameAttribute.Health) is not { Max: > 0, Current: > 1 } health) return;
        double magical = Factor(player, GameAttributes.DamageSusceptibility_Magical), fire = Factor(player, GameAttributes.DamageSusceptibility_Fire);
        int damage = (int)Math.Round(health.Max.Value * Burn[level] * magical * fire, MidpointRounding.AwayFromZero);
        damage = Math.Min(damage, health.Current - 1);
        if (damage <= 0) return;
        int after = Combat.SetHealth(player, health.Current - damage);
        Note($"player {player}: burn {damage}, health {health.Current} -> {after} of {health.Max} (magical x{magical:0.00}, fire x{fire:0.00})");
    }

    // a multiplier attribute of a player; 1 where it cannot be read
    private static double Factor(EntityId player, AttributeId id) =>
        AttributeValues.Read(player, id)?.Value is { } v ? Math.Max(0, Convert.ToDouble(v)) : 1;

    // ---- extra bolts ----

    // tick thread
    public static void OnSequence(SequenceStartedEvent e)
    {
        if (!_on || e.Sequence != BoltCast || !_owners.ContainsKey(e.Actor)) return;
        Purses.TryRemove(e.Actor, out _);
        try
        {
            if (Attributes.Get(e.Actor, GameAttribute.Mana) is not { } mana || Items.Read(e.Actor) is not { } bag) return;
            var spells = new Dictionary<uint, int>();
            foreach (uint bolt in Bolts.Keys)
                if (bag.Count(new ItemId(bolt)) is var n and > 0) spells[bolt] = n;
            Purses[e.Actor] = new Purse(mana.Current, Factor(e.Actor, GameAttributes.ManaCostMod), spells);
        }
        catch (KilnUnavailableException ex) { Note($"player {e.Actor}: no extra bolts: {ex.Message}"); }
    }

    // worker thread, inside the step
    private static void OnRelease(ref ReleaseEvent e)
    {
        if (e.SequenceId != BoltCast || e.Count <= 0 || !_owners.TryGetValue(e.Shooter, out int level)) return;
        double roll = Random.Shared.NextDouble();
        int extra = roll < TwoExtra[level] ? 2 : roll < TwoExtra[level] + OneExtra[level] ? 1 : 0;
        Note($"player {e.Shooter}: Fire Bolt cast, rolled {roll:0.000}: {extra} extra");
        if (extra == 0 || !Bolts.TryGetValue(e.Ammo.Value, out int cost)) return;
        if (!Purses.TryRemove(e.Shooter, out var purse)) { Note($"player {e.Shooter}: {extra} extra rolled, but the start of the cast was not seen"); return; }
        cost = (int)Math.Round(cost * purse.CostMod, MidpointRounding.AwayFromZero);
        // the cast itself takes one of each
        int able = purse.Spells.GetValueOrDefault(e.Ammo.Value) - 1;
        if (cost > 0) able = Math.Min(able, purse.Mana / cost - 1);
        if (able < extra) Note($"player {e.Shooter}: {extra} extra rolled, can pay {Math.Max(0, able)} ({purse.Mana} Mana at {cost}, {purse.Spells.GetValueOrDefault(e.Ammo.Value)} spells)");
        extra = Math.Min(extra, able);
        if (extra <= 0) return;
        Bills.Enqueue(new Bill(e.Shooter, e.Ammo, e.Count, extra, cost));
        e.Count += extra;
        e.Spread = 0;                            // Kiln spreads sideways only: each extra bolt is turned once it exists (Scatter)
    }

    // tick thread; the bill comes first: it is written before the bolts spawn
    private static void OnSpawned(EntitySpawnedByOwnerEvent e)
    {
        if (e.Template != BoltTemplate) return;
        PayBills();
        if (!Volleys.TryGetValue(e.OwnerPlayer, out var queue) || !queue.TryPeek(out var volley)) return;
        if (volley.Own > 0) volley.Own--;
        else
        {
            ExtraBolts[e.Spawned] = Environment.TickCount64 + KeepMs;
            volley.Extra--;
            Scatter(e.OwnerPlayer, e.Spawned);
        }
        if (volley.Own <= 0 && volley.Extra <= 0) queue.Dequeue();
    }

    // 1 to 3 degrees to a random side and 1 to 3 degrees up or down, each bolt on its own. The flight is turned one step after the
    // spawn; the bolt's model keeps the aim's direction.
    private static void Scatter(EntityId player, EntityId bolt)
    {
        double yaw = Turn(), pitch = Turn();
        try
        {
            World.Update<Ecs.Velocity>(bolt, (ref Ecs.Velocity v) =>
            {
                double x = v.velocity.x, y = v.velocity.y, z = v.velocity.z;
                double flat = Math.Sqrt(x * x + z * z), speed = Math.Sqrt(flat * flat + y * y);
                if (speed <= 0) return;
                double heading = Math.Atan2(x, z) + yaw * Math.PI / 180;
                double climb = Math.Clamp(Math.Atan2(y, flat) + pitch * Math.PI / 180, -Math.PI / 2, Math.PI / 2);
                v.velocity.x = (float)(speed * Math.Cos(climb) * Math.Sin(heading));
                v.velocity.y = (float)(speed * Math.Sin(climb));
                v.velocity.z = (float)(speed * Math.Cos(climb) * Math.Cos(heading));
            }).ContinueWith(t => Note($"player {player}: extra bolt {bolt}, sideways {yaw:0.0}, up {pitch:0.0} degrees: "
                + (t.IsFaulted ? t.Exception?.GetBaseException().Message : t.Result.ToString())));
        }
        catch (KilnUnavailableException ex) { Note($"player {player}: extra bolt {bolt} not turned: {ex.Message}"); }
    }

    private static double Turn() =>
        (MinTurn + Random.Shared.NextDouble() * (MaxTurn - MinTurn)) * (Random.Shared.Next(2) == 0 ? 1 : -1);

    private static void PayBills()
    {
        while (Bills.TryDequeue(out var bill))
        {
            if (!Volleys.TryGetValue(bill.Player, out var queue)) Volleys[bill.Player] = queue = new();
            queue.Enqueue(new Volley { Own = bill.Own, Extra = bill.Extra, Until = Environment.TickCount64 + 1000 });
            var (player, extra) = (bill.Player, bill.Extra);
            try
            {
                bool paid = Attributes.TryAdd(player, GameAttribute.Mana, -bill.Cost * extra, out var mana);
                Note($"player {player}: {extra} extra bolt(s), {(paid ? $"{bill.Cost * extra} Mana paid, {mana.Current} left" : "Mana NOT taken")}");
                Items.Take(player, bill.Spell, extra).ContinueWith(t =>
                    Note($"player {player}: {extra} spell(s) taken: {(t.IsFaulted ? t.Exception?.GetBaseException().Message : t.Result.ToString())}"));
            }
            catch (KilnUnavailableException ex) { Note($"player {player}: extra bolts not paid: {ex.Message}"); }
        }
    }

    // ---- wiring (tick thread) ----

    public static void OnTick(in TickInfo _)
    {
        if (!_on) return;
        if (!Bills.IsEmpty) PayBills();
        if (Struck.Count > 0)
        {
            foreach (var player in Struck) Empower(player);
            Struck.Clear();
        }
        long now = Environment.TickCount64;
        if (_burning.Count > 0)
        {
            foreach (var (player, level) in _burning)
            {
                if (now < NextBurn.GetValueOrDefault(player)) continue;
                NextBurn[player] = now + BurnMs;
                try { BurnTick(player, level); }
                catch (KilnUnavailableException) { }
            }
        }
        if (++_step % 60 != 0) return;
        foreach (var kv in BallImpacts) if (now > kv.Value) BallImpacts.TryRemove(kv.Key, out long _);
        foreach (var kv in ExtraBolts) if (now > kv.Value) ExtraBolts.TryRemove(kv.Key, out long _);
        foreach (var queue in Volleys.Values)
            while (queue.TryPeek(out var volley) && now > volley.Until) queue.Dequeue();   // a bolt that was never reported
    }

    public static void Forget(EntityId player)
    {
        _owners = With(_owners, player, 0);
        _burning = With(_burning, player, 0);
        NextBurn.Remove(player);
        Volleys.Remove(player);
        Purses.TryRemove(player, out _);
    }

    private static void Note(string text)
    {
        if (Interlocked.Increment(ref _logged) <= LogCap) _log?.Info("fire evocation: " + text);
    }
}
