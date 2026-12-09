## 1.0.0-rc.4

- **Breaking: the Flutter floor is 3.50.0**, in every package that names
  Flutter; it was 3.47.0, and the Dart floor is the 3.14.0 that Flutter 3.50
  comes with; it was 3.12.0. A project on an older Flutter moves to 3.50 to
  take this release.

## 1.0.0-rc.3

**Nothing in this package changed since 1.0.0-rc.2.** This version
goes up with the rest of the engine.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a time says its unit.** `Arsenal.reloading`,
`PatrolBrain.waited` and `Wave.after` end in `Seconds`, a concept with two
spellings has one, and no public field is a `late final` a caller could
set once. `dart fix` renames every use.

- **Breaking: `GameSimulation.addSystem` takes a `SystemSettings`.** A rule
  a game adds to the step is ordered by `settings: SystemSettings(after: …,
  before: …)`, the shape of `LoopRegistry.addSystem`, so both grow by a
  field rather than a parameter. `migrate` moves the arguments.
- **Breaking: `Arsenal.reloading`, `PatrolBrain.waited` and `Wave.after`
  are `reloadingSeconds`, `waitedSeconds` and `afterSeconds`.** A time in
  a `double` says seconds in its name; the same values. `dart fix` renames
  them.
- **Breaking: one concept has one spelling.** A field of view is
  `fieldOfView` (where it was `fovY`, `yfov` or `fov`), a ray is cast with
  `rayCast` and half a size is `halfExtents`, as the rest of the engine
  names them: `FirstPersonCamera`,
  `FirstPersonCamera.fovY`. The same values under the one name; serialized
  keys are unchanged, and `dart fix` renames the calls, the arguments and
  the overrides.
- **Breaking: a time in a `double` says seconds in its name.**
  `ChaseBrain.attackCooldown` is `ChaseBrain.attackCooldownSeconds`,
  `ChaseBrain.painCooldown` is `ChaseBrain.painCooldownSeconds`,
  `ChaseBrain.stateTime` is `ChaseBrain.stateSeconds`,
  `MonsterDef.alertDuration` is `MonsterDef.alertSeconds`,
  `MonsterDef.hurtDuration` is `MonsterDef.hurtSeconds`,
  `MonsterDef.painCooldown` is `MonsterDef.painCooldownSeconds` and
  `WeaponDef.cooldown` is `WeaponDef.cooldownSeconds`; the value and its
  unit are what they were. `dart fix` carries each rename out.
- **Breaking: no public `late final` setter.**
  `FirstPersonCamera.virtualCamera` is a getter over a private field: the
  setter they had worked once and threw the second time, and every read
  compiles as it did.

## 1.0.0-rc.1

- **Breaking: the shooter's hooks take the engine's contexts.**
  `ChaseBrain.onHurt` and `onNoise`, `Player.applyDamage`, the plugin's
  `stepSimulation`, `publishEvents` and `restoreSimulation` take the one
  context `flutter3d_sim` hands each (`BrainHurt`, `BrainNoise`, `Damage`,
  `GenreStepContext`, `GenrePublishContext`, `GenreRestoreContext`).
- **Breaking: a gift takes one context per question.** `Gift.grantTo`
  takes a `GiftGrant` (new: `to`, `amount`, `detail`) and `Gift.announce` a
  `GiftAnnounce` (new: `amount`, `detail`), so a gift a game adds keeps
  compiling when a minor hands it more.
- **Breaking: `InFlight.fromJson` throws a `SnapshotFormatException`** for
  a row with no blast or no position, where it answered null; the
  component's codec still leaves that rocket out of a restore.
