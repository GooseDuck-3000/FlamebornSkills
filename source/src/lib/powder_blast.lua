-- PREGAME data: the explosive powder balls' blasts (TNT T1/T3/T4), shared by Echoing Throwables (skills/echoing_throwables.lua,
-- which owns the blast patch: one copy of the generic explosion 80a2448f per tier, retargeted onto that tier's blast template)
-- and Sapper (skills/sapper.lua: the scaled crater copies and the level markers).
--
-- Each blast spawns its crater (`Terraform_Explosion_TNT_T*`, program 577a3e7e) at words 46-68 of 80a2448f: word 54 pushes
-- `$37` SpawnTemplate_Pre (config 4138173901, the crater) for spawnEntity at 65 (disassembly; breakImpactHierarchy 1,
-- so the crater is its own root). The crater program's DamageTerraformingSetup decides the dig; vanilla digs with the program's
-- own default, not the template's config (VERIFIED in a test; docs/mechanics/area-hits.md "Terrain damage"). Sapper copies each
-- tier's crater three times running patched programs (skills/sapper.lua), and M.sapper_splice (before word 54) pushes the
-- copy for the player's Sapper level instead of `$37` (the blast's root $#29 is the player: VERIFIED by Echoing Throwables'
-- IsSkillUnlocked check). Without a level marker the vanilla crater.
local ids = require("lib.ids")

local M = {}

M.TIERS = {
    { tier = "t1", blast = "3ed869e3-c65b-4751-98da-4ce3c6242bac", blast_name = "Explosion_Player_Tool_TNT_T1",
      crater = "1ddb5ab5-d732-4fe3-94dd-30ffbd51c14c", crater_name = "Terraform_Explosion_TNT_T1" },
    { tier = "t3", blast = "93ee028c-2fa7-4d31-bfc6-1e7b5ef4ac70", blast_name = "Explosion_Player_Tool_TNT_T3",
      crater = "4581dbe8-c841-4666-a6b8-6d9164be1b5f", crater_name = "Terraform_Explosion_TNT_T3" },
    { tier = "t4", blast = "9a216c97-1d52-4163-aee4-cb3eff129a50", blast_name = "Explosion_Player_Tool_TNT_T4",
      crater = "6fe67239-0513-4c0a-b53e-ce4a992e4b9a", crater_name = "Terraform_Explosion_TNT_T4" },
}

-- Sapper: +12 % terrain damage per level, 3 levels
M.SAPPER_LEVELS = 3
M.SAPPER_PER_LEVEL = 0.12
function M.sapper_marker(level) return require("lib.level_markers").guid("sapper", level) end
function M.sapper_crater(tier, level) return ids.guid_for("sapper:crater_" .. tier .. "_l" .. level .. ":template") end

-- vars for one tier's copy
function M.sapper_vars(t)
    local v = {}
    for l = 1, M.SAPPER_LEVELS do
        v[#v + 1] = { "sp_m" .. l, "BuffTypeReference", guid = M.sapper_marker(l) }
        v[#v + 1] = { "sp_c" .. l, "ecs.TemplateReference", guid = M.sapper_crater(t.tier, l) }
    end
    return v
end

-- replaces word 54-55 (`iconst $SpawnTemplate_Pre`, the whole instruction: splice `at = 54, remove = 2`): the highest level
-- marker on the player pushes its crater copy; no marker pushes the vanilla crater (`$#37`) as before
function M.sapper_splice()
    local c = {}
    for l = M.SAPPER_LEVELS, 1, -1 do
        c[#c + 1] = { "ecall", "hasBuff", "$sp_m" .. l, "$#29" }; c[#c + 1] = { "brt", "sp_l" .. l }
    end
    c[#c + 1] = { "iconst", "$#37" }
    c[#c + 1] = { "br", "sp_done" }
    for l = M.SAPPER_LEVELS, 1, -1 do
        c[#c + 1] = "sp_l" .. l .. ":"
        c[#c + 1] = { "iconst", "$sp_c" .. l }
        if l > 1 then c[#c + 1] = { "br", "sp_done" } end
    end
    c[#c + 1] = "sp_done:"
    return c
end

return M
