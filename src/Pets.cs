// Wolf, Boar and Tiger Companion: the runtime part (server or host). The node programs and the pet program do the summon,
// recall, level, stats and Mend Pet (skills/wolf_companion.lua and lib/pets.lua in the core); this file:
//   * Skill key with a bow (SkillKey.cs): out of combat with no companion and no summon cooldown -> the hidden "summon"
//     trigger buff on the player; companion alive and out of combat -> "recall" (it is put in front of the player). The
//     node program sees the buff and acts, as in the core.
//   * Teleport follow: a player who moves more than 60 m between two reads (a fast travel, a respawn) gets a recall about
//     2 s later, so the companion comes along.
//   * Each pet's arsenal: our copy of its wild arsenal (Pets.g.cs, generated from the skill files: attacks kept, chances,
//     ranges, the boar's and tiger's flee rules out of play) defined with Kiln.Arsenals and put on the pet when it spawns
//     (CreatureRef.Arsenal). Kiln gives a defined arsenal a GUID of its own, so the template copy keeps its source's arsenal
//     until then (a fraction of a second).
//   * The pets alive, for PetTurn.cs (the anti-slide turn).
//   * Rat King's rat: its arsenal (the leap only, from 0 m) when it spawns; it is no companion (15 s, no key, no turn).
//     Without the spawn event the rat fights with the wild rat's attacks.
// The pet: Kiln's EntitySpawnedByOwnerEvent for a spawn of one of our pet templates, owner = the player; as a fallback (the
// event missed it) a scan near an owner whose "alive" buff is on but who has no pet known, every 2 s: a creature of one of
// our pet templates that carries the pets' "wolf" buff. A pet that no longer exists, or whose owner's "alive" buff is gone,
// is forgotten.
//   * The beckon emote on a summon or recall by key: the emote's own sequence (Abilities.TryPlaySequence; the core played the
//     emote by its id through the emote wheel's path).
// PetRoot.cs (the pet as its own root in hits and collisions) and PetBar.cs (a hurt pet's health bar) read the same pets.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): nothing for a
// player without a pet node; per owner one buff read every 2 s, one position read every 0.5 s; the scan only while a pet
// is missing.
// Docs: docs/skills/wolf-companion.md, docs/kiln-port.md "Batch 11"
namespace FlamebornSkills;

using Kiln;

internal static class Pets
{
    private static readonly uint[] Nodes = { NodeIds.WolfCompanion, NodeIds.BoarCompanion, NodeIds.TigerCompanion };
    private const double TeleportM = 60;
    private const int FollowDelayReads = 4;       // 4 x 0.5 s
    private const long GuardMs = 1000;            // a request's buff takes a few hundred ms to show
    private const double ScanRadius = 120;
    private const int LogCap = 200;
    // the "beckons someone" emote's sequence: EmoteResource ba29e2d5, emote 3591134147, actionSequence id 1660884023 =
    // the FNV-1a of this GUID (kfc, 2026-12-24)
    private static readonly Guid Beckon = new("f651eb36-c736-4d95-90f8-05ff7345750a");

    private static readonly Dictionary<Guid, Guid> ArsenalOf = new();     // our template copy -> our arsenal
    private static readonly HashSet<Guid> Companions = new();             // the template copies that are companions
    private static readonly Dictionary<EntityId, EntityId> PetOf = new(); // owner -> pet
    private static readonly Dictionary<EntityId, WorldPosition> LastPos = new();
    private static readonly Dictionary<EntityId, int> FollowIn = new();
    private static readonly Dictionary<EntityId, long> Requested = new();
    private static readonly Dictionary<EntityId, long> SpawnedAt = new();  // owner -> when the pet was seen spawning
    private const long SpawnGraceMs = 5000;   // the summon program puts "alive" on the owner a moment after the spawn
    private static readonly List<IDisposable> Handles = new();
    private static Logger? _log;
    private static int _step, _logged;

    public static void Load(Logger log)
    {
        _log = log;
        foreach (var n in Nodes) OwnedNodes.Watch(n);
    }

