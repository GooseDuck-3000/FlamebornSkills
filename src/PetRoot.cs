// Pet root (Wolf, Boar and Tiger Companion): a companion is its own root where the game asks for a struck entity's root.
// Why: a pet is spawned with its impact hierarchy kept, so its root is the player, and the game looks at the player where it
// asks for "the struck entity's root" (VERIFIED in the core, 2026-12-12, a diagnostic hits-taken log):
//   * hits (sigdb `flameborn-skills/PetHitCall`, the hit system's call to apply a hit; r9 = the hit candidate): a hit whose
//     target is a pet gets the pet as root target (+160; target +148, type +324: entities only), so on-hit effects that read
//     the root (melee on-hit effects, Momentum, Second Wind) see the pet, not the player;
//   * collisions (`PetCollisionRoot`, in the native forEachCollisionInStream after it stored otherRootEntity; esi = the
//     struck entity, r12 = the output): a Poison Spitter's projectile poisons otherRootEntity, which was the player;
//   * single collision events (`PetCollisionEventRoot`, fetchOnCollisionEvent after the same store; r14d = the struck
//     entity, rcx = the output);
//   * the block check (`PetBlockCheck`, in applyDamage after r8d = root ? root : target; r15d = the target): the player's
//     block blocked hits on the pet.
// The SameRoot filter is a separate native and still sees the player as the pet's root, so the player's own projectiles keep
// ignoring the pet (ASSUMED from the code, as in the core).
// The pets are Pets.cs's (server or host, where the hits are decided); each hook first tests PetTurn.None.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): with no pet
// alive one volatile read per hook call; with pets, a compare against at most 8 ids.
// Docs: docs/flameborn-skills/skills/wolf-companion.md (issue 16), docs/data/sigdb-fragment.md
namespace FlamebornSkills;

using Kiln;

internal static unsafe class PetRoot
{
    private const int HitTarget = 148, HitRootTarget = 160, HitType = 324;

    public static void Load(Logger log)
    {
        if (!Capabilities.Is("kiln.hooks")) { log.Warn("pet root: off: kiln.hooks is unavailable"); return; }
        // each on its own: they fix separate routes, and one that fails leaves the others useful
        Install(log, "pet root (hits)", "flameborn-skills/PetHitCall", OnHit);
        Install(log, "pet root (collisions)", "flameborn-skills/PetCollisionRoot", OnCollision);
        Install(log, "pet root (collision events)", "flameborn-skills/PetCollisionEventRoot", OnCollisionEvent);
        Install(log, "pet root (block check)", "flameborn-skills/PetBlockCheck", OnBlock);
    }

    private static void Install(Logger log, string name, string symbol, MidHandler handler)
    {
        var hooks = new HookGroup(name, "hook installed", log);
        if (hooks.Mid(symbol, handler)) hooks.Commit();
    }

    private static void OnHit(ref Registers r)
    {
        if (PetTurn.None) return;
        byte* hit = (byte*)r.R9;
        if (hit == null || hit[HitType] != 0) return;
        uint target = *(uint*)(hit + HitTarget);
        if (*(uint*)(hit + HitRootTarget) != target && PetTurn.IsPet(target)) *(uint*)(hit + HitRootTarget) = target;
    }

    private static void OnCollision(ref Registers r)
    {
        if (PetTurn.None) return;
        uint struck = (uint)r.Rsi;
        if (r.R12 != 0 && PetTurn.IsPet(struck)) *(uint*)r.R12 = struck;
    }

    private static void OnCollisionEvent(ref Registers r)
    {
        if (PetTurn.None) return;
        uint struck = (uint)r.R14;
        if (r.Rcx != 0 && PetTurn.IsPet(struck)) *(uint*)r.Rcx = struck;
    }

    private static void OnBlock(ref Registers r)
    {
        if (PetTurn.None) return;
        uint target = (uint)r.R15;
        if (PetTurn.IsPet(target)) r.R8 = target;
    }
}
