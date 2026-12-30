// Full Belly (slug full_belly; shown as "But what about second 'last meal'?"): follows the vanilla node Last Meal ("Your
// Food buffs persist through death, but they last half as long") and gives food buffs their full duration back; they keep
// persisting through death (that part is Last Meal's own, untouched).
// How: the game halves a food buff's time in one small function (food_mult: the world's food duration setting, x0.5 when
// its flag says Last Meal), called from the buff apply and from the food tooltip. Two mid hooks clear that flag before the
// call when the player owns Full Belly, as the core's DLL did:
//  - flameborn-skills/FoodTimeScale, in the buff apply (where the world runs: server, host, single player): the flag is
//    al = IsUnlocked(Last Meal) of the receiving player, whose tree arguments are at [r12+38h] / [r12+40h]; this part asks
//    the game's IsUnlocked the same for Full Belly. Death persistence reads its own copy of Last Meal's answer ([rsp+48h]),
//    so it stays. The food buff is applied once, with its item, as vanilla.
//  - flameborn-skills/FoodTooltipScale, in the item tooltip (client): the local player's Full Belly, read from the tree
//    once a second on the tick thread (LocalSkills on a joined client, else the world's own tree).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): the hooks
// run only for food (the game calls food_mult for nothing else), one IsUnlocked call when Last Meal is owned.
// Docs: docs/flameborn-skills/skills/full-belly.md; docs/flameborn-skills/kiln-port.md "Batch 8"
namespace FlamebornSkills;

using Kiln;

internal static unsafe class FullBelly
{
    private const int LogCap = 20;

    private static delegate* unmanaged<uint, nuint, nuint, byte> _isUnlocked;
    private static volatile bool _localOwns;   // the local player owns Full Belly (tooltip)
    private static int _step;
    private static Logger? _log;
    private static int _logged;

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.FullBelly);   // the host's tooltip
        if (!Capabilities.Is("kiln.hooks")) { log.Info("full belly: off: " + Capabilities.Why("kiln.hooks")); return; }
        if (!Symbols.TryGet("skills/IsUnlocked", out nuint unlocked))
        {
            log.Warn("full belly: off: skills/IsUnlocked did not resolve on this game build");
            return;
        }
        _isUnlocked = (delegate* unmanaged<uint, nuint, nuint, byte>)unlocked;
        var apply = new HookGroup("full belly", "food time hook installed", log);
        if (apply.Mid("flameborn-skills/FoodTimeScale", OnApply)) apply.Commit();
        if (Client.IsDedicatedServer) return;
        var tip = new HookGroup("full belly tooltip", "food tooltip hook installed", log);
        if (tip.Mid("flameborn-skills/FoodTooltipScale", OnTooltip)) tip.Commit();
    }

    // game thread, in the buff apply: al = the receiving player's Last Meal
    private static void OnApply(ref Registers r)
    {
        if ((byte)r.Rax == 0) return;
        nuint ctx = (nuint)r.R12;
        if (_isUnlocked(NodeIds.FullBelly, *(nuint*)(ctx + 0x38), *(nuint*)(ctx + 0x40)) == 0) return;
        r.Rax &= ~(nuint)0xFF;   // no x0.5
        if (_logged < LogCap) { _logged++; _log?.Info("Full Belly: a food buff at its full time"); }
    }

    // UI thread, in the item tooltip: dl = the local player's Last Meal
    private static void OnTooltip(ref Registers r)
    {
        if ((byte)r.Rdx != 0 && _localOwns) r.Rdx &= ~(nuint)0xFF;
    }

    // tick thread: the local player's Full Belly for the tooltip, once a second
    public static void OnTick(in TickInfo t)
    {
        if (++_step % 60 != 0 || Client.IsDedicatedServer) return;
        try
        {
            var lp = Client.LocalPlayer;
            if (lp.IsNone) { _localOwns = false; return; }
            _localOwns = Client.IsRemote
                ? LocalSkills.Level(NodeIds.FullBelly) > 0
                : OwnedNodes.Level(lp, NodeIds.FullBelly) > 0;
        }
        catch (KilnUnavailableException) { _localOwns = false; }
    }
}