    // Defined once, on the first tick (Kiln's Arsenals.Define refuses other threads: "not on the tick thread", Kiln
    // dev.33.36), in every process: nobody knows yet whether this one will host or join (a joined client's copy is never used).
    private static bool _arsenalsTried;
    private const long RatLifeMs = 16_000;   // the rat's LifeTime is 15 s (rat_king.lua), one more for the despawn
    private static readonly Dictionary<EntityId, long> Rats = new();   // Rat King's rats turned like pets, until when

    private static void DefineArsenals()
    {
        _arsenalsTried = true;
        try
        {
            if (!Arsenals.Available) { _log?.Warn("pets: arsenals unavailable on this build: the companions use their wild attacks"); return; }
            foreach (var (template, name, spec, companion) in PetArsenals.All)
            {
                var h = Arsenals.Define(name, spec);
                Handles.Add(h);
                ArsenalOf[template] = h.Id;
                if (companion) Companions.Add(template);
            }
            _log?.Info($"pets: {ArsenalOf.Count} arsenals defined");
        }
        catch (Exception e) { _log?.Warn($"pets: arsenals not defined ({e.Message}): the companions use their wild attacks"); }
    }

    public static void Forget(EntityId player)
    {
        if (PetOf.Remove(player)) Publish();
        SpawnedAt.Remove(player);
        LastPos.Remove(player);
        FollowIn.Remove(player);
        Requested.Remove(player);
    }

    private static bool OwnsAny(EntityId p)
    {
        foreach (var n in Nodes) if (OwnedNodes.Level(p, n) > 0) return true;
        return false;
    }

    private static (bool Alive, bool Cooldown) Buffs(EntityId player)
    {
        bool alive = false, cooldown = false;
        foreach (var b in Abilities.BuffsOf(player))
        {
            if (b.Id == BuffIds.WolfCompanionAlive) alive = true;
            else if (b.Id == BuffIds.WolfCompanionCooldown) cooldown = true;
        }
        return (alive, cooldown);
    }

    // server or host, tick thread (SkillKey.OnPress): a bow in hand
    public static void Press(Player player)
    {
        var e = player.Entity;
        if (!OwnsAny(e)) return;                      // not owned: nothing, not even a log line
        var now = Environment.TickCount64;
        if (Requested.TryGetValue(e, out var at) && now - at < GuardMs) return;
        (bool alive, bool cooldown) state;
        try { state = Buffs(e); }
        catch (KilnUnavailableException) { return; }
        if (player.IsInCombat) { Note($"pets: {(state.alive ? "recall" : "summon")} refused for player {e}: in combat"); return; }
        if (!state.alive && state.cooldown) { Note($"pets: summon refused for player {e}: on cooldown"); return; }
        try
        {
            Request(e, state.alive ? BuffGuids.WolfCompanionRecall : BuffGuids.WolfCompanionSummon, state.alive ? "recall" : "summon");
            var played = Abilities.TryPlaySequence(e, Beckon, SequenceOptions.Default);
            if (played != SequencePlayResult.Started) Note($"pets: beckon emote not played ({played})");
        }
        catch (KilnUnavailableException) { }
    }

    private static void Request(EntityId player, Guid trigger, string what)
    {
        Requested[player] = Environment.TickCount64;
        Note($"pets: {what} requested for player {player}");
        // the trigger buff's own short lifetime; the node program reacts to it
        Abilities.ApplyBuff(player, trigger, null, player).ContinueWith(t =>
        {
            if (t.IsFaulted) Note($"pets: {what} refused: {t.Exception?.GetBaseException().Message}");
        });
    }

    public static void OnSpawned(EntitySpawnedByOwnerEvent e)
    {
        if (!ArsenalOf.TryGetValue(e.Template, out var arsenal)) return;
        try { Creatures.Of(e.Spawned).Arsenal = arsenal; }
        catch (Exception x) { Note($"pets: arsenal not set on {e.Spawned}: {x.Message}"); }
        if (!Companions.Contains(e.Template))          // Rat King's rat: its arsenal and the turn (it lives 15 s)
        {
            if (PetTurn.AddRat(e.Spawned.Value)) Rats[e.Spawned] = Environment.TickCount64 + RatLifeMs;
            return;
        }
        if (e.OwnerPlayer.IsNone) return;
        PetOf[e.OwnerPlayer] = e.Spawned;
        SpawnedAt[e.OwnerPlayer] = Environment.TickCount64;
        Publish();
        Note($"pets: {e.TemplateName ?? e.Template.ToString()} {e.Spawned} spawned for player {e.OwnerPlayer}");
    }

