// Fortified nodes: hits do not interrupt (stagger) the player while
//   * Heavily Fortified (slug heavily_fortified): a light attack or a tool swing runs (tool swings run as light attacks),
//   * Lightly Fortified (slug lightly_fortified): a heavy attack runs,
//   * Steady Footing (slug steady_footing): a dodge runs, or a bow is drawn (a bow in hand and the ranged state flag).
// The flinch played over the action, the push-back and the damage stay; strong reactions (Boss 5, LongStun 6, TrapStun 7,
// BeGone 8, ThrowIntoAir 9/10) still interrupt. Protected: reaction types VeryLight 1 .. Heavy 4.
//
// How a hit interrupts the player (IDA 2026-11-24, docs/flameborn-skills/skills/fortified.md): the player hit system calls, per living player,
//   decide(&reaction, &flag, &hitSequence, &overlay, ..., actorState, playerEntityId)   (14 arguments)
// which picks the frame's hit on that player and its reaction from the player's DynamicHitReactionBehavior: an overlay (a
// flinch over the current action) or a hit sequence. A non-zero hitSequence makes the caller request that sequence with
// trigger HitReaction: that request is the interrupt. Setting it to 0 after the decision takes the caller's own
// no-interrupt path; overlay, push-back and damage are separate and stay.
// Two mid hooks on that one call site (our sigdb fragment, sigdb/client.json and sigdb/server.json, one pattern):
//   * HitReactionCall, the pattern's first instruction: every argument is set by then (the 13th and 14th are stored on the
//     stack before it, the 5th right after it), so r8 = &hitSequence, rcx = &reaction, [rsp+60h] = actorState,
//     [rsp+68h] = the player's entity id (ABI positions, no frame offsets of this build). Kept per thread.
//   * HitReactionReturn, the instruction after the call (al = the decision's result): decides and clears hitSequence.
// Only this caller is touched (the client exe has a second caller of the decision, which stays as it is), which is what the
// core's detour checked with the return address.
// Which action runs, from the game at the moment of the hit: actor state flags (actorState +3064, with the set / unset
// masks at +3024 / +3032 when +433 bit 0 is set): HeavyAttack bit 29, Dodging bit 3, InRangeCombat bit 25; else the running
// action's trigger at actorState +0x18 (keen::actor::ActionSequenceTrigger: Primary 1-3 light, Heavy 4, Tool 6, Evade 7).
// VERIFIED in the core's C++ (core 0.60.x, 0.99.x; through Kiln in phase 1, client and dedicated server).
// The handlers run on the hit system's thread: they read only an immutable table of what each player owns, rebuilt on the
// tick thread; the bow in hand is read 4 times a second, for Steady Footing owners only.
// Off with one log line when kiln.hooks is off or a symbol does not resolve on this game build.
// Server and host only (the hit system runs in the server world).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
// Docs: docs/flameborn-skills/skills/fortified.md; the fragment: docs/data/sigdb-fragment.md; docs/flameborn-skills/kiln-port.md "Batch 8"
namespace FlamebornSkills;

using Kiln;

internal static unsafe class Fortify
{
    [Flags]
    private enum Own : byte { None = 0, Light = 1, Heavy = 2, DodgeTool = 4, BowInHand = 8 }

    private const int StateCurrent = 3064, StateSet = 3024, StateUnset = 3032, StatePredicted = 433;
    private const int BitDodging = 3, BitHeavyAttack = 29, BitInRangeCombat = 25;
    private const int TriggerType = 0x18;
    private const int BowEvery = 15;   // steps (60 a second): 4 reads a second

    private static readonly HashSet<string> Bows = new(StringComparer.OrdinalIgnoreCase) { "Bow", "RangedBow" };

    // replaced whole, never changed in place: the hook threads read it without a lock
    private static volatile Dictionary<uint, Own> _table = new();
    private static readonly Dictionary<EntityId, bool> BowHeld = new();
    private static int _step;
    private static bool _on;

    // the call's arguments, from HitReactionCall to HitReactionReturn on the same thread
    [ThreadStatic] private static nuint _reaction, _hitSequence, _actorState;
    [ThreadStatic] private static uint _entity;

