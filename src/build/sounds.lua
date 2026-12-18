-- Own sounds (e.g. the wolf's whistle, FX_Emote_Whistle_01):
-- a keen::SoundResource made from a file in the mod's assets, and a keen::SoundContainerResource that plays it (a container
-- is what effects and sound events reference, e.g. AudioResourceComponent.soundContainer).
--
-- The game's format is "FramelessQOA" (OBSERVED, dumper sound_format.jsonl): QOA slices only, 8 bytes per 20 samples,
-- each slice a little-endian 64-bit word, mono, 48000 Hz. The asset is made offline from a 16-bit WAV with
-- `docs/tools/qoa.pl encode in.wav out.qoa` (the .ogg -> WAV step needs an audio program; none on the build machine).
-- Like our icons (build/buffs.lua create_icon): the bytes go in with game.assets.create_content, the resource takes the
-- content hash and the base sound's streaming category and bundle. The base resources are only read.
-- spec = { file = "assets/sfx/<name>.qoa", base_sound = <SoundResource GUID>, base_container = <SoundContainerResource GUID>,
--          volume = <container volume, optional> }
-- Returns the container GUID (ids.guid_for("<key>:sound:container")), or raises.
local ids = require("lib.ids")
local log = require("lib.log")
local M = {}

local RATE = 48000
local function num(v) return tonumber(tostring(v)) end

function M.guid_for(key) return ids.guid_for(key .. ":sound:container") end

-- io.read returns a byte buffer (userdata), not a Lua string (a `type == "string"` test never builds the sound,
-- VERIFIED in game). The buffer goes to create_content as is (as the icon pixels do); its size comes from there.
function M.exists(file)
    local ok, bytes = pcall(io.read, file)
    return ok and bytes ~= nil
end

function M.make(key, spec)
    local bytes = io.read(spec.file)
    if bytes == nil then error(spec.file .. ": not readable") end
    local okc, content = pcall(game.assets.create_content, bytes)
    if not okc then
        -- fallback: the file as a Lua string (binary; ASSUMED to keep every byte)
        log.info("sounds: " .. key .. ": create_content(io.read buffer) refused (" .. tostring(content)
            .. "); trying io.read_to_string")
        content = game.assets.create_content(io.read_to_string(spec.file))
    end
    local size = math.tointeger(num(content.size)) or 0
    if size < 8 or size % 8 ~= 0 then
        error(spec.file .. ": not QOA slices (" .. tostring(content.size) .. " bytes; a multiple of 8 expected)")
    end
    local frames = size // 8 * 20

    local base = game.assets.get_resource(spec.base_sound, "keen::SoundResource")
    if not base then error("base sound " .. spec.base_sound .. " is not a SoundResource") end
    local b = base.data
    if tostring(b.format) ~= "FramelessQOA" then error("base sound format " .. tostring(b.format) .. ", expected FramelessQOA") end
    local sd = b.streamedData
    local sound_guid = ids.guid_for(key .. ":sound")
    game.assets.create_resource({
        channelConfiguration = "Mono",
        data = {},
        debugName = "BetterSkills_" .. key,
        duration = { value = frames * 1000000000 // RATE },
        format = "FramelessQOA",
        frameCount = frames,
        framesPerSecond = RATE,
        streamedData = {
            hash = game.guid.to_content_hash(content.guid),
            category = { value = num(sd.category.value) },
            bundleId = num(sd.bundleId),
            sortKey = math.tointeger(num(sd.sortKey)) or 0,
        },
    }, "keen::SoundResource", sound_guid, 0)

    local bc = game.assets.get_resource(spec.base_container, "keen::SoundContainerResource")
    if not bc then error("base container " .. spec.base_container .. " is not a SoundContainerResource") end
    local c = bc.data
    local cont_guid = M.guid_for(key)
    local value = {
        entries = { { type = "keen::SoundContainerResourceSoundEntry", value = { chance = 1, sound = sound_guid } } },
        volume = spec.volume or num(c.volume),
        avoidRepeatingLastX = 0,
        mode = "Random",
        loop = false,
        loopSameChosenEntry = false,
    }
    -- the rest as the base container (3D position, distances, priority, scene, limits)
    for _, f in ipairs({ "gamepadSpeaker", "gamepadVibration", "hasPosition", "hasRandomPosition", "muteOnMain",
        "useMaxCountLimiting", "scene", "stealingMode" }) do
        local okf, v = pcall(function() return c[f] end)
        -- not `type(v) == "boolean" and v or tostring(v)`: a false boolean falls through to the string "false"
        -- ("at hasRandomPosition: expected `boolean`, got `false`", the container was not created, no sound)
        if okf and v ~= nil then
            if type(v) == "boolean" then value[f] = v
            elseif tostring(v) == "true" or tostring(v) == "false" then value[f] = tostring(v) == "true"
            else value[f] = tostring(v) end
        end
    end
    for _, f in ipairs({ "gamepadSpeakerVolume", "gamepadVibrationIntensity", "maxCount", "maxDistance", "minDistance",
        "pitch", "pitchRandomness", "priority", "randomFrontBack", "randomLeftRight", "volumeRandomness" }) do
        local okf, v = pcall(function() return num(c[f]) end)
        if okf and v ~= nil then value[f] = v end
    end
    value.sleep = { value = 0 }
    value.sleepRandomness = { value = 0 }
    game.assets.create_resource(value, "keen::SoundContainerResource", cont_guid, 0)

    -- read back
    local r = game.assets.get_resource(cont_guid, "keen::SoundContainerResource")
    local n = r and #r.data.entries or 0
    local s = game.assets.get_resource(sound_guid, "keen::SoundResource")
    log.info(string.format("sounds: %s = %s (%d bytes, %d frames, %.2f s) in container %s (%d entry, read back %s)", key,
        sound_guid, size, frames, frames / RATE, cont_guid, n, s and tostring(s.data.debugName) or "MISSING"))
    if n ~= 1 or not s then error("read back failed") end
    return cont_guid
end

return M
