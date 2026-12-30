// Thrown Traps: a player carries at most 3 Throwing Snap Traps.
// The game has no such limit for an item: maxStackSize caps one stack only, so the server closes the ways in:
//   crafting          CraftEvent: nothing is made, the materials stay
//   from a container  ContainerTransferEvent: a second stack never comes in, by a drag, a shift-click, or a swap for another item. Onto the
//                     stack the player has, the game itself fills up to maxStackSize (= Max). The target is the player or the worn
//                     backpack, which is an inventory owner of its own (Own)
//   quick stack, move all   Items.Transfers.KeepItem: the traps stay where they are, in every inventory (these moves cannot be judged per item)
//   Retrieve          ThrownTraps.OnRetrieve asks Room first: the trap stays on the ground
//   a trap lying about      ItemPickingUpEvent, walked over: it stays there
// Not covered: loot-all of a container (a gravestone must never refuse its owner), E on a trap item lying in the world, a mod's or an
// admin's give. Nothing is ever lost: who already has more keeps them and gets no new ones, and what a container has no room for stays.
// Docs: docs/flameborn-skills/skills/thrown-traps.md
namespace FlamebornSkills;

using System.Collections.Concurrent;
using Kiln;

internal static class TrapLimit
{
    public const int Max = 3;
    private const long NoticeEveryMs = 2000;             // the walk-over and a held key ask again and again

    private static ItemId _item;
    private static uint _recipe;
    private static IDisposable? _keep;
    private static readonly ConcurrentDictionary<EntityId, int> Coming = new();   // retrieved, not in the inventory yet
    private static readonly Dictionary<EntityId, long> Told = new();              // tick thread

    public static void Load(Logger log, uint item, uint recipe)
    {
        _item = new ItemId(item);
        _recipe = recipe;
        Events.On<CraftEvent>(OnCraft);
        Try(log, "moves from a container", () => Events.On<ContainerTransferEvent>(OnTransfer));
        if (BuildKind.Test) Try(log, "log of what arrived", () => Events.On<ItemsReceivedEvent>(OnReceived));
        Try(log, "traps lying about", () => Events.On<ItemPickingUpEvent>(OnPickingUp));
    }

    // tick thread, once the item exists
    public static void Ready(Logger? log)
    {
        if (_keep is null) Try(log, "quick stack and move all", () => _keep = Items.Transfers.KeepItem(_item, default, TransferKinds.QuickStack | TransferKinds.MoveAll));
    }

    private static void Try(Logger? log, string what, Action register)
    {
        try { register(); }
        catch (KilnUnavailableException ex) { log?.Info($"trap limit: {what}: not limited: {ex.Message}"); }
    }

    /// <summary>Has the player room for this many more? Tells them if not (tick thread).</summary>
    public static bool Room(EntityId player, int more)
    {
        int has;
        try { has = (Items.Read(player)?.Count(_item) ?? 0) + Coming.GetValueOrDefault(player); }
        catch (KilnUnavailableException) { return true; }
        if (has + more <= Max) return true;
        if (Tell(player)) ThrownTraps.Note($"trap limit: player {player} has {has}, {more} more refused");
        return false;
    }

    // false: told a moment ago
    private static bool Tell(EntityId player)
    {
        long now = Environment.TickCount64;
        if (Told.TryGetValue(player, out var at) && now - at < NoticeEveryMs) return false;
        Told[player] = now;
        try { Notices.Show(player, $"You can carry only {Max} Throwing Snap Traps.", ToastKind.Warning, 3); }
        catch (KilnUnavailableException) { }
        return true;
    }

    /// <summary>One retrieved trap is on its way into the inventory; Arrived ends it (any thread).</summary>
    public static void Expect(EntityId player) => Coming.AddOrUpdate(player, 1, (_, n) => n + 1);
    public static void Arrived(EntityId player) => Coming.AddOrUpdate(player, 0, (_, n) => Math.Max(0, n - 1));

    public static void Forget(EntityId player) { Coming.TryRemove(player, out _); Told.Remove(player); }

    private static void OnCraft(CraftEvent e)
    {
        if (e.RecipeId == _recipe && e.ByPlayer && !Room(e.Operator, (int)e.Amount)) e.Cancel();
    }

    // tick thread, before the move
    private static void OnTransfer(ContainerTransferEvent e)
    {
        // no traps involved: another item brings traps in only by a swap, so only onto a named slot of a container
        bool trap = e.ItemId == _item.Value;
        if (!trap && (e.ToSlot < 0 || e.To == e.Player)) return;
        try
        {
            // null: the game picks the slot (a shift-click, ToSlot -1)
            InventorySlot? target = e.ToSlot >= 0 && Items.Read(e.To)?.Slots is { } slots && e.ToSlot < slots.Count ? slots[e.ToSlot] : null;
            if (!trap && target?.Item != _item) return;
            if (Items.Read(e.Player) is not { } bag) return;
            bool fromOwn = Own(bag, e.Player, e.From), toOwn = Own(bag, e.Player, e.To);
            if (trap) ThrownTraps.Note($"trap limit: move asked: {e.Count} from {e.From} slot {e.FromSlot} to {e.To} slot {e.ToSlot}, {e.How}, {e.Kind}");
            if (fromOwn == toOwn) return;                // within the player's inventories, or between two containers
            int more;
            if (toOwn && trap) more = target?.Item == _item ? 0 : e.Count;            // onto the stack: only up to maxStackSize
            else if (fromOwn && !trap) more = target!.Count;     // the two stacks swap
            else return;
            bool ok = more == 0 || Room(e.Player, more);
            if (!ok) e.Cancel();
            ThrownTraps.Note($"trap limit: player {e.Player} has {bag.Count(_item)}, moves {e.Count} {e.From} -> {e.To} slot {e.ToSlot}: {(ok ? "allowed" : "refused")}");
        }
        catch (KilnUnavailableException ex) { ThrownTraps.Note("trap limit: not checked: " + ex.Message); }
    }

    // the player, or the backpack they wear (an item entity in one of the player's slots, with pages of its own)
    private static bool Own(InventoryContents bag, EntityId player, EntityId owner) =>
        owner == player || (!owner.IsNone && bag.Slots.Any(b => b.ItemEntity == owner || b.Slot.Inventory == owner));

    // test build: every trap that did come in, and how
    private static void OnReceived(ItemsReceivedEvent e)
    {
        if (e.Item == _item)
            ThrownTraps.Note($"trap limit: player {e.Player} got {e.Count} ({e.Kind} from {e.Source}, pickup {e.Pickup}, mod {e.Mod ?? "-"}), has {Items.Read(e.Player)?.Count(_item)}");
    }

    public static void OnTick()
    {
        if (BuildKind.Test && Client.IsRemote) LogOwnCount();
    }

    // test build, joined client: what the player's own game counts, to compare with the server's log
    private static long _ownAt;
    private static int _own = -1;
    private static void LogOwnCount()
    {
        long now = Environment.TickCount64;
        if (now - _ownAt < 200) return;
        _ownAt = now;
        if (!ClientItems.ReadsAvailable || Client.LocalPlayer is not { IsNone: false } me || ClientItems.Read(me) is not { } bag) return;
        int n = bag.Count(_item);
        if (n == _own) return;
        _own = n;
        ThrownTraps.Note($"trap limit: this game counts {n} trap(s)");
    }

    private static void OnPickingUp(ItemPickingUpEvent e)
    {
        if (e.Item == _item && Players.Find(e.Receiver) is not null && !Room(e.Receiver, e.Amount)) e.Cancel();
    }
}
