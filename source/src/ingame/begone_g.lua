-- Begone! on the Skill key.
-- Docs: docs/flameborn-skills/skills/v-begone.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): nothing
-- runs until the key is pressed; then one owned check, one DLL arm, one emote request; then one DLL read per update until the punch went out (at most ~1.5 s).
--
-- The shared Skill key's context "standing, a wand or staff in hand" (ingame/hotkey.lua): if Begone! (vanilla node
-- 3408936759) is owned, the player throws the vanilla unarmed punch, the fists' first combo step 06cb777d (its Begone
-- effects are gated on the Begone node in the vanilla data, so the magic punch and its Mana are the game's own). How: the
-- DLL arms its sequence swap (native/src/emote_swap.cpp: a request for the beckon emote's sequence becomes a request for
-- 06cb777d), then plays the beckon emote through skills.emote (as Wolf Companion's "come here"). The next update reads the
-- swap count (and disarms): 0 = the game took no emote yet, so it is sent again (press buffer below).
local log = require("lib.log")
local ids = require("lib.ids")
local native = require("native.bridge")

local M = {}

local BEGONE = 3408936759
local EMOTE_BECKON = 3591134147         -- keen::EmoteResource entry "%k beckons someone"
local BECKON_SEQUENCE = 1660884023      -- its actionSequence (devscan, docs/flameborn-skills/skills/log/wolf-companion.md)
-- our copy of the fists' jab 06cb777d cut to 0.75 s (skills/v_begone.lua; sequences.copy key "<slug>:<name>:sequence"),
-- so the next G punch can start sooner (the vanilla sequence lasts 1.68 s)
local PUNCH = ids.guid_for("v_begone:punch:sequence")
-- Press buffer: the game ignores an emote while the player is still in an action or a hit reaction (log: about every
-- other press "0 request(s) swapped", right after the previous punch or a hit on the player). A press stays pending: each update the
-- swap count is read (disarm returns it, then re-armed) and, while 0, the emote is sent again, up to SENDS times (~1.5 s).
local SENDS = 6
local GUARD_UPDATES = 1                 -- after a punch went out: one update before the next press counts (key repeat)

-- Unarmed punches get the 50 Mana check (vanilla bug V8): while Begone! is owned the DLL
-- plays our copies of the two fists combo steps (skills/v_begone.lua `fists1` / `fists2`: the 50 Mana check, the effects at 50)
-- in place of the vanilla ones (emote_swap.redirect slots 1 and 2); cleared when it is not. One owned check a second.
local FISTS = {
    { from = "06cb777d-8ee2-4e2c-bb2b-c5626cc01b9e", to = ids.guid_for("v_begone:fists1:sequence") },
    { from = "ff6e0695-da01-4d82-80e9-fecbdf7c22f2", to = ids.guid_for("v_begone:fists2:sequence") },
}
local OWNED_EVERY = 4
local refused                            -- the last DLL refusal logged (swap or redirect)
local tick_count, redirected = 0, nil   -- redirected: true / false as last sent, nil = not sent yet

local function seq_id(guid) return (math.tointeger or math.floor)(tonumber(ids.guid_hash(guid))) end

local function set_redirects(on, h)
    for slot, f in ipairs(FISTS) do
        local ok, why = native.call("emote_swap.redirect", slot, on and seq_id(f.from) or 0, on and seq_id(f.to) or 0)
        if not ok then
            if tostring(why) ~= refused then
                refused = tostring(why)
                log.err("begone g: DLL refused the fists redirect: " .. refused)
            end
            return false
        end
    end
    if h.dev() then log.info("begone g: fists redirects " .. (on and "on (50 Mana copies)" or "off")) end
    return true
end

local punch_id
local sends_left = 0                    -- > 0: a press is pending
local guard = 0
local armed = false               -- the DLL swap is armed (a send's result not read yet)

-- Arms the swap and sends the emote; true when armed.
local function send(h)
    local ok, why = native.call("emote_swap.arm", BECKON_SEQUENCE, punch_id)
    if not ok then
        if tostring(why) ~= refused then
            refused = tostring(why)
            log.err("begone g: DLL refused the swap: " .. refused)
        end
        sends_left = 0
        return false
    end
    local oke, ewhy = native.call("skills.emote", EMOTE_BECKON)
    if not oke and h.dev() then log.info("begone g: emote not sent (" .. tostring(ewhy) .. ")") end
    sends_left = sends_left - 1
    return true
end

function M.tick(player, h)
    tick_count = tick_count + 1
    if tick_count % OWNED_EVERY == 1 then
        local owned = h.owned_vanilla(player, BEGONE) and true or false
        if owned ~= redirected and set_redirects(owned, h) then redirected = owned end
    end
    if guard > 0 then guard = guard - 1 end
    if not armed then return end
    local n = tonumber(native.call("emote_swap.disarm")) or 0
    armed = false
    if n > 0 then
        sends_left, guard = 0, GUARD_UPDATES
        if h.dev() then log.info("begone g: punch played (" .. n .. " request(s) swapped)") end
    elseif sends_left > 0 then
        armed = send(h)
        if h.dev() then log.info("begone g: emote not taken yet, sent again (" .. sends_left .. " left)") end
    elseif h.dev() then
        log.info("begone g: press dropped (the game took no emote within ~1.5 s)")
    end
end

function M.press(player, h, held)
    if guard > 0 or armed then return end   -- a pending press is already buffered
    if not h.owned_vanilla(player, BEGONE) then
        if h.dev() then log.info("begone g: Begone! not owned (holding " .. tostring(held) .. ")") end
        return
    end
    if not punch_id then punch_id = (math.tointeger or math.floor)(tonumber(ids.guid_hash(PUNCH))) end
    sends_left = SENDS
    armed = send(h)
    if h.dev() then log.info(string.format("begone g: punch requested (holding %s, sequence %u -> %08X)",
        tostring(held), BECKON_SEQUENCE, punch_id)) end
end

return M
