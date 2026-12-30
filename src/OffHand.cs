// Which players have a ward (not a shield) in the off-hand slot, for the native HoldsWard (src/Natives.cs; Spiked Shell).
// No attribute tells a ward from a tank shield (both ParryProficiency_Base 1.0), so the slot's item name does: "Ward_T*".
// Kept by Kiln's PlayerEquipmentChangedEvent (the Shield slot) and read once whenever an owner's nodes change (join, tree change).
// An item Kiln cannot name counts as a shield. Server or host only: that is where the programs' hits count.
// Written on the tick thread, read from the programs' threads.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24).
// Docs: docs/flameborn-skills/skills/spiked-shell.md
namespace FlamebornSkills;

using System.Collections.Concurrent;
using Kiln;

internal static class OffHand
{
    private static readonly ConcurrentDictionary<EntityId, bool> Wards = new();
    private static Logger? _log;

    public static bool IsWard(EntityId player) => Wards.ContainsKey(player);

    public static void Load(Logger log)
    {
        _log = log;
        OwnedNodes.Watch(NodeIds.SpikedShell);
        OwnedNodes.Changed += Read;
    }

    public static void OnEquipment(PlayerEquipmentChangedEvent e)
    {
        if (e.Slot == PlayerEquipSlot.Shield) Set(e.Player.Entity, e.Now);
    }

    private static void Read(EntityId player)
    {
        if (OwnedNodes.Level(player, NodeIds.SpikedShell) == 0) return;
        try
        {
            if (PlayerStates.EquipmentOf(player) is { } worn) Set(player, worn[PlayerEquipSlot.Shield]);
        }
        catch (KilnUnavailableException ex) { _log?.Info($"off hand: not read for player {player}: {ex.Message}"); }
    }

    private static void Set(EntityId player, PlayerItem item)
    {
        bool ward = !item.IsNone && item.Name.StartsWith("Ward_", StringComparison.Ordinal);
        if (ward) Wards[player] = true; else Wards.TryRemove(player, out _);
        if (BuildKind.Test && OwnedNodes.Level(player, NodeIds.SpikedShell) > 0)
            _log?.Info($"off hand: player {player} {(item.IsNone ? "empty" : item.Name)}{(ward ? " (ward)" : "")}");
    }

    public static void Forget(EntityId player) => Wards.TryRemove(player, out _);
}
