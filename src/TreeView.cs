// The skill tree screen (client only): zoom-out past vanilla, and the level badges hidden when zoomed out that far.
//
// Zoom-out: the tree's zoom levels are data, keen::FbUiBundle -> menu.skilltree.zoomSteps (vanilla {2.3, 1.5}, descending: a
// smaller value is further out; VERIFIED in the core, docs/mechanics/skill-tree.md "Zoom levels"). In OnBoot the setting
// ZoomOutPercent (100 = vanilla, nothing written; 50 = twice as far) becomes a Kiln resource patch that replaces the list,
// client-local (Personal). Extra steps beyond vanilla's farthest, spaced like vanilla's two farthest, or (KeepStepCount) the
// same count spread evenly. A change applies at the next start. The vanilla steps are written here (the patch replaces the
// list and cannot read it): a game update that changes them needs this file changed (ASSUMED stable).
//
// Level badges: the node draw function draws a node's "0/3".."3/3" pill only when its entry has levels
// (`cmp byte [rax+40h],0 / je` over the call). A mid hook of ours on that cmp (sigdb TreeBadgeCheck) points rax at a zeroed
// block when the screen's zoom (*(*(rbx+40h)+10h)) is below 1.49, so the game takes its own no-levels path; rax is dead
// after the two paths meet (the draw call clobbers it). HideBadgesZoomedOut, off by default (a screenshot setting).
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): the badge hook only with its setting on, and only while the tree screen draws.
// Docs: docs/mechanics/skill-tree.md "Zoom levels", docs/flameborn-skills/kiln-port.md "Batch 12"
namespace FlamebornSkills;

using System.Runtime.InteropServices;
using Kiln;

[Personal("only changes your own skill tree screen")]
public sealed class TreeSettings
{
    [Comment("How far the skill tree zooms out. 100 = vanilla; lower lets you see more of the bigger tree (50 = twice as far)."),
     Range(10, 100), RequiresRestart]
    public int ZoomOutPercent { get; set; } = 100;

    [Comment("With zoom-out below 100: off adds extra zoom steps, on spreads the same number of steps wider."), RequiresRestart]
    public bool KeepStepCount { get; set; }

    [Comment("Screenshots: hide the node level badges when zoomed out past vanilla's farthest step.")]
    public bool HideBadgesZoomedOut { get; set; }
}

internal static unsafe class TreeView
{
    private static readonly Guid UiBundle = Guid.Parse("46e14df6-fb8f-4f66-9463-e23b9e19e48e");   // the one keen::FbUiBundle
    private static readonly double[] VanillaSteps = { 2.3, 1.5 };
    private const int MaxExtra = 16;
    private const float BadgeZoom = 1.49f;   // just below vanilla's farthest step

    private static ModConfig<TreeSettings>? _config;
    private static byte* _noLevels;          // zeroed: [+40h] = 0, "no levels"

    private static ModConfig<TreeSettings> Settings() => _config ??= Config.Register<TreeSettings>(ConfigKind.Client, "tree");

    // boot thread, before the game reads its data
    public static void Boot(BootContext boot, Logger log)
    {
        if (Client.IsDedicatedServer) return;
        var s = Settings().Value;
        if (s.ZoomOutPercent >= 100) return;
        var steps = Steps(VanillaSteps, Math.Max(10, s.ZoomOutPercent), s.KeepStepCount);
        var values = new List<ResourceValue>();
        foreach (var v in steps) values.Add(v);
        if (!Capabilities.Is("mods.boot")) { log.Warn("tree zoom: off: mods.boot is unavailable"); return; }
        var made = BootDefinitions.For(boot).Define("tree-zoom", new ResourcePatchBlock
        {
            Resource = UiBundle,
            Type = "keen::FbUiBundle",
            Personal = true,
            Replace = new() { ["menu.skilltree.zoomSteps"] = new ResourceListReplace { Values = values } },
        });
        if (!made.Ok) { log.Warn($"tree zoom: off: the patch was refused ({made.Reason})"); return; }
        log.Info($"tree zoom: {s.ZoomOutPercent} % ({(s.KeepStepCount ? "same step count" : "extra steps")}): " +
                 $"{{{string.Join(", ", steps.Select(x => x.ToString("0.####")))}}}");
    }

    // New steps in the vanilla list's order (descending), as the core's build/tree_zoom.lua
    private static List<double> Steps(double[] vanilla, int pct, bool keepCount)
    {
        var asc = vanilla.OrderBy(x => x).ToList();   // asc[0] = farthest, last = nearest
        double far = asc[0], near = asc[^1], target = far * pct / 100.0;
        var next = new List<double>();
        if (keepCount)
        {
            int n = asc.Count;
            double r = Math.Pow(near / target, 1.0 / (n - 1));
            for (int i = 0; i < n; i++) next.Add(target * Math.Pow(r, i));
            next[n - 1] = near;
        }
        else
        {
            double ratio = asc[1] / far;   // vanilla's two farthest
            if (ratio <= 1.01) ratio = 1.5;
            next.AddRange(asc);
            double v = far;
            for (int i = 0; i < MaxExtra; i++)
            {
                v /= ratio;
                if (v <= target * 1.001) break;
                next.Insert(0, v);
            }
            if (next[0] > target * 1.001) next.Insert(0, target);
        }
        return next.OrderByDescending(x => x).ToList();
    }

    public static void Load(Logger log)
    {
        if (Client.IsDedicatedServer) return;
        if (!Settings().Value.HideBadgesZoomedOut) return;   // read at load: a change applies at the next start
        if (!Capabilities.Is("kiln.hooks")) { log.Warn("tree badges: off: kiln.hooks is unavailable"); return; }
        _noLevels = (byte*)NativeMemory.AllocZeroed(0x80);
        var hooks = new HookGroup("tree badges", "hidden below zoom 1.49", log);
        if (hooks.Mid("flameborn-skills/TreeBadgeCheck", OnCheck)) hooks.Commit();
    }

    // UI thread, once per drawn node
    private static void OnCheck(ref Registers r)
    {
        byte* screen = (byte*)r.Rbx;
        if (screen == null) return;
        byte* block = *(byte**)(screen + 0x40);
        if (block == null) return;
        float zoom = *(float*)(block + 0x10);
        if (zoom > 0f && zoom < BadgeZoom) r.Rax = (nuint)_noLevels;
    }
}
