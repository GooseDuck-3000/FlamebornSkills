-- Smithing (Neutral node, big node with its own icon)
-- While sitting, the Skill key repairs your equipment like a repair kit; cooldown 10 minutes. The node is a flag; the
-- work is done at runtime by ingame/smithing.lua and the native DLL.
-- Docs: docs/flameborn-skills/skills/smithing.md
--
-- Data routes that do NOT work (research and tests; details in build/sequences.lua and docs/flameborn-skills/skills/smithing.md):
--   * repair kit = ActorSequenceResource e46613ca (six RepairAllItems 8 %); sitting = b5e65ebc Interaction_Sit with
--     SetActionOportunity events (triggeredBy Block / Primary) and a sit loop.
--   * Adding events to the sit sequence (RepairAllItems at 1 s; opportunities on Heavy, Secondary, Jump, Evade,
--     Sneak, Interact -> a copied repair sequence or the vanilla one): saved without errors, NO effect in game.
--   * Special Ability while sitting: "Skill not unlocked" (the game's focus ability takes the key first).
--   * Editing existing events of the dagger Crash Down sequence (gravity / camera shake): the startup save panics
--     ("failed to convert modified value ... BlobVariant<SequenceEvent>") and EVERY mod's asset changes are rolled
--     back. Never rewrite the event list of a sequence with complex events (SpawnImpact, notifiers).
-- Open: whether the game plays sequences from data our pregame edits do not reach.
--
-- Cooldown (like Blood Magic): Blood Magic's program applies a cooldown
-- buff whose lifetime is the cooldown (BuffType f2852578…, id 3284170290: Debuff slot, cooldown icon, not removed on
-- death). Ours is a copy of that record with Veil of Night's effect-free indicator program, saved with
-- the character. The DLL applies it through the game's ApplyBuffEvent right after the repair; ingame/smithing.lua
-- refuses the key while it is on the player.
local VENOMOUS_BLADES = 1985702775
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local BLOOD_MAGIC_COOLDOWN_BUFF = 3284170290
local COOLDOWN_NS = 10 * 60 * 1000000000   -- 10 minutes
return {
    slug = "smithing",
    node = {
        class = "Neutral",
        -- ActiveSkill: the big node with its own icon (passives draw none; docs/mechanics/icons.md), as Boar Companion.
        type = "ActiveSkill",
        clone_of = VENOMOUS_BLADES, clone_expect = "Venomous Blades",
        -- the user's pair, 112x112 each (transparent pixels RGB 0)
        icon_files = {
            active = { file = "assets/icons/smithing_active.png", width = 112, height = 112 },
            inactive = { file = "assets/icons/smithing_inactive.png", width = 112, height = 112 },
        },
        id_guid = true,
        cost = 3, max_level = 0,
        name = { En_Us = "Smithing" },
        description = { En_Us = "While sitting, press the <b>Skill key</b> (default G) to repair your equipment by <b>48%%</b>, like a repair kit.\n\n<b>Cooldown:</b> 10 minutes" },
        buff = {
            base_id = BLOOD_MAGIC_COOLDOWN_BUFF,
            slot = "Debuff",
            name = "Cooldown: Smithing",
            description = "Your tools need time before you can repair again.",
            lifetime_ns = COOLDOWN_NS,
            hide_duration = false,
            saved = true,
            despawn_on_death = false,
            impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
            configs = {
                { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
                { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
                { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
            },
        },
    },
}
