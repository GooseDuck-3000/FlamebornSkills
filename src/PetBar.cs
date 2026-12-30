// Pet health bar (Wolf, Boar and Tiger Companion): a hurt companion keeps its vanilla overhead health bar on screen (vanilla
// fades it like an enemy's). At full health the bar stays hidden (the line-of-sight byte is 0 there; the core left it so).
// How: the health bar widget pass walks one entry per entity with a bar (entity id at +4) and shows or refreshes a widget only
// when the entry has a reason to (focused, recently damaged, health changed, a marker, status effects), OR-ed into r14b. A mid
// hook right after that OR (sigdb `flameborn-skills/PetBarShow`, client exe only: a dedicated server has no UI) sets
// r14b = 1 for a pet's entry: the same "show" a recently damaged enemy gets; style, the friendly-bar setting and the distance
// fade stay the game's.
// The pets are Pets.cs's: on a host (the server world in this process). A joined client knows no pets yet, so its players
// see the bar as vanilla (open: docs/flameborn-skills/kiln-port.md "Batch 11").
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): per health
// bar entry one volatile read with no pet alive.
// Docs: docs/flameborn-skills/skills/wolf-companion.md, docs/data/sigdb-fragment.md
namespace FlamebornSkills;

using Kiln;

internal static unsafe class PetBar
{
    public static void Load(Logger log)
    {
        if (Client.IsDedicatedServer) return;
        if (!Capabilities.Is("kiln.hooks")) { log.Warn("pet bar: off: kiln.hooks is unavailable"); return; }
        var hooks = new HookGroup("pet bar", "health bar hook installed", log);
        if (hooks.Mid("flameborn-skills/PetBarShow", OnEntry)) hooks.Commit();
    }

    private static void OnEntry(ref Registers r)
    {
        if (PetTurn.None) return;
        byte* entry = (byte*)r.Rsi;
        if (entry != null && PetTurn.IsPet(*(uint*)(entry + 4))) r.R14 = (r.R14 & ~(nuint)0xFF) | 1;
    }
}
