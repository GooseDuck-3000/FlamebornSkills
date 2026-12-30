-- EDITOR-OWNED (Better Skills editor: Ship view). The shipped tree: where each of our skills sits and what it links to,
-- and the vanilla nodes' moves, links and unlinks. Plain data only. Built when "Load test skills" is off (build/compile.lua); a skill with no move here is not placed
-- and not built. A link naming an unplaced skill waits until both ends are placed. docs/flameborn-skills/editor.md#layers. Exported 2026-12-30 23:44, game 1326332.
return {
  ops = {
    { op = "move", node = 1003933989, x = 5567.666, y = 2797.087, expect = { x = 5620.716, y = 2868.555 } },   -- Shell Shock
    { op = "move", node = 1012172970, x = 6004.103, y = 4536.998, expect = { x = 5909.655, y = 4511.964 } },   -- Wizard
    { op = "move", node = 1075009690, x = 3437.431, y = 1900.464, expect = { x = 3438.025, y = 1905.043 } },   -- Endurance of the Flame
    { op = "move", node = 1087433670, x = 4562.558, y = 1902.866, expect = { x = 4000.028, y = 2814.994 } },   -- Eagle Eye
    { op = "move", node = 1090908724, x = 5880.357, y = 2910.847, expect = { x = 5881.434, y = 2916.1 } },   -- Vile Concoction
    { op = "move", node = 1101080504, x = 5746.554, y = 5746.554, expect = { x = 5805.314, y = 5530.859 } },   -- Righteous Fire
    { op = "move", node = 1173146866, x = 3040.135, y = 1938.507, expect = { x = 3763.563, y = 1637.881 } },   -- Vukah Culture
    { op = "move", node = 1222197801, x = 4342.148, y = 2456.671, expect = { x = 2710.41, y = 2919.658 } },   -- Swiftshot Sustenance
    { op = "move", node = 1262972838, x = 5886.278, y = 2113.722, expect = { x = 5817, y = 2182.125 } },   -- Graceful Stride
    { op = "move", node = 1365862896, x = 3493.126, y = 2607.376, expect = { x = 3407.944, y = 2972.992 } },   -- Survival Instinct
    { op = "move", node = 1393481644, x = 3560.709, y = 2793.059, expect = { x = 3745.678, y = 3049.734 } },   -- Mithridatist
    { op = "move", node = 142828059, x = 2323.308, y = 2323.308, expect = { x = 2463.395, y = 2458.586 } },   -- Dessert Stomach
    { op = "move", node = 1444116688, x = 2463.395, y = 2458.586, expect = { x = 2602.451, y = 2603.966 } },   -- Dexterity
    { op = "move", node = 1587016302, x = 4684.311, y = 2685.45, expect = { x = 4705.163, y = 2787.05 } },   -- Cutthroat
    { op = "move", node = 1587746322, x = 5270.148, y = 5513.704, expect = { x = 5281.716, y = 5529.102 } },   -- Spirit
    { op = "move", node = 168513822, x = 2377.131, y = 4940.858, expect = { x = 2119.682, y = 5087.104 } },   -- Shockwave
    { op = "move", node = 1707727214, x = 5882.393, y = 5086.8, expect = { x = 5798.507, y = 5263.37 } },   -- Spirit
    { op = "move", node = 174576457, x = 5714.128, y = 3539.108, expect = { x = 5333.804, y = 3642.186 } },   -- Sleight of Hand
    { op = "move", node = 1769595312, x = 3243.818, y = 2174.414, expect = { x = 3258.677, y = 1963.108 } },   -- Calm Spirit
    { op = "move", node = 1770341796, x = 3206.661, y = 2298.679, expect = { x = 2997.78, y = 1854.426 } },   -- Beast Master
    { op = "move", node = 1781808122, x = 5402.187, y = 4729.932, expect = { x = 5358.62, y = 4787.466 } },   -- Advanced Necromancy
    { op = "move", node = 1813568515, x = 5880.407, y = 4876.848, expect = { x = 5791.212, y = 4834.307 } },   -- Radiant Aura
    { op = "move", node = 1899983678, x = 2543.46, y = 2263.499, expect = { x = 2606.954, y = 2339.197 } },   -- Sweet Tooth
    { op = "move", node = 190967951, x = 2323.308, y = 5676.692, expect = { x = 2311.84, y = 5689.723 } },   -- Strength
    { op = "move", node = 1966155335, x = 5606.829, y = 5606.829, expect = { x = 5525.034, y = 5531.531 } },   -- Divine Surge
    { op = "move", node = 202635800, x = 2322.995, y = 3421.592, expect = { x = 2199.128, y = 3517.428 } },   -- Crash Down: Force
    { op = "move", node = 2091926037, x = 2138.86, y = 3754.976, expect = { x = 2258.529, y = 3661.241 } },   -- Vigorous Deflection
    { op = "move", node = 2150218293, x = 5673.209, y = 3853.613, expect = { x = 5565.809, y = 3790.125 } },   -- Quick Charge
    { op = "move", node = 2166505620, x = 2710.41, y = 2919.658, expect = { x = 2886.645, y = 2884.622 } },   -- Rebound
    { op = "move", node = 2200866113, x = 5771.633, y = 4154.998, expect = { x = 5772.296, y = 4159.082 } },   -- Ice Resistance
    { op = "move", node = 2203998011, x = 1834.671, y = 3810.558, expect = { x = 2035.077, y = 3800.92 } },   -- Blood Warrior
    { op = "move", node = 2233896186, x = 3386.288, y = 1709.597, expect = { x = 3385.224, y = 1704.699 } },   -- Dexterity
    { op = "move", node = 2238298807, x = 5622.369, y = 4434.712, expect = { x = 5716.577, y = 4460.215 } },   -- Intelligence
    { op = "move", node = 2276004814, x = 3168.727, y = 1989.901, expect = { x = 3624.052, y = 1860.788 } },   -- Vukah Language
    { op = "move", node = 232558175, x = 3745.678, y = 3049.734, expect = { x = 3793.354, y = 2834.14 } },   -- Snake Eater
    { op = "move", node = 2346031477, x = 3177.591, y = 6145.618, expect = { x = 3213.361, y = 6050.775 } },   -- Nemesis
    { op = "move", node = 2357176191, x = 5522.235, y = 3290.17, expect = { x = 5456.277, y = 3391.711 } },   -- Blast and Cast
    { op = "move", node = 2360135054, x = 4793.371, y = 5133.051, expect = { x = 4760.674, y = 5155.942 } },   -- Emergency Blink
    { op = "move", node = 2402369183, x = 2547.377, y = 4841.007, expect = { x = 2289.959, y = 4987.306 } },   -- Breach
    { op = "move", node = 2460851263, x = 5467.105, y = 5467.105, expect = { x = 5714.128, y = 3539.108 } },   -- Arcane Concentration
    { op = "move", node = 2489448655, x = 2248.618, y = 4308.816, expect = { x = 2207.656, y = 4317.019 } },   -- Titan Edge
    { op = "move", node = 2500131673, x = 5197.886, y = 4691.6, expect = { x = 5166.356, y = 4738.817 } },   -- Necromancer
    { op = "move", node = 2508204276, x = 2602.757, y = 5397.243, expect = { x = 2476.631, y = 5520.626 } },   -- Swift Blades
    { op = "move", node = 2561298721, x = 5665.074, y = 2602.837, expect = { x = 5655.819, y = 2692.442 } },   -- Venom Mastery
    { op = "move", node = 2632701081, x = 4079.032, y = 5379.916, expect = { x = 4281.066, y = 5566.286 } },   -- Wand Evasion Attack
    { op = "move", node = 2661746342, x = 3488.574, y = 2091.331, expect = { x = 3458.03, y = 2516.02 } },   -- Dexterity
    { op = "move", node = 2751446638, x = 2443.216, y = 4274.503, expect = { x = 2282.889, y = 4627.015 } },   -- Brute
    { op = "move", node = 2757603307, x = 5195.814, y = 1838.803, expect = { x = 5042.084, y = 1763.453 } },   -- Shrapnel Blast
    { op = "move", node = 2805707774, x = 3819.169, y = 6066.905, expect = { x = 3827.2, y = 5968.646 } },   -- Constitution
    { op = "move", node = 2877196577, x = 5456.78, y = 5020.048, expect = { x = 5366.13, y = 5141.58 } },   -- Healing Revive
    { op = "move", node = 2903868533, x = 2882.206, y = 5117.794, expect = { x = 2956.03, y = 5042.815 } },   -- One-Handed Specialization
    { op = "move", node = 291846185, x = 3093.29, y = 2705.084, expect = { x = 4187.634, y = 3948.293 } },   -- Inner Fires
    { op = "move", node = 2932169734, x = 2183.583, y = 2183.583, expect = { x = 2324.12, y = 2326.985 } },   -- Endurance
    { op = "move", node = 293824207, x = 4775.553, y = 2510.177, expect = { x = 4590.739, y = 2975.19 } },   -- Silent Stride
    { op = "move", node = 2968145550, x = 5190.056, y = 2300.423, expect = { x = 5136.578, y = 2387.812 } },   -- Slice And Dice
    { op = "move", node = 2998370207, x = 2415.71, y = 2114.004, expect = { x = 2479.259, y = 2189.655 } },   -- Last Meal
    { op = "move", node = 3005573120, x = 4256.164, y = 3046.739, expect = { x = 4937.911, y = 2375.835 } },   -- Fatal Precision
    { op = "move", node = 3040026531, x = 4416.699, y = 1595.914, expect = { x = 4581.69, y = 1633.062 } },   -- Multi Shot Trigger
    { op = "move", node = 3060709718, x = 4043.778, y = 1523.797, expect = { x = 4215.052, y = 1535.339 } },   -- Multi Shot Spread
    { op = "move", node = 3092706612, x = 5323.204, y = 5724.433, expect = { x = 5245.883, y = 5779.591 } },   -- Shared Misery
    { op = "move", node = 3126571237, x = 3708.341, y = 2345.917, expect = { x = 4100.359, y = 3621.389 } },   -- Fisherman’s Resolve
    { op = "move", node = 3147036259, x = 2630.987, y = 3209.6, expect = { x = 2057.839, y = 2649.026 } },   -- Strategic Maneuver
    { op = "move", node = 3166359215, x = 2793.059, y = 4439.291, expect = { x = 2701.183, y = 4471.707 } },   -- Strength
    { op = "move", node = 3170981638, x = 2030.049, y = 3081.397, expect = { x = 2201.466, y = 3183.9 } },   -- Upwards Slash Attack
    { op = "move", node = 3178698450, x = 5443.495, y = 2118.801, expect = { x = 5599.228, y = 2249.922 } },   -- Expose Weakness
    { op = "move", node = 3179300754, x = 4198.053, y = 1736.247, expect = { x = 4354.056, y = 1757.948 } },   -- Multi Shot
    { op = "move", node = 3242233909, x = 5780.509, y = 5246.726, expect = { x = 5183.561, y = 3998.234 } },   -- Counterstrike
    { op = "move", node = 3304713733, x = 1511.343, y = 3330.549, expect = { x = 1703.095, y = 3382.131 } },   -- Splash Dash
    { op = "move", node = 3316523540, x = 5763.991, y = 4642.04, expect = { x = 5671.288, y = 4607.714 } },   -- Fire Resistance
    { op = "move", node = 3337133885, x = 2716.55, y = 4741, expect = { x = 2459.074, y = 4887.193 } },   -- Bash
    { op = "move", node = 3390913916, x = 3742.653, y = 2540.515, expect = { x = 3725.198, y = 2445.01 } },   -- Bounty Bonanza
    { op = "move", node = 3408597457, x = 4081.882, y = 2124.587, expect = { x = 3987.803, y = 2077.505 } },   -- Bee Sting
    { op = "move", node = 3433516950, x = 1956.721, y = 4360.285, expect = { x = 1859.442, y = 4374.365 } },   -- Whirlwind Crescendo
    { op = "move", node = 3435349512, x = 3362.499, y = 6375.649, expect = { x = 3388.205, y = 6277.598 } },   -- Earth Aura
    { op = "move", node = 344823068, x = 4445.646, y = 2586.591, expect = { x = 4356.858, y = 2664.287 } },   -- Barrage
    { op = "move", node = 3519088837, x = 2735.113, y = 4223.034, expect = { x = 2640.046, y = 4240.769 } },   -- Strength
    { op = "move", node = 3532424874, x = 4434.712, y = 2377.631, expect = { x = 4409.58, y = 2472.575 } },   -- Puncture
    { op = "move", node = 3651771067, x = 4950.522, y = 1933.503, expect = { x = 4804.12, y = 1874.998 } },   -- Dexterity
    { op = "move", node = 3655395818, x = 5513.704, y = 5270.148, expect = { x = 4278.703, y = 4278.215 } },   -- Saviour
    { op = "move", node = 3763211473, x = 6650.812, y = 4201.526, expect = { x = 4562.368, y = 6099.475 } },   -- Exalted
    { op = "move", node = 3781823445, x = 2479.577, y = 4711.325, expect = { x = 2210.394, y = 4834.647 } },   -- Constitution
    { op = "move", node = 3804983481, x = 2377.631, y = 4434.712, expect = { x = 2422.857, y = 4420.925 } },   -- Relentless
    { op = "move", node = 3830325263, x = 3407.944, y = 2972.992, expect = { x = 3300.18, y = 2789.037 } },   -- Kick
    { op = "move", node = 3861731929, x = 5003.657, y = 5928.007, expect = { x = 4918.228, y = 5969.764 } },   -- Intelligence
    { op = "move", node = 3870348226, x = 4756.182, y = 5825.586, expect = { x = 4339.624, y = 5743.265 } },   -- Sting
    { op = "move", node = 3904289011, x = 2626.849, y = 4965.293, expect = { x = 2383.271, y = 5133.63 } },   -- Strength
    { op = "move", node = 4023524580, x = 2854.798, y = 3693.144, expect = { x = 2762.189, y = 3668.365 } },   -- Soaked Dog
    { op = "move", node = 4039776277, x = 3644.173, y = 6267.472, expect = { x = 3659.35, y = 6167.25 } },   -- Martyr
    { op = "move", node = 4071143870, x = 1900.464, y = 3437.431, expect = { x = 1955.158, y = 3451.933 } },   -- Athlete
    { op = "move", node = 4166833546, x = 4562.368, y = 6099.475, expect = { x = 5295.512, y = 3526.658 } },   -- Spirit
    { op = "move", node = 4239066035, x = 3123.152, y = 5880.407, expect = { x = 3163.991, y = 5788.35 } },   -- Strength
    { op = "move", node = 4259351834, x = 5253.605, y = 4584.566, expect = { x = 5231.474, y = 4628.359 } },   -- Dark Arts
    { op = "move", node = 4272552236, x = 2250.131, y = 5114.789, expect = { x = 1959.816, y = 4746.776 } },   -- Barbarian
    { op = "move", node = 504202023, x = 5018.983, y = 4781.893, expect = { x = 5525.564, y = 4408.569 } },   -- Totem Mastery
    { op = "move", node = 521283386, x = 4000, y = 2616.8, expect = { x = 4562.558, y = 1902.866 } },   -- Ranger
    { op = "move", node = 530860338, x = 4842.497, y = 1710.541, expect = { x = 4681.094, y = 1660.122 } },   -- Echoing Explosives
    { op = "move", node = 601427122, x = 2265.693, y = 3281.627, expect = { x = 2322.995, y = 3421.592 } },   -- Constitution
    { op = "move", node = 610475778, x = 5646.05, y = 5263.058, expect = { x = 5518.26, y = 5263.965 } },   -- Intelligence
    { op = "move", node = 660703408, x = 3308.4, y = 5197.886, expect = { x = 3539.954, y = 5715.213 } },   -- Constitution
    { op = "move", node = 677895850, x = 4257.92, y = 5959.095, expect = { x = 5360.98, y = 3762.989 } },   -- Spirit
    { op = "move", node = 712870937, x = 5945.98, y = 4343.129, expect = { x = 5942.174, y = 4341.787 } },   -- Frost
    { op = "move", node = 728443669, x = 3456.986, y = 6028.526, expect = { x = 3482.718, y = 5930.482 } },   -- Thick Skin
    { op = "move", node = 770186136, x = 5599.228, y = 2249.922, expect = { x = 5294.929, y = 2333.663 } },   -- Dagger Mastery
    { op = "move", node = 856922754, x = 4866.794, y = 2334.903, expect = { x = 4256.164, y = 3046.739 } },   -- Marksman
    { op = "move", node = 899622224, x = 1614.163, y = 4639.283, expect = { x = 1712.714, y = 4614.346 } },   -- Strength
    { op = "move", node = "arcane_charge", x = 4339.624, y = 5743.265 },
    { op = "move", node = "arrow_burst", x = 4356.858, y = 2664.287 },
    { op = "move", node = "arrow_burst_simple", x = 4306.856, y = 2854.798 },
    { op = "move", node = "artillery", x = 4513.222, y = 1685.007 },
    { op = "move", node = "barbarian_shout", x = 2050.326, y = 4709.623 },
    { op = "move", node = "bards_melody", x = 5383.2, y = 4000 },
    { op = "move", node = "boar_companion", x = 3121.419, y = 1586.118 },
    { op = "move", node = "breathing_technique", x = 1957.484, y = 3256.585 },
    { op = "move", node = "catch_breath", x = 2602.451, y = 2603.966 },
    { op = "move", node = "cleave", x = 2334.926, y = 5397.163 },
    { op = "move", node = "combat_medicine", x = 5047.932, y = 5047.932 },
    { op = "move", node = "conjuration_totems", x = 5213.983, y = 4850.04 },
    { op = "move", node = "consecrated_parry", x = 3499.885, y = 5871.861 },
    { op = "move", node = "cornered_beast", x = 2326.791, y = 4146.387 },
    { op = "move", node = "dagger_lunge", x = 5397.163, y = 2334.926 },
    { op = "move", node = "death_from_above", x = 2258.529, y = 3661.241 },
    { op = "move", node = "dice_and_slice", x = 5133.387, y = 2381.356 },
    { op = "move", node = "drenched_dog", x = 2663.931, y = 3642.001 },
    { op = "move", node = "echoing_throwables", x = 5861.441, y = 2696.605 },
    { op = "move", node = "elemental_fire", x = 5186.631, y = 3508.481 },
    { op = "move", node = "elemental_ice", x = 5350.413, y = 3700.621 },
    { op = "move", node = "elemental_lightning", x = 5319.181, y = 3584.064 },
    { op = "move", node = "elemental_poison", x = 5273.412, y = 3832.352 },
    { op = "move", node = "evasion_lunge", x = 3918.999, y = 5377.948 },
    { op = "move", node = "fancy_footwork", x = 4663.402, y = 2849.833 },
    { op = "move", node = "far_shot", x = 4639.283, y = 1614.163 },
    { op = "move", node = "feather_fall", x = 5813.236, y = 4485.855 },
    { op = "move", node = "flame_protect_me", x = 5366.13, y = 5141.58 },
    { op = "move", node = "flurry", x = 5143.133, y = 2637.667 },
    { op = "move", node = "focus_all_weapons", x = 3021.93, y = 4978.07 },
    { op = "move", node = "focus_daggers", x = 5362.333, y = 2856.867 },
    { op = "move", node = "focus_tools", x = 4100.359, y = 3621.389 },
    { op = "move", node = "focus_two_handed", x = 2232.921, y = 4473.752 },
    { op = "move", node = "full_belly", x = 2639.935, y = 2057.626 },
    { op = "move", node = "glider_turn", x = 5166.579, y = 3256.807 },
    { op = "move", node = "grabbing_hook", x = 4187.634, y = 3948.293 },
    { op = "move", node = "gust", x = 5226.913, y = 3361.309 },
    { op = "move", node = "heavily_fortified", x = 2328.851, y = 4608.249 },
    { op = "move", node = "hook_dash", x = 4278.703, y = 4278.215 },
    { op = "move", node = "indomitable", x = 2124.587, y = 4081.882 },
    { op = "move", node = "lightly_fortified", x = 3667.573, y = 5240.635 },
    { op = "move", node = "long_throw", x = 5581.302, y = 2989.471 },
    { op = "move", node = "maim", x = 2602.837, y = 5665.074 },
    { op = "move", node = "marshwalker", x = 3278.252, y = 3059.4 },
    { op = "move", node = "mend_pet", x = 3284.003, y = 1327.863 },
    { op = "move", node = "momentum", x = 3539.716, y = 5717.802 },
    { op = "move", node = "murder_of_crows", x = 3827.78, y = 2031.519 },
    { op = "move", node = "night_song", x = 5183.561, y = 3998.234 },
    { op = "move", node = "persistent_caster", x = 5431.502, y = 4383.57 },
    { op = "move", node = "point_blank", x = 4713.034, y = 1738.546 },
    { op = "move", node = "quick_roll", x = 4590.739, y = 2975.19 },
    { op = "move", node = "quickdraw", x = 4555.99, y = 1492.091 },
    { op = "move", node = "rapid_blink", x = 4849.363, y = 5333.233 },
    { op = "move", node = "rapid_recovery", x = 1859.422, y = 3622.558 },
    { op = "move", node = "rat_king", x = 3639.715, y = 1956.721 },
    { op = "move", node = "rat_mischief", x = 3810.558, y = 1834.671 },
    { op = "move", node = "recovery", x = 1703.095, y = 3382.131 },
    { op = "move", node = "riposte", x = 2885.211, y = 5749.869 },
    { op = "move", node = "sapper", x = 6051.344, y = 2811.807 },
    { op = "move", node = "second_wind", x = 2091.331, y = 3488.574 },
    { op = "move", node = "sidestep", x = 5020.048, y = 2543.22 },
    { op = "move", node = "smithing", x = 2812.343, y = 2812.343 },
    { op = "move", node = "snowwalker", x = 3059.4, y = 3278.252 },
    { op = "move", node = "spellblade", x = 4281.066, y = 5566.286 },
    { op = "move", node = "spiked_shell", x = 3324.168, y = 5856.833 },
    { op = "move", node = "steady_aim", x = 4772.454, y = 1550.092 },
    { op = "move", node = "steady_footing", x = 4000.028, y = 2814.994 },
    { op = "move", node = "sunder", x = 2463.033, y = 5536.967 },
    { op = "move", node = "thrown_traps", x = 3776.966, y = 2735.113 },
    { op = "move", node = "tiger_companion", x = 3553.933, y = 1470.226 },
    { op = "move", node = "veil_of_night", x = 3290.936, y = 2048.415 },
    { op = "move", node = "venom_boss_bane", x = 5881.199, y = 2556.505 },
    { op = "move", node = "venom_plunge", x = 2282.198, y = 3539.716 },
    { op = "move", node = "versatile_combatant", x = 2183.584, y = 5816.416 },
    { op = "move", node = "vs_scavenger", x = 3425.543, y = 2421.692 },
    { op = "move", node = "wandweaving", x = 4729.932, y = 5402.187 },
    { op = "move", node = "wolf_companion", x = 3335.146, y = 1518.73 },
    { op = "move", node = "zealous_reserves", x = 5618.644, y = 5133.387 },
    { op = "unlink", a = 1393481644, b = 1087433670 },   -- Mithridatist - Eagle Eye
    { op = "unlink", a = 1393481644, b = 232558175 },   -- Mithridatist - Snake Eater
    { op = "unlink", a = 1365862896, b = 882997635 },   -- Survival Instinct - Runner
    { op = "unlink", a = 1365862896, b = 1393481644 },   -- Survival Instinct - Mithridatist
    { op = "unlink", a = 3830325263, b = 2555735449 },   -- Kick - Endurance
    { op = "unlink", a = 1393481644, b = 1669339746 },   -- Mithridatist - Endurance
    { op = "unlink", a = 2661746342, b = 2555735449 },   -- Dexterity - Endurance
    { op = "link", a = 2555735449, b = 1365862896 },   -- Endurance - Survival Instinct
    { op = "unlink", a = 856922754, b = 2282076069 },   -- Marksman - Dexterity
    { op = "unlink", a = 856922754, b = 1087433670 },   -- Marksman - Eagle Eye
    { op = "unlink", a = 856922754, b = 226037501 },   -- Marksman - Counter Battery
    { op = "unlink", a = 856922754, b = 1442728401 },   -- Marksman - Sniper
    { op = "unlink", a = 856922754, b = 293824207 },   -- Marksman - Silent Stride
    { op = "unlink", a = 856922754, b = 344823068 },   -- Marksman - Barrage
    { op = "unlink", a = 3005573120, b = 543522262 },   -- Fatal Precision - Blessed Arrows
    { op = "unlink", a = 3005573120, b = 137870545 },   -- Fatal Precision - Vitality Surge
    { op = "unlink", a = 3005573120, b = 2968145550 },   -- Fatal Precision - Slice And Dice
    { op = "link", a = 2968145550, b = 856922754 },   -- Slice And Dice - Marksman
    { op = "link", a = 856922754, b = 543522262 },   -- Marksman - Blessed Arrows
    { op = "link", a = 856922754, b = 137870545 },   -- Marksman - Vitality Surge
    { op = "link", a = 226037501, b = 3005573120 },   -- Counter Battery - Fatal Precision
    { op = "link", a = 1442728401, b = 3005573120 },   -- Sniper - Fatal Precision
    { op = "link", a = 3005573120, b = 2282076069 },   -- Fatal Precision - Dexterity
    { op = "unlink", a = 2276004814, b = 2233896186 },   -- Vukah Language - Dexterity
    { op = "unlink", a = 2276004814, b = 237479378 },   -- Vukah Language - Endurance
    { op = "unlink", a = 3242233909, b = 2826484814 },   -- Counterstrike - Mana Currents
    { op = "unlink", a = 3242233909, b = 3166875476 },   -- Counterstrike - Mage Apprentice
    { op = "unlink", a = 3655395818, b = 1376932952 },   -- Saviour - Spark
    { op = "unlink", a = 1769595312, b = 2233896186 },   -- Calm Spirit - Dexterity
    { op = "unlink", a = 1769595312, b = 237479378 },   -- Calm Spirit - Endurance
    { op = "unlink", a = 3178698450, b = 2832342611 },   -- Expose Weakness - Endurance
    { op = "unlink", a = 3178698450, b = 1262972838 },   -- Expose Weakness - Graceful Stride
    { op = "link", a = 770186136, b = 2832342611 },   -- Dagger Mastery - Endurance
    { op = "link", a = 770186136, b = 1262972838 },   -- Dagger Mastery - Graceful Stride
    { op = "unlink", a = 3178698450, b = 770186136 },   -- Expose Weakness - Dagger Mastery
    { op = "unlink", a = 1222197801, b = 1078926128 },   -- Swiftshot Sustenance - Endurance
    { op = "unlink", a = 1222197801, b = 1444116688 },   -- Swiftshot Sustenance - Dexterity
    { op = "link", a = 2166505620, b = 1078926128 },   -- Rebound - Endurance
    { op = "unlink", a = 660703408, b = 3576056527 },   -- Constitution - Absorb
    { op = "unlink", a = 660703408, b = 3086646529 },   -- Constitution - Constitution
    { op = "link", a = 2346031477, b = 728443669 },   -- Nemesis - Thick Skin
    { op = "link", a = 4039776277, b = 728443669 },   -- Martyr - Thick Skin
    { op = "unlink", a = 660703408, b = 220208207 },   -- Constitution - Soul Leech
    { op = "unlink", a = 4272552236, b = 3377542145 },   -- Barbarian - Heavy Hitter
    { op = "unlink", a = 4272552236, b = 3781823445 },   -- Barbarian - Constitution
    { op = "unlink", a = 4272552236, b = 2751446638 },   -- Barbarian - Brute
    { op = "unlink", a = 4272552236, b = 1757117632 },   -- Barbarian - Blood Rage
    { op = "unlink", a = 4272552236, b = 899622224 },   -- Barbarian - Strength
    { op = "unlink", a = 3147036259, b = 1444116688 },   -- Strategic Maneuver - Dexterity
    { op = "unlink", a = 3147036259, b = 3304713733 },   -- Strategic Maneuver - Splash Dash
    { op = "unlink", a = 3147036259, b = 2932169734 },   -- Strategic Maneuver - Endurance
    { op = "link", a = 643526784, b = 3147036259 },   -- Constitution - Strategic Maneuver
    { op = "link", a = 601427122, b = 3147036259 },   -- Constitution - Strategic Maneuver
    { op = "link", a = 3147036259, b = 2166505620 },   -- Strategic Maneuver - Rebound
    { op = "unlink", a = 2508204276, b = 190967951 },   -- Swift Blades - Strength
    { op = "unlink", a = 3126571237, b = 2467630731 },   -- Fisherman’s Resolve - Spark
    { op = "unlink", a = 3804983481, b = 1757117632 },   -- Relentless - Blood Rage
    { op = "unlink", a = 3904289011, b = 3646732803 },   -- Strength - Constitution
    { op = "unlink", a = 4239066035, b = 3980909207 },   -- Strength - Strength
    { op = "link", a = 3646732803, b = 4272552236 },   -- Constitution - Barbarian
    { op = "unlink", a = 293824207, b = 494749233 },   -- Silent Stride - Airborne
    { op = "link", a = 237479378, b = 2661746342 },   -- Endurance - Dexterity
    { op = "link", a = 237479378, b = 3126571237 },   -- Endurance - Fisherman’s Resolve
    { op = "unlink", a = 504202023, b = 3675065567 },   -- Totem Mastery - Iceman
    { op = "unlink", a = 504202023, b = 1778625218 },   -- Totem Mastery - Arsonist
    { op = "unlink", a = 2632701081, b = 3901216476 },   -- Wand Evasion Attack - Unity
    { op = "unlink", a = 2632701081, b = 3232917652 },   -- Wand Evasion Attack - Life Burst
    { op = "unlink", a = 2632701081, b = 3870348226 },   -- Wand Evasion Attack - Sting
    { op = "link", a = 1667913488, b = 2632701081 },   -- Evasion Attack - Wand Evasion Attack
    { op = "link", a = 1407590399, b = 504202023 },   -- Bone to Ash - Totem Mastery
    { op = "link", a = 226037501, b = 1222197801 },   -- Counter Battery - Swiftshot Sustenance
    { op = "link", a = 226037501, b = 344823068 },   -- Counter Battery - Barrage
    { op = "unlink", a = 3870348226, b = 3232917652 },   -- Sting - Life Burst
    { op = "link", a = 738565796, b = 3870348226 },   -- Arcane Proliferation - Sting
    { op = "unlink", a = 521283386, b = 2054949573 },   -- Ranger - Eagle's Bane
    { op = "unlink", a = 521283386, b = 543522262 },   -- Ranger - Blessed Arrows
    { op = "unlink", a = 521283386, b = 3179300754 },   -- Ranger - Multi Shot
    { op = "unlink", a = 521283386, b = 3651771067 },   -- Ranger - Dexterity
    { op = "unlink", a = 521283386, b = 1573526808 },   -- Ranger - Bow Specialization
    { op = "link", a = 1087433670, b = 3179300754 },   -- Eagle Eye - Multi Shot
    { op = "link", a = 1087433670, b = 3651771067 },   -- Eagle Eye - Dexterity
    { op = "link", a = 1087433670, b = 1573526808 },   -- Eagle Eye - Bow Specialization
    { op = "link", a = 2054949573, b = 1087433670 },   -- Eagle's Bane - Eagle Eye
    { op = "link", a = 543522262, b = 1087433670 },   -- Blessed Arrows - Eagle Eye
    { op = "unlink", a = 2877196577, b = 610475778 },   -- Healing Revive - Intelligence
    { op = "unlink", a = 1101080504, b = 1707727214 },   -- Righteous Fire - Spirit
    { op = "link", a = 1707727214, b = 3242233909 },   -- Spirit - Counterstrike
    { op = "link", a = 3242233909, b = 610475778 },   -- Counterstrike - Intelligence
    { op = "link", a = 3653629718, b = 660703408 },   -- Veteran - Constitution
    { op = "unlink", a = 2489448655, b = 3519088837 },   -- Titan Edge - Strength
    { op = "unlink", a = 4166833546, b = 2826484814 },   -- Spirit - Mana Currents
    { op = "unlink", a = 4166833546, b = 2357176191 },   -- Spirit - Blast and Cast
    { op = "unlink", a = 677895850, b = 2826484814 },   -- Spirit - Mana Currents
    { op = "unlink", a = 677895850, b = 2150218293 },   -- Spirit - Quick Charge
    { op = "unlink", a = 2460851263, b = 408134555 },   -- Arcane Concentration - Spellslinger
    { op = "link", a = 1966155335, b = 2460851263 },   -- Divine Surge - Arcane Concentration
    { op = "unlink", a = 3763211473, b = 3861731929 },   -- Exalted - Intelligence
    { op = "unlink", a = 3763211473, b = 2134094382 },   -- Exalted - Aerial Wand Attack
    { op = "link", a = 4166833546, b = 2134094382 },   -- Spirit - Aerial Wand Attack
    { op = "link", a = 4166833546, b = 3861731929 },   -- Spirit - Intelligence
    { op = "link", a = 1263598172, b = 3763211473 },   -- Shock Resistance - Exalted
    { op = "link", a = 2134094382, b = 677895850 },   -- Aerial Wand Attack - Spirit
    { op = "link", a = 677895850, b = 3232917652 },   -- Spirit - Life Burst
    { op = "link", a = 1819719245, b = 3655395818 },   -- Intelligence - Saviour
    { op = "unlink", a = 2751446638, b = 3804983481 },   -- Brute - Relentless
    { op = "unlink", a = 2751446638, b = 3166359215 },   -- Brute - Strength
    { op = "unlink", a = 2751446638, b = 3781823445 },   -- Brute - Constitution
    { op = "link", a = 2751446638, b = 3519088837 },   -- Brute - Strength
    { op = "link", a = 2751446638, b = 2489448655 },   -- Brute - Titan Edge
    { op = "unlink", a = 1444116688, b = 2166505620 },   -- Dexterity - Rebound
    { op = "unlink", a = 1444116688, b = 1779930900 },   -- Dexterity - Good Metabolism
    { op = "link", a = 1669339746, b = 232558175 },   -- Endurance - Snake Eater
    { op = "link", a = "arrow_burst", b = "arrow_burst_simple" },
    { op = "link", a = "full_belly", b = 2998370207 },   -- Last Meal
    { op = "link", a = "rat_mischief", b = "rat_king" },
    { op = "link", a = "recovery", b = "rapid_recovery" },
    { op = "link", a = "venom_boss_bane", b = 2561298721 },   -- Venom Mastery
    { op = "link", a = "death_from_above", b = 2517449291 },   -- Crash Down Attack
    { op = "link", a = 237479378, b = "vs_scavenger" },   -- Endurance
    { op = "link", a = 1667913488, b = "evasion_lunge" },   -- Evasion Attack
    { op = "link", a = "tiger_companion", b = "mend_pet" },
    { op = "link", a = 2233896186, b = "rat_king" },   -- Dexterity
    { op = "link", a = "rat_king", b = 237479378 },   -- Endurance
    { op = "link", a = 3166875476, b = "night_song" },   -- Mage Apprentice
    { op = "link", a = 2826484814, b = "night_song" },   -- Mana Currents
    { op = "link", a = "night_song", b = "bards_melody" },
    { op = "link", a = 2517449291, b = "venom_plunge" },   -- Crash Down Attack
    { op = "link", a = 1003933989, b = "echoing_throwables" },   -- Shell Shock
    { op = "link", a = 1003933989, b = "sapper" },   -- Shell Shock
    { op = "link", a = 2701798535, b = "flurry" },   -- Dexterity
    { op = "link", a = 2701798535, b = "focus_daggers" },   -- Dexterity
    { op = "link", a = "focus_daggers", b = 1082068405 },   -- Veiled Vigor
    { op = "link", a = "flurry", b = 1082068405 },   -- Veiled Vigor
    { op = "link", a = 856922754, b = "dice_and_slice" },   -- Marksman
    { op = "link", a = "dice_and_slice", b = 2832342611 },   -- Endurance
    { op = "link", a = 1003933989, b = "long_throw" },   -- Shell Shock
    { op = "link", a = 3088989644, b = "glider_turn" },   -- Updraft
    { op = "link", a = 29426941, b = "hook_dash" },   -- Giant Slayer Hook
    { op = "link", a = 1149171418, b = "focus_all_weapons" },   -- Strength
    { op = "link", a = 237479378, b = "veil_of_night" },   -- Endurance
    { op = "link", a = "veil_of_night", b = 2233896186 },   -- Dexterity
    { op = "link", a = 2233896186, b = "tiger_companion" },   -- Dexterity
    { op = "link", a = "veil_of_night", b = 1769595312 },   -- Calm Spirit
    { op = "link", a = "veil_of_night", b = 2276004814 },   -- Vukah Language
    { op = "link", a = 4071143870, b = "second_wind" },   -- Athlete
    { op = "link", a = 4071143870, b = "recovery" },   -- Athlete
    { op = "link", a = 770186136, b = "dagger_lunge" },   -- Dagger Mastery
    { op = "link", a = "dagger_lunge", b = 3178698450 },   -- Expose Weakness
    { op = "link", a = 728443669, b = "consecrated_parry" },   -- Thick Skin
    { op = "link", a = "momentum", b = 220208207 },   -- Soul Leech
    { op = "link", a = "momentum", b = 3576056527 },   -- Absorb
    { op = "link", a = 3646732803, b = "sunder" },   -- Constitution
    { op = "link", a = 3646732803, b = "cleave" },   -- Constitution
    { op = "link", a = "sunder", b = 3980909207 },   -- Strength
    { op = "link", a = "maim", b = 3980909207 },   -- Strength
    { op = "link", a = "maim", b = "sunder" },
    { op = "link", a = "sunder", b = "cleave" },
    { op = "link", a = 2791798199, b = "focus_tools" },   -- Felling Axe Specialization
    { op = "link", a = "indomitable", b = 3433516950 },   -- Whirlwind Crescendo
    { op = "link", a = "cornered_beast", b = 2489448655 },   -- Titan Edge
    { op = "link", a = 3804983481, b = "focus_two_handed" },   -- Relentless
    { op = "link", a = "focus_two_handed", b = 1757117632 },   -- Blood Rage
    { op = "link", a = 3980909207, b = "riposte" },   -- Strength
    { op = "link", a = "maim", b = "riposte" },
    { op = "link", a = "riposte", b = 4239066035 },   -- Strength
    { op = "link", a = "barbarian_shout", b = 3377542145 },   -- Heavy Hitter
    { op = "link", a = "barbarian_shout", b = 1757117632 },   -- Blood Rage
    { op = "link", a = "barbarian_shout", b = 899622224 },   -- Strength
    { op = "link", a = 190967951, b = "cleave" },   -- Strength
    { op = "link", a = 190967951, b = "maim" },   -- Strength
    { op = "link", a = 190967951, b = "sunder" },   -- Strength
    { op = "link", a = 190967951, b = "versatile_combatant" },   -- Strength
    { op = "link", a = "cleave", b = 4272552236 },   -- Barbarian
    { op = "link", a = "snowwalker", b = 882997635 },   -- Runner
    { op = "link", a = "marshwalker", b = 882997635 },   -- Runner
    { op = "link", a = 3005573120, b = "arrow_burst_simple" },   -- Fatal Precision
    { op = "link", a = 3005573120, b = "quick_roll" },   -- Fatal Precision
    { op = "link", a = "quick_roll", b = 494749233 },   -- Airborne
    { op = "link", a = "far_shot", b = "quickdraw" },
    { op = "link", a = "far_shot", b = "steady_aim" },
    { op = "link", a = 2238298807, b = "persistent_caster" },   -- Intelligence
    { op = "link", a = 3901216476, b = "spellblade" },   -- Unity
    { op = "link", a = "spellblade", b = 3232917652 },   -- Life Burst
    { op = "link", a = "spellblade", b = "arcane_charge" },
    { op = "link", a = "arcane_charge", b = 3232917652 },   -- Life Burst
    { op = "link", a = "arcane_charge", b = 2134094382 },   -- Aerial Wand Attack
    { op = "link", a = 1210493692, b = "wandweaving" },   -- Wand Specialization
    { op = "link", a = "wandweaving", b = 738565796 },   -- Arcane Proliferation
    { op = "link", a = 1087433670, b = "far_shot" },   -- Eagle Eye
    { op = "link", a = 1087433670, b = "artillery" },   -- Eagle Eye
    { op = "link", a = 1087433670, b = "point_blank" },   -- Eagle Eye
    { op = "link", a = 3005573120, b = "steady_footing" },   -- Fatal Precision
    { op = "link", a = "steady_footing", b = 521283386 },   -- Ranger
    { op = "link", a = 1980671994, b = "flame_protect_me" },   -- Life Essences
    { op = "link", a = "flame_protect_me", b = 610475778 },   -- Intelligence
    { op = "link", a = 1023573379, b = "lightly_fortified" },   -- Heavy Plates
    { op = "link", a = 2826484814, b = "elemental_fire" },   -- Mana Currents
    { op = "link", a = 2826484814, b = "elemental_poison" },   -- Mana Currents
    { op = "link", a = 2826484814, b = "elemental_lightning" },   -- Mana Currents
    { op = "link", a = 2826484814, b = "elemental_ice" },   -- Mana Currents
    { op = "link", a = "elemental_poison", b = 597251164 },   -- Spirit
    { op = "link", a = "elemental_fire", b = 939257483 },   -- Intelligence
    { op = "link", a = "elemental_ice", b = 597251164 },   -- Spirit
    { op = "link", a = "elemental_lightning", b = 939257483 },   -- Intelligence
    { op = "link", a = "combat_medicine", b = 1468975901 },   -- Spirit
    { op = "link", a = "heavily_fortified", b = 3166359215 },   -- Strength
    { op = "link", a = "heavily_fortified", b = 3804983481 },   -- Relentless
    { op = "link", a = "heavily_fortified", b = "barbarian_shout" },
    { op = "link", a = 3781823445, b = "heavily_fortified" },   -- Constitution
    { op = "link", a = "catch_breath", b = "smithing" },
    { op = "link", a = "catch_breath", b = 2166505620 },   -- Rebound
    { op = "link", a = "catch_breath", b = 1779930900 },   -- Good Metabolism
    { op = "link", a = 2233896186, b = "wolf_companion" },   -- Dexterity
    { op = "link", a = 2233896186, b = "boar_companion" },   -- Dexterity
    { op = "link", a = "boar_companion", b = "mend_pet" },
    { op = "link", a = "wolf_companion", b = "mend_pet" },
    { op = "link", a = 4023524580, b = "drenched_dog" },   -- Soaked Dog
    { op = "link", a = 232558175, b = "steady_footing" },   -- Snake Eater
    { op = "link", a = 232558175, b = 3830325263 },   -- Snake Eater - Kick
    { op = "set_class", node = "veil_of_night", value = "Ranger" },
    { op = "set_class", node = "rat_king", value = "Ranger" },
    { op = "set_class", node = "rat_mischief", value = "Ranger" },
    { op = "set_class", node = "quickdraw", value = "Ranger" },
    { op = "set_class", node = "sapper", value = "Ranger" },
    { op = "set_class", node = "elemental_fire", value = "Mage" },
    { op = "set_class", node = "elemental_lightning", value = "Mage" },
    { op = "set_class", node = "elemental_ice", value = "Mage" },
    { op = "set_class", node = "elemental_poison", value = "Mage" },
    { op = "set_class", node = "night_song", value = "Mage" },
    { op = "set_class", node = "bards_melody", value = "Mage" },
    { op = "set_class", node = "persistent_caster", value = "Mage" },
    { op = "set_class", node = "flame_protect_me", value = "Mage" },
    { op = "set_class", node = "combat_medicine", value = "Mage" },
    { op = "set_class", node = "wandweaving", value = "Mage" },
    { op = "set_class", node = "spellblade", value = "Mage" },
    { op = "set_class", node = "arcane_charge", value = "Mage" },
    { op = "set_class", node = "evasion_lunge", value = "Warrior" },
    { op = "set_class", node = "lightly_fortified", value = "Warrior" },
    { op = "set_class", node = "momentum", value = "Warrior" },
    { op = "set_class", node = "consecrated_parry", value = "Warrior" },
    { op = "set_class", node = "focus_all_weapons", value = "Warrior" },
    { op = "set_class", node = "sunder", value = "Warrior" },
    { op = "set_class", node = "cleave", value = "Warrior" },
    { op = "set_class", node = "maim", value = "Warrior" },
    { op = "set_class", node = "riposte", value = "Warrior" },
    { op = "set_class", node = "versatile_combatant", value = "Warrior" },
    { op = "set_class", node = "heavily_fortified", value = "Warrior" },
    { op = "set_class", node = "focus_two_handed", value = "Warrior" },
    { op = "set_class", node = "barbarian_shout", value = "Warrior" },
    { op = "set_class", node = "cornered_beast", value = "Warrior" },
    { op = "set_class", node = "indomitable", value = "Warrior" },
    { op = "set_class", node = "venom_plunge", value = "Warrior" },
    { op = "set_class", node = "death_from_above", value = "Warrior" },
    { op = "set_class", node = "second_wind", value = "Warrior" },
    { op = "set_class", node = "recovery", value = "Warrior" },
    { op = "set_class", node = "rapid_recovery", value = "Warrior" },
    { op = "set_class", node = "hook_dash", value = "Neutral" },
    { op = "set_class", node = "focus_tools", value = "Neutral" },
    { op = "link", a = "quick_roll", b = "fancy_footwork" },
    { op = "link", a = 3904289011, b = 3141319256 },   -- Strength - Slasher
    { op = "link", a = "recovery", b = "breathing_technique" },
    { op = "unlink", a = 291846185, b = 2778233134 },   -- Inner Fires - Well Rested
    { op = "unlink", a = 291846185, b = 1148578013 },   -- Inner Fires - Airborne Architect
    { op = "link", a = 3206142296, b = "grabbing_hook" },   -- Grounding Hook
    { op = "link", a = 3243069428, b = "rapid_blink" },   -- Blink
    { op = "link", a = 728443669, b = "spiked_shell" },   -- Thick Skin
    { op = "set_class", node = "murder_of_crows", value = "Ranger" },
    { op = "set_class", node = "mend_pet", value = "Ranger" },
    { op = "set_class", node = "tiger_companion", value = "Ranger" },
    { op = "set_class", node = "wolf_companion", value = "Ranger" },
    { op = "set_class", node = "boar_companion", value = "Ranger" },
    { op = "link", a = "rat_king", b = "murder_of_crows" },
    { op = "link", a = "thrown_traps", b = 2555735449 },   -- Endurance
    { op = "link", a = "catch_breath", b = 1444116688 },   -- Dexterity
    { op = "link", a = 1779930900, b = 291846185 },   -- Good Metabolism - Inner Fires
    { op = "set_class", node = "steady_footing", value = "Ranger" },
    { op = "set_class", node = "fancy_footwork", value = "Ranger" },
    { op = "set_class", node = "focus_daggers", value = "Ranger" },
    { op = "set_class", node = "smithing", value = "Ranger" },
    { op = "link", a = "flurry", b = "sidestep" },
    { op = "set_class", node = "venom_boss_bane", value = "Ranger" },
    { op = "link", a = 504202023, b = "conjuration_totems" },   -- Totem Mastery
    { op = "unlink", a = 2238298807, b = 1012172970 },   -- Intelligence - Wizard
    { op = "link", a = 2238298807, b = "feather_fall" },   -- Intelligence
    { op = "link", a = "feather_fall", b = 1012172970 },   -- Wizard
    { op = "set_class", node = "gust", value = "Ranger" },
    { op = "link", a = 3088989644, b = "gust" },   -- Updraft
    { op = "link", a = "flame_protect_me", b = "zealous_reserves" },
  },
}
