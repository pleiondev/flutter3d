# 40. The domain packages read as one engine? Rechecked (2026-10-18)

Branch `1.0.0` at `c4961e843`, read-only. This repeats audit 32 on the tree
after row 4.3N (decisions 173–185), the one-spelling renames (`rayCast`,
`fieldOfView`, `halfExtents`, commit `a90cbcca8`), row 4.3J (`Duration` in
settings, `a2ef81bf1`) and row 4.3B (`…Seconds`). The subject is the same
set of domain packages, read through their committed snapshots
(`packages/<pkg>/api/<pkg>.api`, cited as `<pkg>.api:N` with the
`flutter3d_` prefix dropped, `pn.api` for physics_native), their sources,
`docs/CONTRACTS.md` and the structure rules in `tool/structure/`.

No code was changed and no suite or analyzer was run. Counts come from `rg`
over the snapshots.

Severity, as asked for this recheck:
- **BLOCKER**: breaking to change after the tag, so it is fixed before rc.1.
  A docs-only fix counts when the contract text itself is what freezes.
- **RC2**: additive, or a bug fix that changes no signature; it can wait.
- **NOTE**: cosmetic, or decided and only worth a sentence.

## Verdict

**4.3N landed what it promised, and the vocabulary at the level of names
now holds.** Of audit 32's 25 findings, 11 are fixed outright and 9 are
partly fixed. Five are open: one by design (records in parameters), three
additive ones that are untouched, and `step`. Here is what landed:

- one body dialect (`applyForce`, `applyTorque`, `applyImpulse(at:)`,
  `orientation`, `angularVelocity`);
- `CharacterBody` and `RigidBodyComponent`;
- the ghost triple, and the app exporting the whole input tape;
- `Registration` subscriptions in place of the slots;
- one creation callback;
- the units renames: W, `engineSpeed`, `rate`;
- `SaveFile.read → SaveRead?`;
- the floating origin's single verb;
- `fieldOfView`, `rayCast` and `halfExtents` everywhere;
- `register` → `add`.

