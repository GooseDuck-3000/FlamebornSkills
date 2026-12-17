# Better Skills

A skill tree overhaul for **Enshrouded**: 67 new skills placed into the game's own skill tree, a few vanilla skills
reworked, and the tree extended past the game's node limit. Every skill is a real node you buy with skill points, with
its own icon and tooltip; nothing replaces the vanilla tree, it grows it.

<!-- TODO banner: a screenshot of the whole tree (setting "Skill tree zoom-out" at 50, badges hidden) -->

## Requirements

- **Enshrouded** on Steam (Windows).
- **[ShroudForge](https://github.com/)** <!-- TODO link -->, the Lua mod loader. Tested with ShroudForge 1.8.4.
- The mod includes a small native plugin (`bin/better_skills_native.dll`) that ShroudForge loads. It is built for one
  exact game build; see [After a game update](#after-a-game-update).

## Install

1. Install ShroudForge and start the game once, so it creates the `mods` folder.
2. Download this repository (Code -> Download ZIP, or a release) and put the folder **aa-better-skills-core** into the
   game's **mods** folder, so that the file Enshrouded\mods\aa-better-skills-core\mod.json exists.
3. Start the game. The new skills appear in the skill tree; the startup log (ShroudForge's log folder) lists what was
   applied.

To uninstall, delete the folder. To play with the vanilla tree without uninstalling, turn off
**Apply skill tree changes** in the mod's settings and restart.

## The Skill key

Several active skills share one key (default **G**, setting **Skill key**). What it does depends on the situation:

| Situation | Skill |
|---|---|
| Sitting | Smithing: repair your equipment |
| Two-handed weapon in hand | Barbarian Shout |
| Bow in hand, out of combat | Summon or call your companion (Boar, Wolf or Tiger) |
| Wand or staff in hand | Begone! (vanilla, reworked) |

## Skills

### Melee

| Skill | What it does |
|---|---|
| Cleave | Sword and Greatsword hits have a 15 % chance to cleave the closest other enemy within 5 m and a 10 % chance to cleave the two closest. |
| Maim | Axe and Great Axe hits may Maim (slow 50 % for 8 s) and Rend (the enemy bleeds for the hit's damage again over 5 s; crits always Rend). |
| Sunder | Heavy attacks and Crash Down with Maces and Hammers break armor (+25 % physical damage taken); stunned enemies take +35 %; more stamina damage to bosses. |
| Versatile Combatant | A hit with a Sword, Axe or Mace primes the other two: their next hit triggers its specialization for sure. |
| Momentum | Each consecutive hit: +2 % damage and +3 % melee attack speed, up to +20 % / +30 %. Taking damage resets it. |
| Cornered Beast | +1 % melee damage per 2 % Health missing, up to +40 % at 20 % Health. |
| Indomitable | +1 % attack speed per 4 % Health missing, up to +20 % at 20 % Health. |
| Riposte | Landing a Parry makes your next attack or spell a guaranteed critical hit. |
| Consecrated Ground | Parrying with a Shield or Ward sets the ground ablaze; its strength follows your Parry. |
| Death from Above | Crash Down with a two-handed weapon or daggers hits enemies within 4 m instead of 2.4 m. |
| Barbarian Shout | With a two-handed weapon, the Skill key unleashes a shockwave that pushes enemies back and fills their stun bar. |
| Evasion Lunge | Your melee Evasion Attack dashes further forward. |
| Lightly Fortified | Enemy hits no longer interrupt your Heavy Attacks (you still take the damage). |
| Heavily Fortified | Enemy hits no longer interrupt your Light Attacks or tool swings. |
| Spellblade | One-handed weapon damage +5 % per point of Intelligence. |

### Daggers

| Skill | What it does |
|---|---|
| Flurry | Each dagger hit grants +1 Dexterity for 3 s, up to +10. |
| Dagger Lunge | Your dagger heavy attack lunges three times as far. |
| Poisoned Talons | Crash Down with Venomous Blades daggers always poisons. |
| Venom Bane | Venomous Blades poison deals 15 % more damage to bosses. |

### Bow

| Skill | What it does |
|---|---|
| Steady Aim | Holding full draw: +20 % damage, +20 % more per second held, up to +100 %. |
| Point Blank / Artillery | +25 % arrow damage close up (within 10 m) or far away (beyond 15 m), -25 % at the other range. Pick one. |
| Far Shot | Arrows leave your bow 33 % faster: they fly farther and drop less. |
| Quickdraw | For 3 s after a dodge, your bow draws faster. |
| Dice and Slice | After a bow crit, your next melee attack within 10 s deals +50 %. |
| Splinter Shot | Weak spot or backstab hits with simple arrows burst for half the damage on every enemy within 4 m. |
| Arrow Burst | Splinter Shot also works with Fire, Ice, Lightning and Poison arrows. |
| Steady Footing | Enemy hits no longer interrupt your dodges or drawing your bow. |
| Scavenger Bane | More damage against Scavengers. |

### Elements

| Skill | What it does |
|---|---|
| Pyromancy | Eternal Fire Arrows, Fire Bolt and Fire Ball scorch for 8 s; the flames spread to enemies nearby. |
| Cryomancy | Eternal Ice Arrows and Ice Bolt encrust in frost: -50 % movement speed for 8 s. |
| Venomancy | Poison Arrows and Acid Bite inflict Vile Poison: +15 % physical damage taken and poison over time. Combines with frost into Frozen Poison. |
| Electromancy | Eternal Voltaic Arrows and Chain Lightning drain enemy stamina until they are stunned. Combines with poison into Static Poison. |

### Magic

| Skill | What it does |
|---|---|
| Arcane Charge | Each melee hit shortens your next staff spell's charge time by 3 %, up to 60 %. |
| Concentration | Cancel a staff spell and keep its casting progress for 5 s. |
| Wandweaving | Wands fire faster, up to +24 % shots per second. |
| Flame, protect me | Physical and magical armor per point of Spirit. |
| Fancy Footwork | Move faster while aiming, charging or firing a bow, staff or wand. |

### Companions

| Skill | What it does |
|---|---|
| Boar Companion | Summon a Boar of your level: a tank that draws enemies to itself. |
| Wolf Companion | Summon a Wolf of your level: balanced. |
| Tiger Companion | Summon a Sabertooth of your level: high damage, draws less attention. |
| Mend Pet | Bandaging yourself also heals your companion over 10 s. |
| Rat King | Melee, bow and throwable hits may summon a Rat that fights for you for 15 s. |
| Rat Mischief | Rat King can keep more rats at a time. |

One companion at a time. Summon and call it back with the Skill key while holding a bow, out of combat.

### Survival and movement

| Skill | What it does |
|---|---|
| Recovery / Rapid Recovery | Regenerate Health while injured, scaling with Constitution. |
| Second Wind | Dropping below 20 % Health spends your Stamina and Mana for an instant heal (5 min cooldown). |
| Combat Medicine | Being hit no longer interrupts your bandages. |
| Full Belly | Requires Last Meal: food buffs last their full duration again and persist through death. |
| Fresh Air | More stamina regeneration out of combat and out of the Shroud. |
| Drenched Dog | Wet and Soaked weaken you less and wear off sooner. |
| Quick Roll | Each dodge carries you further. |
| Aerobatics | Your glider turns faster. |
| Hook Dash | The Giant Slayer Hook pulls you to any ground enemy, not only large ones. |
| Marshwalker / Snowwalker | Mud and tar, or snow, slow you down 75 % less. |
| Veil of Night | At night you move faster and enemies notice you less. |

### Utility

| Skill | What it does |
|---|---|
| Smithing | Sitting, the Skill key repairs your equipment like a repair kit. |
| Focus Gain (Weapons, Daggers, Two-Handed, Tools) | More Focus per hit with that kind of weapon or tool. |
| Long Throw | Throw explosive powder balls faster and farther. |
| Echoing Throwables | Enemies hit by a powder ball blast may trigger a second explosion. |
| Sapper | Powder balls deal more damage to terrain. |
| Melody: Heartseeker | Playing an instrument for 10 s grants a 30 min critical strike bonus, by instrument quality. |
| Melody of the Sun | Playing an instrument at night, sheltered and warm, passes the night like sleeping. |

Exact values per level are in each skill's tooltip in game.

### Vanilla skills changed

| Skill | Change |
|---|---|
| Begone! | With a wand or staff, the Skill key throws the magic punch. |
| Kick | Also pushes hard and launches grounded enemies, with Begone!'s glow and trail. |
| Sneak Attack | Entering combat also grants Ambush: +100 % dagger damage and +50 % movement speed for 5 s (45 s cooldown). |

## Settings

In ShroudForge's mod settings (changes need a restart unless noted):

| Setting | Default | What it does |
|---|---|---|
| Apply skill tree changes | on | Off: start with the vanilla skill tree without uninstalling. |
| Skill key | G | The shared key for the active skills above. |
| Skill tree zoom-out (%) | 100 | How far the skill tree zooms out. 100 = vanilla; lower lets you see more of the bigger tree. |
| Skill tree zoom: keep step count | off | With zoom-out below 100: off adds extra zoom steps, on spreads the same number of steps wider. |
| DLL debug logging | off | Writes the native plugin's diagnostic lines to the log. Turn on only when asked to for a bug report. |

## After a game update

The skills themselves are game data and survive most updates. The native plugin is tied to one exact game build: after
an update it refuses to start and says so in the log, and Better Skills waits for a new release. Until then:

- If the game or ShroudForge reports a problem, turn off **Apply skill tree changes** to play with the vanilla tree.
- ShroudForge itself often needs an update after a game patch.

## Bug reports

Open an issue with what happened, what you expected, and the ShroudForge log from that session. If asked, turn on
**DLL debug logging**, reproduce the problem and attach the new log.

Multiplayer has not been tested yet.

## Credits

- **ShroudForge**, the mod loader that makes this possible. <!-- TODO author / link -->
- **Kiln**, an MIT-licensed Enshrouded modding framework: research findings and patterns were learned from it. <!-- TODO link -->
- Icons: the game's own icons, free RPG icon packs <!-- TODO pack names, authors, licences -->, and icons from the
  Deadfire mod under its permissive licence <!-- TODO link -->.

## License

[MIT](LICENSE). Enshrouded and its assets belong to Keen Games; this mod is not affiliated with or endorsed by them.
