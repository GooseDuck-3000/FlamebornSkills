-- Versatile Combatant (Warrior node): rewards weapon swapping in melee. A hit with a weapon
-- whose specialization you own primes the two OTHER weapon types for 5 s; the next hit with one of them consumes the primers
-- and triggers its specialization's effects for sure:
--     sword / greatsword  (Cleave)  primes axe + mace     a primed sword hit: Cleave strikes the two closest (no roll)
--     axe / great axe     (Maim)    primes sword + mace   a primed axe hit:   Maimed + Rend (no rolls, Rend without a crit)
--     mace / hammer       (Sunder)  primes sword + axe    a primed mace hit:  Sundered + Crushed on any attack
-- Melee only: staffs, wands and bows are left out. Everything fires; primers last 5 s.
--
-- Built as data plus Cleave's existing DLL roll:
--   * this node: a flag (Rebound clone, no program), id_guid so the three programs can check it.
--   * the primers: three hidden buffs (5 s, ResetTime), visible with "Load test skills" ("Versatile Primer: Sword" ...).
--   * skills/maim.lua, skills/sunder.lua (their node programs, so only while that skill is owned): on their weapon's hit, with
--     this node owned: the other two primers on the player -> remove them, force the effects; then apply their own primer.
--   * skills/cleave.lua (node program): on a sword hit, with this node owned: remove the axe / mace primers, apply the sword
--     primer. The certain roll itself: ingame/cleave.lua arms the DLL's one-shot flag (cleave.prime, native/src/hits.cpp) while an
--     axe or mace primer is on and a sword is in hand.
-- Docs: docs/flameborn-skills/skills/versatile-combatant.md
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): data in the
-- existing hit loops; Lua reads the buffs only while Cleave and this node are owned and a sword is held.
local REBOUND = 2166505620
local NEMESIS_NODE = 2346031477
local FLOAT_CONFIG_BUFF = 2886977219
local MOVEMENT_MOD = "75f222d4-8cb9-4e4b-bb99-73f692d78f07"   -- only for the indicator buff's zero configs
local ENEMY_ATTENTION = "57069383-e483-461b-bd7f-8f44c18e6391"
local PRIMER_NS = 5000000000   -- 5 s

-- Visible only with "Load test skills".
local TESTING = false
pcall(function() TESTING = shroudforge.settings.get("load_test_ops", false) == true end)

local function primer(name, weapon, primes)
    return {
        name = name,
        base_id = 3819962759,   -- plain "Buff" slot record (as Fresh Air)
        slot = "Buff",
        name_text = "Versatile Primer: " .. weapon,
        description = "Your next hit with " .. primes .. " triggers its specialization for sure.",
        lifetime_ns = PRIMER_NS,
        hidden = not TESTING, hide_duration = false, saved = false,
        impact = "94c448fe-d497-4c9a-9cc7-612f52d7bd1f",   -- Nemesis's program, values 0 = indicator only
        configs = {
            { from_node = NEMESIS_NODE, config_id = 921759303, attribute = MOVEMENT_MOD },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 168593383, value = 0 },
            { from_node = NEMESIS_NODE, config_id = 4261284165, attribute = ENEMY_ATTENTION },
            { from_buff = FLOAT_CONFIG_BUFF, config_id = 1106870070, value = 0 },
        },
    }
end

return {
    slug = "versatile_combatant",
    node = {
        class = "Warrior",
        -- ActiveSkill: the big node with its own icon (passives draw none; as Boar Companion).
        type = "ActiveSkill",
        icon_files = {
            -- the user's "weaponmaster" pair, vanilla-emulation stack (docs/mechanics/icons.md)
            active = { file = "assets/icons/weaponmaster_red_vanilla.png", width = 104, height = 112 },
            inactive = { file = "assets/icons/weaponmaster_gray_vanilla.png", width = 104, height = 112 },
        },
        clone_of = REBOUND, clone_expect = "Rebound",
        flag = true,   -- no program: Rebound's would add Stamina Regeneration
        id_guid = true,
        cost = 3, max_level = 0,
        name = { En_Us = "Versatile Combatant" },
        description = { En_Us = "A hit with a <b>Sword</b>, <b>Axe</b> or <b>Mace</b> whose specialization you know primes the other two "
            .. "weapon types for <b>5</b> seconds. Your next hit with one of them triggers its specialization for sure:\n\n"
            .. "<b>Cleave</b> strikes the two closest enemies, <b>Maim</b> slows and makes the enemy bleed, <b>Sunder</b> breaks armor "
            .. "and crushes with any attack, no stun needed." },
        extra_buffs = {
            primer("primer_sword", "Sword", "an axe or a mace"),
            primer("primer_axe", "Axe", "a sword or a mace"),
            primer("primer_mace", "Mace", "a sword or an axe"),
        },
    },
}
