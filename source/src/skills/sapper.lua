-- Sapper (Neutral node, 3 levels, 1 point each)
-- Explosive powder balls (T1/T3/T4) deal 12 % more damage to terrain per level: they dig 12 / 24 / 36 % harder. VERIFIED
-- (6 throws instead of 7).
-- Docs: docs/flameborn-skills/skills/sapper.md
--
-- Built as data (docs/flameborn-skills/skills/sapper.md; no DLL, no Lua at runtime):
--   * node: a Quick Charge clone (a 3-level passive, as Quickdraw), 1 point per level; config 168593383 = 0.12 per
--     level (the tooltip's %k; the node program tells the level by it).
--   * node program (lib/level_markers.lua): every second, the hidden marker of the current level on the player ("lvl1" / "lvl2" / "lvl3", 3 s), the
--     other two removed; shutdown (refund, death, world exit) removes all three.
--   * crater programs: 577a3e7e patched per tier and level: the terraform call (native 0x9aabd181) gets a plain
--     DamageTerraformingSetup: the program's own default (1666/1250/833/625/416, what vanilla digs with) x 1.12 / 1.24 / 1.36 (not the template's
--     config: the dig does not use it, VERIFIED).
--   * templates: each tier's crater (`Terraform_Explosion_TNT_T1/T3/T4`) copied three times, running those programs.
--   * the blast: Echoing Throwables' per-tier copy of 80a2448f (skills/echoing_throwables.lua) swaps the crater it spawns for
--     the copy of the highest marker on the player (lib/powder_blast.lua sapper_splice); no marker: the vanilla crater.
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): data only; no
-- Lua at runtime. An owner's node program renews one marker a second; each powder ball blast makes up to three hasBuff checks.
local powder = require("lib.powder_blast")
local markers = require("lib.level_markers")

local QUICK_CHARGE = 2150218293
local ARROW_CHARGE_DURATION_MOD = "cef2661a-eba1-47bb-839a-ac1588ad67d8"   -- Quick Charge's own attribute config (unused here)
local CRATER_PROGRAM = "577a3e7e-5431-4e4d-8127-b001ce24ed9e"   -- Terraform_Explosion_TNT_* (all three tiers)
local HANDLE = 4294901760

-- The baseline: the crater program's own DamageTerraformingSetup default, the same for all three tiers. Vanilla
-- digs with it, not with the templates' config (3000 .. 25): a test with very hard 250 (10 x the config) needed ~14
-- throws where vanilla needs 7, so vanilla ~ 2 x 250 (416 fits; docs/flameborn-skills/skills/sapper.md Log). Guarded: the patch is
-- refused if the program's default no longer reads this (set_data `expect` below).
local DIG_DEFAULT = { 1666, 1250, 833, 625, 416 }   -- soft, slightly hard, moderately hard, hard, very hard
local DIG_DEFAULT_HEX = "82060000e20400004103000071020000a0010000"   -- the same, as stored at data offset 20

local function craters()
    local list = {}
    for _, t in ipairs(powder.TIERS) do
        for l = 1, powder.SAPPER_LEVELS do
            -- the copy runs its own crater program (patches below); its config is not what the dig reads
            -- (docs/flameborn-skills/skills/sapper.md Open issue 0), so the copy changes nothing else.
            -- name -> GUID guid_for("sapper:crater_<tier>_l<level>:template") = powder.sapper_crater(tier, level)
            list[#list + 1] = { name = "crater_" .. t.tier .. "_l" .. l, source = t.crater, expect_name = t.crater_name,
                program_patch = "dig_" .. t.tier .. "_l" .. l }
        end
    end
    return list
end

-- (IDA, docs/mechanics/area-hits.md "Terrain damage"): the crater program 577a3e7e hands its
-- DamageTerraformingSetup (var 2, config-bound 2458828771) to the terraform native 0x9aabd181 at word 37. Our copy pushes a
-- plain variable with the program's own default (DIG_DEFAULT) x the level's factor instead.
local function le32(n)
    n = math.floor(n + 0.5)
    local out = {}
    for _ = 1, 4 do out[#out + 1] = string.format("%02x", n % 256); n = math.floor(n / 256) end
    return table.concat(out)
end
local function dig_patches()
    local list = {}
    for _, t in ipairs(powder.TIERS) do
        for l = 1, powder.SAPPER_LEVELS do
            local f = 1 + powder.SAPPER_PER_LEVEL * l
            local hex = ""
            for _, v in ipairs(DIG_DEFAULT) do hex = hex .. le32(v * f) end
            list[#list + 1] = {
                name = "dig_" .. t.tier .. "_l" .. l,
                source = CRATER_PROGRAM, expect_id = 1622686646, expect_words = 49,
                checks = {
                    { word = 36, value = 11 }, { word = 37, value = HANDLE + 2 },   -- iconst $DamageTerraformingSetup
                    { word = 43, value = 19 }, { word = 45, value = 0x9aabd181 },  -- ecall terraform
                },
                -- guard only (writes the same bytes): the default we scale must still be the program's own
                set_data = { { offset = 20, expect = DIG_DEFAULT_HEX, hex = DIG_DEFAULT_HEX } },
                vars = { { "dmg", "DamageTerraformingSetup", hex = hex } },
                replace = { { word = 37, value = "$dmg" } },
            }
        end
    end
    return list
end

return {
    slug = "sapper",
    node = {
        class = "Neutral",
        type = "PassiveSkill",
        clone_of = QUICK_CHARGE, clone_expect = "Quick Charge",
        cost = 1, max_level = 3,   -- 3 levels, 1 point per level (cost: balancing pass)
        name = { En_Us = "Sapper" },
        description = { En_Us = "<b>Explosive powder balls</b> (all three tiers) deal <b>%k</b> more damage to terrain." },
        per_level = { En_Us = "<b>+%k</b> terrain damage per level" },
        configs = {
            { config_id = 921759303, attribute = ARROW_CHARGE_DURATION_MOD },   -- Quick Charge's own config, kept (unused)
            markers.config(powder.SAPPER_PER_LEVEL),
        },
        program = markers.program(powder.SAPPER_PER_LEVEL),
        patches = dig_patches(),   -- built before the templates (build/apply.lua)
        templates = craters(),
        extra_buffs = markers.buffs("Sapper"),
    },
}
