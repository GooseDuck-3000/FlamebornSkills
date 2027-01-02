// Flameborn Skills: the mod's C# part. Most of the mod is data (skills/, content/, impact/), generated from the Lua
// source by tools/build.py; this assembly adds what data cannot do:
//   * Natives.cs: Impact natives our programs call (IsBoss);
//   * OwnedNodes.cs: which of our nodes each player owns (the one cache every part reads);
//   * Speed.cs: attack and cast speed through Kiln's ActionSpeed (Momentum, Indomitable, Wandweaving);
//   * Fortify.cs: the Fortified nodes, two mid hooks of our own on the player's hit-reaction call (sigdb/ fragment);
//   * FullBelly.cs: food buffs at full length with Last Meal (hooks on the food time scale);
//   * SteadyAim.cs: Steady Aim's tiers from the bow's draw (the player's replicated ranged weapon);
//   * Cleave.cs: Cleave's second hits, Versatile Combatant's primed roll (damage events, Combat.Damage);
//   * Melody.cs: Melody: Heartseeker's crit buff after 10 s of playing an instrument;
//   * Concentration.cs: a cancelled staff charge keeps its progress for 5 s (Kiln's spell events); ConcentrationLook.cs: its
//     charge circle on the caster's own screen (a prediction wrap);
//   * FeatherFall.cs: Levitation: a staff cast in the air slows the fall, Bee Sting's formula (wraps after the game's airwolf_skill);
//   * Aerobatics.cs: an owner's glider turns faster (a mid hook of ours after the glider item lookup);
//   * HookDash.cs: the grappling hook pulls you to any enemy that is not flying (our hooks at the hook gate and attach);
//   * HookPull.cs: Hook Dash lands lower and starts sooner, Grabbing Hook grabs and pulls faster (wraps, no hook of ours);
//   * NightBanner.cs: Melody of the Sun's night-skip banner on the HUD (two mid hooks in the client's sleeper count);
//   * NightSong.cs: Melody of the Sun: the night runs faster while owners play, sheltered and warm (Kiln's clock);
//   * Pets.cs: the companions' Skill key, teleport follow, their arsenals (Pets.g.cs); PetTurn.cs: their anti-slide turn
//     (a mid hook of ours at actor_rotation's loop tail); PetRoot.cs: the pet is its own root in hits and collisions;
//     PetBar.cs: a hurt pet's health bar stays on screen (hooks of ours);
//   * MurderOfCrows.cs: crows that fight for the player until combat ends, summoned when it starts (Kiln spawns and guard orders);
//   * ConjurationTotems.cs: an owner's totems deal more damage and last longer (Kiln's spawn and damage events, a write to LifeTime);
//   * FrostEvocation.cs: every second Ice Bolt that hits the same enemy shatters for extra damage;
//   * FireEvocation.cs: Fire Ball empowers and burns the caster, Fire Bolt can fire extra bolts;
//   * StandingMelody.cs: test build: the upper body states for playing the lute while standing;
//   * Shots.cs: launch speed of arrows and powder balls through Kiln's Combat.OnRelease (Far Shot, Heater);
//   * SkillKey.cs: the shared Skill key (client key, server routing by context; Barbarian Shout);
//   * RuntimePatches.cs: our patched copies of vanilla programs, rebuilt from the game when the mod loads;
//   * SequenceSwap.cs: skill-gated attack copies swapped in for their owners at the one sequence start (Evasive Strike);
//   * Gust.cs: lets the second Updraft of a flight through, for owners of Gust;
//   * SequenceProbe.cs: debug, off by default: logs the sequences actors start (the gated attack copies' swap point).
// This class only routes Kiln's events to the parts. Server and host: the player events come from the server world.
// Built to the performance best practice (docs/mechanics/core-architecture.md#performance-design, 2026-11-24): wiring only; each part keeps its own costs.
// Docs: docs/flameborn-skills/kiln-port.md
namespace FlamebornSkills;

using Kiln;

public sealed class FlamebornSkillsMod : Mod
{
    // boot thread, once per process, before the game reads its data: the tree zoom (a client setting as a resource patch),
    // the standing lute's animation states (test build)
    public override void OnBoot(BootContext boot)
    {
        try { TreeView.Boot(boot, Log); }
        catch (Exception e) { Log.Error($"tree zoom: off: {e.GetType().Name}: {e.Message}"); }
        // try { StandingMelody.Boot(Log); }
        // catch (Exception e) { Log.Error($"standing melody: off: {e.GetType().Name}: {e.Message}"); }
    }