Rules now guard each of these (`refusedSpellings`, `refusedVerbs`,
`callbackShapeProblemsIn`, `listenerProblemsIn`, the world-defaults
rule, `lightUnitsAllowed`, `_settingsTimeIsDuration`). The two blockers of
32 (vector ownership, exposure) are closed in CONTRACTS ("Who owns a
vector", "Exposure is a linear factor").

**What is left lives where the rules are weaker than the decisions.**
There are three such gaps:

- **Time.** Decision 77 has three halves. Only "`tick` goes" and "a time
  word ends in `Seconds`" are checked. "`advance` is playback" and "`step`
  is an int" (the addition audit 32 §4 proposed) are not checked. About
  fifteen types still use `advance` for a frame or a step. `step` is
  still seconds or an increment in four named places. Times named
  `window`, `patience`, `gone`, `life`, `crossFade` and `clock` pass the
  word list.
- **CONTRACTS' Time section** still says `Duration` is only for a clock
  the platform owns. Decision 77 and row 4.3J put it in every setting.
- **The fluids of 4.3P** came in after the 4.3N renames were measured.
  `FluidWorld` takes gravity apart from its world, falls back to the
  standard air, and names its step length `step`. `LiquidBody` says
  `rotation` and `clock`.

On the asked tails: `DemoFile.read`, `CoreClothSettings`' fallback, the
water's light and `SkyPreset.sunIntensity` are blockers. Two more
blockers are new: `followOrigin` points in two directions, and `NativeHit.at`
means two different things. `Scoring` outside `sim.save()` is a real bug
with an additive fix (RC2). The `…Def` time fields are a NOTE once
CONTRACTS draws the line, and the "executor" docs are a NOTE.

**13 blockers, all small.** Most are a rename with a `fix_data.yaml`
migration. Two are a paragraph of CONTRACTS, and one is a sealed result.
Then come 6 RC2 items and 11 notes.

## Blockers

| # | Item | Evidence | Fix | Touches |
|---|---|---|---|---|
| B1 | CONTRACTS "Time" contradicts decision 77 and 4.3J | `docs/CONTRACTS.md:150-153` says "`Duration` only where a clock the platform owns comes in … nothing a step runs reads one". `RunnerSettings.coyote` is a `Duration` (platformer.api:526) read per step after `runner.dart:255` converts it | Amend: a setting or a widget takes time as a `Duration`, converted once where it comes in. A value a step reads as data (a `…Def`, a `…Rule`, a bus effect, a brain) keeps `double` seconds named `…Seconds`. Name the rule | `docs/CONTRACTS.md` |
| B2 | `DemoFile.read` answers null for a missing demo and for a refused one | `game.api:390`; `demo_file.dart:42-49`; allowlisted at `repository.dart:2861-2864` with "no sealed answer of its own yet" | `Future<DemoRead?>`: null only for absent, and a sealed `DemoFound`/`DemoNotRead(reason, newer)` beside `SaveRead`. Drop the allowlist entry | `flutter3d_game` (`demo_file.dart`, its barrel), `tool/structure/repository.dart`, `fix_data.yaml` |
| B3 | `CoreClothSettings` falls back to standard gravity, and the snapshot cannot see it | `pn.api:63` is `typedef CoreClothSettings = ClothSettings` over a class the barrel hides (`flutter3d_physics_native.dart:16-26`), so none of its members are in the snapshot. `ClothSystemStep.settings` prints as `ClothSettings` (pn.api:57), which a reader resolves to physics' class. The constructor has `gravity ?? world?.gravity ?? standardGravityVector` (`native_cloth.dart:116-127`). Beside it, physics' `ClothSettings` takes `required double gravity` (physics.api:129) | Make the native class a real exported `CoreClothSettings` (and `CoreClothMesh`) with `required NativeWorld world` or `required Vector3 gravity`, no fallback. Have the snapshot tool fail on a typedef whose target it does not print | `flutter3d_physics_native` (`native_cloth.dart`, barrel), `tool/api`, `fix_data.yaml` |
| B4 | `FluidWorld` and `LiquidBody` (4.3P) miss 173, 179 and 77 | `FluidWorld({required this.gravity, this.step = 1/240, … WorldProperties? world, FluidAir? air})` (physics.api:518; `fluid_world.dart:53-61`): gravity is not read from the world, and the air is "the standard world's when not given". `step` is seconds (`:103-104`). `int advance(double elapsed)` is a frame (`:174-176`). `LiquidBody.rotation` beside `place(Matrix3 orientation, …)` (physics.api:702, 708). `LiquidBody.clock` is seconds (`liquid_body.dart:155-157`) | `FluidWorld({required WorldProperties world, double dt = 1/240, …})` takes gravity and air from the world (`air:` only as `FluidAir.of`). `step` becomes `dt`, `advance` becomes `update`, `rotation` becomes `orientation`, and `clock` becomes `timeSeconds` | `flutter3d_physics` (`lib/src/fluid/`), `packages/education/chemlab`, `fix_data.yaml` |
| B5 | `step` still names seconds or an increment | `BodyForceContext.step` is seconds (physics.api:27, 39; `body_force.dart:39, 45`). `Ballistics.aim(step: 1/60)` (elements.api:8; `ballistics.dart:48`). `Scoring.step` is the multiplier's growth (sim.api:2713, 2724; `scoring.dart:34-35`). `FluidWorld.step` is in B4. No rule says `step` is an int (`rg "'step'" tool/structure` finds nothing) | `BodyForceContext.dt`, `aim(dt:)`, and `Scoring.growth`. Add a clause to the time rule: a field or named parameter called `step` is an `int`, with an allowlist for UI increments (`editor_widgets.api:190`, core's slider `step`s) | `flutter3d_physics`, `flutter3d_elements`, `flutter3d_sim`, `tool/structure/naming.dart`, `fix_data.yaml` |
| B6 | Time in `double` without `Seconds`, which the word list cannot see | `Crumbling(delaySeconds:, gone:)` in one constructor (platformer.api:164; `blocks.dart:40, 47`). `Hunter.patience` (`enemy.dart:252`). `RacingSimulation.offRoadPatience` (`simulation.dart:140`). `ModelAnimationComponent.crossFade` (`model_animation_component.dart:29`). `NativeParticle.life` (`native_particles.dart:72`). `Pace.window` (sim.api:2261; `pace.dart:29`). `Scoring.window` (`scoring.dart:32`). Each doc says "in seconds". `_timeWord` lists only `duration`, `time`, `delay` and similar words (`naming.dart:2170-2173`) | Rename each to `…Seconds`. Add a doc detector to the time rule, as `settingsTimeDocsIn` does: a public `double` whose doc says "seconds" must end in `Seconds`, or be `dt`, `seconds` or `timeSeconds` | `flutter3d_game_platformer`, `flutter3d_game_racing`, `flame_flutter3d`, `flutter3d_physics_native`, `flutter3d_sim`, `tool/structure/naming.dart`, `fix_data.yaml` |
| B7 | `advance` is decision 77's playback verb, but it also names frames and steps | Frame (`update`): `ParticleSystem.advance` beside its own `step` (particles.api:368, 377); `ImpulseShake` (camera.api:182); `Daylight` (game_kit.api:47); `Mixer` (audio_core.api:221); `OrbitController` (core.api:3796); `RunStats` (sim.api:2641); the three Flame camera syncs (flame_flutter3d.api:139, 250, 722); `LabClock` (education.api:194). One step (`step`): `EngineRollback`, `RollbackSession` (net.api:20, 208), `AuthorityServer`, `PartyTapeWatcher`, `PredictingClient` (flame_multiplayer.api:18, 49, 79). Playback, which is right: `AnimationLayer`, `SequencePlayer`, `ManualTime`. The rule's own name accepts all three verbs (`rules.dart:618-624`) | Either rename (about 17 methods, one migration each), or amend decision 77 and CONTRACTS to "`advance(seconds)` moves a thing that keeps its own clock along by a span", and leave `step` for the fixed step only. Decide one now: the rule cannot hold a meaning nobody wrote down | the packages named, `docs/CONTRACTS.md`, `tasks/1.0-readiness-review.md` |
| B8 | `NativeHit.at` is a distance for a ray and a fraction for a cast | pn.api:579-583; `native_world.dart:2075-2076`, "The distance along a ray, m, or the fraction of a cast". Elsewhere a hit says `distance` (`RayHit`, physics.api:979; `VoxelHit`, voxel.api:46) or `fraction` (`SweepHit`, physics.api:1164) | Split it into `distance` (rays) and `fraction` (shape casts), or give the casts a `NativeSweepHit` | `flutter3d_physics_native` (`native_world.dart`), `flutter3d_elements`, `fix_data.yaml` |
| B9 | `followOrigin` points both ways | `particles.followOrigin(scene)`: the receiver follows (`particle_system.dart:197`). `loop.followOrigin(world)` (`engine_loop.dart:701`), `engine.followOrigin(particles)` (`flutter3d_view.dart:139`) and `collisionWorld.followOrigin(point)` (`collision_world.dart:336`): the argument follows | One direction. Keep `x.followOrigin(holder)` for "x follows", and rename the other three to `carryWithOrigin(x) → Registration` (or the reverse), saying the direction in each doc | `flutter3d_sim`, `flutter3d_app`, `flutter3d_physics`, `naming.dart` (`refusedVerbs`), `fix_data.yaml` |
| B10 | The water's sky is in the renderer's light scale | `Elements.sky` and `LiquidLook.sky({zenith, horizon})`, "Both linear" (effects.api:80, 190; `liquid_look.dart:172-179`), are handed to the shader raw. The sun beside it is scaled by `illuminance / LightNode.defaultIntensity` (`:153`). So a 100 000 lux sun leaves the sky where a 15 000 lux one would. `lightValuesIn` misses it because `zenith` and `horizon` are not light words (`naming.dart:597-598`) | `sky({zenith, horizon, required double luminance})` in nits (the colours become chromaticities), converted as `glow` is. Add `zenith`, `horizon` and `sky` to the light-word pattern | `flutter3d_effects`, `flutter3d_game_physics` (`daylight_on_water.dart:29-32`), apps' river and dungeon, `naming.dart`, `fix_data.yaml` |
| B11 | `SkyPreset.sunIntensity` is in the level format's light scale | `sky.dart:165-167`, "a unitless multiplier … in the pre-1.0 light scale". It is allowlisted as "a format's field" (`repository.dart:4048-4051`). It is a Dart field of a 1.0 value type all the same, and decision 178 converts every unit outside the contract | `SkyPreset.sunIlluminance` in lux, with `fromJson` converting the file's `sunIntensity` at the reader (as it already converts degrees, `sky.dart:101-104, 125-128`). The same for `ambientIntensity`. Drop the allowlist entry | `flutter3d_game_racing` (`sky.dart`, `sky_presets.dart`, the level builder), `repository.dart`, `fix_data.yaml` |
| B12 | `Future<void> dispose()` stays on two 1.0 packages under a stale reason | `Gamepad.dispose`, `GamepadPlatform.dispose` and `PointerLock.dispose` (pad_input.api:17, 27; pointer_lock.api:12) are exempt as "a 0.x platform plugin, outside the 1.0 set" (`repository.dart:4016-4024`). Both pubspecs say `1.0.0-rc.1`, and SUPPORT keeps them inside the promise (`SUPPORT.md:229-241` lists four packages outside it, not these). That breaks 182 | `Future<void> close()` per 182 (and `Gamepad.closeInstance`). Or, if they really are outside, add them to SUPPORT's list of four. Either way the reasons go | `pad_input`, `flutter3d_pointer_lock`, `repository.dart`, `SUPPORT.md`, `fix_data.yaml` |
| B13 | `listen` is a subscription everywhere but on `CueSheet` | `CueSheet.listen(events) → List<Heard>` (game_kit.api:28, 453), against 11 `Registration listen…(…)` in the snapshots after decision 176 (e.g. elements.api:213, core.api:4640). Its siblings query with `ImpulseTable.impulsesFor` (camera.api:189) and `ReactionTable.react` (game_kit.api:180) | `CueSheet.cuesFor(events)`, matching `impulsesFor`. Add `listen` to `refusedVerbs` for a member that does not answer a `Registration` | `flutter3d_game_kit`, `naming.dart`, `fix_data.yaml` |

