-- PREGAME: make Poison Spitter plants targetable by companions (docs/flameborn-skills/neon-research.md thread 8,
-- docs/flameborn-skills/skills/wolf-companion.md issue 15).
--
-- In enemy_combat_targets (build 27234833, 0x140383050), all three target-insertion paths (spatial sensor scan,
-- incoming hits, and threat/callout events) run the same validator (0x140381420):
--   1. Hard faction blacklist (0x14038146B / 0x1403833CC): unconditionally rejects Environment (0), HitAll (1), and
--      HitOthers (9), even on direct hits.
--   2. Hostility check (0x140EC3E00): PlayerAlly (11) is hostile to Fogger (2) (and HitOthers, if it reached here).
--   3. ServerTarget.canBeTargetedByNonPlayers: must be true (all 10 spitter templates already have true + MovementSensor,
--      VERIFIED in the startup log).
--
-- The placed Poison Spitter templates (*_hookPtE and Enemy_Plant_Spitter_Fog_Stare) have Faction = HitOthers (9), so
-- enemy_combat_targets rejected them on every path. Switching their faction from HitOthers to Fogger (matching the
-- other 6 Enemy_Plant_Spitter_Fog* templates) lets companions target and attack them with zero DLL hooks.
-- In-place edit on the vanilla templates (the world spawns them by GUID;
-- every startup begins from vanilla data, so ENABLE = false retires it cleanly).
local log = require("lib.log")

local M = {}

local ENABLE = true
local TEMPLATE_TYPE = "keen::ecs::TemplateResource"
local COMP_FACTION = "keen::ecs::Faction"
local TARGET_FACTION = "Fogger"

-- All 4 HitOthers (9) spitter templates from dumper enemy_stats.jsonl (game build 27234833).
local HIT_OTHERS_SPITTERS = {
    "7b69057f-272c-4a22-adcb-5ff4b2244ac1",   -- Enemy_Plant_Spitter_hookPtE
    "4932e495-d4b3-4aae-8266-bc395c8a2b78",   -- Enemy_Plant_Spitter_Size_L_hookPtE
    "7a8a826d-c50d-4e8c-9643-ae04268c8e6c",   -- Enemy_Plant_Spitter_Size_S_hookPtE
    "9e9a55a1-5912-4f00-90d5-235e54ea60a0",   -- Enemy_Plant_Spitter_Fog_Stare
}

local function find(components, type_name)
    for _, c in ipairs(components) do
        if tostring(c.type) == type_name then return c end
    end
    return nil
end

function M.run()
    if not ENABLE then return end
    local updated, skipped, missing, failed = 0, 0, 0, 0
    for _, guid in ipairs(HIT_OTHERS_SPITTERS) do
        local okg, tpl = pcall(game.assets.get_resource, guid, TEMPLATE_TYPE)
        if not okg or not tpl then
            missing = missing + 1
            log.err("spitter targets: template " .. guid .. " not found")
        else
            local okc, err = pcall(function()
                local d = tpl.data
                local name = tostring(d.name)
                local fac_c = find(d.components, COMP_FACTION)
                if not fac_c then
                    skipped = skipped + 1
                    log.info("spitter targets: " .. name .. " has no Faction; skipped")
                    return
                end
                local before = tostring(fac_c.value.faction)
                if before ~= "HitOthers" and before ~= "9" then
                    skipped = skipped + 1
                    log.info("spitter targets: " .. name .. " faction is " .. before .. " (not HitOthers); skipped")
                    return
                end
                -- Component values are copies: read, set leaf, write back to c.value, then tpl.data.
                local v = fac_c.value
                v.faction = TARGET_FACTION
                fac_c.value = v
                tpl.data = d
                updated = updated + 1
                local vd = game.assets.get_resource(guid, TEMPLATE_TYPE).data
                local vfac = find(vd.components, COMP_FACTION)
                log.info(string.format("spitter targets: %s | faction %s -> %s (verified: %s)",
                    name, before, TARGET_FACTION, vfac and tostring(vfac.value.faction) or "none"))
            end)
            if not okc then
                failed = failed + 1
                log.err("spitter targets: " .. guid .. ": " .. tostring(err))
            end
        end
        collectgarbage("collect")
    end
    collectgarbage("collect")
    log.info(string.format("spitter targets: done (%d updated, %d skipped, %d missing, %d failed)",
        updated, skipped, missing, failed))
end

return M
