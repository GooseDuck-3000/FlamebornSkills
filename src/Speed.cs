// Attack and cast speed, per player, through Kiln's ActionSpeed (one multiplier per player and kind; Kiln multiplies every
// mod's value and the game's own speed nodes keep working beside it). The values:
//   * Melee = 1 + Momentum + Indomitable (additive, as the core's ingame/attack_speed.lua):
//       Momentum (slug momentum): +3 % per tier I-X, the highest of its tier buffs the player has (skills/momentum.lua
//         applies and removes them; we follow BuffGainedEvent / BuffEndedEvent, no polling);
//       Indomitable (slug indomitable): +1 % per 4 % of Health missing, counted up to 80 % missing (the full +20 % at
//         20 % Health, no more below); Health read 4 times a second, for players who own it only.
//   * Wand = 1 + 8 % per Wandweaving level (slug wandweaving, 3 levels): shots per second, as the core's ingame/wandweaving.lua.
//   * two-handed weapon classes = 1.12 / 1.10 with Heavy Hitter (vanilla node, skills/v_heavy_hitter.lua): the game's own
//     earlier follow-ups give about 10 %, this the rest to 12 %. A class value multiplies the Melee one.
// Kiln scales the whole action (its clock: swings, hand-overs, recovery; for the wand the whole shot), where the core's
// DLL started only the next combo swing sooner and cut only the wand's Fire hold: the rates match, the animations run
// faster (docs/flameborn-skills/kiln-port.md "Batch 4"). Kiln's Melee kind is only melee actions, so no held-weapon check is needed.
// A value is sent only when it changes (in permille); 1.0 is cleared, so a player without a bonus costs Kiln nothing.
// Server and host only (ActionSpeed.Set throws on a joined client; the owner cache is empty there).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
// Docs: docs/flameborn-skills/kiln-port.md "Batch 4"
namespace FlamebornSkills;

using Kiln;

internal static class Speed
{
    private const double MomentumPerTier = 0.03;
    private const int IndomitableStep = 4;       // +1 % per 4 % Health missing
    private const int IndomitableCap = 80;       // missing Health counted up to 80 %
    private const double IndomitablePerStep = 0.01;
    private const double WandPerLevel = 0.08;
    private const uint HeavyHitter = 3377542145;   // vanilla node
    private const double HeavyHitterFactor = 1.12 / 1.10;
    private const int HealthEvery = 15;          // steps (60 a second): 4 reads a second

    private static readonly uint[] Tiers =
    {
        BuffIds.MomentumTier1, BuffIds.MomentumTier2, BuffIds.MomentumTier3, BuffIds.MomentumTier4, BuffIds.MomentumTier5,
        BuffIds.MomentumTier6, BuffIds.MomentumTier7, BuffIds.MomentumTier8, BuffIds.MomentumTier9, BuffIds.MomentumTier10,
    };

    private static readonly Dictionary<EntityId, HashSet<int>> TiersHeld = new();
    private static readonly Dictionary<EntityId, int> MissingPct = new();
    private static readonly Dictionary<(EntityId, ActionKind), int> Sent = new();   // permille
    private static readonly HashSet<EntityId> HeavyHitters = new();                 // class values set

    public static void Load()
    {
        OwnedNodes.Watch(NodeIds.Momentum);
        OwnedNodes.Watch(NodeIds.Indomitable);
        OwnedNodes.Watch(NodeIds.Wandweaving);
        OwnedNodes.Watch(HeavyHitter);
        OwnedNodes.Changed += OnOwnedChanged;
    }

    private static int Tier(uint buff) => Array.IndexOf(Tiers, buff) + 1;   // 0: not a tier buff

    public static void OnBuffGained(EntityId target, uint buff)
    {
        var k = Tier(buff);
        if (k == 0 || OwnedNodes.Level(target, NodeIds.Momentum) == 0) return;
        if (!TiersHeld.TryGetValue(target, out var held)) TiersHeld[target] = held = new HashSet<int>();
        if (held.Add(k)) UpdateMelee(target);
    }

    public static void OnBuffEnded(EntityId target, uint buff)
    {
        var k = Tier(buff);
        if (k == 0 || !TiersHeld.TryGetValue(target, out var held)) return;
        if (held.Remove(k)) UpdateMelee(target);
    }