## 1. Audit 32's findings today

| 32 # | Finding | Status | Evidence today |
|---|---|---|---|
| 1 | Live or copy | **Fixed** | CONTRACTS "Who owns a vector" (`docs/CONTRACTS.md:73-110`), with four cases and a rule. `PhotoCamera.eye => _eye.clone()` (`photo_camera.dart:104`), and likewise `CameraRig.eye/target` (`camera_rig.dart:68, 83`), `OverheadFraming.focus` (`presets.dart:363`) and `ParticleGlow.center` (`light_emitter.dart:56`) |
| 2 | Exposure against EV100 | **Fixed** | `docs/CONTRACTS.md:321-334`; `render_settings.dart:2020-2028`; `render_view.dart:316-319` ("A linear multiplier") |
| 3 | One body, three dialects | **Partly** | `RigidBody.applyForce/applyImpulse({at})/applyTorque` (physics.api:1041-1044). Still a scalar context: `BodyForceContext.add(fx, fy, fz)` and `moveTo` with seven doubles (physics.api:40-41), for RC2 views. Its `step` is B5 |
| 4 | ECS `Body`/`Physical` | **Fixed** | `CharacterBody` (sim.api:550), `RigidBodyComponent` (sim.api:2562) |
| 5 | `step` as seconds | **Open** | B5 and B4 |
| 6 | `turn`/`spin` | **Fixed** | `addBody(…, orientation:, angularVelocity:)` (elements.api:211; effects.api:57). No `turn` or `spin` concept is left in the snapshots. `refusedSpellings` (`naming.dart:513-515`). New: `LiquidBody.rotation` (B4) |
| 7 | Gravity defaults | **Partly** | Physics' `ClothSettings(required gravity)` (physics.api:129); `Runner` reads the body's world (`runner.dart:68-69`); pendulums `required gravity` (education.api:213, 221); `ParticleSystem.gravity` writes through to `world` (`particle_system.dart:105-123`). The rule is at `naming.dart:670-704`. Open: native cloth (B3) and `FluidWorld` (B4) |
| 8 | Elements' sun and glow | **Partly** | `sun({along, color, required illuminance})` in lux (effects.api:81; `liquid_look.dart:141-155`); `glow` in nits (`:164-170`); `LiquidParameters` gone from every snapshot. Open: `sky` (B10) |
| 9 | Units in names | **Fixed** | `SmokePlume.centerlineSpeed(power, …)` in W (`smoke_plume.dart:9-30`); `engineSpeed` (racing.api:401); `ParticleSpin(rate:)` (particles.api:339); `unitSuffix` extended (`naming.dart:862-872`). A doc slip is a NOTE (N3) |
| 10 | Ghost names, half export, attach | **Fixed** | `GhostRecorder/GhostTape/GhostPlayback` (sim.api:1261-1278), with racing re-exporting them and not aliasing (racing.api:593); `InputTape`, `InputTapePlayback` and `InputTapeRecorder` in the app (app.api:1154); `DemoRecording.attach → Registration` (game.api:401) |
| 11 | Listener slots, `on`-less callbacks | **Fixed** | `Collider.onContact → Registration` (physics.api:166); `listen(ElementsListener)` (elements.api:213; effects.api:53); `ElementsListener(onCaught, …)` (elements.api:182); `SimulationObserver(onRestore, onReplay, onShow, onReadings)` (net.api:245); `findParty(onLeft:)` (net.api:304) |
| 12 | One callback name, two signatures | **Partly** | `SceneSurface.onBeforeDraw` (app.api:614); Flame `onCreated` (flame_flutter3d.api:297); stereo `onFrame` (stereo.api:64). Open: `onFrame` has three value types (N1); `ReflectionProbe3D(near:)` (app.api:542, N9) |
| 13 | Save read answers null | **Fixed** for saves | `SaveFile.read → Future<SaveRead?>`, null only for absent (game.api:891; `save_file.dart:110-124`). `DemoFile` is open (B2) |
| 14 | Five floating-origin verbs | **Fixed**, with a new issue | `shiftOrigin(WorldPosition)` on `Scene`, `NativeWorld`, `ParticleSystem`, `EngineLoop` and `CollisionWorld` (core.api:4862; pn.api:1091; particles.api:375; sim.api:900; physics.api:358); `refusedVerbs` (`naming.dart:538-541`). New: B9 |
| 15 | Synchronous `open`, promising reasons | **Fixed** | `factory ElementsSimulation()` (elements.api:222); `createStrategyLevel` (strategy.api:466); `registryFor` (game.api:1136); `open3d` with a Flame reason (`repository.dart:4025`). "becomes" is gone from the reasons, but see the "yet" in B2 |
| 16 | Four field-of-view spellings | **Fixed** | `fieldOfView` 52 times, `fovY`/`fov`/`maxFov` 0 times in the snapshots. This is the opposite of 32's suggestion, by decision |
| 17 | Half and full sizes | **Partly** | `halfExtents` on `CollisionBox`, `CollisionWedge`, `NativeShape.box`, `Solid.box` and `BoxEmitter` (physics.api:192, 305; pn.api:838; elements.api:360; particles.api:8). Open: capsule `halfLength` positionally, and CONTRACTS' size sentence (N4) |
| 18 | `rayCast`/`raycast`, hit `at` | **Partly** | `rayCast` is the one spelling (`naming.dart:542-544`; no `raycast` in any snapshot). `NativeHit.at` is B8 |
| 19 | `Future<void> dispose()`, `close()` both ways | **Partly** | No `Future<void> dispose()` is left outside pad_input and pointer_lock (B12). A synchronous `close()` remains on `ObserverFeed`, `SimulationObserver` and `HttpCloudSaves` (net.api:62, 256; game.api:618), which is RC2 (R5) |
| 20 | Facade discoverability | **Open** | No `Light3D.lumens` (app.api:271-275); the app's physics `show` still lacks `RigidBody`/`Dynamics` (app.api:1142). RC2 (R2) |
| 21 | Three world entry patterns | **Open** | `AudioScene.play(sound, Vector3 at, {follow: PoseSource})` (audio_core.api:87); `addBody(at: Vector3)` (elements.api:211). RC2 (R3) |
| 22 | Typed and bare neighbours | **Open** | `HostField.sample` and `ElementFields.temperatureOf` docs still do not name `quantityAt`/`quantityOf`. RC2 (R4) |
| 23 | Records in parameters | **Open by design** | The rule reads results only, "a parameter's record is the caller's to build" (`naming.dart:1138-1141`). Parameter records remain (elements.api:204, 211; pn.api:1053-1057). NOTE (N2) |
| 24 | Decision 77 instances | **Partly** | `tick` is gone. `advance` misuse is B7, unnamed times are B6 |
| 25 | Small drift | **Partly** | `register` → `add`, and `config`/`tuning`/`options` → `settings`, are done and locked (`naming.dart:522-524`). `*Addon` is still undocumented (N8). The event-table verbs are B13 |

