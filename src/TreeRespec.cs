// Test builds only: the skill tree screen always offers unlearning, as at the Flame Altar's "Modify Skill Tree". The hover card
// then has both buttons: learn or upgrade as usual, and unlearn (one level at a time, for the game's Runes; no node may be cut off).
// How: the game draws the tree in one function (Kiln's sigdb `skills/TreePage`) with the respec mode as its first argument
// (0 normal, 1 respec), stored anew every frame. A mid hook at its entry sets 1. The second argument (the altar page's own frame) stays, so
// the screen opens and closes as usual. The server checks each unlearn itself and asks for no altar (OBSERVED, Kiln's docs).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design): one write per frame, only while
// the tree is on screen; no hook in a release build or on a dedicated server.
// Docs: docs/mechanics/skill-tree.md "Unlearning without the altar"
namespace FlamebornSkills;

using Kiln;

internal static class TreeRespec
{
    public static void Load(Logger log)
    {
        if (!BuildKind.Test || Client.IsDedicatedServer) return;
        if (!Capabilities.Is("kiln.hooks")) { log.Warn("tree respec: off: " + Capabilities.Why("kiln.hooks")); return; }
        var hooks = new HookGroup("tree respec", "test build: the skill tree always offers unlearning", log);
        if (hooks.Mid("skills/TreePage", static (ref Registers r) => r.Rcx = 1)) hooks.Commit();
    }
}