    public static void OnTick(in TickInfo t)
    {
        if (t.Step % HealthEvery != 0) return;
        if (!OwnedNodes.Owners(NodeIds.Indomitable).Any()) return;
        foreach (var player in OwnedNodes.Owners(NodeIds.Indomitable).ToList())
        {
            var missing = ReadMissing(player);
            if (missing is null) continue;
            if (MissingPct.TryGetValue(player, out var old) && old == missing) continue;
            MissingPct[player] = missing.Value;
            UpdateMelee(player);
        }
    }

    private static int? ReadMissing(EntityId entity)
    {
        try
        {
            foreach (var p in Players.All)
            {
                if (p.Entity != entity) continue;
                if (p.Health is not int hp || p.HealthMax is not int max || max <= 0) return null;
                return Math.Clamp(100 - hp * 100 / max, 0, 100);
            }
        }
        catch (KilnUnavailableException) { }   // kiln.players off: no Health, the bonus stays as it was
        return null;
    }

    private static void OnOwnedChanged(EntityId player)
    {
        if (OwnedNodes.Level(player, NodeIds.Momentum) == 0) TiersHeld.Remove(player);
        else if (!TiersHeld.ContainsKey(player))
        {
            // the tiers already on the player when Momentum is first seen (a join mid-fight, a reload)
            var held = new HashSet<int>();
            try
            {
                foreach (var b in Abilities.BuffsOf(player))
                {
                    var k = Tier(b.Id);
                    if (k > 0) held.Add(k);
                }
            }
            catch (KilnUnavailableException) { }   // the buff list is off: the tiers start empty, the events fill them
            TiersHeld[player] = held;
        }
        if (OwnedNodes.Level(player, NodeIds.Indomitable) == 0) MissingPct.Remove(player);
        UpdateMelee(player);
        var wand = OwnedNodes.Level(player, NodeIds.Wandweaving);
        Send(player, ActionKind.Wand, 1 + WandPerLevel * wand);
        SendHeavyHitter(player, OwnedNodes.Level(player, HeavyHitter) > 0);
    }

    private static void SendHeavyHitter(EntityId player, bool on)
    {
        if (HeavyHitters.Contains(player) == on) return;
        try
        {
            foreach (var name in TwoHander.Categories)
            {
                if (on) ActionSpeed.SetCategory(player, new WeaponCategory(name), HeavyHitterFactor);
                else ActionSpeed.ClearCategory(player, new WeaponCategory(name));
            }
            if (on) HeavyHitters.Add(player); else HeavyHitters.Remove(player);
        }
        catch (InvalidOperationException) { }   // a joined client: the server decides
        catch (ArgumentException) { }           // no longer a player (left meanwhile)
    }

    private static void UpdateMelee(EntityId player)
    {
        double bonus = 0;
        if (TiersHeld.TryGetValue(player, out var held) && held.Count > 0)
            bonus += MomentumPerTier * held.Max();
        if (OwnedNodes.Level(player, NodeIds.Indomitable) > 0 && MissingPct.TryGetValue(player, out var missing))
            bonus += IndomitablePerStep * (Math.Min(missing, IndomitableCap) / IndomitableStep);
        Send(player, ActionKind.Melee, 1 + bonus);
    }

    private static void Send(EntityId player, ActionKind kind, double value)
    {
        var permille = (int)Math.Round(value * 1000);
        Sent.TryGetValue((player, kind), out var old);
        if (old == 0) old = 1000;
        if (old == permille) return;
        try
        {
            if (permille == 1000) ActionSpeed.Clear(player, kind);
            else ActionSpeed.Set(player, kind, permille / 1000.0);
            Sent[(player, kind)] = permille;
        }
        catch (InvalidOperationException) { }   // a joined client: the server decides
        catch (ArgumentException) { }           // no longer a player (left meanwhile)
    }

    public static void Forget(EntityId player)
    {
        TiersHeld.Remove(player);
        MissingPct.Remove(player);
        HeavyHitters.Remove(player);
        Sent.Remove((player, ActionKind.Melee));
        Sent.Remove((player, ActionKind.Wand));
    }
}
