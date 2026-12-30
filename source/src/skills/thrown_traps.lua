-- Thrown Traps (Ranger node, experimental): owners can craft the "Throwing Snap Trap" at the Workbench, one of the
-- game's Snap Traps (bear traps) that is thrown to where the player aims. The node has no program: the server unlocks the recipe.
--
-- How:
--   * the item, its recipe and the flight: src/ThrownTraps.cs; its throw is the powder ball's without the glow in the hand, and the
--     ring keeps following the aim during it (sequence `throw`). It throws `flying`;
--   * flying: a copy of the powder ball's projectile (Projectile_Player_Tool_TNT_T1): it wears the trap's model instead of the fuse
--     and sparks, and its Gravity is on (vanilla stores it off with value 0; projectiles in flight carry 25: docs/mechanics/ammunition.md).
--     Its vanilla program bae6dc9c removes it where it hits something; what that spawns (config 4138173901, vanilla the explosion) is empty;
--     It carries the throw's sound (the game's own throw sequence has none);
--   * dropping: the same without a sound: src/ThrownTraps.cs drops it to find the surface of a prop;
--   * landing: src/ThrownTraps.cs sees the flying trap gone and places the trap on the ground below;
--   * trap: a copy of the player's Snap Trap (the item's placedEntity), a complete actor that snaps shut and deals its vanilla damage
--     (zone 14a9cf90, 19.5 Pierce) plus the thrower's level x 0.75 x (Strength + Dexterity), added by src/ThrownTraps.cs
--     (enemies only: its program checks Faction_AllEnemies). Changed: never saved (the vanilla one is a
--     saved prop), src/ThrownTraps.cs removes it after 60 s and offers "Retrieve" in place of the vanilla arm / disarm, it never falls (a falling trap goes
--     through the terrain), and it springs at once: no 3 s cooldown after it was placed, and
--     src/ThrownTraps.cs skips the game's random wait (0-5 s) before a new trap first looks for a target;
--   * vulnerable: the debuff of an enemy hit by a trap, 15 s, renewed and not stacked by another hit: +0.15 on the damage taken of each
--     physical type (Cut, Pierce, Blunt) and each elemental one (Fire, Ice, Lightning, Shroud, Poison), so an enemy with 50 % resistance
--     has 35 %, one with none takes 15 % more, and an immune one takes 15 %. Per type, not on the group values Physical and Magical:
--     those multiply the type's own, so a strong resistance would hardly drop. src/ThrownTraps.cs applies it; the program changes the
--     holder and takes it back at the end (as Sundered's vanilla program f447bac3 does for one attribute).
-- Docs: docs/flameborn-skills/skills/thrown-traps.md
local REBOUND = 2166505620

local POWDER_BALL = "7fa09f0f-9f05-457d-b070-86a120d248d7"           -- Projectile_Player_Tool_TNT_T1
local SNAP_TRAP = "d13f2bf6-dd48-4664-b7fe-260a74a09480"             -- the Snap Trap item's placedEntity
local TRAP_ZONE = "14a9cf90-3868-4d2b-a7d0-1fe30cc18fb0"             -- Zone_Trap_BearTrap_StunDamage: donor of DoNotSave
local LANDING_TEMPLATE = 4138173901                                  -- bae6dc9c's SpawnTemplate config
local THROW_SOUND = "e85eacfb-fb14-4399-932e-5b1d78e0b33b"           -- the water bomb's throw (IO_player_throw_waterbomb_sfx_01-05)
local LAND_SOUND = "90a51374-12b6-4504-ad54-f6b8255425d9"            -- the trap opening (IO_scavenger_beartrap_rearm_01-03), as when it is armed anew
local ZERO_GUID = "00000000-0000-0000-0000-000000000000"

local EXPOSE_WEAKNESS_DEBUFF = 2249433406
local PROGRAM_STRUCT = "9781b46d-d823-4d49-a488-1f9eb99623db"
local VULNERABLE_NS = 15 * 1000000000
-- 0.15 as a float32's bytes
local LOWER_BY = "9a99193e"
-- DamageSusceptibility_*, docs/data/attributes.md. Not Explosion, Wood, Stone, Metal: neither physical nor elemental
local RESISTANCES = {
    { site = "cut", guid = "3c40b8a1-6146-45e1-a5b4-96e26aa8f970" },
    { site = "pie", guid = "763b78f6-21cc-4a16-8a7b-eee0ff735e3e" },
    { site = "blu", guid = "75bd2050-a925-498c-98fe-9f8ac8a64f07" },
    { site = "fir", guid = "142aa1a6-a25c-47c6-b6c7-241f525f197f" },
    { site = "ice", guid = "b4fce925-8793-47af-aa41-b14d72a7831c" },
    { site = "lig", guid = "9335eca1-bd14-476d-b11c-d68ab9866e51" },
    { site = "fog", guid = "12058b0b-fc5f-4c5d-ad6d-db83091c79c1" },
    { site = "poi", guid = "96f041eb-8611-4664-a826-0262abc52e58" },
}

-- the change and its revert share one call site per attribute (they share the stored value)
local function changes(native, code)
    for _, r in ipairs(RESISTANCES) do
        code[#code + 1] = { "ecall", native, "$" .. r.site .. "attr", "$addop", "$" .. r.site .. "store", "$" .. r.site .. "sign",
            "$e", "_", "$by", site = r.site }
        code[#code + 1] = { "pop" }
    end
    return code
end

local function vulnerable_program()
    local vars = {
        { "self", "ecs.EntityId" },
        { "e", "ecs.EntityId" },
        { "ttype", "ecs.TargetType" },
        { "addop", "impact_nodes.ValuesMathOperator", u8 = 0 },   -- Add
        { "by", "float32", hex = LOWER_BY },
    }
    for _, r in ipairs(RESISTANCES) do
        vars[#vars + 1] = { r.site .. "attr", "AttributeReference", guid = r.guid }
        vars[#vars + 1] = { r.site .. "store", "float32" }
        vars[#vars + 1] = { r.site .. "sign", "bool" }
    end
    local code = changes("applyAttributeValue", {
        { "ecall", "getSelf", "$self" }, { "pop" },
        { "ecall", "getLockedTarget", "$e", "$ttype", "$self" }, { "pop" },   -- the enemy that has the debuff
    })
    for _, i in ipairs({ "wait:", { "rvm" }, { "br", "wait" }, { "halt" } }) do code[#code + 1] = i end
    local shutdown = changes("revertApplyAttributeValue", {})
    shutdown[#shutdown + 1] = { "halt" }
    return { name = "vulnerable", template = PROGRAM_STRUCT, source = { vars = vars, code = code, shutdown = shutdown } }
end

-- the projectile that carries the trap's model
local function thrown(name, sound)
    return {
        name = name, source = POWDER_BALL, expect_name = "Projectile_Player_Tool_TNT_T1",
        set = {
            { component = "keen::ecs::ImpactConfiguration", path = "configValues.simple[#" .. LANDING_TEMPLATE .. "].value.value",
                value = ZERO_GUID },
            { component = "keen::ecs::Gravity", field = "value", value = 25.0 },
            { component = "keen::ecs::Gravity", field = "isActive", value = true },
            { component = "keen::ecs::ScaleComponent", field = "uniformScale", value = 1.0 },   -- vanilla 0.3 (the ball)
            { component = "keen::ecs::VfxComponentResource", field = "vfx", value = ZERO_GUID },
            { component = "keen::ecs::AudioResourceComponent", field = "soundContainer", value = sound },   -- vanilla: the fuse
        },
        add = {
            { from = SNAP_TRAP, component = "keen::ecs::ModelComponent" },
            { from = SNAP_TRAP, component = "keen::ecs::ModelRenderHint" },
            { from = SNAP_TRAP, component = "keen::ecs::ModelResource" },
        },
    }
end

return {
    slug = "thrown_traps",
    node = {
        class = "Ranger",
        type = "PassiveSkill",
        clone_of = REBOUND, clone_expect = "Rebound",
        cost = 3, max_level = 0,
        name = { En_Us = "Thrown Traps" },
        description = { En_Us = "You can craft <b>Throwing Snap Traps</b> at the Workbench: thrown where you aim, they snap shut on the "
            .. "first enemy, damage and stun it, and leave it <b>Vulnerable</b> for <b>15</b> seconds: all its physical and elemental resistances are lowered by <b>15%%</b>. Their damage grows with your level, <b>Strength</b> and <b>Dexterity</b>." },
        sequence_copies = { {
            name = "throw",   -- the item's, named in src/ThrownTraps.cs
            source = "c33ea6f6-c56e-4aaa-b4c4-d685601f5d3d", expect_name = "UseItem_Consumable_Tool_Grenade_TNT_Throw",
            set_events = {
                { event_type = "keen::VfxNotifierEvent", index = 0, set = { vfx = "none" } },   -- the powder ball's glow in the hand
                -- vanilla's list without CanChangeBuildingCursor: the ring stood still until the throw was over
                { event_type = "keen::actor::EnableAbilityEvent", index = 0, set = { mask = {
                    "CanTriggerPrimary", "CanEvade", "CanJump", "CanSneak", "CanMove", "CanRotate", "CanChangeBuildingCursor",
                } } },
            },
        } },
        programs = { vulnerable_program() },
        extra_buffs = { {
            name = "vulnerable",
            base_id = EXPOSE_WEAKNESS_DEBUFF,
            slot = "Debuff",
            apply_type = "ResetTime",
            name_text = "Vulnerable",
            description = "Hit by a Snap Trap: all physical and elemental resistances lowered by 15 percent.",
            lifetime_ns = VULNERABLE_NS,
            hide_duration = false,
            saved = false,
            program_own = "vulnerable",
            configs = {},
            icon_file = "assets/icons/sunder.png", icon_width = 64, icon_height = 64,   -- the cracked shield, as Sundered
            color = 4294967295,
        } },
        templates = {
            {
                name = "trap", source = SNAP_TRAP,
                expect_name = "Trap_Scavenger_Camp_BearTrap_PLAYER_VERSION_DO_NOT_USE_IN_LD",
                set = {
                    -- vanilla AddGravity: a trap whose ground search misses falls, and nothing stops it reliably
                    { component = "keen::ecs::AttachToSurface", field = "detachAction", value = "None" },
                    -- vanilla 3 s: how long after it was armed (or placed) a trap cannot spring; a sprung trap stays shut either way
                    { component = "keen::ecs::SimpleTrapActor", path = "triggerCooldownTime.value", value = 0 },
                },
                -- vanilla E: arm / disarm. Gone, so that the server can offer "Retrieve" (one offer per entity)
                remove = { "keen::ecs::InteractionToggle", "keen::ecs::InteractionOfferRuntime", "keen::ecs::ClientInteractionOffer" },
                add = {
                    { from = TRAP_ZONE, component = "keen::ecs::DoNotSave" },
                    -- a sound of its own, played where it lands (vanilla: none until it is armed or springs)
                    { from = POWDER_BALL, component = "keen::ecs::AudioComponent" },
                    { from = POWDER_BALL, component = "keen::ecs::AudioResourceComponent", set = { soundContainer = LAND_SOUND } },
                },
            },
            thrown("flying", THROW_SOUND),
            thrown("dropping", ZERO_GUID),
        },
    },
}
