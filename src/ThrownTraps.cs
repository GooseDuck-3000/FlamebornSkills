// Thrown Traps (experimental): the craftable item "Throwing Snap Trap", which owners of the node can make.
// Landing: OnTick follows the flying traps (thrown_traps:flying, skills/thrown_traps.lua: a projectile with gravity that only disappears
// where it hits); once one is gone, the real trap (thrown_traps:trap) is placed on the ground under its last position
// (Queries.GroundHeight: terrain and buildings), with the player as its root, so its hits count for the player. Not left to the
// projectile's own landing spawn: that puts the trap exactly at the hit point, where the game's ground search can miss, and a trap that
// then falls goes through the terrain (docs/mechanics/templates-and-summons.md "The Snap Trap").
// Props (wooden walkways, furniture): the flying trap collides with them, but Queries.GroundHeight sees only terrain and buildings. So
// where a hit is well above that ground, a second flying trap is dropped straight down from just before the hit, and the trap is placed
// where that one ends: on the prop, or on the ground beside it if it was a wall or a post.
// The item "Throwing Snap Trap": a copy of the powder ball (its throw sequence spawns the item's placedEntity, so
// ours throws the flying trap) with the Snap Trap's icon, made at the Workbench. Its explosion, which the powder ball names a second time in
// materialInteraction, is cleared. The game spawns that projectile, so EntitySpawnedByOwnerEvent adds it to the followed traps.
// Aiming: the game shows a ground ring for the held item only if its category is BuildTools or Blueprints (or it uses fuel), so the item is a
// BuildTools one with Pillar of Flames' ring (cursorVfx, crosshair, reach). Nothing gets built: that takes a ChangeVoxel event, which the
// throw sequence does not have. The player's game sends the ring's point in PlayerInput; OnTick caches it for players who hold the item,
// and Combat.OnRelease (a worker thread) turns the game's own launch into an arc that ends there.
// Arming: a new trap waits a random 0-5 s before its first look for a target (DynamicIsPlayerInRange.startTime 0 = not drawn yet), so
// ours is placed with a start time in the past.
// Damage: the game hits with every trap as a level 1 enemy would (19.5 Pierce) and reads nothing from the player. OnCalculated
// (Combat.OnDamageCalculated, a worker thread) adds the thrower's level x 0.75 x (Strength + Dexterity), read when a trap is placed. Added as a
// share of the hit, so the target's susceptibility applies to it too.
// The end of a trap: gone after LifeMs (a LifeTime component does nothing on this template), or its thrower takes it back: Kiln's Offers
// put the E prompt "Retrieve" on it, sprung or not, and one item returns to the inventory (at the feet if that is full).
// How many a player carries: TrapLimit.cs.
// Debuff: OnDamaged puts Vulnerable (skills/thrown_traps.lua) on every enemy a thrower's trap hits, 15 s; a further hit starts the time anew.
// Stun: the game's, by the trap's hit; TrapStun.cs adds it for enemies in the middle of an attack that cannot be interrupted.
// Who may craft it: the recipe's unlock condition reads flag 1 of the player's knowledge of the recipe's own id (Kiln gives every mod recipe
// that entry from the second start on), and the server sets the flag for owners of the node and clears it for everyone else. The game sets the
// same flag when the recipe is crafted, which only an owner can do. The game checks the condition in the crafting menu only, not on the server.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): nothing runs
// until a throw; while traps fly, one Spawn.Inspect per trap and step.
// Docs: docs/flameborn-skills/skills/thrown-traps.md
namespace FlamebornSkills;

using System.Runtime.InteropServices;
using Kiln;

internal static class ThrownTraps
{
    // written out: the ids of the generated data
    private static readonly Guid Flying = new("94a885a4-d005-4ef3-8fba-80f23e7d1ba1");
    private static readonly Guid Dropping = new("eae2413e-3650-4139-bc77-9dd875927613");   // the same without the throw's sound
    private static readonly Guid Trap = new("c2f4c960-9278-4e57-8db1-bea6afd74a2d");

    public static readonly uint HitProgram = BuffId(new("c10bbc0d-605d-461f-b37e-8e22eeffaa16"));   // the trap's damage zone
    // the damage added per thrower; replaced whole, never changed in place: the worker thread reads it without a lock
    private static volatile Dictionary<EntityId, int> _extra = new();