    public static void OnTick(in TickInfo _)
    {
        if (Client.IsRemote) return;                  // a joined client: the pets (and their arsenals) live on the server
        if (!_arsenalsTried) DefineArsenals();
        if (++_step % 15 != 0) return;                // about 0.5 s
        if (Rats.Count > 0) PruneRats();
        PetTurn.Update();
        bool slow = _step % 60 == 0;                  // about 2 s
        IReadOnlyList<Player> players;
        try { players = Players.All; }
        catch (KilnUnavailableException) { return; }
        foreach (var p in players)
        {
            var e = p.Entity;
            if (!OwnsAny(e)) continue;
            Follow(p);
            if (!slow) continue;
            bool alive, exists = true;
            try
            {
                alive = Buffs(e).Alive;
                if (PetOf.TryGetValue(e, out var known)) exists = Creatures.Of(known).Exists;
            }
            catch (KilnUnavailableException) { continue; }
            if (PetOf.ContainsKey(e))
            {
                bool young = SpawnedAt.TryGetValue(e, out var at) && Environment.TickCount64 - at < SpawnGraceMs;
                if (!exists || (!alive && !young)) { PetOf.Remove(e); SpawnedAt.Remove(e); Publish(); }
            }
            else if (alive) Find(p);
        }
    }

    private static void Follow(Player p)
    {
        var e = p.Entity;
        if (p.Position is not { } pos) return;
        if (LastPos.TryGetValue(e, out var last) && pos.DistanceTo(last) > TeleportM)
            FollowIn[e] = FollowDelayReads;
        LastPos[e] = pos;
        if (!FollowIn.TryGetValue(e, out var left)) return;
        if (--left > 0) { FollowIn[e] = left; return; }
        FollowIn.Remove(e);
        try { if (Buffs(e).Alive) Request(e, BuffGuids.WolfCompanionRecall, "recall (teleport follow)"); }
        catch (KilnUnavailableException) { }
    }

    // fallback: the spawn event did not name this owner's pet
    private static void Find(Player p)
    {
        try { FindNear(p); }
        catch (KilnUnavailableException) { }
    }

    private static void FindNear(Player p)
    {
        if (p.Position is not { } pos) return;
        var claimed = new HashSet<EntityId>(PetOf.Values);
        foreach (var id in Creatures.Near(pos, ScanRadius, CreatureKind.Enemy))
        {
            var c = Creatures.Of(id);
            if (claimed.Contains(c.Entity) || c.Template is not { } t || !Companions.Contains(t.Id)
                || !ArsenalOf.TryGetValue(t.Id, out var arsenal)) continue;
            bool isPet = false;
            foreach (var b in Abilities.BuffsOf(c.Entity)) if (b.Id == BuffIds.WolfCompanionWolf) { isPet = true; break; }
            if (!isPet) continue;
            PetOf[p.Entity] = c.Entity;
            Publish();
            if (c.Arsenal != arsenal) c.Arsenal = arsenal;
            Note($"pets: found {t.Name} {c.Entity} for player {p.Entity} (scan)");
            return;
        }
    }

    // tick thread: rats that died or whose lifetime is up leave the turn (an id the game may reuse after a death)
    private static void PruneRats()
    {
        long now = Environment.TickCount64;
        List<EntityId>? gone = null;
        foreach (var (rat, until) in Rats)
        {
            bool exists;
            try { exists = now < until && Creatures.Of(rat).Exists; }
            catch (KilnUnavailableException) { exists = false; }
            if (!exists) (gone ??= new()).Add(rat);
        }
        if (gone is null) return;
        foreach (var rat in gone) { Rats.Remove(rat); PetTurn.RemoveRat(rat.Value); }
    }

    private static void Publish()
    {
        var ids = new List<uint>(PetOf.Count);
        foreach (var pet in PetOf.Values) ids.Add(pet.Value);
        PetTurn.Set(ids);
    }

    private static void Note(string line)
    {
        if (_logged >= LogCap) return;
        _logged++;
        _log?.Info(line);
    }
}
