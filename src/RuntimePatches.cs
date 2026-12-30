// Our changed copies of vanilla resources, rebuilt from the player's (or the server's) own game when the mod loads and
// served through Kiln.Assets as new resources, so the mod ships no game data and needs no cook step (the route Kiln's
// support bot recommended for servers, docs/flameborn-skills/kiln-port.md "Run-time patches"). Two kinds:
//   * patched copies of vanilla Impact programs (tools/patches.py): Kiln's abilities service inserts each into every
//     server world, and data-pack rules may point buffs, perks and templates at it (content/*.json);
//   * sequence copies that add an event (tools/sequences.py; Dagger Lunge: the dagger dodge's forward root-motion scale in
//     the dagger heavy), which a Kiln sequence clone cannot do. The bytes are registered under a GUID of their own, which
//     the copy's `sequences.add` entry (content/sequences.json) names as its base: Kiln lists every sequence its asset
//     store serves, copies the base under the clone's GUID and puts the clone into the world's sequence registry at world
//     start (OBSERVED in Kiln's source: gamedata_res.cpp build_sections, gamedata_clones.cpp register_sequence), so
//     src/SequenceSwap.cs plays it for owners like any clone. Must run before any world, as the program copies.
// src/Generated/patches.json (embedded, written by tools/build.py): per copy its GUID, its type (default an Impact program),
// the vanilla resource it starts from (source 0) and any other it takes bytes from (`more`: source 1, 2 ...), each with the
// SHA-256 of its bytes, and a recipe: spans [source, offset, length] (or [offset, length] from source 0) and the bytes that
// are ours. Replaying it gives exactly the copy the build made and checked. A source that differs (a game update) turns
// that copy off with one log line, the rest go on.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): load time only, nothing per tick.
// Docs: docs/flameborn-skills/kiln-port.md "Run-time patches"; docs/flameborn-skills/skills/dagger-lunge.md
namespace FlamebornSkills;

using System.Reflection;
using System.Security.Cryptography;
using System.Text.Json;
using Kiln;

internal static class RuntimePatches
{
    private const string ProgramType = "keen::ImpactProgram";

    private sealed record Source(string Guid, string Sha256);
    private sealed record Patch(string Key, string Guid, string? Type, string Source, string Sha256, List<Source>? More,
        int Size, List<Op> Ops);
    private sealed record Op(int[]? C, string? B);
    private sealed record File(int Format, List<Patch> Patches);

    private static List<Patch>? _patches;

    private static List<Patch> Load()
    {
        if (_patches is not null) return _patches;
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("patches.json")
            ?? throw new InvalidOperationException("patches.json is not embedded in the assembly");
        var opts = new JsonSerializerOptions { PropertyNameCaseInsensitive = true };
        var file = JsonSerializer.Deserialize<File>(stream, opts) ?? throw new InvalidOperationException("patches.json is empty");
        if (file.Format != 1) throw new InvalidOperationException("patches.json format " + file.Format);
        return _patches = file.Patches;
    }

    /// <summary>Rebuilds and serves every copy; one summary line, one line per copy that could not be made.</summary>
    public static void Register(Logger log)
    {
        List<Patch> all;
        try { all = Load(); }
        catch (Exception e) { log.Error("run-time patches: " + e.Message); return; }
        int made = 0;
        var cache = new Dictionary<(string, string), byte[]?>();   // copies of the same vanilla resource read it once
        foreach (var p in all)
        {
            var type = p.Type ?? ProgramType;
            try
            {
                var sources = new List<byte[]>();
                foreach (var s in (p.More ?? new()).Prepend(new Source(p.Source, p.Sha256)))
                {
                    var bytes = Vanilla(cache, s.Guid, type);
                    if (bytes is null) { log.Warn($"run-time patch {p.Key}: vanilla {type} {s.Guid} not found: off"); break; }
                    var sha = Convert.ToHexStringLower(SHA256.HashData(bytes));
                    if (sha != s.Sha256)
                    {
                        log.Warn($"run-time patch {p.Key}: vanilla {type} {s.Guid} differs from the one it was built for (game update?): "
                            + $"{bytes.Length} bytes, SHA-256 {sha[..12]}, built for {s.Sha256[..12]}: off");
                        break;
                    }
                    sources.Add(bytes);
                }
                if (sources.Count != 1 + (p.More?.Count ?? 0)) continue;
                Assets.Register(new AssetKey(new Guid(p.Guid), type), Replay(p, sources), mustBeNew: true);
                made++;
            }
            catch (Exception e) when (e is KilnUnavailableException or InvalidOperationException or ArgumentException or FormatException)
            {
                log.Warn($"run-time patch {p.Key}: {e.Message}: off");
            }
        }
        log.Info($"run-time patches: {made} of {all.Count} served");
    }

    private static byte[]? Vanilla(Dictionary<(string, string), byte[]?> cache, string guid, string type)
    {
        if (!cache.TryGetValue((guid, type), out var bytes))
            cache[(guid, type)] = bytes = Assets.ReadResource(new AssetKey(new Guid(guid), type));
        return bytes;
    }

    private static byte[] Replay(Patch p, List<byte[]> sources)
    {
        var blob = new byte[p.Size];
        int at = 0;
        foreach (var op in p.Ops)
        {
            if (op.C is { Length: 2 or 3 } c)
            {
                // [offset, length] from the vanilla resource, or [source, offset, length]
                int s = c.Length == 3 ? c[0] : 0, off = c[^2], len = c[^1];
                if (s >= sources.Count || off < 0 || len < 0 || off + len > sources[s].Length || at + len > blob.Length)
                    throw new FormatException($"recipe span [{s}, {off}, {len}] outside its source or the copy");
                Buffer.BlockCopy(sources[s], off, blob, at, len);
                at += len;
            }
            else if (op.B is not null)
            {
                var ours = Convert.FromBase64String(op.B);
                if (at + ours.Length > blob.Length) throw new FormatException("recipe bytes past the copy's end");
                Buffer.BlockCopy(ours, 0, blob, at, ours.Length);
                at += ours.Length;
            }
        }
        if (at != p.Size) throw new FormatException($"recipe gives {at} bytes, expected {p.Size}");
        return blob;
    }
}
