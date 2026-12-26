-- The shared Skill key (setting "skill_key", default G): one key for several skills; the context decides which one
-- runs:
--   * sitting                                  -> Smithing (ingame/smithing.lua)
--   * standing, a two-handed weapon in hand    -> Barbarian Shout (ingame/shout.lua)
--   * standing, a bow in hand                  -> Wolf Companion summon / recall (ingame/wolf.lua)
--   * standing, a wand or staff in hand         -> Begone!'s vanilla punch (ingame/begone_g.lua)
-- More skills add a context here. Each skill checks its own node, cooldown buff etc. A held key repeats every update
-- (VERIFIED with the probe); each skill guards against repeats with its cooldown buff / running state.
-- Shared helpers for the skills: node ownership, sitting, the player's InventorySetup link (how the DLL recognises
-- the player), buffs on the player, the held item.
local log = require("lib.log")
local ids = require("lib.ids")
local items = require("ingame.items")
local native = require("native.bridge")
local tree_check = require("ingame.tree_check")

local M = {}

local LEVEL_UNIT = 32
local BOW = { family = "weapon", kinds = { "Bow" } }   -- Wolf Companion context
local CASTER = { family = "weapon", kinds = { "Wand", "Staff" } }   -- Begone! context
local function num(x) return tonumber(tostring(x)) end
M.num = num

local node_ids = {}
local function node_id(slug)
    local id = node_ids[slug]
    if not id then
        -- id_guid nodes (Smithing) use the hash of their GUID, others fnv1a("bs:node:" .. slug): lib/ids decides.
        id = tonumber(ids.node(slug))
        node_ids[slug] = id
    end
    return id
end

function M.owned(player, slug)
    if not tree_check.allowed(slug) then return false end   -- node the game cannot handle right now (tree_check.lua)
    local skills = runtime.ecs.read(player, "keen::ecs::UnlockedSkillNodes")
    if not skills or not skills.initialized then return false end
    local want = node_id(slug)
    for i, node in ipairs(skills.knownSkillNodes) do
        if num(node.value) == want then return (num(skills.unlockLevel[i].value) or 0) >= LEVEL_UNIT end
    end
    return false
end

-- The level of one of our nodes (0 = not bought; nodes without levels: 1 once bought), e.g. Aerobatics.
function M.level(player, slug)
    if not tree_check.allowed(slug) then return 0 end
    local skills = runtime.ecs.read(player, "keen::ecs::UnlockedSkillNodes")
    if not skills or not skills.initialized then return 0 end
    local want = node_id(slug)
    for i, node in ipairs(skills.knownSkillNodes) do
        if num(node.value) == want then return math.floor((num(skills.unlockLevel[i].value) or 0) / LEVEL_UNIT) end
    end
    return 0
end

