// Synchronous Impact natives our programs call (Kiln's [ImpactNative]: the build generates the registration and the
// typed entry in impact/natives.json; tools/build.py's NATIVE_DECL declares the same for its offline cook).
//
// IsBoss(target): 1 when the entity's template has the game's Boss component (Kiln's CreatureRanks; [AnyThread],
// cached per template, never throws), so modded boss clones count too. It replaces the core's own boss entity tag,
// which Kiln cannot create or add to vanilla templates; the generator turns the core's hasEntityTag(x, boss tag)
// calls into this one (tools/kiln_source.lua). Used by Venom Bane (poison ticks on bosses) and Sunder (the boss
// stamina watcher). A target Kiln cannot rank (null: a prop, a dummy, or the game's reads off) is no boss.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): IsBoss cached per template by Kiln (CreatureRanks), any thread.
// Docs: docs/kiln-port.md "Batch 3, rest of point 1"
using Kiln;

namespace FlamebornSkills;

public static class BossNatives
{
    [ImpactNative("IsBoss")]
    public static bool IsBoss(EntityId target) => CreatureRanks.Of(target) == CreatureRank.Boss;
}
