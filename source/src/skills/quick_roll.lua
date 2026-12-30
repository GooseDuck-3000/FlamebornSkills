-- Quick Roll (Ranger node, 3 levels)
-- A dodge carries you further. The dodge moves at the player's movement speed, so from the start of each dodge, for 0.5 s or as long as it lasts,
-- movement speed is raised by 20 % per level (+60 % at level 3).
--
-- Built as data (no DLL), the Veil of Night pattern with a per-frame trigger:
--   * node: a Rebound clone with our own program; its config 168593383 carries the boost, 0.2 per level.
--   * program: every frame (`rvm`) isInState(Dodging = actor StateFlag 3, player). On the frame a dodge starts (the
--     flag was off the frame before): deadline = now + 0.5 s and, if not yet active, add the boost to Movement_Mod (the
--     attribute Veil of Night VERIFIED for movement speed; fresh scratch variables before every apply). A new dodge
--     inside the window only moves the deadline. Past the deadline and no longer Dodging: revert. Shutdown (respec, death, world exit): revert.
--   * Per frame on purpose: the boost has to cover the roll from its first frame. Cost: one native
--     call per frame per player owning the node.
-- VERIFIED in game: the dodge goes further; works with Strategic Maneuver, not with Blink (Blink
-- does not set Dodging; wanted: Blink is strong as is). Both stated in the tooltip.
-- Docs: docs/flameborn-skills/skills/quick-roll.md
local REBOUND = 2166505620
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local BOOST = 0.2                -- +20 % movement speed per level
local WINDOW_NS = 500000000      -- 0.5 s from the start of the dodge
-- The glider landing roll also sets Dodging and would be boosted. A program cannot see the dodge
-- INPUT (and Lua, which could, is too slow for a 0.5 s boost), so the program remembers the last frame spent
-- HangGliding (actor StateFlag 37) and ignores a roll that starts within this grace. Glider only (design):
-- landings from jumps or falls still boost.
local GLIDE_GRACE_NS = 300000000

local function change(native)
    return { "ecall", native, "$attr", "$op", "$store", "$sign", "$root", "_", "$val", site = "change" }
end

return {
    slug = "quick_roll",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 3,
        name = { En_Us = "Quick Roll" },
        description = { En_Us = "Each <b>dodge</b> carries you further: for <b>0.5</b> seconds after you start a dodge, you move <b>%k</b> faster.\n\nWorks with <b>Strategic Maneuver</b>. Does not work with <b>Blink</b>." },   -- \n\n: a blank line, as in vanilla texts (Blink Attack)
        per_level = { En_Us = "<b>+%k</b> movement speed during a dodge" },
        configs = { { config_id = 168593383, scale_factor = BOOST } },   -- 0.2 / 0.4 / 0.6
        program = {
            template = "9781b46d-d823-4d49-a488-1f9eb99623db",   -- struct template only (Silent Stride's / Rebound's)
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "dodging", "actor.StateFlag", u8 = 3 },        -- Dodging
                    { "was", "bool" },                               -- dodging on the previous frame
                    { "active", "bool" },                            -- 1 while the boost is applied
                    { "until", "Time" },                             -- deadline (ms on the stack)
                    { "window", "Time", ns = WINDOW_NS },
                    { "gliding", "actor.StateFlag", u8 = 37 },       -- HangGliding
                    { "lastglide", "Time" },                         -- last frame spent gliding (ms on the stack)
                    { "grace", "Time", ns = GLIDE_GRACE_NS },
                    { "attr", "AttributeReference", guid = MOVEMENT_MOD },
                    { "val", "float32", config = 168593383 },          -- the boost of the node's level
                    { "op", "impact_nodes.ValuesMathOperator" },     -- 0 = Add
                    { "store", "float32" },
                    { "sign", "bool" },
                },
                code = {
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    "loop:",
                    -- remember the last frame spent gliding (the glider landing roll sets Dodging too)
                    { "ecall", "isInState", "$gliding", "$root" }, { "brf", "noglide" },
                    { "ltime" }, { "gstore", "$lastglide" },
                    "noglide:",
                    { "ecall", "isInState", "$dodging", "$root" }, { "brf", "calm" },
                    { "gload", "$was" }, { "brt", "check" },          -- still the same dodge
                    { "iconst1" }, { "gstore", "$was" },
                    -- a roll that starts within GLIDE_GRACE of gliding is the glider landing: no boost
                    { "gload", "$lastglide" }, { "gload", "$grace" }, { "iadd" }, { "ltime" }, { "ileq" },
                    { "brf", "check" },                               -- lastglide + grace > now: skip
                    -- a dodge starts: (re)start the window
                    { "gload", "$window" }, { "ltime" }, { "iadd" }, { "gstore", "$until" },
                    { "gload", "$active" }, { "brt", "check" },
                    { "iconst0" }, { "gstore", "$store" }, { "iconst0" }, { "gstore", "$sign" },   -- fresh scratch
                    change("applyAttributeValue"), { "pop" },
                    { "iconst1" }, { "gstore", "$active" },
                    { "br", "check" },
                    "calm:",
                    { "iconst0" }, { "gstore", "$was" },
                    "check:",
                    { "gload", "$active" }, { "brf", "frame" },
                    -- still dodging: keep the boost past the window. Rolls chained without a visible gap in Dodging have no
                    -- new start, so the window alone would leave every second one unboosted
                    { "gload", "$was" }, { "brt", "frame" },
                    { "gload", "$until" }, { "ltime" }, { "ileq" }, { "brf", "frame" },   -- until <= now: expired
                    change("revertApplyAttributeValue"), { "pop" },
                    { "iconst0" }, { "gstore", "$active" },
                    "frame:",
                    { "rvm" },
                    { "br", "loop" },
                    { "halt" },
                },
                shutdown = {
                    { "gload", "$active" }, { "brf", "done" },
                    change("revertApplyAttributeValue"), { "pop" },
                    "done:",
                    { "halt" },
                },
            },
        },
    },
}
