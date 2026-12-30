// Kick's launch (vanilla node Kick, reworked: skills/v_kick.lua): an enemy that Kick throws into the air goes up 13 and back
// 9 (vanilla up 12) through our copy of the enemies' ThrowIntoAir reaction (13c924a6, content/sequences.json FB_v_kick_launch).
// How: Kick's copy (FB_v_kick_kick, swapped in for owners by src/SequenceSwap.cs) gives its hit the Uppercut's reaction
// ThrowIntoAir_OnlyWhenGrounded; the enemy then plays 13c924a6, shared by every enemy and attack. So the launch copy may
// reach only enemies a Kick hit: SequenceSwap notes each start of our Kick copy (which player, when); a hit about to push
// or stagger an enemy (EntityKnockbackEvent, before the game applies its reaction) from a player who started the Kick
// within KickWindowMs arms the swap 13c924a6 -> our launch for that enemy for LaunchWindowMs. Other attacks that throw into
// the air (the Uppercut) start no Kick copy and keep the vanilla launch.
// Sides: where the world runs (host, single player, dedicated server: Kiln's combat events come from the server world). A
// joined client arms nothing, so it draws the enemy's vanilla launch while the server plays ours (ASSUMED only the
// animation differs; multiplayer test).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): subscribed to
// EntityKnockbackEvent only while a player owns Kick (Kiln holds every game hit one step while anyone listens); one ring
// scan of 32 slots per knockback then; one swap armed per Kick hit.
// Docs: docs/flameborn-skills/skills/v-kick.md
namespace FlamebornSkills;

using Kiln;

internal static class KickLaunch
{
    private const uint Kick = 3830325263;                // vanilla node
    private static readonly Guid VanillaLaunch = new("13c924a6-09cf-47d7-8816-2497fdb5a696");   // Enemy_Hit_Reaction_ThrowIntoAir
    private const long KickWindowMs = 1500;              // from the Kick's start; its hit comes at 0.417 s
    private const long LaunchWindowMs = 1000;            // from the hit to the enemy's reaction sequence (the core's window)
    private const int LogCap = 50;

    private static EventSubscription? _sub;
    private static Logger? _log;
    private static int _logged;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(Kick);
        SequenceSwap.Note(SequenceSwaps.All.First(s => s.Name == "v_kick:kick").Copy);   // FB_v_kick_kick
        OwnedNodes.Changed += _ => Update();
    }

    // tick thread: listen only while someone owns Kick
    private static void Update()
    {
        bool any = OwnedNodes.Owners(Kick).Any();
        if (any && _sub is null) _sub = Events.On<EntityKnockbackEvent>(OnKnockback);
        else if (!any && _sub is not null) { _sub.Dispose(); _sub = null; }
    }

    // tick thread, before the game applies the hit's reaction
    private static void OnKnockback(EntityKnockbackEvent e)
    {
        if (e.Attacker.IsNone || OwnedNodes.Level(e.Attacker, Kick) == 0) return;
        if (!SequenceSwap.StartedWithin(e.Attacker, KickWindowMs)) return;
        bool armed = SequenceSwap.Arm(e.Target, VanillaLaunch, SequenceCopies.VKickLaunch, "v_kick:launch", LaunchWindowMs);
        if (Interlocked.Increment(ref _logged) <= LogCap)
            _log?.Info($"kick launch: {e.Target} hit by {e.Attacker}'s Kick ({e.Reaction}): launch copy {(armed ? "armed" : "not available")}");
    }
}
