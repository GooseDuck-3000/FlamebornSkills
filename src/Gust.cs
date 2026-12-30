// Gust (slug gust): keeps Updraft usable after the first one of a flight. The sequences are data (source/src/skills/gust.toml): owners
// play a copy of Updraft with a follow-up window to the copy `second`, which has none itself.
//   * The game marks Updraft as used (DynamicLocomotion.flags, bit 6 IsUpdraftDepleted) when it passes a gliding player's jump on: the
//     HUD greys it out and the next jump is refused. A mid hook just after that store (our sigdb UpdraftMarked: rax = the player's
//     DynamicLocomotion, [rbp+A8h] = their Actor) takes the mark back when the jump leads to the vanilla Updraft and
//     SequenceSwap gives this player our copy of it. The jump that leads to `second` keeps the mark.
//   * The charge meter starts anew with the first Updraft: the game works out Updraft's strength, for the jump and the HUD, from the time
//     since the glider opened. A mid hook there (UpdraftElapsed) counts from the start of our copy while it plays.
//   * The Actor's place on the stack, its list of open windows and the current time's place are proved by three more patterns (OffsetProofs), never hooked.
//   * The HUD greys the Updraft icon and its key hint out below 100 Mana, whatever the next Updraft costs. The second costs 50, so
//     on the client two more mid hooks (UpdraftIconMana, UpdraftPromptMana) use that while the local player's second one is waiting.
// Host, dedicated server and joined client: each runs this code for the players it simulates.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design): runs when a gliding player jumps; on the HUD
// one flag and one compare per frame while gliding.
// Docs: docs/flameborn-skills/skills/gust.md, docs/mechanics/glider.md
namespace FlamebornSkills;

using Kiln;

internal static unsafe class Gust
{
    private static readonly string[] OffsetProofs = ["flameborn-skills/UpdraftActor", "flameborn-skills/ActorFollowUps", "flameborn-skills/UpdraftNow"];
    private const int FlagsAt = 0xF8;          // DynamicLocomotion.flags
    private const ushort Depleted = 0x40;
    private const int ActorSlot = 0xA8;        // from rbp
    private const int StartedAt = 0x08;        // Actor.currentAction.triggerContext.sequenceRuntimeId.triggerTime (ns); the sequence id is at 0
    private const int NowSlot = 0x70;          // in the strength function, from rsp: the current time (ns)
    private const int EntityAt = 0x10;         // Actor.currentAction.triggerContext.sequenceRuntimeId.actorEntityId
    private const int FollowUpsAt = 0x1D8;     // Actor.currentAction.playbackContext.followUps: the open windows, first field the sequence id
    private const int TriggerAt = 0x18;        // in a window: the input it waits for
    private const int FollowUpSize = 0x1A8;
    private const int FollowUps = 6;
    private const ushort Jump = 10;
    private const int HudMana = 100;           // the HUD greys Updraft out below this, a fixed number in the game's code
    private const int SecondMana = 50;         // what the second costs (gust.toml)
    private const int HudManaAt = 0x5A4;       // in the HUD's data
    private const int HudFlagsAt = 0x828;      // the HUD's copy of DynamicLocomotion.flags
    private const int PromptGreyAt = 0x58;     // from rsp
    private static readonly nuint Gliding = (nuint)1 << 37;

    private static uint _vanilla, _first;   // 0: Gust is not in this build
    private static volatile bool _waiting;              // client: the local player's next Updraft is the second one

    public static void Load(Logger log)
    {
        var swap = SequenceSwaps.All.FirstOrDefault(s => s.Name == "gust:updraft");
        if (swap.Name is null) return;
        if (!Capabilities.Is("kiln.hooks")) { log.Warn("gust: off: " + Capabilities.Why("kiln.hooks")); return; }
        foreach (var proof in OffsetProofs)
            if (!Symbols.TryGet(proof, out _)) { log.Warn($"gust: off: {proof} did not resolve on this game build"); return; }
        _vanilla = ReleaseEvent.SequenceIdOf(swap.Vanilla);
        _first = ReleaseEvent.SequenceIdOf(swap.Copy);
        var hooks = new HookGroup("gust", "second Updraft: hook installed", log);
        if (hooks.Mid("flameborn-skills/UpdraftMarked", OnMarked) && hooks.Mid("flameborn-skills/UpdraftElapsed", OnElapsed)) hooks.Commit();
        if (Client.IsDedicatedServer) return;
        var hud = new HookGroup("gust hud", "second Updraft on the HUD: hooks installed", log);
        if (hud.Mid("flameborn-skills/UpdraftIconMana", OnIconMana) && hud.Mid("flameborn-skills/UpdraftPromptMana", OnPromptMana)) hud.Commit();
    }

    // game worker threads: a gliding player's jump was passed on and Updraft marked as used
    private static void OnMarked(ref Registers r)
    {
        byte* actor = *(byte**)((byte*)r.Rbp + ActorSlot);
        if (actor == null) return;
        uint entity = *(uint*)(actor + EntityAt), next = 0;
        for (int i = 0; i < FollowUps && next == 0; i++)
        {
            byte* window = actor + FollowUpsAt + i * FollowUpSize;
            if (*(ushort*)(window + TriggerAt) == Jump) next = *(uint*)window;
        }
        bool again = next == _vanilla && SequenceSwap.Swaps(entity, _vanilla);
        if (again) *(ushort*)((byte*)r.Rax + FlagsAt) &= unchecked((ushort)~Depleted);
        if (entity != 0 && entity == LocalSkills.Player.Value) _waiting = again;
    }

    // game worker threads: Updraft's strength is worked out (jump, HUD); rax = the time since the glider opened, rdi = the Actor
    private static void OnElapsed(ref Registers r)
    {
        byte* actor = (byte*)r.Rdi;
        if (_first == 0 || actor == null || *(uint*)actor != _first) return;
        long since = *(long*)((byte*)r.Rsp + NowSlot) - *(long*)(actor + StartedAt);
        if (since >= 0 && since < (long)r.Rax) r.Rax = (nuint)since;
    }

    // UI thread, each frame the charge display shows: r15d = the Mana, rbx = the HUD's data, rax = the player's state bits
    private static void OnIconMana(ref Registers r)
    {
        if (!_waiting) return;
        if ((r.Rax & Gliding) == 0) { _waiting = false; return; }   // the flight is over
        if ((int)(uint)r.R15 is >= SecondMana and < HudMana) r.R15 = HudMana;
    }

    // UI thread, each frame the glider's key hints show, after the Updraft hint's "greyed out" byte is set
    private static void OnPromptMana(ref Registers r)
    {
        byte* hud = (byte*)r.Rbx;
        if (_waiting && (hud[HudFlagsAt] & Depleted) == 0 && *(int*)(hud + HudManaAt) >= SecondMana) *((byte*)r.Rsp + PromptGreyAt) = 0;
    }
}
