-- PREGAME data: the vanilla dagger weapons (ItemInfo GUIDs), for skill-gated dagger attack variants
-- (build/sequences.lua gated_variant: a twin of the item's heavy entry). A fixed list, as build/boss_templates.lua:
-- reading every ItemInfo at startup exhausts the reference pool. Generated from the dumper's exports
-- (game build svn 1287369): every vanilla item (items.jsonl) whose weapon category is daggers (weapons_live.jsonl,
-- category 2a0af7d9-0baa-45fd-bfc1-6b39906b3ee8): 39 Weapon_* and 21 crafted lore daggers (Craft_Weapon_*_Lore_*,
-- real weapons despite the "hint" names). Refresh after game updates. Items whose sequences do not start the vanilla
-- heavy are skipped and logged at startup.
return {
    "2474cb79-42f7-44bc-9344-eb791d20a6d8",   -- Craft_Weapon_T1_2H_Lore_Daggers_townsfolk_female_02_hint_01
    "0689297d-cbac-4436-a253-da93d0afb410",   -- Craft_Weapon_T2_2H_Lore_DaggersEpic_Parry_bard_Hint02
    "46f36315-607f-4331-9389-dbb35707ae61",   -- Craft_Weapon_T2_2H_Lore_Daggers_townsfolk_female_02_hint_01
    "c424c6ec-f13d-4d41-bed4-a40ab146c2a0",   -- Craft_Weapon_T3_2H_Lore_DaggersEpic_DPS_hunter_hint04
    "61caf8ac-5eb8-49c2-a8e1-44523af51311",   -- Craft_Weapon_T3_2H_Lore_DaggersEpic_Parry_bard_Hint02
    "1a68e68d-d328-4fe6-aab5-55a67150d34e",   -- Craft_Weapon_T3_2H_Lore_Daggers_townsfolk_female_02_hint_01
    "0f590310-e405-4848-94f0-50e06255883e",   -- Craft_Weapon_T4_2H_Lore_DaggersEpic_DPS_hunter_hint04
    "7bc09aa6-1b44-4693-97a9-0ea0ff9c514c",   -- Craft_Weapon_T4_2H_Lore_DaggersEpic_Parry_bard_Hint02
    "4db2582d-aa7e-4ffc-9721-7f362c7bed9d",   -- Craft_Weapon_T4_2H_Lore_Daggers_townsfolk_female_02_hint_01
    "6ab15ed4-092a-4cde-9241-a5b5b563e718",   -- Craft_Weapon_T5_2H_Lore_DaggersEpic_DPS_hunter_hint04
    "ecf221c4-9f8b-4afb-8234-bfd0f8bd7984",   -- Craft_Weapon_T5_2H_Lore_DaggersEpic_Parry_bard_Hint02
    "0d1cfca5-f5b6-4b63-82d9-95f5b06b0d47",   -- Craft_Weapon_T5_2H_Lore_Daggers_DPS_ministory_02
    "158723cc-dbda-4263-9d71-ad1154fdb71e",   -- Craft_Weapon_T5_2H_Lore_Daggers_townsfolk_female_02_hint_01
    "6d8fc9b6-3e46-4725-bece-93e5d5762b22",   -- Craft_Weapon_T6_2H_Lore_DaggersEpic_DPS_hunter_hint04
    "2608eb76-efc0-45df-b377-610c098e0054",   -- Craft_Weapon_T6_2H_Lore_DaggersEpic_Parry_bard_Hint02
    "df2b1596-73bb-4424-95d5-bb1785d18dbf",   -- Craft_Weapon_T6_2H_Lore_Daggers_DPS_ministory_02
    "18bb9e44-d549-4445-984a-61427c61acd6",   -- Craft_Weapon_T6_2H_Lore_Daggers_townsfolk_female_02_hint_01
    "504261a0-f535-4610-a1af-c5639adbbfad",   -- Craft_Weapon_T7_2H_Lore_DaggersEpic_DPS_hunter_hint04
    "8c480be5-eef8-4d56-8244-c16a21f5b160",   -- Craft_Weapon_T7_2H_Lore_DaggersEpic_Parry_bard_Hint02
    "2c70004d-729b-4359-bb50-8e7dec3be397",   -- Craft_Weapon_T7_2H_Lore_Daggers_DPS_ministory_02
    "4d0759ae-1170-4b51-ba2e-b5ce03e6225a",   -- Craft_Weapon_T7_2H_Lore_Daggers_townsfolk_female_02_hint_01
    "5ab219ca-3e3d-42ce-bc32-7badb3a992fb",   -- Weapon_T0_2H_Daggers_DPS_Craft
    "2c9626de-bc2a-4883-b27e-5d95f590d954",   -- Weapon_T1-TX_2H_Daggers_Scavenger_Weakling
    "8f3147c8-4faf-4e96-8d7a-dc107141818e",   -- Weapon_T1_2H_DaggersEpic_DPS
    "1cabee3c-2a43-4bfa-9043-68552c81621b",   -- Weapon_T1_2H_DaggersEpic_Parry
    "a133d701-838b-4bdc-a6ff-4ec8e9269b6b",   -- Weapon_T1_2H_Daggers_01_DPS
    "541cde33-fa9a-4788-823d-e7a9f87e2e89",   -- Weapon_T1_2H_Daggers_02_Parry
    "a9e9288e-6b62-45fc-b524-e82d55331ea3",   -- Weapon_T1_2H_Lore_Daggers_townsfolk_female_02_hint_01
    "8b90ec16-c52e-48d2-a14e-70eee5885df9",   -- Weapon_T2_2H_DaggersEpic_DPS
    "ff55f2c1-4d43-4338-b3f1-7b6733eac79f",   -- Weapon_T2_2H_DaggersEpic_Poison
    "809fdf61-54cb-408e-9b3e-434d1253d386",   -- Weapon_T2_2H_Daggers_DPS
    "6f05283b-a73d-416f-8ff5-1c6cf6a70bf6",   -- Weapon_T2_2H_Daggers_Poison
    "f275c4e7-46bc-476b-96b3-063f0d8149d2",   -- Weapon_T2_2H_Lore_DaggersEpic_Parry_bard_Hint02
    "0a220bd2-1247-48de-9223-d141b89efa6b",   -- Weapon_T3_1H_Lore_DaggersEpic_DPS_hunter_hint04
    "a4c38738-3406-45c5-8f71-d0ded63865e2",   -- Weapon_T3_2H_DaggersEpic_DPS
    "daa9f4be-d8a7-4afc-9b46-cc06770aee69",   -- Weapon_T3_2H_DaggersEpic_Parry_Poison
    "3bb16659-3082-43b2-a6d2-3c70e96c4ae0",   -- Weapon_T3_2H_Daggers_DPS
    "f8528488-e8ce-4458-929b-901898f26264",   -- Weapon_T3_2H_Daggers_Parry_Poison
    "ca3d84b5-e583-4daf-a91f-e03fb0e9737a",   -- Weapon_T4_2H_DaggersEpic_DPS
    "e67c4576-2120-4cf6-b3b7-dd6986c0b249",   -- Weapon_T4_2H_DaggersEpic_Parry
    "58a42a80-772f-4c1a-a1c4-3013311afc3a",   -- Weapon_T4_2H_DaggersEpic_Poison
    "05666334-ebff-4e6e-a7a6-c5dc284904aa",   -- Weapon_T4_2H_Daggers_DPS
    "690d6cf3-a448-4003-9556-867fa58ddb4d",   -- Weapon_T4_2H_Daggers_Parry
    "cc97403a-e310-496c-bc12-fc73a8f14266",   -- Weapon_T4_2H_Daggers_Poison
    "378b424b-a911-4441-84ce-d46fec6b5b97",   -- Weapon_T5_2H_DaggersEpic_DPS
    "e469a4f6-e738-4541-885d-6f46a52e801b",   -- Weapon_T5_2H_DaggersEpic_Parry
    "28e80e2f-a378-4a2c-ba7a-c20b605088f5",   -- Weapon_T5_2H_DaggersEpic_Poison
    "3aefc7e3-e4a7-4bba-b80d-591065ea1661",   -- Weapon_T5_2H_Daggers_DPS
    "2f3d6709-d77b-4c40-b340-aa6fd20cfa66",   -- Weapon_T5_2H_Daggers_Parry
    "f8f4deba-7b2d-499f-a290-35bd31db8d2a",   -- Weapon_T5_2H_Daggers_Poison
    "4a0f62d3-7c40-41dc-9f16-9fd042f30064",   -- Weapon_T5_2H_Lore_Daggers_DPS_ministory_02
    "bc42d452-4937-4c5d-b359-1fe8e69e0316",   -- Weapon_T6_2H_DaggersEpic_DPS_Parry
    "825d1ede-85a3-44d3-9143-1d4e51d9fdcb",   -- Weapon_T6_2H_DaggersEpic_Poison
    "d525ad4e-f5c4-463d-94e9-8205f75dc00a",   -- Weapon_T6_2H_Daggers_DPS_Parry
    "e6244e6e-d1b5-4e51-bc75-f40fcb581a02",   -- Weapon_T6_2H_Daggers_Poison
    "e5cd1762-f65e-4e69-bff0-7bc05ddb58c9",   -- Weapon_T7_2H_DaggersEpic_DPS
    "041bda81-9658-4440-a272-417e233f72b0",   -- Weapon_T7_2H_DaggersEpic_Poison_Parry
    "56778757-5b00-4b8d-8486-30fba3b81a80",   -- Weapon_T7_2H_Daggers_DPS
    "24cd8a25-9a41-462c-b815-1a5ccd9be84b",   -- Weapon_T7_2H_Daggers_Poison_Parry
    "b471dc2a-ca0b-4298-8447-e7fd2bf36e42",   -- Weapon_TX_2H_Daggers_DPS_FogNest
    "25247661-c79c-48d5-a9b0-4abde4bef400",   -- Weapon_TX_2H_Daggers_DPS_Fishing (game build 27063612)
}