## 2. Known tails, classified

| Tail | Class | Where |
|---|---|---|
| `DemoFile.read` null for missing and refused | **BLOCKER** | B2 |
| Racing's `SkyPreset.sunIntensity` in the format's scale | **BLOCKER** | B11 |
| `CoreClothSettings`' standard-gravity fallback | **BLOCKER** | B3; the hidden typedef target makes it worse |
| Time fields in `double` on `WeaponDef`, `MonsterDef`, `DuckRule`, `ReverbEffect`, `PatrolBrain` and `Daylight.secondsPerHour` | **NOTE**, once B1 lands | N5 |
| Library docs saying "executor" where the API says `ComputeSite` | **NOTE** | N6 |
| The platformer's `Scoring` not in `sim.save()` | **RC2** (bug) | R1 |

## 3. RC2

| # | Item | Evidence | Fix | Touches |
|---|---|---|---|---|
| R1 | The platformer's score is outside its snapshot | `PlatformerSimulation.scoring` (`simulation.dart:347`) is stepped (`:390`) and scored (`:584`), but `save()` and `restore()` never touch it (`:621-649`, `:656-`). `Scoring.save/restore` exist (`scoring.dart:129-144`). A rewind keeps the chain and the total of the future, so a replay's events (`ChainEnded`) diverge from the run | `'scoring': scoring.save()` and the matching `restore`, with a red snapshot test first. The key is additive under "Unknown keys are kept", so it may enter after the freeze as a bug | `flutter3d_game_platformer` (`simulation.dart`, `test/`) |
| R2 | Facade gaps | app.api:271-275, 1142 | `Light3D.lumens`; widen the app's physics `show` to the types its shown members name | `flutter3d_app` |
| R3 | World entry points | audio_core.api:86-87; elements.api:211, 217, 220 | `AudioScene.playInWorld`, `ElementsSimulation.addBodyInWorld`, through `Scene.toScene`. Each `Vector3 at` doc names its space now | `flutter3d_audio_core`, `flutter3d_elements` |
| R4 | Typed and bare neighbours | fields.api, elements.api (32 #22) | Cross-reference the docs | `flutter3d_fields`, `flutter3d_elements` |
| R5 | A synchronous `close()` on network observers and the cloud store | net.api:62, 256; game.api:618 | `Future<void> close()`. Turning `void` into a `Future` is source compatible on a `final` class | `flutter3d_net`, `flutter3d_game` |
| R6 | `BodyForceContext` has only scalars | physics.api:28-41 | `Vector3` views beside `add(fx, fy, fz)` and `moveTo`, additive | `flutter3d_physics` |

## 4. Notes

- **N1. `onFrame` has three value types.** `EngineFrame` on the views
  (app.api:161, 575; stereo.api:64), `FrameInfo` on `SceneSurface`
  (`scene_surface.dart:138`), and a wire map on `BatonStream`
  (`baton_stream.dart:69`). The rule compares arity, not type, on purpose
  (`naming.dart:739-745`), while decision 177 says "one type". Amend 177's
  text to "one shape", or rename `BatonStream.onFrame` → `onSnapshot`.
  Files: `tasks/1.0-readiness-review.md`, or `flame_multiplayer`.
- **N2. Records in parameters** (`collides: ({int layer, int mask})?`,
  `setJointMotor(…, ({double speed, double maxForce})?)`) are allowed by
  the results-only reading of 63. A record parameter cannot gain a field
  either. Say so in decision 63's line, or turn the four into small
  classes in rc.2 beside the old overloads.
- **N3. `SmokePlume.virtualOrigin`'s doc** says "[power] in kW"
  (`smoke_plume.dart:21`), but the method divides watts by 1000. Say "Q
  the fire's [power] in kW, from the watts given". Same file.
- **N4. Sizes.** `NativeShape.capsule(radius, halfLength)` and
  `Solid.capsule` (pn.api:839; elements.api:361) beside
  `CollisionCapsule.halfHeight` (physics.api:207). The name is positional,
  so renaming it costs nothing. CONTRACTS "Space" still lacks 32's sentence
  ("a size is the whole extent; `half…` is half of it; a capsule's height
  is its straight part"). Files: `docs/CONTRACTS.md`,
  `native_physics.dart`, `elements` `solid.dart`.
- **N5. `…Def` time fields.** `WeaponDef.reloadSeconds` (shooter.api:601),
  `MonsterDef.hurtSeconds/alertSeconds/painCooldownSeconds`
  (shooter.api:336), `PatrolBrain.pauseSeconds` (shooter.api:380),
  `DuckRule.attackSeconds/releaseSeconds` (audio_core.api:128),
  `ReverbEffect.decaySeconds` (audio_core.api:253),
  `Daylight.secondsPerHour` (game_kit.api:34), and likewise
  `Climbable.periodSeconds`, `Crumbling.delaySeconds`,
  `PulseLight.periodSeconds` and `AnimationTransition.durationSeconds`.
  Each is data a step reads, already says its unit, and sits outside
  4.3J's `…Settings`/widget boundary. With B1's sentence these are
  consistent, and they stay. If Dmitrii wants them as `Duration` instead,
  that is a blocker of about a dozen renames.
- **N6. "Executor" in the docs.** 53 lines in the domain-side libraries
  (effects, physics_native, core, fields) say "executor", and hardware's
  own docs say it about 75 more times (for example
  `shallow_water_workload.dart:10-36`, `liquid_kernels.dart`,
  `compute_step.dart`). Domain code meets `ComputeSite`. The hardware
  layer still publishes `ComputeExecutor`/`ComputeExecutors` beside
  `ComputeSite` (hardware.api:229-243, 326), so the word is not wrong
  there. In the domain packages, write "site" (`FrameCompute.placeOnFrame`).
  Whether `ComputeExecutor` should be public is audit 27's recheck.
- **N7. Positional `step`/`seconds` on `fixedUpdate`.**
  `fixedUpdate(double step)` and `fixedUpdate(double seconds)` both appear
  (flame_flutter3d.api:25, 164, 227, 343, 357, 439, 545). The names are
  positional and free. Use `dt` everywhere.
- **N8. `*Addon`.** It is still the suffix of the post-processing plugins beside `*Plugin`,
  and is still not mentioned in CONTRACTS "Plugins". Add one sentence:
  "an addon is a plugin that adds render steps".
- **N9. `ReflectionProbe3D(near:, far:)`** (app.api:542) where the views
  say `depthNear` (core.api:760). A named parameter, so a cheap rename.
  Decision 177 did not cover it.
- **N10. `EditorSession.open`/`ModelSession.open`** are synchronous
  factories (mcp.api:54, 288), allowlisted as in-memory sessions
  (`repository.dart:4008-4011`). That is outside the domain subject, and
  the reasons are sound.
- **N11. `ParticleSystem.world` defaults to `WorldProperties.standard`**
  (`particle_system.dart:106`). This is documented ("The world's, and the
  particles only read it"), and a scene-side system has no world to read
  until one is set. Acceptable. Say in `Particles3D`'s doc that the app
  sets it from the loop's world.

## 5. What the rules claim and cannot see, after 4.3N

| Rule | Gap | Lock |
|---|---|---|
| "time is stepped, updated or advanced, and a double time says seconds" (`rules.dart:618-624`) | It accepts any of the three verbs for any clock (B7). `_timeWord` misses `window`, `patience`, `gone`, `life`, `crossFade` and `clock` (B6). Nothing says `step` is an int (B5) | Read the doc, as `settingsTimeDocsIn` does. Add the `step`-is-`int` clause. Settle `advance` by B7's decision |
| one spelling (`refusedSpellings`, `naming.dart:513-530`) | `rotation` is allowed (a scene node's word) and so passes on a simulated body (B4). Hit fields are not in the table (B8) | Refuse `rotation` on a type with `step(dt)`, or list `LiquidBody`. Add `at` → `distance`/`fraction` for `…Hit` |
| light values (`naming.dart:594-660`) | `zenith`, `horizon` and `sky` are not light words (B10). An allowlist reason can accept a non-contract unit (B11) | Widen the pattern. Have the allowlist refuse a reason that names no photometric unit |
| world defaults (`naming.dart:670-704`) | It sees `= standardGravity` in a snapshot, not `?? standardGravityVector` in an initializer list, nor a member the snapshot does not print (B3) | Scan `lib/` initializers for `?? standard\w+`. Fail the snapshot on a typedef to a hidden class |
| null as error (`nullAsErrorAllowed`) | It accepts "no sealed answer of its own yet" (`repository.dart:2864`), the same "becomes" trap 185 forbade | Forbid "yet" in reasons, as "becomes" is |
| teardown verbs | The pad_input and pointer_lock reasons claim a 0.x status the pubspecs no longer have (B12) | Have the teardown rule refuse a "0.x" reason for a package whose pubspec is at the engine's number and that SUPPORT does not list as outside the promise |
