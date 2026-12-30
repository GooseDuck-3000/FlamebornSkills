-- PREGAME data: the element table of the elemental school. One entry per element of the elemental school (Fire,
-- Ice, Lightning, Poison, ...): its node, its debuff and the projectiles (arrows, spells) and weapons that carry it.
-- Not tied to any one skill: arrows and spells are the bulk, melee uses it too ("we will reuse this for
-- spells and melee"). Features read it and add one piece per element:
--   * the arrows (skills/arrow_burst.lua): an element's arrows run a copy of their arrow program that applies the element's
--     buffs on a landed hit (M.code) and spawns that element's burst row (`program`: "shot" = a copy of c0a8231a of their own,
--     "poison" = the poison arrow copy, which then skips the vanilla poison);
--   * the arrow burst (lib/arrow_burst_code.lua): one grid row per element, whose burst applies the element's buffs (M.code)
--     to every living enemy it hits, the spared primary included.
-- Each piece checks the element's node itself (IsSkillUnlocked), so nothing happens without it.
-- **Mixing**: an element landing on an enemy that carries the visible debuff of its partner in a
-- mix removes that debuff and applies the mix instead (M.MIXES); an enemy that has the mix's visible debuff takes neither
-- element until it ends.
-- **Sources and "only the highest applies"**: a spell can be a source of an element too (Acid Bite
-- for Poison: skills/elemental_poison.lua patches "acid" and "acid_ground"); it passes `clear`, a lingering one `dot_once`. A
-- buff with `unless = <a vanilla debuff's GUID>` is not applied while the enemy has that debuff (Vile Poison / Frozen Poison's
-- physical-damage-taken part while Acid Bite's own +25 % is on), and `clear` removes those buffs (Acid Bite landing after them).
-- The visible debuff, the mix and the ticks stay.
-- Docs: docs/flameborn-skills/skills/elemental-effects.md; mapping research: docs/mechanics/ammunition.md ("Debuff per arrow", spells).
--
-- Element: { name = <grid row name>, slug = <its node skill>, node = <node GUID (id_guid)>, debuff = <the visible debuff's GUID,
--   what a mix looks for>, buffs = { { key, guid, life_ns, damage = true when it takes the hit's damage setup, unless = <GUID>: skipped while
--   the enemy has that debuff } },
--   program = "shot" | "poison", arrows = { { guid, name } } (for "shot"); `no_burst` = true: no Arrow Burst grid row;
--   `pending` = hit watcher entries as a mix's (e.g. Vile Poison's ticks), their markers applied with the element's buffs }
--   A `pending` entry (element or mix) may carry `only_from` as a buff; with `o.dot_once` a "buff" entry's marker is skipped while its
--   buff runs; a wipe removes the partner's "buff" entries' buff and marker.
-- Mix: { name, a, b = element names, marker = <its visible debuff's GUID>, buffs = { ... as above, only_from = <element name>:
--   applied only when that element triggers the mix, to_root = true: applied to the shooter (`o.root`), not the enemy
--   (Static Shell) }, wipe = true: the partner's other buffs are removed too }. A mix without a marker
--   leaves nothing on the enemy (Static Shell: both debuffs go, `block` keeps the next hits off for a moment).
-- Explosive mix: { name, a, b, explode = <template GUID> } instead of marker and buffs: every buff of the partner
--   element is removed and the template is spawned at the enemy (it keeps the hit's hierarchy, so its damage setup is the hit's).
-- Pending mix: { name, a, b, pending = <hit watcher entry> or a list of them (lib/hit_watcher.lua documents the fields) }:
--   a non-`keep` entry's marker goes on the enemy when the mix forms (the partner's buffs go only with `wipe`); the Better
--   Skills hit watcher (lib/hit_watcher.lua) then acts on the hit's DEALT damage (a spawn or a buff).
-- **Built to the performance best practice** (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): data
-- only, the checks run inside the programs at the hit.
local ids = require("lib.ids")

local M = {}

-- Faction_AllEnemies, raw bytes 7c e6 (value 0xE67C; skills/maim.lua)
local ENEMY_MASK = "7ce6"
local S = 1000000000

-- Acid Bite's own debuff (+25 % physical damage taken, 10 s; docs/mechanics/ammunition.md, spells): our physical-damage-taken
-- buffs step aside while it is on ("only highest applies"; ours are +15 % / +25 %, so it is never lower).
M.ACID_DEBUFF = "30e3d3d4-65d2-47b7-bbc4-c3337b5864da"