    public override void OnLoad()
    {
        RuntimePatches.Register(Log);   // first: the data packs' rules point at these programs
        LoadSymbols();
        // each part on its own: one that throws is off (logged), the others load
        Part("speed", () => Speed.Load());
        Part("shots", () => Shots.Load(Log));
        Part("fortify", () => Fortify.Load(Log));
        Part("full belly", () => FullBelly.Load(Log));
        Part("steady aim", () => SteadyAim.Load(Log));
        Part("cleave", () => Cleave.Load(Log));
        Part("melody", () => Melody.Load(Log));
        Part("concentration", () => Concentration.Load(Log));
        Part("concentration look", () => ConcentrationLook.Load(Log));
        Part("levitation", () => FeatherFall.Load(Log));
        Part("aerobatics", () => Aerobatics.Load(Log));
        Part("hook dash", () => HookDash.Load(Log));
        Part("hook pull", () => HookPull.Load(Log));
        Part("hook pose", () => HookPose.Load(Log));
        Part("melody of the sun", () => NightSong.Load(Log));
        Part("night banner", () => NightBanner.Load(Log));
        Part("pet turn", () => PetTurn.Load(Log));
        Part("pets", () => Pets.Load(Log));
        Part("pet root", () => PetRoot.Load(Log));
        Part("pet bar", () => PetBar.Load(Log));
        Part("tree badges", () => TreeView.Load(Log));
        Part("level texts", () => LevelTexts.Load(Log));
        Part("tree respec", () => TreeRespec.Load(Log));
        Part("tree focus", () => TreeFocus.Load(Log));
        Part("sidestep", () => Sidestep.Load(Log));
        Part("off hand", () => OffHand.Load(Log));
        Part("two-hander", TwoHander.Load);
        Part("zealotry", () => ZealousReserves.Load(Log));
        Part("thrown traps", () => ThrownTraps.Load(Log));
        Part("trap stun", () => TrapStun.Load(Log));
        Part("murder of crows", () => MurderOfCrows.Load(Log));
        Part("conjuration totems", () => ConjurationTotems.Load(Log));
        // Off for now, with their lines in source/src/skills/_list.lua and tuning/test_layout.lua (user 2026-12-30):
        // Part("frost evocation", () => FrostEvocation.Load(Log));
        // Part("fire evocation", () => FireEvocation.Load(Log));
        // Part("standing melody", () => StandingMelody.Load(Log));
        Part("skill key", () => SkillKey.Load(Log));
        Part("sequence swap", () => SequenceSwap.Load(Log));
        Part("gust", () => Gust.Load(Log));
        Part("blink mana", () => BlinkMana.Load(Log));
        Part("kick launch", () => KickLaunch.Load(Log));
        Part("sequence probe", () => SequenceProbe.Load(Log));
        Context.Tick.Pre += HookGroup.OnTick;
        Context.Tick.Pre += LocalSkills.OnTick;   // first: the parts below read it
        Context.Tick.Pre += OwnedNodes.OnTick;
        Context.Tick.Pre += Speed.OnTick;
        Context.Tick.Pre += TwoHander.OnTick;
        Context.Tick.Pre += ZealousReserves.OnTick;
        Context.Tick.Pre += Fortify.OnTick;
        Context.Tick.Pre += FullBelly.OnTick;
        Context.Tick.Pre += SteadyAim.OnTick;
        Context.Tick.Pre += Cleave.OnTick;
        Context.Tick.Pre += Melody.OnTick;
        Context.Tick.Pre += StandingMelody.OnTick;
        Context.Tick.Pre += Concentration.OnTick;
        Context.Tick.Pre += ConcentrationLook.OnTick;
        Context.Tick.Pre += FeatherFall.OnTick;
        Context.Tick.Pre += Aerobatics.OnTick;
        Context.Tick.Pre += HookDash.OnTick;
        Context.Tick.Pre += HookPull.OnTick;
        Context.Tick.Pre += NightSong.OnTick;
        Context.Tick.Pre += Pets.OnTick;
        Context.Tick.Pre += Sidestep.OnTick;
        Context.Tick.Pre += ThrownTraps.OnTick;
        Context.Tick.Pre += MurderOfCrows.OnTick;
        Context.Tick.Pre += ConjurationTotems.OnTick;
        Context.Tick.Pre += FrostEvocation.OnTick;
        Context.Tick.Pre += FireEvocation.OnTick;
        Context.Tick.Pre += BlinkMana.OnTick;   // before the swap: who has the Mana
        Context.Tick.Pre += SequenceSwap.OnTick;
        Context.Tick.Pre += TreeFocus.OnTick;
        Context.Tick.Pre += SequenceProbe.OnTick;
    }