- **Breaking: a game's rules hang on the step through `addSystem`.**
  `GameSimulation.systems` (sim's `StepSystems`) is gone: a rule is added
  with `addSystem(name, ShooterPhases.afterActors, (LoopContext c) {...},
  after: [...], before: [...])` and removed by cancelling the
  `Registration` it returns, as a system of the engine's loop is. A system
  is handed a `LoopContext`: the loop's own, with `phase` the shooter's,
  when the plugin steps the run, and one of the run's own when it is
  stepped by hand. `ShooterPhases` holds `LoopPhase`s named `shooter.…`,
  with `begin` and `end` of its own in place of `StepPhase.begin` and
  `StepPhase.end`, and `all` in step order; a phase the shooter does not
  announce, or a name used twice, is refused. `GameSimulation.step` takes
  the loop's context as an optional `context:`.
- **The weapon view's lights are in lux and candela.** The key is
  26 058 lux and the fill 17 372 cd, the picture they gave before, written
  as numbers rather than through the pre-1.0 light unit.

- **A rocket's launcher survives a rewind.** `FiredBy` is saved under
  `firedBy`, where it was excluded. An actor's launcher is named by its
  entity; anything else is named through `ProjectileSystem.nameOwner`, and
  `GameSimulation` names the player. After a rollback a rocket in the air
  used to hit its own launcher a step out of the muzzle and credit nobody,
  so the resimulated step differed from the live one. A save with a rocket
  in flight is one component longer, and a checkpoint taken then moves.

- **`shooterWorld`, the shooter's world at 24 m/s²**, the gravity its
  characters always had, now the crypt's bodies, fire and sparks' too.
- **`ShooterPlugin.headless` is the base's nullable field**, passed as
  `super.headless`, as every genre's is.
- **The tests written against the unpublished demo content moved to
  `flutter3d_demo_content`**; no dev dependency on it any more, so pana
  resolves the package.

- **The run is in the loop's snapshots, and its monsters in published
  state.** `ShooterPlugin` captures and restores its run as a part of the
  engine's snapshots and publishes the run's world, so a rollback restores
  the run and a view reads the monsters from `PublishedState`. It installs
  `shooterKinds()` — a secret and a note — unless the game hands its own.

- **Breaking: `GameSimulation.events` is gone; the run publishes onto the
  bus.** `GameSimulation.publishTo` hands the run a bus, which
  `ShooterPlugin` does when its `simulation` is set, and each event is
  published at the moment it happens, in the order it always was; a
  cutscene's signals are published as they fire, where the drain used to
  put them. A game that drained the buffer subscribes on the loop's bus, or
  reads `StepEventSummary.events` at the step's end; a test that steps a
  run by hand hands it a `DirectBus`. The events are declared with codecs
  under camel-case names, `shooter.shotFired`, `shooter.shotLanded`,
  `shooter.playerHurt`, `shooter.playerDied`, `shooter.secretFound` and
  `shooter.mechanismUsed`, which are now also their `name`s, so a run's
  event digest folds in what each event carries. `shotEvents` is unchanged.

- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `ChaseBrain.resting` is `isResting`; `PatrolBrain.resting` is `isResting`;
  `TreeBrain.resting` is `isResting`; `ShotHit.struckSomething` is
  `didStrikeSomething`. `dart fix` carries the renames.
- **Breaking: units in names (docs/CONTRACTS.md).**
  `MeleeBehavior.arcDegrees` is `arc`, in radians. `WeaponDef.cooldown` is a
  `double` of seconds, and `cooldownSeconds`, which was the same number, is
  gone. `FirstPersonCamera(fov:)` and its getter are `fovY`.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `addArmour` is `addArmor`, `armour` is `armor`, `ArmourGift` is
  `ArmorGift`, `behaviour` is `behavior`, `BehaviourKinds` is
  `BehaviorKinds`, `BehaviourTree` is `BehaviorTree`, `centre` is `center`,
  `colour` is `color`, `colours` is `colors`, `HasBehaviourTree` is
  `HasBehaviorTree`, `HitscanBehaviour` is `HitscanBehavior`, `maxArmour`
  is `maxArmor`, `MeleeBehaviour` is `MeleeBehavior`, `ProjectileBehaviour`
  is `ProjectileBehavior`, `WeaponBehaviour` is `WeaponBehavior`. Only the
  Dart names changed: a file keeps the keys it was written with, and `dart
  fix` carries the renames.
- **The shooter declares its actions.** `ShooterActions.set` is the
  engine's common set with fire, alternate fire, reload and crouch, for an
  action map and a rebinding screen.

- **1.0.0 is a promise: strict semver from there.** This release candidate
  already keeps it. A patch fixes bugs and
  breaks nothing, a minor adds, and a break waits for a major. The whole
  public API is stable, with no experimental exceptions, and is held to the
  snapshot in `api/`. A deprecated name stays until the next major and for
  at least six months, and says what replaces it.
  [CONTRIBUTING.md](https://github.com/pleiondev/flutter3d/blob/main/CONTRIBUTING.md#the-api-is-a-snapshot)
  has the rules, and
  [SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md)
  says which releases get fixes and on which platforms.

- **A first-person camera.** `FirstPersonCamera` puts the view at
  `Player.eyeFrom` looking along `Player.aim`, recoil included, on
  `FirstPersonFraming` from `flutter3d_addon_camera`: no smoothing and no
  walls, the same picture as placing the camera from those two calls by
  hand, plus a rig for kicks and shakes and a `virtualCamera` a
  `CameraDirector` can blend out of the head and back.

- **The shooter is a plugin.** `ShooterPlugin` installs into an
  `EngineLoop`: one system, `shooter.step`, in the engine's `physics` phase,
  which steps the `GameSimulation` it is handed (`simulation`, set again for
  each level). `ShooterPhases` and `GameSimulation.systems` are sub-phases of
  that one system, and the order inside the step is unchanged, so a run
  recorded before replays to the bit. The genre declares its own events
  under `shooter.` names, and the simulation publishes them onto the bus.
  The entity kinds it is given
  go into the engine's `EntityKinds` while it is on. A host pairs it with
  `ShooterHeadlessGame` through `headless`. Everything it registers goes when
  it is switched off.

- **`shooterSimulationVersion`**, and `ShooterHeadlessGame` says it
  (`VersionedSimulation`): a tool refuses a run recorded on other shooter
  rules before playing it. A minor that changes the rules bumps it; a patch
  never does.

- **Breaking: `Collector` can no longer be implemented outside their own
  library: it is an `abstract base mixin class` now, so a game or a test mixes
  it in (`with`) and its class is `final` or `base`. A member added to it in a
  1.x release arrives with a body, which an `implements` could not have taken
  without breaking somebody.

- **The crypt's water answers to its world.** Wading is slowed under the
  world's gravity: `CryptHarm.wadingShare` takes a `g`, and the crypt passes
  its world's `gravityMagnitude` in place of its own 9.81. The vault is
  flooded at the world's air temperature, and the shins are dragged by the
  same water preset the core flows, not a density written beside it. A run
  under the default world is the run it was, to the bit.

- **The crypt's fire, water and loose wood are the package's.**
  `package:flutter3d_game_shooter/crypt.dart` holds `CryptWorld`: the
  torches as burners, the crates and barrels, the flooded vault, stepped on
  `GameSimulation.systems` and saved in the run's snapshot. It was the
  dungeon's, so `ShooterHeadlessGame`, a session and the `.f3drun` verifier
  stood the level without it, and a run recorded with the elements diverged
  before its first step. `ShooterHeadlessGame` now stands it on the physics
  core, and takes `dress` for state the host's game hangs on a run itself,
  such as the dungeon's monster strides. A run the game records retraces
  headless to the bit. A torch's flame is worked out from the level
  (`CryptTorch.flameOf`), not read off the drawn scene, and `Staged.fixtures`
  lists what the level spawned.

- **A rule hung on the step can hurt the player and read the shot.**
  `GameSimulation.hurtPlayer` scales by the difficulty and reports
  `PlayerHurt`/`PlayerDied`, as every other harm does. `shotEvents` gives the
  player's shot this step without draining `events`. The crypt's heat and
  its crates use both, where before they kept their own copy of the first
  and drained and refilled the event buffer for the second.

- **A chase goes through a breach.** `followBreaches` keeps the flow
  field's grid in step with the level, as it already did for the meshes.
  Before, a monster that had seen the player walked into the wall that a
  patrolling guard next to it walked through.

- **The shooter stages onto the run's physics.** `stage` defaults to
  `shooterDynamics`: the backend's dynamics on the core, none on the
  reference. The game, a headless tool and a server replaying a run now
  all build the same world.

- **Monsters rest by behaviour trees.** A `monster` entity naming a
  `behaviour` the level has gets a `TreeBrain`: the tree walks it while it
  rests, with the entity's `board` on its blackboard, and the chase takes
  over the moment sight, a noise or pain wakes it. `sampleRules` checks the
  trees with `BehaviorsRead`.

- **A guard on its beat notices the player.** `ChaseBrain.resting` is
  what sight, a noise and pain wake from; each compared with idle, so a
  `PatrolBrain` walked past a player in plain view and past a shot in the
  next room. `PatrolBrain` and `TreeBrain` rest in `patrolling`.

- **A cutscene's signals are the run's events.** Each step the
  simulation moves every cutscene's signals into `GameSimulation.events`,
  on the step they fired, where sounds and reactions already listen.

- **Cutscenes in the shooter.** `sampleRegistry` reads `cutscene`
  entities for sixty steps a second, and `GameSimulation.cutscene` is the
  one playing. While one plays the player's input moves, turns, fires and
  uses nothing; the controls come back on the step it ends.

- **Monsters learn the way through a broken wall.** The navigation meshes
  are baked in four-metre tiles (`routeConfig`), and `followBreaches`
  bakes again the part of every mesh a hole changed as the hole is blown,
  in the step, and bakes the authored meshes again for every saved hole on
  a restore. A guard whose post is behind a wall with no way round waits
  until a rocket breaks it and then goes through; a restored breach gives
  the meshes the digests the live ones had.

- **Monsters walk to a point by a route, and round each other.**
  `stageRoutes` sets a navigation mesh per width in the roster on the
  actor system, on the grid's quarter-metre lattice, and avoidance; both
  stagings call it. A guard whose next post is behind a wall walks round
  the wall's end, where it walked into the wall; two guards meeting in a
  corridor step round each other, where they pushed against each other
  and stayed. A monster fighting another routes to it the same way.

- **`stage(dynamicsFor:)`** makes a level's dynamics before anybody is
  spawned and hands them to the simulation. None by default.

- **A save carries what the dynamics need beyond the bodies.** The
  simulation's snapshot holds `RigidDynamics.saveState()` under
  `dynamics` and gives it back after the bodies are restored. For
  `Dynamics` that is nothing, so a reference run's saves and digests are
  unchanged. For the native core it is the core's own state, without which
  a rewind stepped on from a keyframe would not repeat the run.

- **Breaking: the shipped game's roster left the package.** `sample.dart`,
  `crypt.dart` and `staging.dart` (`Monsters`, `Weapons`, `sampleRegistry`,
  `sampleArsenal`, `CryptWorld`, `stage()`, `Staged`,
  `ShooterHeadlessGame` and the rest) were one game's content, held to the
  genre's semver as if a second game would build on its monsters. They live
  in the repository's unpublished `flutter3d_demo_content` now, beside the
  dungeon that ships them; a game copies what it wants. The second,
  smaller `stage()` and `Staged` that `sample.dart` declared beside
  `staging.dart`'s are gone, with `agentStartingInventory`: the one
  `stage()` takes `sampleRegistry()` and `startingInventory()`. The package
  no longer depends on `flutter3d_physics_native`.

- **Breaking: `ReadoutStyle` is `ShooterReadoutStyle`, and `KeyKind` is
  `ShooterKeyKind`.** The platformer and racing declare their own, so a
  file importing two genres met two of each. `dart fix` renames them.

- **Breaking: `ShooterPlugin` is a `GenrePlugin<GameSimulation>`**, the
  shape every genre has: `kinds`, `simulation`, `install` and `uninstall`
  are inherited, `replaceKinds` is new, and the constructor reads
  `ShooterPlugin({kinds, replaceKinds, headless})` as before. A kind
  another genre already added is shared when it is the same kind instead
  of refused.

- **Breaking: `Gift.announce` returns a `GiftAnnouncement`, not an English
  sentence.** A message id (`pickedUp`, `key`, `poweredUp`, or a game's
  own) with the gift, the amount and the detail, worded by the game in its
  language; `english` is the old wording. `Pickup.announcement` carries it,
  and `Pickup.message` still says it in English.

- **Breaking: `GameState` is a class with constants, not an enum**, so a
  state added in a minor release is not a break in every exhaustive
  `switch`. `playing`, `dead`, `complete`, `values` and `name` are as they
  were; `outcome` is a field, and `byName` reads a snapshot's word. There
  is no `paused`: pausing is the loop's.

- **`FirstPersonCamera(reframe:)`** replaces the camera's framing with one
  of the game's own, given the preset to wrap.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.1

**A claw that catches the player beside the one it swung at has caught
them.** `ChaseBrain` credits a melee hit to whichever focus owns the body it
reached, through `flutter3d_sim`'s `hurtFocus`, rather than only to the one
it was aimed at. With one player nothing changes.

Its `flutter3d_sim` dependency asks for `^0.8.1`.

## 0.8.0

**Moves with the stack to 0.8.0**, whose `flutter3d_hardware` changes
`PassEncoder.bindTexture` to return `bool` and makes every backend forget its
bindings at `bindPipeline`. Nothing in this package changed.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.1

**Released with the rest of the stack at 0.7.1.** Nothing in this package
changed. The release it resolves against builds from pub.dev again and no
longer crashes Metal on the first unlit draw.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

* **Breaking. The readouts are in `bridge.dart`.** `HealthBar`, `AmmoReadout`,
  `KeyPips` and `ReadoutStyle` are widgets, and the simulation's barrel names
  no Flutter now; import `package:flutter3d_game_shooter/bridge.dart` for them.
  `WeaponView` was there already. `doc/boundary-0.7.0.md` has the same move for
  the platformer and racing.
* **Breaking. `flutter3d_game` is no longer a dependency.** The simulation
  imports `flutter3d_sim` by name rather than through `flutter3d_game`, which
  stopped re-exporting it. A game that reached `flutter3d_game` or a simulation
  type through this package's pubspec alone names them in its own.
* **`sample.dart` gains `Staged`, `stage()` and `agentStartingInventory()`.**
  Promoted from `flutter3d_sim_mcp`'s own `staging.dart` — a fourth copy of
  `apps/flutter3d_demo_dungeon`'s composition, kept there only because
  `tool/structure.dart`'s "no package depends on an application" rule meant
  that package could not reach the original. It already depended on this one
  for the genre itself, so the composition moves to where it can be named
  once instead of copied. Deliberately smaller than the app's own `stage()` —
  no mechanisms, no breaches, no automap — for the reason that copy's own doc
  comment already gave.
* **`package:flutter3d_game_shooter/staging.dart`: the shipped game's assembly,
  and the game as a `HeadlessGame`.** The full `stage(level, world, input:,
  registry:, inventory:)` moved here from
  `apps/flutter3d_demo_dungeon/lib/src/staging.dart`, with the automap and the
  breaches the copy above leaves out, and `startingInventory()` is what a
  player starts a level holding. `ShooterHeadlessGame` implements
  `flutter3d_sim`'s `HeadlessGame` over the sample roster: its `name` is
  `shooter`, its one button is `fire`, and `start` answers a `HeadlessRun` a
  tool can step and read. `ShooterHeadlessGame(extra:)` takes entity kinds this
  package cannot know, which is how a level with a `widget_surface` entity in
  it loads headless. This library and `sample.dart` both declare a `Staged` and
  a `stage`, so a file that imports the two hides one pair.
* **A spawned monster carries the name its level gave it.**
  `Bestiary.spawn(name:)` passes an entity's `name` to the `Actor`, which is
  what `ActorSystem.byName` and `remapEntitySave` in `flutter3d_sim` 0.7.0 read.
* The monsters, the weapons, the inventory and the step order are otherwise
  0.6.0's. The floors on `flutter3d`, `flutter3d_physics` and `flutter3d_sim`
  are `^0.7.0`.

## 0.6.0

* **Floors, and no code.** The monsters, the weapons, the inventory and the step
  order are byte for byte 0.5.1's. The four lines that changed are the floors on
  `flutter3d`, `flutter3d_game`, `flutter3d_physics` and `flutter3d_sim`, all
  `^0.6.0` — the versions this genre was built and tested against in the one
  resolve the workspace performs.

## 0.5.1

* The player's aim, the shotgun's spread, a wave's ring of spawn points and the
  melee cone call `Portable` rather than `dart:math`, so a run replays
  identically in a browser and on the VM. See `flutter3d_sim` 0.5.1 for what
  that is and why. No API change; a saved run from 0.5.0 replays a hair
  differently in its last bits.

## 0.5.0

**Breaking.** Three closed types open, four per-step fields go, and the genre
ships its readouts.

* **`AmmoType`, `MonsterState` and `WeaponBehaviour` are open.** A game written
  on this template can say its weapon fires cells, that its monster is fleeing,
  and that its shot is a beam that charges. Both enums lose `values`: a list of
  everything that exists cannot be kept once anybody can add to it, and it was
  the wrong question — `Arsenal.carrying` answers what a HUD wanted, and both
  restores read the names the file holds, which is what lets a game's own
  ammunition survive a round trip.
* **`firedThisStep`, `usedThisStep`, `damageTakenThisStep`, `foundThisStep` and
  `hits` are gone.** What a game gets is `GameSimulation.events`, which carries
  two of anything and says what order it was in: a shotgun's eight pellets are
  eight `ShotLanded` rather than a list read beside a flag.
* **`ChaseBrain` says what it does with a state it does not know: nothing.** It
  leaves the monster where the game's own code put it, because a brain that
  guessed would fight the game for control of its monster.
* **Readouts, not a HUD.** `HealthBar`, `AmmoReadout` and `KeyPips` take the
  genre's own types, because pulling the numbers out is where every game got
  the same three details wrong — the fists printing `0`, armour drawn as a
  second bar, a key ring showing a key that had been used.
* **`Difficulty` is read in two places**: what the player deals, which
  multiplies with berserk rather than losing to it, and what the player takes,
  in the one method every source arrives at.
* **A second trigger.** `WeaponDef.alternate` is a whole `WeaponDef`, so an
  alternate fire is described exactly as a weapon is. One cooldown, shared,
  because it is one weapon in one pair of hands; `canFireAlternate` is a second
  getter rather than `canFire` gaining a parameter, because turning a published
  getter into a method is a change every caller has to make.
* **Magazines and reloading.** Null by default, so a weapon without one is
  untouched by any of it. Per weapon rather than per arsenal — the first
  version shared one count, so a rifle would have been full because the pistol
  was. A weapon starts full, a reload never conjures rounds nobody carries, and
  the weapon stays selectable while it runs.
* **`PatrolBrain` and `Spawner`.** A crypt whose monsters all stand still until
  seen reads as a museum; a room that can fill after the player is in it was
  entirely unavailable. `ChaseBrain` is `base` so a game can build on it the
  way `PatrolBrain` does.

## 0.4.1

* **The sensor.** A power-up that shows what walks behind the walls, as
  silhouettes, for as long as it lasts: `PowerUpGift('sensor')` in the
  sample gifts and `Inventory.hasSensor` beside the other two, which is the
  one power-up the renderer reads rather than the simulation. A gift rather
  than a setting so that seeing through a wall is a thing a level hands out
  and takes back.
* **The sample vocabulary speaks `reflection_probe`.** `sampleRegistry`
  includes `ReflectionProbeKind`, so a level of this game may place a probe
  per room and a key or a barrel in it reflects the torch-lit walls around
  it rather than a sky a crypt does not have.

## 0.4.0

* The weapon holder sits at its rest position from construction rather than
  from the first simulation step, so the frame every start shows no longer
  draws the weapon at the origin, inside the camera. The light it is drawn
  under is the renderer's fix — the studio's own lights are uploaded now —
  and `weapon_view_light_test.dart` holds both.

## 0.3.0

* `ShooterPhases` names the points inside the step a game can hang its own
  rules off, and the simulation announces every one of them unconditionally — a
  phase that exists only on levels with doors is a phase nobody can rely on.

## 0.2.0

* The parts of a first-person shooter that are not parts of an engine: monsters
  with brains, weapons with recoil and spread, hitscan and projectiles, keys,
  doors and a way down.
* Extracted from the game layer, which is what made the engine's boundaries
  real rather than asserted.