-- Several nodes from ONE UnlockedSkillNodes read (a first building block of the single snapshot,
-- docs/mechanics/core-architecture.md#performance-design). Returns { [slug] = true/false }.
function M.owned_many(player, slugs)
    local out, want = {}, {}
    for _, slug in ipairs(slugs) do
        out[slug] = false
        if tree_check.allowed(slug) then want[node_id(slug)] = slug end
    end
    local skills = runtime.ecs.read(player, "keen::ecs::UnlockedSkillNodes")
    if not skills or not skills.initialized then return out end
    for i, node in ipairs(skills.knownSkillNodes) do
        local slug = want[num(node.value)]
        if slug then out[slug] = (num(skills.unlockLevel[i].value) or 0) >= LEVEL_UNIT end
    end
    return out
end

-- Whether a VANILLA node (by its id) is bought (Begone! on G). Vanilla nodes have no levels here: any unlock counts.
function M.owned_vanilla(player, node_id)
    local skills = runtime.ecs.read(player, "keen::ecs::UnlockedSkillNodes")
    if not skills or not skills.initialized then return false end
    for i, node in ipairs(skills.knownSkillNodes) do
        if num(node.value) == node_id then return (num(skills.unlockLevel[i].value) or 0) > 0 end
    end
    return false
end

-- VERIFIED with the probe: while sitting, "Sitting" is in NetworkActor.setStateMask (not in currentState).
function M.sitting(player)
    local na = runtime.ecs.read(player, "keen::ecs::NetworkActor")
    if not na then return false end
    local found = false
    pcall(function()
        for _, name in pairs(na.setStateMask) do if name == "Sitting" then found = true end end
    end)
    return found
end

-- The player's first InventorySetup link: the DLL recognises the player's entity by it.
function M.player_link(player)
    local inv = runtime.ecs.read(player, "keen::ecs::InventorySetup")
    if not inv then return nil end
    local ok, id = pcall(function() return num(inv.linksEntities[1].id) end)
    if ok and id and id > 0 then return id end
    return nil
end

-- Whether any of several buffs (a set: { [id] = true }) is on the player, in one BuffContainer read (e.g.
-- Versatile Combatant's primers).
function M.has_any_buff(player, id_set)
    local bc = runtime.ecs.read(player, "keen::ecs::BuffContainer")
    if not bc then return false end
    local found = false
    for _, field in ipairs({ "genericDebuffs", "genericBuffs" }) do
        pcall(function()
            for _, b in ipairs(bc[field]) do
                if id_set[num(b.typeId.value)] then found = true end
            end
        end)
        if found then return true end
    end
    return false
end

-- Whether a buff (by id) is on the player (Debuff-slot buffs are in genericDebuffs).
function M.has_buff(player, buff_id)
    local bc = runtime.ecs.read(player, "keen::ecs::BuffContainer")
    if not bc then return false end
    local found = false
    for _, field in ipairs({ "genericDebuffs", "genericBuffs" }) do
        pcall(function()
            for _, b in ipairs(bc[field]) do
                if num(b.typeId.value) == buff_id then found = true end
            end
        end)
        if found then return true end
    end
    return false
end

-- Technical name of the item in hand (Equipment.equipmentImpacts[1], VERIFIED for Focus Gain), or nil.
function M.held_item(player)
    local idx = items.step()
    if not idx then return nil end
    local eq = runtime.ecs.read(player, "keen::ecs::Equipment")
    if not eq then return nil end
    local name
    pcall(function()
        local id = num(eq.equipmentImpacts[1].itemInstance.itemId.value)
        name = id and id ~= 0 and idx.byid[id] or nil
    end)
    return name
end

function M.dev() return shroudforge.settings.get("load_test_ops", false) == true end

local status_logged
local extra_set
local key_was_down = false
function M.update()
    if runtime.world.session_id() == 0 then return end
    if not native.available("core") then
        if not status_logged then status_logged = true; log.info("skills: native DLL unavailable (" ..
            native.reason("core") .. "); the Skill key does nothing") end
        return
    end
    local players = runtime.ecs.query("keen::ecs::PlayerInput")
    if not players or #players ~= 1 then return end
    local player = players[1]
    local smithing = require("ingame.smithing")
    local shout = require("ingame.shout")
    local wolf = require("ingame.wolf")
    smithing.tick(player, M)   -- a running repair (cancelled when standing up)
    shout.tick(player, M)
    wolf.tick(player, M)
    local okb, errb = pcall(require("ingame.bard").tick, player, M)
    if not okb and tostring(errb) ~= M.bard_err then
        M.bard_err = tostring(errb)
        log.err("bard: " .. M.bard_err)
    end
    -- (Consecrated Ground needs nothing here: skills/consecrated_parry.lua catches the parry in its node program.)
    -- Per-player attack speed: Momentum + Indomitable -> one bonus for the DLL's follow-up slots.
    -- (Never shared sequence edits.) Isolated: an error
    -- there must not cost the Skill key.
    local okm, errm = pcall(require("ingame.attack_speed").tick, player, M)
    if not okm and tostring(errm) ~= M.momentum_err then
        M.momentum_err = tostring(errm)   -- once per distinct error, not every 250 ms
        log.err("attack speed: " .. M.momentum_err)
    end
    -- Hit observer switch (Cleave; log only). Isolated like Momentum's tick.
    local okh, errh = pcall(require("ingame.hit_log").tick, player, M)
    if not okh and tostring(errh) ~= M.hit_log_err then
        M.hit_log_err = tostring(errh)
        log.err("hit log: " .. M.hit_log_err)
    end
    -- Cleave: node state and the nearby-enemy list for the DLL. Isolated like Momentum's tick.
    local okc, errc = pcall(require("ingame.cleave").tick, player, M)
    if not okc and tostring(errc) ~= M.cleave_err then
        M.cleave_err = tostring(errc)
        log.err("cleave: " .. M.cleave_err)
    end
    -- Maim test diagnostics (only with "Load test skills"; read-only).
    local okd, errd = pcall(require("ingame.maim_debug").tick, player, M)
    if not okd and tostring(errd) ~= M.maim_debug_err then
        M.maim_debug_err = tostring(errd)
        log.err("maim debug: " .. M.maim_debug_err)
    end
    -- Kick launch height: ownership -> the DLL's launch sequence swap. Isolated.
    local okl, errl = pcall(require("ingame.kick_launch").tick, player, M)
    if not okl and tostring(errl) ~= M.kick_launch_err then
        M.kick_launch_err = tostring(errl)
        log.err("kick launch: " .. M.kick_launch_err)
    end
    -- Begone! on G: disarms the DLL's emote swap after a press. Isolated.
    local okg2, errg2 = pcall(require("ingame.begone_g").tick, player, M)
    if not okg2 and tostring(errg2) ~= M.begone_g_err then
        M.begone_g_err = tostring(errg2)
        log.err("begone g: " .. M.begone_g_err)
    end
    -- Sunder test diagnostics (only with "Load test skills"; read-only).
    -- (Debug: Vanish press/watch and the stealth watch: parked, their modules deleted (git 520fc7b);
    -- docs/mechanics/aggro-threat-focus.md.)
    -- Fortified nodes: owned mask + current action class for the DLL stagger hook. Isolated.
    local okf, errf = pcall(require("ingame.fortify").tick, player, M)
    if not okf and tostring(errf) ~= M.fortify_err then
        M.fortify_err = tostring(errf)
        log.err("fortify: " .. M.fortify_err)
    end
    -- Concentration (slug persistent_caster): ownership + player id to the DLL on change (the DLL keeps the progress). Isolated.
    local okp, errp = pcall(require("ingame.persistent_caster").tick, player, M)
    if not okp and tostring(errp) ~= M.persistent_err then
        M.persistent_err = tostring(errp)
        log.err("concentration: " .. M.persistent_err)
    end
    -- Far Shot: ownership + player id + factor to the DLL on change (the DLL scales each arrow's launch velocity). Isolated.
    local oka, erra = pcall(require("ingame.far_shot").tick, player, M)
    if not oka and tostring(erra) ~= M.far_shot_err then
        M.far_shot_err = tostring(erra)
        log.err("far shot: " .. M.far_shot_err)
    end
    -- Long Throw: level + player id + factor to far_shot.cpp on change (scales Explosive Powder Ball T1/T3/T4 velocity). Isolated.
    local oklt, errlt = pcall(require("ingame.long_throw").tick, player, M)
    if not oklt and tostring(errlt) ~= M.long_throw_err then
        M.long_throw_err = tostring(errlt)
        log.err("long throw: " .. M.long_throw_err)
    end
    -- Tree badges: live toggle for hiding 0/3..3/3 skill node badges when zoomed out beyond vanilla's farthest zoom. Isolated.
    local oktb, errtb = pcall(require("ingame.tree_badges").tick)
    if not oktb and tostring(errtb) ~= M.tree_badges_err then
        M.tree_badges_err = tostring(errtb)
        log.err("tree badges: " .. M.tree_badges_err)
    end
    -- Wandweaving: ownership + player id + scale to the DLL on change (the DLL shortens the wand Fire state). Isolated.
    local okw, errw = pcall(require("ingame.wandweaving").tick, player, M)
    if not okw and tostring(errw) ~= M.wand_fire_err then
        M.wand_fire_err = tostring(errw)
        log.err("wandweaving: " .. M.wand_fire_err)
    end
    -- Steady Aim: the held-aim timer; applies the tier buff the node program turns into bow damage. Isolated.
    local oks, errs = pcall(require("ingame.steady_aim").tick, player, M)
    if not oks and tostring(errs) ~= M.steady_aim_err then
        M.steady_aim_err = tostring(errs)
        log.err("steady aim: " .. M.steady_aim_err)
    end
    -- Aerobatics (slug glider_turn): level as a factor + player id to the DLL on change (the DLL scales the glider's turn rates). Isolated.
    local okt, errt = pcall(require("ingame.glider_turn").tick, player, M)
    if not okt and tostring(errt) ~= M.glider_turn_err then
        M.glider_turn_err = tostring(errt)
        log.err("aerobatics: " .. M.glider_turn_err)
    end
    -- DLL debug logging switch (setting dll_debug): channel mask + player id to the DLL on change. Isolated.
    local okg, errg = pcall(require("ingame.dll_debug").tick, player)
    if not okg and tostring(errg) ~= M.dll_debug_err then
        M.dll_debug_err = tostring(errg)
        log.err("dll debug: " .. M.dll_debug_err)
    end
    local oks, errs = pcall(require("ingame.sunder_debug").tick, player, M)
    if not oks and tostring(errs) ~= M.sunder_debug_err then
        M.sunder_debug_err = tostring(errs)
        log.err("sunder debug: " .. M.sunder_debug_err)
    end

    local input = shroudforge.input
    -- ShroudForge matches the trigger key plus EXACT modifiers (hotkeys/observe_keyboard.rs modifiers_match):
    -- holding Ctrl (dodge), Alt or Shift blocked G (seen in a test). Allow them as extra modifiers.
    if not extra_set and input and input.set_keybind_extra_modifiers then
        extra_set = true
        local ok, err = pcall(input.set_keybind_extra_modifiers, "skill_key", "Ctrl+Alt+Shift")
        if not ok then log.err("skills: extra modifiers not set: " .. tostring(err)) end
    end
    local pressed = input and input.was_keybind_pressed and input.was_keybind_pressed("skill_key")
    -- Fallback (seen in a test: with W held, was_keybind_pressed never reported G): our own rising edge of
    -- is_keybind_down between updates.
    local down = input and input.is_keybind_down and input.is_keybind_down("skill_key") or false
    local edge = down and not key_was_down
    key_was_down = down
    local route = pressed and "pressed" or (edge and "down-edge" or nil)
    if not route then return end
    if M.dev() then log.info("skills: Skill key pressed (" .. (M.sitting(player) and "sitting" or "standing") ..
        ", via " .. route .. ")") end
    if M.sitting(player) then
        smithing.press(player, M)
    else
        local held = M.held_item(player)
        if held and items.matches(held, BOW) then
            wolf.press(player, M, held)
        elseif held and items.matches(held, CASTER) then
            local okp, errp = pcall(require("ingame.begone_g").press, player, M, held)
            if not okp then log.err("begone g: " .. tostring(errp)) end
        else
            shout.press(player, M)
        end
    end
end

return M
