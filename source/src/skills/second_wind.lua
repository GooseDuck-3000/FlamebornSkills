-- Second Wind (Neutral node)
-- When a hit drops you below 20 % Health, you instantly spend your Stamina and Mana down to 20 % of their maximum (a
-- dodge left) and regain HEAL_PER_POINT Health for each point spent (3; balancing pass). Then it cannot trigger again for 3 minutes (a visible debuff, like the wolf's summon cooldown).
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): everything runs in the
-- node program, per frame, at the event (hits taken, as Momentum detects them: VERIFIED there); no Lua, no DLL; a node
-- that is not bought runs nothing.
--
-- The program, every frame:
--   1. this frame's hits with targetRootEntity = player and healthChange ~= 0 (forEachHitEvent slots 16 / 21, as
--      Momentum) -> "hit within the last second" (a window: the health change and the event need not land in the
--      same frame);
--   2. within that window, without the cooldown debuff, alive (Health > 0) and Health x 5 < Health_Max (below 20 %):
--      Stamina + Mana fetched; nothing to spend -> nothing happens (no cooldown wasted);
--   3. Stamina and Mana - everything above 1/5 of their max (changeAttributeValue Sub), Health + sum x HEAL_PER_POINT (Add; the game caps it at
--      max, ASSUMED), the 3 min cooldown debuff and a 4 s "Second Wind" buff (the visible cue).
-- Limit: a hit that kills from above 20 % cannot be caught (the program sees it after the damage); that would need the
-- DLL before the damage (applyDamage), out of scope for now.
-- Attributes (docs/data/attributes.md, real GUIDs): Health 2394442133, Health_Max 3699595454, Stamina 79080075,
-- Mana 1789024078; all integers (Stamina VERIFIED Barbarian Shout, Health VERIFIED Mend Pet).
local REBOUND = 2166505620
local BLOOD_MAGIC_COOLDOWN_BUFF = 3284170290
local PLAIN_BUFF = 3819962759
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local HEALTH = "61f22138-a061-4b3f-a15e-35953e731112"
local HEALTH_MAX = "f774bdd4-13a8-4f62-a33e-9630f601b285"
local STAMINA = "0a0eabad-6094-4ba2-8dc5-614d500d0a34"
local MANA = "9f15218b-a7d4-4589-8de1-d5ab745bf51a"
local STAMINA_MAX = "15ce3c3b-155a-4f33-926e-4466a3710eb0"
local MANA_MAX = "5954c341-2e04-411a-967b-f45d181d2833"

local HEAL_PER_POINT = 3               -- balancing pass
local THRESHOLD_DIV = 5                -- below 1/5 = 20 % of max Health
local KEEP_DIV = 5                     -- leave 1/5 = 20 % of max Stamina and Mana (a dodge left)
local SEC = 1000000000
local COOLDOWN_NS = 180 * SEC          -- 3 minutes
local WINDOW_NS = 1 * SEC              -- "a hit within the last second"
local CUE_NS = 4 * SEC

