// Melody of the Sun's night-skip banner (client and host): the HUD shows "1 / 1", "x60" while the client's count of sleeping
// players is above 0. The game counts them each frame in player_daytime_ui, one has_state_flag(actor, Sleeping) call per
// player slot, and adds 1 to G38UiPlayData.sleepingPlayers (+0x1CD1) for each yes. Two mid hooks, no code replaced:
//   * NightBannerEntry (the function's first instruction): the frame's allowance = NightSong.Playing, the players Melody of
//     the Sun counts now;
//   * NightBannerSleepTest (the `test al,al` after the call): a "no" becomes "yes" while the allowance lasts.
// So the banner counts sleepers plus players, as the speed does. The answer feeds only this UI count, never the actor's
// state. On a joined client NightSong.Playing is the server's count, sent on our channel (NightSong.cs). Client only (no HUD
// on a dedicated server).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): with nobody
// playing, one read of a number per call.
// Docs: docs/flameborn-skills/skills/bard-skills.md; docs/data/sigdb-fragment.md; docs/mechanics/player-and-world-state.md (night skip)
namespace FlamebornSkills;

using Kiln;

internal static unsafe class NightBanner
{
    private static int _allowance;   // UI thread only: what is left of this frame's count

    public static void Load(Logger log)
    {
        if (Client.IsDedicatedServer) return;
        if (!Capabilities.Is("kiln.hooks")) { log.Info("night banner: off: " + Capabilities.Why("kiln.hooks")); return; }
        var hooks = new HookGroup("night banner", "night-skip banner hooks installed", log);
        if (!hooks.Mid("flameborn-skills/NightBannerEntry", OnEntry) || !hooks.Mid("flameborn-skills/NightBannerSleepTest", OnTest))
            return;
        hooks.Commit();
    }

    private static void OnEntry(ref Registers r) => _allowance = NightSong.Playing;

    // al = has_state_flag(actor, Sleeping) for one player slot
    private static void OnTest(ref Registers r)
    {
        if (_allowance <= 0 || (r.Rax & 0xFF) != 0) return;
        _allowance--;
        r.Rax = (r.Rax & ~(nuint)0xFF) | 1;
    }
}