local function buff(slug, name) return ids.guid_for(slug .. ":" .. name .. ":buff") end

-- Times, shared with the skill files that create the records (skills/elemental_*.lua).
M.ICE_NS = 8 * S                -- Encrusted in Frost, 8 s
M.POISON_NS = 8 * S             -- Vile Poison, 8 s
M.POISON_TICK_NS = 8250000000   -- its damage buff: ticks at 1..8 s (the extra quarter second lets the last one land)
M.FROZEN_NS = 10 * S            -- Frozen Poison
M.FROZEN_TICK_NS = 10250000000  -- ticks every 0.5 s until 10 s: 20, the first at 0.5 s
M.FIRE_NS = 7750000000          -- Scorched: 8 ticks at 0..7 s (the first at once)
M.ELECTRIFIED_NS = 8 * S        -- Electrified, 8 s
M.STATIC_NS = 10 * S            -- Static Poison, 10 s
M.STATIC_TICK_NS = 10250000000  -- its damage buff: ticks at 1..10 s, as Vile Poison's
-- Vile Poison and Frozen Poison's ticks come through the hit watcher (the Static Poison pattern): the poison
-- element and the Frozen Poison mix leave a hidden "ticks pending" marker (skills/elemental_poison.lua extra_buffs "vile_pending",
-- "frozen_pending"); the hit watcher applies vile_dot with Explosion = the hit's dealt damage, for the element's or the mix's time.
-- (Not with the hit's damage setup here: that is before the hit's bonuses.)
M.VILE_DOT = buff("elemental_poison", "vile_dot")
M.VILE_PENDING = buff("elemental_poison", "vile_pending")
M.FROZEN_PENDING = buff("elemental_poison", "frozen_pending")
-- Static Shell's shield on the player "with an indefinite duration": a buff needs a lifetime, so
-- 24 h with the countdown hidden (Arcane Charge's tiers, docs/mechanics/buffs-and-attributes.md); the first hit taken ends it
M.SHIELD_NS = 24 * 3600 * S

M.LIST = {
    {
        name = "ice", slug = "elemental_ice", program = "shot",
        node = ids.node_guid("elemental_ice"),
        debuff = buff("elemental_ice", "encrusted"),
        buffs = { { key = "encrusted", guid = buff("elemental_ice", "encrusted"), life_ns = M.ICE_NS } },
        -- every eternal ice arrow, whatever its tier (docs/mechanics/ammunition.md, "Arrows: items, templates, programs")
        arrows = {
            { guid = "68c8c747-8cd0-4571-90c6-2654b53ca41a", name = "Projectile_Player_T2_Arrow_Magic_Ice_Eternal" },
            { guid = "fc43aba9-95e9-4d68-95fd-c245ef91fad0", name = "Projectile_Player_T5_Arrow_Magic_Ice_Eternal" },
            { guid = "c29c9063-a06d-442b-9978-74293dbb1f54", name = "Projectile_Player_T7_Arrow_Magic_Ice_Eternal" },
        },
    },
    {
        -- Poisoner. Every poison arrow (all six tiers run d8f3b9a5; skills/arrow_burst.lua "poison")
        name = "poison", slug = "elemental_poison", program = "poison",
        node = ids.node_guid("elemental_poison"),
        debuff = buff("elemental_poison", "vile"),
        buffs = {
            { key = "vile", guid = buff("elemental_poison", "vile"), life_ns = M.POISON_NS },                         -- look, mix marker
            -- +15 % physical damage taken (was -25 % then -10 % damage dealt), not under Acid Bite's debuff
            { key = "vile_weak", guid = buff("elemental_poison", "vile_weak"), life_ns = M.POISON_NS, unless = M.ACID_DEBUFF },
        },
        -- the ticks (vile_dot): through the hit watcher, from the dealt damage (M.VILE_PENDING above)
        pending = { { marker = M.VILE_PENDING, kind = "buff", buff = M.VILE_DOT, life_ns = M.POISON_TICK_NS } },
    },
    {
        -- Pyromancy. Every eternal fire arrow (here: "shot_fire" and the fire burst row), every
        -- Fire Bolt and Fire Ball (skills/elemental_fire.lua) puts Scorched on the enemy: one record, the look and the ticks, and
        -- the trail of fire (the look only). Mixes: Fire + Poison explodes, Fire + Ice fuses (M.MIXES).
        name = "fire", slug = "elemental_fire", program = "shot",
        node = ids.node_guid("elemental_fire"),
        debuff = buff("elemental_fire", "scorched"),
        -- Like every damage over time, a share of the hit, so it scales with all the player's stats: Scorched through the
        -- hit watcher, from the dealt damage, as Vile Poison (the hit leaves "scorch_pending", skills/elemental_fire.lua; the
        -- watcher applies Scorched with Explosion = the dealt damage).
        buffs = {},
        pending = { { marker = buff("elemental_fire", "scorch_pending"), kind = "buff", buff = buff("elemental_fire", "scorched"),
            life_ns = M.FIRE_NS } },
        arrows = {
            { guid = "f1174ce0-7b9f-40c8-a208-2018a58e532c", name = "Projectile_Player_T3_Arrow_Magic_Fire_Eternal" },
            { guid = "12056e78-fbb4-4929-9765-be94c69b91b9", name = "Projectile_Player_T5_Arrow_Magic_Fire_Eternal" },
            { guid = "d6dca074-b8df-454b-a973-608740cf86c4", name = "Projectile_Player_T7_Arrow_Magic_Fire_Eternal" },
        },
    },
    {
        -- Electromancy as an element, so mixes see Electrified. skills/elemental_lightning.lua owns the node and every record.
        -- Only qualifying projectiles shock, and only while the player owns the node: the sources are the Eternal Voltaic Arrows (below; "shot" with a
        -- burst row, as ice and fire) and every Chain Lightning variant (skills/elemental_lightning.lua patch "chain_shock").
        name = "lightning", slug = "elemental_lightning", program = "shot",
        node = ids.node_guid("elemental_lightning"),
        debuff = buff("elemental_lightning", "drain"),
        buffs = { { key = "drain", guid = buff("elemental_lightning", "drain"), life_ns = M.ELECTRIFIED_NS } },
        -- every Eternal Voltaic Arrow (T4, T6, T7: all run c0a8231a, dumper templates.jsonl)
        arrows = {
            { guid = "9e8b9693-f81f-4dbd-82a2-f9a638d7fe6f", name = "Projectile_Player_T4_Arrow_Magic_Lightning_Eternal" },
            { guid = "805d84da-8e66-4757-abee-03271ada0155", name = "Projectile_Player_T6_Arrow_Magic_Lightning_Eternal" },
            { guid = "ee33f908-7e96-449c-b1fe-8596a1e7fe28", name = "Projectile_Player_T7_Arrow_Magic_Lightning_Eternal" },
        },
    },
}

-- Fire + Poison's explosion, a template copy owned by skills/elemental_fire.lua ("blast";
-- build/templates.lua guid_for: "<slug>:<name>:template")
M.BLAST = ids.guid_for("elemental_fire:blast:template")
-- the blast from the DEALT damage. The mix no longer spawns it; it leaves this hidden marker
-- ("blast pending", skills/elemental_fire.lua extra_buffs "fp_pending"), and the Flameborn Skills hit watcher (lib/hit_watcher.lua),
-- on the player's hit on a marked enemy, spawns the blast with 0.5 x that hit's dealt damage.
M.FP_PENDING = buff("elemental_fire", "fp_pending")
M.PENDING_NS = 500000000   -- 0.5 s: the hit that formed the mix reaches the watcher within it (ASSUMED: the same or the next frame)
-- Static Poison's marker and its spread blast (skills/elemental_lightning.lua owns both; the hit watcher
-- spawns the spread, M.MIXES "static_poison"). Defined here, before M.MIXES uses them.
M.STATIC_MARKER = buff("elemental_lightning", "static")
-- Ionized's pull (M.MIXES "ionized"), the wand implosion's copy in skills/elemental_lightning.lua
M.IONIZED = ids.guid_for("elemental_lightning:ionized:template")
M.SPREAD = ids.guid_for("elemental_lightning:spread:template")
-- Static Poison from the dealt damage, as Explosion (as Rend): the mix leaves
-- this hidden marker ("ticks pending", skills/elemental_lightning.lua extra_buffs "sp_pending"); the hit watcher applies the
-- ticks (static_dot) with Explosion = the forming hit's dealt damage
M.SP_PENDING = buff("elemental_lightning", "sp_pending")
M.STATIC_DOT = buff("elemental_lightning", "static_dot")