    private static readonly Guid ThrowSequence = new("cf3270a4-65e9-408d-afff-3dca1f63270b");   // the powder ball's throw without the glow

    private static readonly Guid Vulnerable = new("999a75da-7ef1-43bd-b4c0-9b9062a948d3");   // written out

    private const double Lift = 0.1;                     // the trap's ground search starts at its own position, 0.25 m down
    private const double MaxDrop = 30;                   // metres from the hit down to the ground
    private const long MaxFlightMs = 6000;               // still flying: it left the world or fell off a cliff
    private const double PerPoint = 0.75;                // damage per level and point of Strength or Dexterity
    private const int LogCap = 400;
    private const double PropGap = 0.35;                 // metres above the ground below: more is a prop, a wall or a creature
    private const double DropUp = 0.3, DropBack = 0.3;   // metres: the drop starts above the hit, back towards the thrower
    private const double LongDrop = 1.0;                 // metres: faster than this gives, the last step is too coarse; drop again
    private const int MaxDrops = 3;
    private const double BallRadius = 0.09;              // the flying trap's collider

    private static readonly Guid ItemGuid = new("2d2b19fc-7285-4498-9908-1f98b4ff75ae");   // fixed: saves keep the id
    private static readonly uint ItemIdValue = BuffId(ItemGuid);                           // the same FNV-1a rule as a buff's
    private static readonly Guid RecipeGuid = new("cb4ff3e1-f9c9-45af-b32f-3fcd2d8346bd");
    private static readonly uint RecipeIdValue = BuffId(RecipeGuid);
    private const string Workbench = "0x4da88f73";
    private const int OwnerFlag = 1;                     // the flag's number; the query compares with its bit
    private const long JoinCheckMs = 17000;              // after OwnedNodes' last read of a joining player's tree
    private static readonly Dictionary<EntityId, long> CheckRecipeAt = new();   // tick thread
    private const string RingSpell = "Ammo_T2_Spell_Fire_Pillar_lvl12";
    private const double RingRadius = 1.0;               // metres: the trap springs within 1 m
    private const float Launch = 14f;                    // m/s: the item's own launch speed, straight ahead
    private const float Gravity = 25f;                   // the flying trap's (skills/thrown_traps.lua)
    private const double Reach = 20, ReachSlack = 2;     // metres
    private const double HandHeight = 1.4, SnapRadius = 2.0;
    private const long HeldEveryMs = 200;
    // where PlayerInput holds the ring, read by name from the running game: Kiln refuses a mod compiled against CursorFlag, whose
    // numbers differ between builds (null: not looked up yet; Position -1: this build has no such fields)
    private static (int Position, int Flags, uint Bad)? _ringAt;

    private readonly record struct Aim(WorldPosition Feet, WorldPosition Ring);
    // replaced whole, never changed in place: the worker thread reads it without a lock
    private static volatile Dictionary<EntityId, Aim> _aims = new();
    private static readonly HashSet<EntityId> Holding = new();
    private static readonly System.Collections.Concurrent.ConcurrentDictionary<EntityId, WorldPosition> Targets = new();   // the last throw's ring
    private static long _heldAt;
    private static bool _aiming;

    // keen::ecs::DynamicIsPlayerInRange, 16 bytes
    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct RangeState(uint Query, uint Closest, long StartTime);

    // tick thread: the traps in the air
    private static readonly List<(EntityId Entity, EntityId Player, WorldPosition Last, float Yaw, long Since,
        WorldPosition From, int Drops, WorldPosition? Ring)> InAir = new();
    // tick thread: traps just placed, until their start time is checked
    private static readonly List<(EntityId Trap, long Since)> Placed = new();
    // tick thread: every trap on the ground, until it is retrieved or its time is up
    private static readonly List<(EntityId Trap, EntityId Owner, long Since)> Down = new();
    private const long LifeMs = 60000;
    private const byte RetrieveRange = 4;                // metres
    private static Logger? _log;
    private static int _logged;

    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct Velocity3(float X, float Y, float Z);