    private void Part(string name, Action load)
    {
        try { load(); }
        catch (Exception e) { Log.Error($"{name}: off: {e.GetType().Name}: {e.Message}"); }
    }

    // our sigdb fragment (sigdb/client.json, sigdb/server.json): Kiln resolves it on this game build; a symbol that does
    // not resolve turns off only the part that uses it
    private void LoadSymbols()
    {
        try
        {
            var s = Symbols.LoadShipped();
            Log.Info($"sigdb fragment: symbols {s.SymbolsOk} of {s.Symbols} resolved");
        }
        catch (KilnUnavailableException ex) { Log.Info("sigdb fragment not loaded: " + ex.Message); }
    }

    [Subscribe]
    private void OnSequence(SequenceStartedEvent e)
    {
        Sidestep.OnSequence(e);
        BlinkMana.OnSequence(e);
        FireEvocation.OnSequence(e);
        StandingMelody.OnSequence(e);
    }

    [Subscribe]
    private void OnEquipment(PlayerEquipmentChangedEvent e) => OffHand.OnEquipment(e);

    [Subscribe]
    private void OnJoined(PlayerJoinedEvent e)
    {
        OwnedNodes.Joined(e.Player.Entity);
        ThrownTraps.Joined(e.Player.Entity);
    }

    [Subscribe]
    private void OnSkillsChanged(PlayerSkillsChangedEvent e) => OwnedNodes.Refresh(e.Entity);

    [Subscribe]
    private void OnLeft(PlayerLeftEvent e)
    {
        Sidestep.Forget(e.Player.Entity);
        OffHand.Forget(e.Player.Entity);
        TwoHander.Forget(e.Player.Entity);
        ZealousReserves.Forget(e.Player.Entity);
        Speed.Forget(e.Player.Entity);        // first: Kiln drops a leaving player's speeds itself, nothing to clear
        SkillKey.Forget(e.Player.Entity);
        Fortify.Forget(e.Player.Entity);
        SteadyAim.Forget(e.Player.Entity);
        Cleave.Forget(e.Player.Entity);
        Melody.Forget(e.Player.Entity);
        StandingMelody.Forget(e.Player.Entity);
        Concentration.Forget(e.Player.Entity);
        Pets.Forget(e.Player.Entity);
        MurderOfCrows.Forget(e.Player.Entity);
        FrostEvocation.Forget(e.Player.Entity);
        FireEvocation.Forget(e.Player.Entity);
        OwnedNodes.Forget(e.Player.Entity);
    }

    [Subscribe]
    private void OnBuffGained(BuffGainedEvent e)
    {
        Speed.OnBuffGained(e.Target, e.Buff.Value);
        Cleave.OnBuffGained(e.Target, e.Buff.Value);
        FireEvocation.OnBuffGained(e.Target, e.Buff.Value);
    }

    [Subscribe]
    private void OnDamaged(EntityDamagedEvent e)
    {
        Cleave.OnDamaged(e);
        TrapStun.OnDamaged(e);
        ThrownTraps.OnDamaged(e);
        FireEvocation.OnDamaged(e);
        FrostEvocation.OnDamaged(e);
    }

    [Subscribe]
    private void OnSpawnedByOwner(EntitySpawnedByOwnerEvent e) => Pets.OnSpawned(e);

    [Subscribe]
    private void OnBuffEnded(BuffEndedEvent e)
    {
        Speed.OnBuffEnded(e.Target, e.Buff.Value);
        Cleave.OnBuffEnded(e.Target, e.Buff.Value);
        FireEvocation.OnBuffEnded(e.Target, e.Buff.Value);
    }
}
