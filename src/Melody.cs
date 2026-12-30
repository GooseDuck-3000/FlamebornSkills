// Melody: Heartseeker (slug bards_melody): playing a musical instrument for 10 s (the instrument's max comfort threshold,
// timePerInstrumentUntilMaxBuff) grants a 30-minute critical strike buff by the instrument's quality: Common +2 % crit chance,
// Rare +4 % and +5 % crit damage, Epic +6 % and +10 %. One buff per play; a new play of 10 s renews it.
// Two layers, as in the core: the three tier buffs and their programs are data (skills/bards_melody.lua: each applies
// CritChance_Adder and CritDamageMod_Adder, clears the other tiers, reverts on shutdown); this part times the play and applies
// the tier's buff. The play: the player's state PlayingInstrument (PlayerRef.Is) with an instrument in hand (HeldItem, by item
// id). Counted in reads, 4 a second, from the first read that sees the play: up to one read late, never early.
// Server and host only; reads only for players who own the node.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
// Docs: docs/flameborn-skills/skills/bard-skills.md; docs/flameborn-skills/kiln-port.md "Batch 9"
namespace FlamebornSkills;

using Kiln;

internal static class Melody
{
    private const int Every = 15;      // steps (60 a second): 4 reads a second
    private const int ReadsNeeded = 40; // 10 s

    // item id -> tier (1 Common, 2 Rare, 3 Epic)
    private static readonly Dictionary<uint, int> Instruments = new()
    {
        [1892437103] = 1, [2971345775] = 1, [134682651] = 1, [2247014936] = 1, [2038549065] = 1,   // Lute Flute Harp Drum Hangdrum
        [1094517700] = 2, [1353321355] = 2, [2412532922] = 2, [69172143] = 2, [23035970] = 2,       // ..._Rare
        [3302809729] = 3, [4077419426] = 3, [945847733] = 3, [1325385401] = 3, [697485895] = 3,     // ..._Epic
    };
    private static readonly Guid[] Tiers = { BuffGuids.BardsMelodyTier1, BuffGuids.BardsMelodyTier2, BuffGuids.BardsMelodyTier3 };

    // per player: the play being timed
    private static readonly Dictionary<EntityId, (int Tier, int Reads, bool Granted)> Plays = new();
    private static int _step;
    private static Logger? _log;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.BardsMelody);
    }

    public static void Forget(EntityId player) => Plays.Remove(player);

    // tick thread
    public static void OnTick(in TickInfo t)
    {
        if (++_step % Every != 0 || Client.IsRemote) return;   // decided where the world runs
        try
        {
            foreach (var p in Players.All)
            {
                if (OwnedNodes.Level(p.Entity, NodeIds.BardsMelody) == 0) continue;
                var held = p.HeldItem;
                int tier = 0;
                if (!held.IsNone && p.Is(PlayerStateId.PlayingInstrument)) Instruments.TryGetValue(held.Id, out tier);
                if (tier == 0) { Plays.Remove(p.Entity); continue; }
                if (!Plays.TryGetValue(p.Entity, out var play) || play.Tier != tier) play = (tier, 0, false);
                play.Reads++;
                if (!play.Granted && play.Reads >= ReadsNeeded)
                {
                    play.Granted = true;
                    _log?.Info($"bards melody: player {p.Entity.Value} granted tier {tier} (30 min)");
                    Abilities.ApplyBuff(p.Entity, Tiers[tier - 1], null, p.Entity).ContinueWith(task =>
                    {
                        if (task.IsFaulted) _log?.Info("bards melody: apply refused: " + task.Exception?.GetBaseException().Message);
                    });
                }
                Plays[p.Entity] = play;
            }
        }
        catch (KilnUnavailableException) { }
    }
}