    // keen::ecs::ImpactHierarchy, 16 bytes
    [StructLayout(LayoutKind.Sequential)]
    private readonly record struct Hierarchy(uint Parent, uint Root, uint Weapon, uint Permission);

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.ThrownTraps);
        Content.Items.Register(new ItemDefinition
        {
            Guid = ItemGuid,
            Name = "FB_Throwing_Snap_Trap",
            BaseOn = "Consumable_Grenade_Explosive_PowderBall_T1",
            DisplayName = "Throwing Snap Trap",
            Description = "A Snap Trap light enough to throw. It lands where you aim and opens at once. Its damage grows with your level, Strength and Dexterity. You can carry 3.",
            Lore = "Throwable",                          // the line under the name; the powder ball's is a developer text ("Level 1 KABOOM!")
            Icon = "item:Prop_T1_Scavenger_Snap_Trap",
            Fields = new Dictionary<string, object>
            {
                ["equipment.placedEntityLocalSpawnVelocity.y"] = 0.0,    // vanilla 4: OnRelease gives the arc
                ["equipment.placedEntityLocalSpawnVelocity.z"] = (double)Launch,   // vanilla 20
                ["category"] = "BuildTools",                             // vanilla Weapons: no ring
                ["equipment.crosshairType"] = "Staff_Area",
                ["equipment.maxDistance"] = Reach,
                ["equipment.cursorConfig.attachAngleConfig.floorAngle"] = "Wide",      // as Pillar of Flames
                ["equipment.cursorConfig.attachAngleConfig.wallAngle"] = "Wide",
                ["equipment.cursorConfig.attachAngleConfig.ceilingAngle"] = "Wide",
                ["equipment.cursorConfig.attachAngleConfig.forceUprightNormal"] = true,
                ["equipment.checkInhibitBuild"] = "None",                // as the Snap Trap: it changes no terrain
                ["equipment.buildZoneRequired"] = false,
                ["maxStackSize"] = TrapLimit.Max,
                // the tooltip's damage, 19 (int(25 x 0.78), 25 = a level 10 item): what the trap deals
                // without the thrower's share (OnCalculated). It hits as a level 1 enemy would
                // (base 65) with its zone's Pierce 0.3; not the powder ball's fire and explosion
                ["damageSetup.dmgMod"] = 0.78,
                ["damageSetup.distribution.physicalPierceDamage"] = 1.0,
                ["damageSetup.distribution.magicalFireDamage"] = 0.0,
                ["damageSetup.distribution.woodDamage"] = 0,
                ["damageSetup.distribution.stoneDamage"] = 0,
                ["damageSetup.distribution.explosionDamage"] = 0,
            },
            Refs = new Dictionary<string, string>
            {
                ["equipment.placedEntity"] = Flying.ToString(),
                ["materialInteraction.config.spawnOnSurfaceHit"] = "none",
                ["equipment.cursorVfx"] = "item:" + RingSpell,
            },
        });
        Content.Recipes.Register(new RecipeDefinition
        {
            Guid = RecipeGuid,
            Name = "FB_Throwing_Snap_Trap_Recipe",
            Station = Workbench,                         // no level or prop requirement, unlike the Snap Trap's (the Hunter)
            MenuGroup = CraftingGroups.Workbench.Essentials,
            Inputs = [("Material_T1_Metal_Scraps", 10), ("Material_T1_Metal_Sheets", 3)],
            Outputs = [("FB_Throwing_Snap_Trap", 1)],
            Unlock = RecipeUnlock.Always,                // no condition of the station's; ours:
            Fields = new Dictionary<string, object>
            {
                ["knowledgeRequirement.knowledgeOrQueryId"] = (long)RecipeIdValue,
                ["knowledgeRequirement.compareValue"] = 1 << OwnerFlag,
                ["knowledgeRequirement.compareOperator"] = "Equals",
                ["knowledgeRequirement.type"] = "SimpleFlag",
                ["knowledgeRequirement.isExplicitPlayerKnowledgeQuery"] = true,
            },
        });
        Content.OnReady(_ => { FinishItem(); TrapLimit.Ready(_log); });
        TrapLimit.Load(log, ItemIdValue, RecipeIdValue);
        OwnedNodes.Changed += p => CheckRecipeAt[p] = 0;
        Events.On<EntitySpawnedByOwnerEvent>(OnSpawned);
        try { Combat.OnRelease(OnRelease, -100); _aiming = true; }   // after Shots.cs: the arc needs its exact speed
        catch (KilnUnavailableException ex) { log.Info("thrown traps: the item is thrown straight ahead: " + ex.Message); }
        try { Combat.OnDamageCalculated(OnCalculated); }
        catch (KilnUnavailableException ex) { log.Info("thrown traps: damage does not grow: " + ex.Message); }
    }

    // tick thread, in every world (server and client): what an item definition cannot set
    private static void FinishItem()
    {
        try
        {
            if (Content.ItemData.Get(ItemGuid) is not { } item) { _log?.Info("thrown traps: the item is not registered"); return; }
            item.Set("sequences[0].sequence", ThrowSequence);        // its sequenceId follows
            item.Config("0x5258131e").Set(RingRadius);               // the powder ball has none
            _log?.Info($"thrown traps: item: sequence {item.Get("sequences[0].sequence")}, id {item.Get("sequences[0].sequenceId")}, "
                       + $"category {item.Get("category")}, ring {item.Config("0x5258131e").Get()} m");
        }
        catch (Exception ex) { _log?.Info("thrown traps: the item keeps the powder ball's throw: " + ex.Message); }
    }

    // worker thread, inside the step: reads only the table
    private static void OnRelease(ref ReleaseEvent e)
    {
        if (e.Weapon.Value != ItemIdValue || !e.IsOwnProjectile) return;
        Targets.TryRemove(e.Shooter, out _);
        if (!_aims.TryGetValue(e.Shooter, out var a)) return;        // no ring: the game's own throw
        double dx = a.Ring.X - a.Feet.X, dz = a.Ring.Z - a.Feet.Z, dy = a.Ring.Y - (a.Feet.Y + HandHeight);
        double flat = Math.Sqrt(dx * dx + dz * dz), t = 0.15 + flat / 35;   // short: a flat, fast arc
        var v = new System.Numerics.Vector3((float)(dx / t), (float)(dy / t + 0.5 * Gravity * t), (float)(dz / t));
        float speed = v.Length();
        if (!(speed > 0.1f)) return;
        e.Direction = v / speed;
        e.SpeedScale = speed / Launch;
        Targets[e.Shooter] = a.Ring;
    }

    private static (int Position, int Flags, uint Bad) FindRing()
    {
        int offset = 0;
        var type = GameTypes.Find("keen::ecs::PlayerInput");
        foreach (var name in new[] { "fromClient", "cursorInput" })
        {
            if (type?.Resolved.Field(name) is not { } f) { type = null; break; }
            offset += f.Offset;
            type = f.Type;
        }
        var transform = type?.Resolved.Field("primaryTransform");
        var position = transform?.Type.Resolved.Field("position");
        var flags = type?.Resolved.Field("primaryFlags");
        uint bad = 0;
        foreach (var (name, value) in GameTypes.Find("keen::ecs::CursorFlag")?.EnumValues ?? [])
            if (name is "InvalidCursorTransform" or "CursorTooFarAway") bad |= 1u << (int)value;
        if (transform is null || position is null || flags is null || System.Numerics.BitOperations.PopCount(bad) != 2)
        {
            Note("thrown traps: no ring fields in this game build: the item is thrown straight ahead");
            return (-1, -1, 0);
        }
        var at = (offset + transform.Value.Offset + position.Value.Offset, offset + flags.Value.Offset, bad);
        Note($"thrown traps: ring at PlayerInput +{at.Item1}, flags +{at.Item2}, bad {bad:x}");
        return at;
    }

    // tick thread: the ring of every player who holds the item
    private static void ReadRings()
    {
        if (!_aiming) return;
        long now = Environment.TickCount64;
        if (now - _heldAt >= HeldEveryMs)
        {
            _heldAt = now;
            Holding.Clear();
            foreach (var p in Players.All)
                if (p.HeldItem is { } held && held.Id == ItemIdValue) Holding.Add(p.Entity);
        }
        if (Holding.Count == 0) { if (_aims.Count > 0) _aims = new(); return; }
        var where = _ringAt ??= FindRing();
        if (where.Position < 0) return;
        var next = new Dictionary<EntityId, Aim>();
        foreach (var p in Players.All)
        {
            if (!Holding.Contains(p.Entity) || p.Position is not { } feet) continue;
            if (World.ReadBytes(p.Entity, "PlayerInput") is not { } input || input.Length < Math.Max(where.Position + 24, where.Flags + 4)) continue;
            if ((BitConverter.ToUInt32(input, where.Flags) & where.Bad) != 0) continue;
            double Metres(int i) => BitConverter.ToInt64(input, where.Position + 8 * i) / 4294967296.0;   // 32.32 fixed point
            var ring = new WorldPosition(Metres(0), Metres(1), Metres(2));
            double x = ring.X - feet.X, y = ring.Y - feet.Y, z = ring.Z - feet.Z;
            if (x * x + y * y + z * z > (Reach + ReachSlack) * (Reach + ReachSlack)) continue;   // the client's word is not enough
            next[p.Entity] = new Aim(feet, ring);
        }
        _aims = next;
    }

    // tick thread, server or host: a flying trap thrown as the item
    private static void OnSpawned(EntitySpawnedByOwnerEvent e)
    {
        if (e.Template != Flying) return;
        foreach (var f in InAir) if (f.Entity == e.Spawned) return;
        if (Spawn.Inspect(e.Spawned) is not { } info) { Note($"thrown traps: item throw by {e.OwnerPlayer}: already gone"); return; }
        InAir.Add((e.Spawned, e.OwnerPlayer, info.Position, info.YawDegrees, Environment.TickCount64, info.Position, 0, null));
        Note($"thrown traps: player {e.OwnerPlayer} threw the item from {info.Position}{(Targets.TryGetValue(e.OwnerPlayer, out var to) ? $" to the ring {to}" : ", no ring")}");
    }

    public static void Forget(EntityId player)
    {
        CheckRecipeAt.Remove(player);
        TrapLimit.Forget(player);
        if (!_extra.ContainsKey(player)) return;
        var next = new Dictionary<EntityId, int>(_extra);
        next.Remove(player);
        _extra = next;
    }

    // tick thread: what the player's traps deal on top, from the attributes now
    private static void ReadExtra(EntityId player)
    {
        try
        {
            double Of(AttributeId id) => Math.Max(0, Convert.ToDouble(AttributeValues.Read(player, id)?.Value ?? 0));
            double level = Of(GameAttributes.Level), strength = Of(GameAttributes.Strength), dexterity = Of(GameAttributes.Dexterity);
            int extra = (int)Math.Round(PerPoint * level * (strength + dexterity));
            if (_extra.TryGetValue(player, out var had) && had == extra) return;
            _extra = new Dictionary<EntityId, int>(_extra) { [player] = extra };
            Note($"thrown traps: player {player}: level {level}, strength {strength}, dexterity {dexterity}: +{extra} damage");
        }
        catch (Exception ex) { Note("thrown traps: attributes not read, damage unchanged: " + ex.Message); }
    }

    /// <summary>Has this player placed a trap since joining?</summary>
    public static bool IsThrower(EntityId player) => _extra.ContainsKey(player);

    // server worker thread, inside the step: keep it short
    private static void OnCalculated(ref DamageCalculation c)
    {
        if (c.ProgramId != HitProgram || c.IsHealing || !_extra.TryGetValue(c.Attacker, out var extra)) return;
        float hit = c.Hit[DamageType.Pierce];
        if (extra > 0 && hit > 0 && !c.IsBlocked && !c.TargetImmune)
            c.Amount = (int)Math.Round(c.Amount * (1 + extra / (double)hit), MidpointRounding.AwayFromZero);
    }

    // tick thread, server or host: lower resistances for the enemy a trap hit
    public static void OnDamaged(EntityDamagedEvent e)
    {
        if (e.ProgramId != HitProgram || e.KillingBlow || !IsThrower(e.Attacker)) return;
        var enemy = e.RootTarget.IsNone ? e.Target : e.RootTarget;
        try
        {
            if (BuildKind.Test) Checks.Add((enemy, Resistances(enemy), Environment.TickCount64));
            Abilities.ApplyBuff(enemy, Vulnerable, null, e.Attacker).ContinueWith(t =>
            {
                if (t.IsFaulted) Note($"thrown traps: enemy {enemy} NOT vulnerable: {t.Exception?.GetBaseException().Message}");
            });
        }
        catch (KilnUnavailableException ex) { Note($"thrown traps: enemy {enemy} NOT vulnerable: {ex.Message}"); }
    }

    // test build: the damage an enemy takes per type, before the debuff and with it
    private static readonly List<(EntityId Enemy, string Before, long Since)> Checks = new();
    private static string Resistances(EntityId enemy)
    {
        string Of(AttributeId id) => AttributeValues.Read(enemy, id)?.Value is { } v ? Convert.ToDouble(v).ToString("0.00", System.Globalization.CultureInfo.InvariantCulture) : "-";
        return $"cut {Of(GameAttributes.DamageSusceptibility_Cut)}, pierce {Of(GameAttributes.DamageSusceptibility_Pierce)}, blunt {Of(GameAttributes.DamageSusceptibility_Blunt)}, "
            + $"fire {Of(GameAttributes.DamageSusceptibility_Fire)}, ice {Of(GameAttributes.DamageSusceptibility_Ice)}, lightning {Of(GameAttributes.DamageSusceptibility_Lightning)}, "
            + $"shroud {Of(GameAttributes.DamageSusceptibility_Fog)}, poison {Of(GameAttributes.DamageSusceptibility_Poison)}";
    }

    private static void CheckVulnerable()
    {
        for (int i = Checks.Count - 1; i >= 0; i--)
        {
            var (enemy, before, since) = Checks[i];
            if (Environment.TickCount64 - since < 300) continue;
            Checks.RemoveAt(i);
            try { Note($"thrown traps: enemy {enemy} takes: {before} -> {Resistances(enemy)}"); }
            catch (Exception ex) { Note($"thrown traps: enemy {enemy}: resistances not read: {ex.Message}"); }   // gone
        }
    }

    /// <summary>A player joined: their recipe is checked once their tree is surely read (tick thread).</summary>
    public static void Joined(EntityId player) => CheckRecipeAt[player] = Environment.TickCount64 + JoinCheckMs;

    // tick thread, server or host: the recipe is unlocked for owners of the node, locked for everyone else
    private static void CheckRecipes()
    {
        if (CheckRecipeAt.Count == 0) return;
        long now = Environment.TickCount64;
        foreach (var (player, at) in CheckRecipeAt.ToList())
        {
            if (now < at) continue;
            CheckRecipeAt.Remove(player);
            if (Players.Find(player) is null) continue;          // left
            try
            {
                if (Knowledge.Get(player, RecipeIdValue) is not { } state)
                {
                    Note("thrown traps: the recipe has no knowledge entry yet: it can be unlocked after the next restart");
                    continue;
                }
                bool owned = OwnedNodes.Level(player, NodeIds.ThrownTraps) > 0, open = (state.Value & (1u << OwnerFlag)) != 0;
                if (owned == open) continue;
                var name = $"0x{RecipeIdValue:x8}";
                (owned ? Knowledge.Grant(player, name, OwnerFlag) : Knowledge.Revoke(player, name, OwnerFlag)).ContinueWith(t =>
                    Note($"thrown traps: recipe {(owned ? "unlocked" : "locked")} for player {player}: "
                         + (t.IsFaulted ? t.Exception?.GetBaseException().Message : t.Result.Ok ? "done" : t.Result.Reason)));
            }
            catch (Exception ex) when (ex is KilnUnavailableException or NotSupportedException or ArgumentException)
            {
                Note("thrown traps: recipe not checked: " + ex.Message);
            }
        }
    }

    // tick thread
    public static void OnTick(in TickInfo t)
    {
        try
        {
            ReadRings();
            CheckArmed();
            ExpireTraps();
            TrapStun.OnTick();
            TrapLimit.OnTick();
            CheckVulnerable();
            CheckRecipes();
            if (InAir.Count == 0) return;
            for (int i = InAir.Count - 1; i >= 0; i--)
            {
                var f = InAir[i];
                var info = Spawn.Inspect(f.Entity);
                if (info is { } there && there.Template == (f.Drops > 0 ? Dropping : Flying))    // the id may already belong to another entity
                {
                    if (Environment.TickCount64 - f.Since <= MaxFlightMs) { InAir[i] = f with { Last = there.Position }; continue; }
                    Spawn.Destroy(f.Entity);
                    InAir.RemoveAt(i);
                    Note("thrown traps: one flew too long, removed");
                    if (f.Drops > 0) Place(f.Player, f.From, f.Yaw, null);
                    continue;
                }
                InAir.RemoveAt(i);
                Landed(f.Player, f.Last, f.Yaw, f.From, f.Drops, f.Ring);
            }
        }
        catch (KilnUnavailableException ex) { InAir.Clear(); Note("thrown traps: unavailable: " + ex.Message); }
    }

    // tick thread: a flying trap is gone, last seen at `hit`; `drops` counts the drops before it, `ring` is where the item was aimed
    private static void Landed(EntityId player, WorldPosition hit, float yaw, WorldPosition from, int drops, WorldPosition? ring)
    {
        if (drops == 0 && Targets.TryRemove(player, out var aimed))
        {
            double x = hit.X - aimed.X, z = hit.Z - aimed.Z, off = Math.Sqrt(x * x + z * z);
            Note($"thrown traps: landed {off:0.00} m beside the ring {aimed}");
            if (off <= SnapRadius && Math.Abs(hit.Y - aimed.Y) <= SnapRadius) { ring = aimed; hit = aimed; }   // the last step before the hit
        }
        var ground = Queries.GroundHeight(WorldKind.Server, hit with { Y = hit.Y + 0.3 }, MaxDrop);
        bool above = ground.Ok && !ground.Inside && (!ground.Found || hit.Y - ground.Height > PropGap);
        if (!above) { Place(player, hit, yaw, null); return; }

        double fell = drops == 0 ? double.MaxValue : from.Y - hit.Y;
        if (drops < MaxDrops && fell > LongDrop)
        {
            var start = hit;
            if (drops == 0)
            {
                double x = from.X - hit.X, z = from.Z - hit.Z, d = Math.Sqrt(x * x + z * z), back = d > 0.01 ? Math.Min(DropBack, d) / d : 0;
                start = new WorldPosition(hit.X + x * back, hit.Y + DropUp, hit.Z + z * back);
            }
            var r = Spawn.TryEntity(Dropping, start, yaw, new SpawnOptions
            {
                Flags = SpawnFlags.NoTrack | SpawnFlags.Transient,
                Components =
                [
                    SpawnComponent.Of("Velocity", new Velocity3(0, 0, 0)),
                    SpawnComponent.Of("ImpactHierarchy", new Hierarchy(player.Value, player.Value, 0, player.Value)),
                ],
            });
            if (r.Ok) { InAir.Add((r.Entity.Id, player, start, yaw, Environment.TickCount64, start, drops + 1, ring)); return; }
            Note($"thrown traps: drop refused: {r.Reason} (code {r.Code})");
            Place(player, hit, yaw, null);
            return;
        }

        double surface = hit.Y - BallRadius;
        // the drop ended on a creature's body: the trap goes to its feet, which stand on the same prop or ground
        foreach (var id in Creatures.Near(hit, 3))
        {
            if (World.Position(id) is not { } feet) continue;
            double x = feet.X - hit.X, z = feet.Z - hit.Z;
            if (x * x + z * z > 1.5 * 1.5 || surface - feet.Y <= 0.5 || surface < feet.Y) continue;
            Note($"thrown traps: the drop ended on creature {id}: down to its feet");
            surface = feet.Y;
            break;
        }
        // the ring lies on the surface the drop found: exactly there
        if (ring is { } to && Math.Abs(to.Y - surface) <= PropGap) { hit = to; surface = to.Y; }
        Place(player, hit, yaw, surface);
    }

    // tick thread: the start time given at the spawn must have survived; else the trap would wait up to 5 s
    private static void CheckArmed()
    {
        for (int i = Placed.Count - 1; i >= 0; i--)
        {
            var (trap, since) = Placed[i];
            if (World.TryRead<RangeState>(trap, "DynamicIsPlayerInRange", out var r))
            {
                bool kept = r.StartTime == 1;
                bool fixedNow = !kept && World.WriteRaw(trap, "DynamicIsPlayerInRange", 8, 1L);
                Note($"thrown traps: trap {trap} looks for targets {(kept ? "at once" : fixedNow ? $"at once (start time {r.StartTime} replaced)" : "after its random wait: not written")}");
            }
            else if (Environment.TickCount64 - since < 1000) continue;
            else Note($"thrown traps: trap {trap} has no DynamicIsPlayerInRange");
            Placed.RemoveAt(i);
            OfferRetrieve(trap);
        }
    }

    // tick thread
    private static void ExpireTraps()
    {
        long now = Environment.TickCount64;
        for (int i = Down.Count - 1; i >= 0; i--)
        {
            if (now - Down[i].Since < LifeMs) continue;
            var trap = Down[i].Trap;
            Down.RemoveAt(i);
            if (Spawn.Inspect(trap)?.Template != Trap) continue;   // destroyed before; the id may belong to another entity by now
            Note($"thrown traps: trap {trap}: time is up, removed {Spawn.Destroy(trap)}");
        }
    }

    // tick thread, right after the trap appeared
    private static void OfferRetrieve(EntityId trap)
    {
        try
        {
            if (!Offers.TryAdd(trap, "Retrieve", OfferVerbs.Take, OnRetrieve, out var why, new OfferOptions { RangeMeters = RetrieveRange }))
                Note($"thrown traps: trap {trap} cannot be retrieved: {why}");
        }
        catch (Exception ex) { Note($"thrown traps: trap {trap} cannot be retrieved: {ex.Message}"); }
    }

    // tick thread: a player pressed E on a trap
    private static void OnRetrieve(OfferAccepted a)
    {
        int i = Down.FindIndex(d => d.Trap == a.Entity);
        if (i < 0) return;                               // already taken or expired
        if (Down[i].Owner != a.Player) { Note($"thrown traps: player {a.Player} pressed Retrieve on a trap of player {Down[i].Owner}"); return; }
        if (!TrapLimit.Room(a.Player, 1)) return;        // the trap stays; another press asks again
        Down.RemoveAt(i);                                // first: never two items for one trap
        if (Spawn.Inspect(a.Entity)?.Template != Trap || !Spawn.Destroy(a.Entity)) { Note($"thrown traps: trap {a.Entity} not removed: nothing given back"); return; }
        TrapLimit.Expect(a.Player);
        Items.GiveOrDrop(a.Player, new ItemId(ItemIdValue)).ContinueWith(t =>
        {
            TrapLimit.Arrived(a.Player);
            Note($"thrown traps: player {a.Player} retrieved trap {a.Entity}: "
                 + (t.IsFaulted ? t.Exception?.GetBaseException().Message : t.Result.Ok ? t.Result.Dropped > 0 ? "at the feet" : "in the inventory" : t.Result.Reason));
        });
    }

    // on `prop` (the height of a prop's surface), or without it on the terrain or building below
    private static void Place(EntityId player, WorldPosition hit, float yaw, double? prop)
    {
        double height;
        string on;
        if (prop is { } surface) { height = surface; on = "prop"; }
        else
        {
            var ground = Queries.GroundHeight(WorldKind.Server, hit with { Y = hit.Y + 0.3 }, MaxDrop);
            if (ground.Ok && ground.Inside) ground = Queries.GroundHeight(WorldKind.Server, hit with { Y = hit.Y + 1.5 }, MaxDrop);
            if (!ground.Ok || !ground.Found || ground.Inside)
            {
                Note($"thrown traps: no ground under {hit} ({ground.Reason}, inside {ground.Inside}): no trap");
                return;
            }
            height = ground.Height + Lift;               // the trap's own search for the ground looks down from there
            on = ground.OnBuilding ? "building" : "ground";
        }
        ReadExtra(player);                               // before the trap exists: it springs at once
        var at = hit with { Y = height };
        var r = Spawn.TryEntity(Trap, at, yaw, new SpawnOptions
        {
            Flags = SpawnFlags.NoTrack | SpawnFlags.Transient,
            Components =
            [
                SpawnComponent.Of("ImpactHierarchy", new Hierarchy(player.Value, player.Value, 0, player.Value)),
                SpawnComponent.Of("DynamicIsPlayerInRange", new RangeState(0, 0, 1)),   // 1 ns: long past
            ],
        });
        if (r.Ok)
        {
            Placed.Add((r.Entity.Id, Environment.TickCount64));
            Down.Add((r.Entity.Id, player, Environment.TickCount64));
        }
        Note($"thrown traps: hit at {hit}, {on} {height:0.00}: "
             + (r.Ok ? $"trap {r.Entity.Id}" : $"trap refused: {r.Reason} (code {r.Code})"));
    }

    // a buff's id is the FNV-1a-32 of its GUID's bytes
    public static uint BuffId(Guid g)
    {
        uint h = 2166136261;
        foreach (var b in g.ToByteArray()) h = (h ^ b) * 16777619;
        return h;
    }

    public static void Note(string line)
    {
        if (!BuildKind.Test || Interlocked.Increment(ref _logged) > LogCap) return;
        _log?.Info(line);
    }
}
