-- EDITOR-OWNED (Better Skills editor). What both layouts share, applied with and without test skills (build/compile.lua):
-- remove_node and set_class of vanilla nodes; class_hints (the class labels). Positions and links: the layout files.
-- Plain data only: no locals, no functions. docs/flameborn-skills/editor.md#layers. Exported 2026-12-30 23:44, game 1326332.
return {
  ops = {
    { op = "set_class", node = 3126571237, value = "Ranger", expect = "Neutral" },   -- Fisherman’s Resolve
    { op = "set_class", node = 3655395818, value = "Mage", expect = "Neutral" },   -- Saviour
    { op = "set_class", node = 291846185, value = "Ranger", expect = "Neutral" },   -- Inner Fires
  },
  class_hints = {
    {
      index = 1,
      label = "5e71966e-c9ea-40a0-aa94-6fce6b40aa1e",
      text = "Survivor",
      direction = 225,
      distance = 1950,
    },
    {
      index = 2,
      label = "d7bf218c-d705-4249-b3ec-8ed232a6ed8c",
      text = "Beastmaster",
      direction = 255,
      distance = 2140,
    },
    {
      index = 3,
      label = "05989a1e-f028-40b4-87c5-475577b34332",
      text = "Ranger",
      direction = 285,
      distance = 1870,
    },
    {
      index = 4,
      label = "e68d76cf-969c-4a18-83f2-7f9ab50eff4d",
      text = "Assassin",
      direction = 315,
      distance = 2050,
    },
    {
      index = 5,
      label = "e95d023e-823b-4677-9d54-9827d9d0cd68",
      text = "Trickster",
      direction = 345,
      distance = 1740,
    },
    {
      index = 6,
      label = "0ca66911-85a4-4435-86f6-a5ba11637264",
      text = "Wizard",
      direction = 15,
      distance = 1900,
    },
    {
      index = 7,
      label = "3ed52660-8a5d-4c3c-a517-8de8c3e07be4",
      text = "Healer",
      direction = 45,
      distance = 1920,
    },
    {
      index = 8,
      label = "231c6a9f-812d-4fbc-adca-9104b1a7bf6c",
      text = "Battlemage",
      direction = 75,
      distance = 1550,
    },
    {
      index = 9,
      label = "be12dca4-2c75-481d-85dc-0b711c997ba2",
      text = "Tank",
      direction = 105,
      distance = 1900,
    },
    {
      index = 10,
      label = "3bd57695-b735-4b2d-abc8-1baec95fa979",
      text = "Warrior",
      direction = 135,
      distance = 2060,
    },
    {
      index = 11,
      label = "072d6853-9b43-4ba7-b93f-398891f47f22",
      text = "Barbarian",
      direction = 166,
      distance = 1920,
    },
    {
      index = 12,
      label = "1c97fbbe-2631-4a18-a901-4c28df62675a",
      text = "Athlete",
      direction = 195,
      distance = 2160,
    },
  },
}