-- Indicator-only buff record (values 0), as the wolf's markers and Momentum's tiers.
local function indicator(name, text, description, base, slot, lifetime_ns)
    return {
        name = name, name_text = text, description = description,
        base_id = base, slot = slot, lifetime_ns = lifetime_ns,
        hidden = false, hide_duration = false,
        impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
        configs = {
            { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
            { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
        },
    }
end
local cooldown = indicator("cooldown", "Cooldown: Second Wind", "Second Wind can trigger again when this ends.",
    BLOOD_MAGIC_COOLDOWN_BUFF, "Debuff", COOLDOWN_NS)
cooldown.saved, cooldown.despawn_on_death = true, false   -- kept in the save and through death (as the wolf cooldown)
local cue = indicator("proc", "Second Wind", "You caught your second wind.", PLAIN_BUFF, "Buff", CUE_NS)
cue.saved = false

-- forEachHitEvent with the slots we read (25 arguments; the rest unconnected), as Momentum
local function hit_event()
    local slots = { [16] = "$troot", [17] = "$tent", [21] = "$hp", [23] = "$hidx", [24] = "$htick" }
    local args = { "ecall", "forEachHitEvent" }
    for i = 0, 24 do args[#args + 1] = slots[i] or "_" end
    return args
end

return {
    slug = "second_wind",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 2, max_level = 0,
        name = { En_Us = "Second Wind" },
        description = { En_Us = "When a hit drops you below <b>20%%</b> Health, you instantly spend your "
            .. "<b>Stamina</b> and <b>Mana</b> down to <b>20%%</b> and regain <b>" .. HEAL_PER_POINT .. " Health</b> for each point spent."
            .. "\n\n<b>Cooldown:</b> 3 minutes." },
        extra_buffs = { cooldown, cue },
        program = {
            template = PROGRAM_STRUCT,
            source = {
                vars = {
                    { "root", "ecs.EntityId" },
                    { "troot", "ecs.EntityId" }, { "tent", "ecs.EntityId" },
                    { "hp", "sint32" },
                    { "hidx", "uint32" }, { "htick", "uint32" },
                    { "until", "Time" },
                    { "window", "Time", ns = WINDOW_NS },
                    { "hattr", "AttributeReference", guid = HEALTH },
                    { "hmaxattr", "AttributeReference", guid = HEALTH_MAX },
                    { "sattr", "AttributeReference", guid = STAMINA },
                    { "mattr", "AttributeReference", guid = MANA },
                    { "h", "sint32" }, { "hmax", "sint32" }, { "st", "sint32" }, { "mn", "sint32" },
                    { "sum", "sint32" }, { "heal", "sint32" },
                    { "smaxattr", "AttributeReference", guid = STAMINA_MAX },
                    { "mmaxattr", "AttributeReference", guid = MANA_MAX },
                    { "smax", "sint32" }, { "mmax", "sint32" },
                    { "per", "sint32", u32 = HEAL_PER_POINT },
                    { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },   -- Add
                    { "subop", "impact_nodes.ValuesMathOperator", u8 = 1 },   -- Sub
                    { "scr1", "sint32" }, { "scr2", "sint32" }, { "scr3", "sint32" },
                    { "cd", "BuffTypeReference", guid = "buff:cooldown" },
                    { "cdlife", "Time", ns = COOLDOWN_NS },
                    { "cue", "BuffTypeReference", guid = "buff:proc" },
                    { "cuelife", "Time", ns = CUE_NS },
                },
                code = {
                    "frame:",
                    { "ecall", "getRoot", "$root" }, { "pop" },
                    -- 1. hits on the player this frame that cost health
                    { "iconst0" }, { "gstore", "$hidx" },
                    "hnext:",
                    hit_event(), { "brf", "check" },
                    { "ecall", "isSameEntity", "$troot", "$root" }, { "brf", "hnext" },
                    { "ecall", "isSameEntity", "$tent", "$root" }, { "brf", "hnext" },   -- the companion was hit, not the player
                    { "gload", "$hp" }, { "iconst0" }, { "ieq" }, { "brt", "hnext" },   -- no health lost
                    { "ltime" }, { "gload", "$window" }, { "iadd" }, { "gstore", "$until" },
                    { "br", "hnext" },
                    -- 2. within the window, no cooldown, alive, below 20 %
                    "check:",
                    { "ltime" }, { "gload", "$until" }, { "ileq" }, { "brf", "idle" },     -- now <= until
                    { "ecall", "hasBuff", "$cd", "$root" }, { "brt", "idle" },
                    { "ecall", "fetchAttribute", "$h", "$hattr", "$root" }, { "pop" },
                    { "gload", "$h" }, { "iconst0" }, { "ileq" }, { "brt", "idle" },        -- dead
                    { "ecall", "fetchAttribute", "$hmax", "$hmaxattr", "$root" }, { "pop" },
                    { "gload", "$h" }, { "iconst", THRESHOLD_DIV }, { "imul" },
                    { "gload", "$hmax" }, { "ilt" }, { "brf", "idle" },                     -- h x 5 < max
                    -- spend only what is above 1/5 of each maximum (st, mn = the amounts spent, never < 0)
                    { "ecall", "fetchAttribute", "$st", "$sattr", "$root" }, { "pop" },
                    { "ecall", "fetchAttribute", "$smax", "$smaxattr", "$root" }, { "pop" },
                    { "gload", "$st" }, { "gload", "$smax" }, { "iconst", KEEP_DIV }, { "idiv" }, { "isub" },
                    { "gstore", "$st" },
                    { "gload", "$st" }, { "iconst0" }, { "ilt" }, { "brf", "st_ok" },
                    { "iconst0" }, { "gstore", "$st" },
                    "st_ok:",
                    { "ecall", "fetchAttribute", "$mn", "$mattr", "$root" }, { "pop" },
                    { "ecall", "fetchAttribute", "$mmax", "$mmaxattr", "$root" }, { "pop" },
                    { "gload", "$mn" }, { "gload", "$mmax" }, { "iconst", KEEP_DIV }, { "idiv" }, { "isub" },
                    { "gstore", "$mn" },
                    { "gload", "$mn" }, { "iconst0" }, { "ilt" }, { "brf", "mn_ok" },
                    { "iconst0" }, { "gstore", "$mn" },
                    "mn_ok:",
                    { "gload", "$st" }, { "gload", "$mn" }, { "iadd" }, { "gstore", "$sum" },
                    { "gload", "$sum" }, { "iconst0" }, { "ileq" }, { "brt", "idle" },      -- nothing to spend
                    -- 3. spend, heal, cooldown, cue
                    { "ecall", "changeAttributeValue", "$sattr", "$subop", "$scr1", "$root", "_", "$st" }, { "pop" },
                    { "ecall", "changeAttributeValue", "$mattr", "$subop", "$scr2", "$root", "_", "$mn" }, { "pop" },
                    { "gload", "$sum" }, { "gload", "$per" }, { "imul" }, { "gstore", "$heal" },
                    { "ecall", "changeAttributeValue", "$hattr", "$addop", "$scr3", "$root", "_", "$heal" }, { "pop" },
                    { "ecall", "applyBuff", "$cd", "$root", "_", "_", "$cdlife" }, { "pop" },
                    { "ecall", "applyBuff", "$cue", "$root", "_", "_", "$cuelife" }, { "pop" },
                    { "iconst0" }, { "gstore", "$until" },
                    "idle:",
                    { "rvm" },
                    { "br", "frame" },
                    { "halt" },
                },
                shutdown = { { "halt" } },
            },
        },
    },
}
