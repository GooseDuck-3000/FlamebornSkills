// The shared Skill key (default G, rebindable on Kiln's Keys page): one key for several active skills; what the player is
// doing decides which one runs, on the server:
//   * sitting                                   -> Smithing
//   * standing, a two-handed weapon in hand     -> Barbarian Shout
//   * standing, a bow in hand                   -> Wolf, Boar or Tiger Companion (summon / recall)
//   * standing, a wand or staff in hand         -> Begone! (vanilla node): its punch
// How: the client registers the key (Kiln.Ui KeyBindings, not on a dedicated server) and sends one empty message per
// press on our channel; the server (or the host) reads the sender from the channel (never from the message), picks the
// context from Kiln's player state (sitting, the item in hand and its weapon category) and hands the press to that skill,
// which checks its own node, cooldown and so on.
// Ported: Begone! (Punch below: our punch copy through Abilities.TryPlaySequence); Barbarian Shout (Shout below: its cooldown buff through Abilities.ApplyBuff; the node's program sees the buff and
// spawns the shockwave, as in the core); Smithing (Smith below: the repair kit's own use sequence on the player through
// Abilities.TryPlaySequence, then its 10-minute cooldown buff); the companions (Pets.Press: their summon / recall trigger
// buffs).
// Presses closer than 200 ms apart are dropped per player (a held key, a client that sends too much).
// More skills add a context here instead of a key of their own (the shared Skill key: docs/mechanics/player-and-world-state.md#facts).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): nothing
// runs until a press; one Players lookup and one category read per press; no log line for a skill the player does not own.
// Docs: docs/kiln-port.md "Skill key"
namespace FlamebornSkills;

using Kiln;

/// <summary>Client to server: the Skill key was pressed (the sender is the channel's, so the message carries nothing).</summary>
public sealed record SkillKeyPress : INetMessage<SkillKeyPress>
{
    public void Encode(NetWriter w) { }
    public static SkillKeyPress Decode(ref NetReader r) => new();
}

internal static class SkillKey
{
    public const string KeyId = "flameborn-skills.skill";
    private const long MinGapMs = 200;
    private const int LogCap = 200;                      // lines per session, so a stuck key cannot flood kiln.log

    // Begone! is a vanilla node: its id is the game's
    private const uint Begone = 3408936759;

    // The game's weapon category names, as ActionSpeed.WeaponCategories lists them (kiln.log, VERIFIED 2026-12-26: OneHandAxe,
    // OneHandClub, OneHandSword, OneHandWeapon, RangedBow, RangedStaff, RangedWand, TwoHandAxe, TwoHandClub, TwoHandHammer,
    // GreatSword, UnarmedFists, Throwable, Dagger, Skill, Gem)
    private static readonly HashSet<string> TwoHanded = new(StringComparer.OrdinalIgnoreCase) { "GreatSword", "TwoHandAxe", "TwoHandClub", "TwoHandHammer" };
    private static readonly HashSet<string> Bows = new(StringComparer.OrdinalIgnoreCase) { "RangedBow" };
    private static readonly HashSet<string> Casters = new(StringComparer.OrdinalIgnoreCase) { "RangedStaff", "RangedWand" };

    private static readonly Dictionary<EntityId, long> LastPress = new();
    private static NetChannel? _channel;
    private static int _logged;
    private static bool _categoriesLogged;
    private static Logger? _log;

    public static void Load(Logger log)
    {
        _log = log;
        foreach (var node in new[] { NodeIds.Smithing, NodeIds.BarbarianShout, Begone })
            OwnedNodes.Watch(node);
        _channel = Network.Channel("flameborn-skills:skillkey", "1")
            .Register<SkillKeyPress>((_, ctx) => OnPress(ctx.Player), NetDirection.ToServer);
        if (Client.IsDedicatedServer) return;          // no keys on a server
        var key = KeyBindings.Register(KeyId, "G", Press,
            "Skill key: the active skill for what you are doing (sitting, weapon in hand)", "Flameborn Skills");
        key.Consume = false;                           // the game keeps G for its own use, as with the core's key
    }

    public static void Forget(EntityId player)
    {
        LastPress.Remove(player);
        PunchAt.Remove(player);
        ShoutRequested.Remove(player);
    }

    // client, main thread: one message per press; a hosted world's server is this process (same channel)
    private static void Press()
    {
        if (_channel is null || !_channel.ReachesServer) return;
        _channel.SendToServer(new SkillKeyPress());
    }

    // server or host, tick thread
    private static void OnPress(EntityId entity)
    {
        var now = Environment.TickCount64;
        if (LastPress.TryGetValue(entity, out var last) && now - last < MinGapMs) return;
        LastPress[entity] = now;

        Player? player = null;
        try
        {
            foreach (var p in Players.All)
                if (p.Entity == entity) { player = p; break; }
        }
        catch (KilnUnavailableException) { return; }
        if (player is null) return;

        if (player.IsSitting) { if (OwnedNodes.Level(entity, NodeIds.Smithing) > 0) Smith(entity); return; }

        var held = player.HeldItem;
        string category = "";
        try { category = held.IsNone ? "" : ActionSpeed.WeaponCategoryOf(new ItemId(held.Id))?.Name ?? ""; }
        catch (KilnUnavailableException) { }
        LogCategoriesOnce();

        if (TwoHanded.Contains(category)) { if (OwnedNodes.Level(entity, NodeIds.BarbarianShout) > 0) Shout(entity, category); }
        else if (Bows.Contains(category)) Pets.Press(player);
        else if (Casters.Contains(category)) Punch(entity, category);
        else if (OwnedNodes.Level(entity, NodeIds.Smithing) + OwnedNodes.Level(entity, NodeIds.BarbarianShout)
                 + OwnedNodes.Level(entity, NodeIds.WolfCompanion) + OwnedNodes.Level(entity, NodeIds.BoarCompanion)
                 + OwnedNodes.Level(entity, NodeIds.TigerCompanion) + OwnedNodes.Level(entity, Begone) > 0)
            Note($"Skill key: no skill for '{held.Name}' (category '{category}')");
    }