    public static void Load(Logger log)
    {
        if (!Capabilities.Is("kiln.hooks")) { log.Info("fortify: Fortified nodes off: " + Capabilities.Why("kiln.hooks")); return; }
        var hooks = new HookGroup("fortify", "hit-reaction hooks installed", log);
        if (!hooks.Mid("flameborn-skills/HitReactionCall", OnCall) || !hooks.Mid("flameborn-skills/HitReactionReturn", OnReturn))
            return;
        hooks.Commit();
        _on = true;
        OwnedNodes.Watch(NodeIds.HeavilyFortified);
        OwnedNodes.Watch(NodeIds.LightlyFortified);
        OwnedNodes.Watch(NodeIds.SteadyFooting);
        OwnedNodes.Changed += Rebuild;
    }

    public static void Forget(EntityId player) => BowHeld.Remove(player);

    // tick thread
    private static void Rebuild(EntityId player)
    {
        var own = Own.None;
        if (OwnedNodes.Level(player, NodeIds.HeavilyFortified) > 0) own |= Own.Light;
        if (OwnedNodes.Level(player, NodeIds.LightlyFortified) > 0) own |= Own.Heavy;
        if (OwnedNodes.Level(player, NodeIds.SteadyFooting) > 0)
        {
            own |= Own.DodgeTool;
            if (BowHeld.TryGetValue(player, out var bow) && bow) own |= Own.BowInHand;
        }
        else BowHeld.Remove(player);
        var next = new Dictionary<uint, Own>(_table);
        if (own == Own.None) next.Remove(player.Value); else next[player.Value] = own;
        _table = next;
    }

    // tick thread: the bow in hand, for Steady Footing owners only
    public static void OnTick(in TickInfo t)
    {
        if (!_on || ++_step % BowEvery != 0) return;
        foreach (var player in OwnedNodes.Owners(NodeIds.SteadyFooting))
        {
            bool bow = false;
            try
            {
                foreach (var p in Players.All)
                {
                    if (p.Entity != player) continue;
                    var held = p.HeldItem;
                    bow = !held.IsNone && Bows.Contains(ActionSpeed.WeaponCategoryOf(new ItemId(held.Id))?.Name ?? "");
                    break;
                }
            }
            catch (KilnUnavailableException) { return; }
            if (BowHeld.TryGetValue(player, out var was) && was == bow) continue;
            BowHeld[player] = bow;
            Rebuild(player);
        }
    }

    // hit system thread, before the decision
    private static void OnCall(ref Registers r)
    {
        if (_table.Count == 0) return;   // nobody owns a Fortified node: OnReturn finds no hit sequence and leaves
        _reaction = r.Rcx;
        _hitSequence = r.R8;
        _actorState = *(nuint*)(r.Rsp + 0x60);
        _entity = *(uint*)(r.Rsp + 0x68);
    }

    // hit system thread, after the decision (al: its result)
    private static void OnReturn(ref Registers r)
    {
        var seq = (uint*)_hitSequence;
        var reactionPtr = (ushort*)_reaction;
        var state = (byte*)_actorState;
        _hitSequence = 0;
        if ((r.Rax & 0xFF) == 0 || seq == null || reactionPtr == null || *seq == 0) return;
        if (!_table.TryGetValue(_entity, out var own)) return;
        var type = *reactionPtr;
        if (type < 1 || type > 4) return;

        ulong flags = 0;
        byte trigger = 0;
        if (state != null)
        {
            flags = *(ulong*)(state + StateCurrent);
            if ((state[StatePredicted] & 1) != 0)
                flags = ~*(ulong*)(state + StateUnset) & (*(ulong*)(state + StateSet) | flags);
            trigger = state[TriggerType];
        }
        bool protect;
        if ((own & (Own.DodgeTool | Own.BowInHand)) == (Own.DodgeTool | Own.BowInHand) && ((flags >> BitInRangeCombat) & 1) != 0)
            protect = true;
        else if (((flags >> BitHeavyAttack) & 1) != 0) protect = (own & Own.Heavy) != 0;
        else if (((flags >> BitDodging) & 1) != 0) protect = (own & Own.DodgeTool) != 0;
        else protect = trigger switch
        {
            1 or 2 or 3 => (own & Own.Light) != 0,
            4 => (own & Own.Heavy) != 0,
            6 or 7 => (own & Own.DodgeTool) != 0,
            _ => false,
        };
        if (protect) *seq = 0;
    }
}