-- the **element blocker**, a hidden debuff that stops every element of this table from landing
-- on the enemy while it is on (each M.code checks it first). A mix with `block = true` puts it on the enemy when it triggers.
-- Use: a mix that leaves no lasting debuff (Fire + Poison's blast) would otherwise be followed by the hits that land just after
-- it: the arrow's own burst (~0.11 s, it applies its element to the struck enemy) and Multi Shot's extra arrows (~0.15 s), which
-- find no partner left and apply their own debuff. 0.3 s covers them. Reusable for any later effect that must keep the
-- elements off an enemy for a moment. The record: skills/elemental_fire.lua extra_buffs "mix_block" (the hidden-marker recipe
-- of lib/arrow_burst_code.lua M.marker_buff).
M.BLOCK = buff("elemental_fire", "mix_block")
M.BLOCK_NS = 300000000

-- Fire + Ice. The fuse lasts a little longer than its wait, so its program reaches the spawn.
M.FUSE_WAIT_NS = 3 * S
M.FUSE_NS = 3250000000
M.FUSE_BLAST = ids.guid_for("elemental_fire:fuse_blast:template")
-- Thermal Shock at 100 % of the hit, the fuse kept: the forming hit leaves the
-- hidden marker FUSE_PENDING; the hit watcher uses it up and applies FUSE_DMG (hidden, Explosion = the dealt damage), whose
-- program (skills/elemental_fire.lua "fuse_boom") detonates at 3 s with the hit's damage. It lives 0.5 s past the blast to clear
-- its hand-off. A fuse formed without a hit (the frozen ground) keeps the visible fuse's own blast (the stat formula).
M.FUSE_PENDING = buff("elemental_fire", "fuse_pending")
M.FUSE_DMG = buff("elemental_fire", "fuse_dmg")
M.FUSE_DMG_NS = M.FUSE_NS + 500000000

M.MIXES = {
    {
        -- Frozen Poison (working name). The damage over time is the poison's own ticks (vile_dot),
        -- whose program ticks twice as often (every 0.5 s) while this marker is on the
        -- enemy. Whatever is on the enemy already is removed and the new one applied (the two orders interchangeable): the hit that forms the mix, poison or ice, starts them anew from its own dealt damage for
        -- the mix's full time (Replace: running Vile ticks end). A source without a hit (Cryomancy's frozen ground) leaves the running ones.
        name = "frozen_poison", a = "ice", b = "poison",
        marker = buff("elemental_poison", "frozen"),
        buffs = {
            { key = "frozen", guid = buff("elemental_poison", "frozen"), life_ns = M.FROZEN_NS },             -- slow 70 %, visible
            { key = "frozen_weak", guid = buff("elemental_poison", "frozen_weak"), life_ns = M.FROZEN_NS,   -- +25 % phys. taken
                unless = M.ACID_DEBUFF },
        },
        -- the ticks through the hit watcher (M.FROZEN_PENDING), from either element
        pending = { marker = M.FROZEN_PENDING, kind = "buff", buff = M.VILE_DOT, life_ns = M.FROZEN_TICK_NS },
    },
    {
        -- "an enemy carrying the fire debuff is hit with the poison, they essentially explode
        -- and wipe both buffs" (either way round): 3 m, 0.5 x the forming hit's dealt damage as Fire (each enemy's own fire resistance
        -- applies; skills/elemental_fire.lua, patch "blast"). No lasting debuff. `pending`, not `explode = M.BLAST` (an inherited
        -- setup misses the hit's bonuses): the hit watcher spawns it from the hit's dealt damage x 0.5
        name = "fire_poison", a = "fire", b = "poison",
        -- spawned 1.75 m above the enemy's
        -- transform (the whole blast, its 3 m hit sphere too)
        -- the 0.5 share sits in the blast patch (skills/elemental_fire.lua BLAST_MUL_HEX); the watcher publishes the raw hit
        pending = { marker = M.FP_PENDING, template = M.BLAST, lift = "000000000000e03f00000000" },
        wipe = true,    -- Vile Poison's hidden parts go
        block = true,   -- the element blocker for 0.3 s (M.BLOCK)
    },
    {
        -- Fire + Ice, a delayed explosion. Fire landing on Encrusted in Frost, or ice on Scorched,
        -- removes that debuff and applies the fuse (visible, 3 s; its marker keeps every element of both off the enemy meanwhile).
        -- The fuse's own program (skills/elemental_fire.lua "fuse_tick") waits 3 s and spawns the blast (M.FUSE_BLAST) at the
        -- enemy: 3 m, 100 % of the forming hit's dealt damage (M.FUSE_DMG; a fuse without a hit: the stat formula); a
        -- 50 % slow while it burns. The enemy dies first -> the fuse goes, no blast.
        name = "fire_ice", a = "fire", b = "ice",
        marker = buff("elemental_fire", "fuse"),
        buffs = {
            { key = "fuse", guid = buff("elemental_fire", "fuse"), life_ns = M.FUSE_NS },
            -- 50 % slow while the fuse burns (hidden; the fuse shows)
            { key = "fuse_slow", guid = buff("elemental_fire", "fuse_slow"), life_ns = M.FUSE_NS },
        },
        -- the blast from the forming hit's dealt damage (M.FUSE_DMG)
        pending = { marker = M.FUSE_PENDING, kind = "buff", buff = M.FUSE_DMG, life_ns = M.FUSE_DMG_NS },
    },
    {
        -- Static Poison. Poison landing on an Electrified enemy, or Electrified on a poisoned one:
        -- damage over time and a stronger stamina drain, spreading to enemies nearby when hit; 10 s. Records and programs:
        -- skills/elemental_lightning.lua ("static" visible: poison look, 4 % stamina drain; "static_dot" hidden: the ticks, 0.2
        -- of the dealt damage each; and the 4 m spread). `wipe`: Vile Poison's hidden parts go with its look (the mix brings its own ticks).
        name = "static_poison", a = "lightning", b = "poison",
        marker = buff("elemental_lightning", "static"),
        wipe = true,
        -- Both from the DEALT damage, as Explosion (Rend's): not applied here with the hit's setup, nor the spread spawned
        -- here: the hit watcher does both. Entry 1: the forming hit's ticks (marker sp_pending). Entry 2: every hit of the player on a
        -- Static-Poisoned enemy (the visible debuff, kept) spawns the spread, which reads the dealt damage from the hand-off; any
        -- hit counts (melee, wands, spells, arrows).
        buffs = {
            { key = "static", guid = buff("elemental_lightning", "static"), life_ns = M.STATIC_NS },
        },
        pending = {
            { marker = M.SP_PENDING, kind = "buff", buff = M.STATIC_DOT, life_ns = M.STATIC_TICK_NS },
            { marker = M.STATIC_MARKER, keep = true, template = M.SPREAD },
        },
    },
    {
        -- Static Shell, Lightning + Ice. Ice landing on an Electrified enemy, or
        -- Electrified on an Encrusted one, removes that debuff and gives the SHOOTER a one-hit shield (`to_root`): the next hit
        -- taken deals no damage (the vanilla Gem of Armoring "Shielded" method: physical and magical damage taken x 0), then the
        -- shield is gone; one at a time, no time limit (24 h). Mix design rule: "sort of the inverse of each of
        -- the elements strengths": a defence, not more damage or control. Records and the shield program: skills/elemental_lightning.lua
        -- ("static_shell", "static_shell_shield"). Nothing stays on the enemy, so `block` keeps the burst and Multi Shot's arrows
        -- that land right after from applying their element at once (as Fire + Poison).
        name = "static_shell", a = "lightning", b = "ice",
        block = true,
        buffs = {
            { key = "static_shell", guid = buff("elemental_lightning", "static_shell"), life_ns = M.SHIELD_NS, to_root = true },
        },
    },
    {
        -- Ionized, Lightning + Fire: "Fire + Lightning performs an AoE pull toward the afflicted
        -- enem/ies" (design rule: setup for the next spellcast, no damage or defence). Fire landing on an Electrified enemy, or
        -- Electrified on a Scorched one, removes both and spawns M.IONIZED at the enemy: a copy of the wand special attack's
        -- Lightning implosion (skills/elemental_lightning.lua template "ionized"), which pulls every enemy within 3 m toward it
        -- (push-back PullNormal every 0.5 s for 6 s: 12 gentle pulls, 1 lightning damage each). Same sources as the two elements (the mix sits in both
        -- elements' code). Nothing stays on the enemy, so `block` (as Static Shell).
        name = "ionized", a = "lightning", b = "fire", explode = M.IONIZED,
        block = true,
        -- spawned 1.5 m above the enemy's feet (the visual off the ground). The colliders (3 m spheres)
        -- rise with it: at the ground about 2.6 m, at 1 m height 2.96 m (ASSUMED spheres; enemies' colliders stand
        -- upright, so the sphere meets their bodies, not their feet).
        lift = "000000000000c03f00000000",   -- (0, 1.5, 0)
    },
}

-- a mix's `pending` as a list (one entry or several)
function M.pending_list(m)
    local p = m.pending
    if not p then return {} end
    if p.marker then return { p } end
    return p
end

function M.by_name(name)
    for _, e in ipairs(M.LIST) do if e.name == name then return e end end
end

-- The mixes element `e` takes part in, each with its partner element.
local function mixes_of(e)
    local out = {}
    for _, m in ipairs(M.MIXES) do
        if m.a == e.name then out[#out + 1] = { mix = m, other = M.by_name(m.b) }
        elseif m.b == e.name then out[#out + 1] = { mix = m, other = M.by_name(m.a) } end
    end
    return out
end

-- The variables M.code uses for element `e` (prefix el_: no clash with the burst or range code).
function M.vars(e)
    local v = {
        { "el_node", "skilltree_nodes.NodeReference", guid = e.node },
        { "el_enemy", "FactionMask", hex = ENEMY_MASK },
        { "el_gone", "bool" },
        { "el_block", "BuffTypeReference", guid = M.BLOCK },   -- the element blocker
        { "el_blife", "Time", ns = M.BLOCK_NS },
    }
    local seen = {}
    local function add_buff(b)
        if seen[b.key .. "/" .. b.life_ns] then return end
        seen[b.key .. "/" .. b.life_ns] = true
        v[#v + 1] = { "el_b_" .. b.key .. "_" .. b.life_ns, "BuffTypeReference", guid = b.guid }
        v[#v + 1] = { "el_l_" .. b.key .. "_" .. b.life_ns, "Time", ns = b.life_ns }
        if b.unless and not seen["u:" .. b.key] then
            seen["u:" .. b.key] = true
            v[#v + 1] = { "el_u_" .. b.key, "BuffTypeReference", guid = b.unless }
        end
    end
    for _, b in ipairs(e.buffs) do add_buff(b) end
    -- a hit watcher marker's variables (`prefix` .. "m" the marker, "l" its 0.5 s, "d" the buff it starts: the
    -- `dot_once` check)
    local function add_pending(prefix, p)
        v[#v + 1] = { prefix .. "m", "BuffTypeReference", guid = p.marker }
        v[#v + 1] = { prefix .. "l", "Time", ns = M.PENDING_NS }
        if p.kind == "buff" then v[#v + 1] = { prefix .. "d", "BuffTypeReference", guid = p.buff }
            -- its life, for `o.no_hit` sources (M.code mark)
            v[#v + 1] = { prefix .. "t", "Time", ns = p.life_ns }
        end
    end
    for j, p in ipairs(M.pending_list(e)) do add_pending("el_ep" .. j, p) end
    for i, x in ipairs(mixes_of(e)) do
        if x.mix.marker then v[#v + 1] = { "el_mark" .. i, "BuffTypeReference", guid = x.mix.marker } end
        v[#v + 1] = { "el_other" .. i, "BuffTypeReference", guid = x.other.debuff }
        for _, b in ipairs(x.mix.buffs or {}) do add_buff(b) end
        -- `explode` or `wipe` only (not `pending`: Frozen Poison formed by ice would wipe the
        -- running Vile ticks)
        if x.mix.explode or x.mix.wipe then
            -- the partner's other buffs (wiped); `wipe` (Static Poison) wipes them too
            for j, b in ipairs(x.other.buffs) do
                if b.guid ~= x.other.debuff then v[#v + 1] = { "el_w" .. i .. "_" .. j, "BuffTypeReference", guid = b.guid } end
            end
            -- and the partner's watcher ticks with their marker (Vile Poison's, since they left `buffs`)
            for j, p in ipairs(M.pending_list(x.other)) do
                if p.kind == "buff" and not p.keep then add_pending("el_wp" .. i .. "_" .. j, p) end
            end
        end
        for j, p in ipairs(M.pending_list(x.mix)) do
            -- the hit watcher's markers (lib/hit_watcher.lua); a list, `keep` ones are not applied here
            if not p.keep then add_pending("el_p" .. i .. "_" .. j, p) end
        end
        if x.mix.explode then
            -- the spawn
            v[#v + 1] = { "el_x" .. i, "ecs.TemplateReference", guid = x.mix.explode }
            if not seen.spawn then
                seen.spawn = true
                v[#v + 1] = { "el_xpos", "float3" }   -- the spawn takes a position (float3), as the bursts' $#27 ForEach::position
                v[#v + 1] = { "el_brk", "bool", u8 = 0 }    -- breakImpactHierarchy: no (the blast takes the hit's damage and root)
                v[#v + 1] = { "el_desp", "bool", u8 = 0 }   -- addDespawnLink
                v[#v + 1] = { "el_lvl", "bool", u8 = 1 }    -- copyParentLevel
                v[#v + 1] = { "el_fac", "bool", u8 = 1 }    -- copyParentFaction (the hit's: the player's)
            end
            -- `lift` (float3 hex): spawn at the enemy's transform raised by it (as the zap, Cleave's mark)
            if x.mix.lift then
                v[#v + 1] = { "el_lift" .. i, "float3", hex = x.mix.lift }
                if not seen.lift then
                    seen.lift = true
                    v[#v + 1] = { "el_etr", "WorldTransform" }
                    v[#v + 1] = { "el_xtr", "WorldTransform" }
                end
            end
        end
    end
    return v
end

-- Element `e` lands on `o.target` (an enemy root) from `o.root` (the shooter): its node owned (else -> `o.unowned`, default the
-- end), an enemy, no mix debuff on it yet; a partner's debuff there -> removed, the mix applied; otherwise e's own buffs.
-- `o.damage` = the hit's damage setup variable for buffs with `damage` (nil: none available; such a buff is then an error).
-- `o.clear`: first remove every `unless` buff of the element and its mixes from the target (the source's own debuff outranks them). `o.dot_once`: a `damage` buff only when the target has none running (a source that re-applies every few frames, as
-- Acid Bite's ground every 0.1 s, would restart the tick timer each time and no tick would land). `o.no_hit`: the
-- source deals no hit (Acid Bite's ground), so a "buff" watcher entry's buff is applied at once from `o.damage` instead of its
-- marker (the hit watcher would never see a hit). `o.node_checked`: the caller has
-- checked the node already (its result cached), so no IsSkillUnlocked here.
-- Falls through to the label `o.done` (unique in its insert), which this code places at its end.
function M.code(e, o)
    local c = {}
    local function add(...) for _, x in ipairs({ ... }) do c[#c + 1] = x end end
    local n = 0
    local function apply(b)
        local dmg = "_"
        if b.damage then dmg = assert(o.damage, "elemental_effects: buff " .. b.key .. " needs the hit's damage setup") end
        -- `to_root` goes to the shooter (Static Shell's shield)
        local who = o.target
        if b.to_root then who = assert(o.root, "elemental_effects: buff " .. b.key .. " goes to the root, none given") end
        local skip
        if b.unless or (b.damage and o.dot_once) then
            n = n + 1
            skip = o.done .. "_u" .. n
        end
        if b.unless then add({ "ecall", "hasBuff", "$el_u_" .. b.key, who }, { "brt", skip }) end
        if b.damage and o.dot_once then
            add({ "ecall", "hasBuff", "$el_b_" .. b.key .. "_" .. b.life_ns, who }, { "brt", skip })
        end
        add({ "ecall", "applyBuff", "$el_b_" .. b.key .. "_" .. b.life_ns, who, dmg, "_", "$el_l_" .. b.key .. "_" .. b.life_ns },
            { "pop" })
        if skip then add(skip .. ":") end
    end
    -- a hit watcher marker (variables from M.vars add_pending). `only_from` as for buffs; with `o.dot_once` a
    -- "buff" entry's marker only while its buff is not running (Acid Bite's ground, as `damage` buffs before)
    local function mark(prefix, p)
        if p.keep or (p.only_from and p.only_from ~= e.name) then return end
        local skip
        if o.dot_once and p.kind == "buff" then
            n = n + 1
            skip = o.done .. "_p" .. n
            add({ "ecall", "hasBuff", "$" .. prefix .. "d", o.target }, { "brt", skip })
        end
        if o.no_hit and p.kind == "buff" then
            -- a source that deals no hit (Acid Bite's ground) gives the watcher nothing to act on: its buff
            -- straight from the source's damage setup
            local dmg = assert(o.damage, "elemental_effects: no_hit needs the source's damage setup")
            add({ "ecall", "applyBuff", "$" .. prefix .. "d", o.target, dmg, "_", "$" .. prefix .. "t" }, { "pop" })
        else
            add({ "ecall", "applyBuff", "$" .. prefix .. "m", o.target, "_", "_", "$" .. prefix .. "l" }, { "pop" })
        end
        if skip then add(skip .. ":") end
    end
    local mixes = mixes_of(e)
    if not o.node_checked then add({ "ecall", "IsSkillUnlocked", "$el_node", o.root }, { "brf", o.unowned or o.done }) end
    add({ "ecall", "hasFaction", "$el_enemy", o.target, "_" }, { "brf", o.done })
    -- no element while the blocker is on (M.BLOCK)
    add({ "ecall", "hasBuff", "$el_block", o.target }, { "brt", o.done })
    if o.clear then
        -- the source's own debuff now outranks every `unless` buff on the enemy (Acid Bite: "only the highest
        -- applies"): remove them, whatever applied them; before the mix check, so Frozen Poison's part goes too
        local seen = {}
        local function clear(b)
            if not b.unless or seen[b.key .. "/" .. b.life_ns] then return end
            seen[b.key .. "/" .. b.life_ns] = true
            n = n + 1
            local var, next_label = "$el_b_" .. b.key .. "_" .. b.life_ns, o.done .. "_c" .. n
            add({ "ecall", "hasBuff", var, o.target }, { "brf", next_label })
            add({ "ecall", "removeBuff", "$el_gone", var, o.target }, { "pop" })
            add(next_label .. ":")
        end
        for _, b in ipairs(e.buffs) do clear(b) end
        for _, x in ipairs(mixes) do for _, b in ipairs(x.mix.buffs or {}) do clear(b) end end
    end
    for i, x in ipairs(mixes) do
        if x.mix.marker then add({ "ecall", "hasBuff", "$el_mark" .. i, o.target }, { "brt", o.done }) end
    end
    for i, x in ipairs(mixes) do
        local next_label = o.done .. "_m" .. i
        add({ "ecall", "hasBuff", "$el_other" .. i, o.target }, { "brf", next_label })
        add({ "ecall", "removeBuff", "$el_gone", "$el_other" .. i, o.target }, { "pop" })
        for _, b in ipairs(x.mix.buffs or {}) do
            if not b.only_from or b.only_from == e.name then apply(b) end
        end
        for j, p in ipairs(M.pending_list(x.mix)) do
            -- the marker for the hit watcher (lib/hit_watcher.lua), which acts on this hit's dealt damage
            mark("el_p" .. i .. "_" .. j, p)
        end
        -- `explode` or `wipe` only (not `pending`: Frozen Poison formed by ice would wipe the
        -- running Vile ticks)
        if x.mix.explode or x.mix.wipe then
            -- wipe the partner's other buffs (also for `wipe`)
            for j, b in ipairs(x.other.buffs) do
                if b.guid ~= x.other.debuff then
                    add({ "ecall", "removeBuff", "$el_gone", "$el_w" .. i .. "_" .. j, o.target }, { "pop" })
                end
            end
            -- the partner's watcher ticks and their marker
            for j, p in ipairs(M.pending_list(x.other)) do
                if p.kind == "buff" and not p.keep then
                    local w = "$el_wp" .. i .. "_" .. j
                    add({ "ecall", "removeBuff", "$el_gone", w .. "d", o.target }, { "pop" })
                    add({ "ecall", "removeBuff", "$el_gone", w .. "m", o.target }, { "pop" })
                end
            end
        end
        if x.mix.explode then
            -- then the blast at the enemy, at its position (getTransform's second output, float3; the WorldTransform spawns no blast)
            if x.mix.lift then
                -- the transform, raised (spawnEntity's transform argument, as zap_code)
                add({ "ecall", "getTransform", "$el_etr", "$el_xpos", o.target }, { "pop" })
                add({ "ecall", "applyOffset", "$el_xtr", "$el_etr", "$el_lift" .. i, "_", "_" }, { "pop" })
                add({ "ecall", "spawnEntity", "_", "$el_brk", "$el_desp", "$el_lvl", "$el_fac", "$el_x" .. i, "$el_xtr", "_",
                    "_", "_", "_", "_", "_" }, { "pop" })
            else
                add({ "ecall", "getTransform", "_", "$el_xpos", o.target }, { "pop" })
                add({ "ecall", "spawnEntity", "_", "$el_brk", "$el_desp", "$el_lvl", "$el_fac", "$el_x" .. i, "_", "$el_xpos",
                    "_", "_", "_", "_", "_" }, { "pop" })
            end
        end
        if x.mix.block then
            add({ "ecall", "applyBuff", "$el_block", o.target, "_", "_", "$el_blife" }, { "pop" })
        end
        add({ "br", o.done }, next_label .. ":")
    end
    for _, b in ipairs(e.buffs) do apply(b) end
    for j, p in ipairs(M.pending_list(e)) do mark("el_ep" .. j, p) end   -- the element's watcher markers
    add(o.done .. ":")
    return c
end

return M