    // Begone!: our punch copy (FB_v_begone_punch: the first fists jab cut to 0.75 s, its hit spawning the echo blast; the
    // Mana checks and the cost are the game data's, skills/v_begone.lua). The core played it in place of an emote (its DLL);
    // Kiln plays it on the player directly. A press while the last punch still plays is dropped, so a repeated press cannot
    // restart it. ASSUMED until the run: TryPlaySequence takes a clone's GUID, and the game data's Mana check holds.
    private const long PunchGapMs = 750;                 // the punch's length
    private static readonly Dictionary<EntityId, long> PunchAt = new();

    private static void Punch(EntityId player, string category)
    {
        if (OwnedNodes.Level(player, Begone) == 0) return;   // not owned: nothing, not even a log line
        var now = Environment.TickCount64;
        if (PunchAt.TryGetValue(player, out var at) && now - at < PunchGapMs) return;
        try
        {
            var r = Abilities.TryPlaySequence(player, SequenceCopies.VBegonePunch, SequenceOptions.Default);
            Note($"Skill key: Begone! ({category}) for player {player}: punch {r}");
            if (r == SequencePlayResult.Started) PunchAt[player] = now;
        }
        catch (KilnUnavailableException ex) { Note("Skill key: Begone! unavailable: " + ex.Message); }
    }

    // Barbarian Shout: the cooldown buff is the trigger (skills/barbarian_shout.lua: the node program spawns the shockwave
    // when the buff appears and re-arms when it is gone). No buff while it runs, so a press on cooldown does nothing.
    // The buff shows up in the BuffContainer a few steps after the request (the core saw some hundred ms): presses within
    // ShoutGuardMs of a request are ignored, so a repeated press cannot request twice.
    private const long ShoutGuardMs = 1000;
    private static readonly Dictionary<EntityId, long> ShoutRequested = new();

    private static void Shout(EntityId player, string category)
    {
        var now = Environment.TickCount64;
        if (ShoutRequested.TryGetValue(player, out var at) && now - at < ShoutGuardMs) return;
        try
        {
            foreach (var b in Abilities.BuffsOf(player))
                if (b.Id == BuffIds.BarbarianShout) return;   // on cooldown
        }
        catch (KilnUnavailableException) { return; }
        ShoutRequested[player] = now;
        Note($"Skill key: Barbarian Shout ({category}) for player {player}");
        // the buff's own lifetime is the cooldown (20 s), so no duration is passed
        Abilities.ApplyBuff(player, BuffGuids.BarbarianShout, null, player).ContinueWith(t =>
        {
            if (t.IsFaulted) Note($"Skill key: Barbarian Shout refused: {t.Exception?.GetBaseException().Message}");
        });
    }

    // Smithing: the repair kit's use sequence (UseItem_Consumable_RepairKit: six RepairAllItems of 8 %, its sound and sparkle),
    // played on the player with no item, so no kit is used up. The core added one RepairAllItems of 48 % to the player's
    // pending sequence events instead (a hook of its own); the total is the same. ASSUMED until the run: the sequence has no
    // event that consumes its item (Kiln refuses such a sequence without one and logs the event), and playing it does not
    // stand the player up (if it does, the press still repairs). The cooldown buff's own lifetime is the 10 minutes.
    private static readonly Guid RepairKitUse = new("e46613ca-9ca9-4398-b29b-76097fd720d1");

    private static void Smith(EntityId player)
    {
        try
        {
            foreach (var b in Abilities.BuffsOf(player))
                if (b.Id == BuffIds.Smithing) { Note($"Skill key: Smithing for player {player}: on cooldown"); return; }
            var r = Abilities.TryPlaySequence(player, RepairKitUse, SequenceOptions.Default);
            Note($"Skill key: Smithing for player {player}: repair sequence {r}");
            if (r != SequencePlayResult.Started) return;
            Abilities.ApplyBuff(player, BuffGuids.Smithing, null, player).ContinueWith(t =>
            {
                if (t.IsFaulted) Note($"Skill key: Smithing cooldown refused: {t.Exception?.GetBaseException().Message}");
            });
        }
        catch (KilnUnavailableException ex) { Note("Skill key: Smithing unavailable: " + ex.Message); }
    }

    private static void Note(string line)
    {
        // also called from a task's continuation (Shout's refusal), so the count is atomic
        if (Interlocked.Increment(ref _logged) > LogCap) return;
        _log?.Info(line);
    }

    // once, for the first press: the category names this game build has, so the sets above can be checked in kiln.log
    private static void LogCategoriesOnce()
    {
        if (_categoriesLogged) return;
        _categoriesLogged = true;
        try { Note("Skill key: weapon categories: " + string.Join(", ", ActionSpeed.WeaponCategories.Select(c => c.Name))); }
        catch (KilnUnavailableException) { }
    }
}
