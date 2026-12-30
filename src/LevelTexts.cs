// The description of a vanilla node we changed shows the values of the player's level (level 1 while it is not learned), as our own
// nodes do. Kiln fills in %k per level only for nodes a mod adds (tooltipValues), and there no decimals (Fresh Air); an edited game node
// has one fixed text. So the build
// writes that text once per level (tools/build.py level_texts, table src/Generated/LevelTexts.g.cs), and here the hover card gets the
// text of the level.
// How: a text exists only with something that owns it, so each level's text is the description of a buff nothing ever applies; Kiln
// derives the text's id from the buff's GUID (kiln-content derive_guid with "kiln:description"; TagOf repeats it, and the hook checks that
// Kiln knows a text of that id: without one the node keeps its level 1 text). The hook is a link on Kiln's own site
// `skills/TreePageDescriptionTag`: r14 = the page's node entry (+0 node id, +0x48 its record with the level), edx = the text id.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): runs only while a hover
// card is drawn, one lookup.
// Docs: docs/mechanics/skill-tree.md "Rules (VERIFIED)"
namespace FlamebornSkills;

using System.Collections.Frozen;
using Kiln;

internal static unsafe class LevelTexts
{
    // The page entry points to the node's record, which holds the level bytes. The two symbols are the game's own code that reads them
    // (sigdb/client.json, these offsets are literal bytes of the patterns): a game build with other offsets turns the part off, with a log line.
    private const int EntryRecord = 0x48, MaxLevel = 0x40, Level = 0x41, SoftLevels = 0x42, Unlocked = 0x43;
    private static readonly string[] OffsetProofs = ["flameborn-skills/TreeEntryRecord", "flameborn-skills/TreeRecordLevel"];

    private static FrozenDictionary<uint, uint[]> _tags = FrozenDictionary<uint, uint[]>.Empty;   // node -> text id per level
    private static readonly HashSet<(uint, int)> Told = new();   // UI thread
    private static Logger? _log;

    public static void Load(Logger log)
    {
        if (Client.IsDedicatedServer || LevelTextTable.All.Length == 0) return;
        if (!Capabilities.Is("kiln.hooks")) { log.Warn("level texts: off: " + Capabilities.Why("kiln.hooks")); return; }
        foreach (string proof in OffsetProofs)
            if (!Symbols.TryGet(proof, out _)) { log.Warn($"level texts: off: {proof} did not resolve on this game build"); return; }
        _log = log;
        _tags = LevelTextTable.All.ToFrozenDictionary(n => n.Node, n => n.Texts.Select(TagOf).ToArray());
        var hooks = new HookGroup("level texts", $"{_tags.Count} node(s) have a text per level and show the values of the player's level", log);
        if (hooks.Mid("skills/TreePageDescriptionTag", OnDescription)) hooks.Commit();
    }

    // UI thread, while a hover card is measured and drawn
    private static void OnDescription(ref Registers r)
    {
        byte* entry = (byte*)r.R14;
        if (entry == null || !_tags.TryGetValue(*(uint*)entry, out var tags)) return;
        byte* record = *(byte**)(entry + EntryRecord);
        // as the game's own formatter: level 1 for a node not learned
        int level = record[Unlocked] != 0 && record[MaxLevel] != 0 ? record[Level] + record[SoftLevels] : 1;
        uint tag = tags[Math.Clamp(level, 1, tags.Length) - 1];
        string? text = Texts.Own(tag);
        if (text is not null) r.Rdx = tag;
        if ((text is null || BuildKind.Test) && Told.Add((*(uint*)entry, level)))
        {
            if (text is null) _log?.Error($"level texts: node 0x{*(uint*)entry:x8} level {level}: Kiln does not know its text 0x{tag:x8}, the card shows level 1");
            else _log?.Info($"level texts: node 0x{*(uint*)entry:x8} level {level}: {text}");
        }
    }

    private static uint TagOf(Guid buff)
    {
        ulong a = 0xcbf29ce484222325, b = 0x84222325cbf29ce4;
        foreach (byte c in buff.ToByteArray().Concat("kiln:description"u8.ToArray()))
        {
            a = (a ^ c) * 0x100000001b3;
            b = (b ^ (ulong)(c + 0x5b)) * 0x100000001b3;
        }
        var guid = BitConverter.GetBytes(a).Concat(BitConverter.GetBytes(b)).ToArray();
        guid[7] = (byte)((guid[7] & 0x0F) | 0x40);
        return Texts.TagOf(new Guid(guid));
    }
}
