## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.
- **One table of keyboard keys for every host.** `KeyCode` numbers a key as
  Flutter's `LogicalKeyboardKey.keyId` does, so the `key:<id>` a player's
  saved bindings hold means the same key in a Flutter view and in a window
  under `dart run`; `KeyCode.fromGlfw` and `toGlfw` cross to GLFW's numbers,
  and `KeyCode.named` and `nameOf` give a person the key's name.

## 1.0.0-rc.3

- **The ground keeps what a later minor writes inside it.**
  `Heightfield.unknown` holds the section's keys this build does not read
  and `toJson` writes them back; `Heightfield.withHeights` is the field
  with new samples and everything else as it was, a cut `region` and a
  joined field carry them too.
- **A level with ground requires `f3d.level.heightfield`.** A build from
  before the heightfield refuses such a level, naming the feature, instead
  of opening it with no floor; a level without one is written as before.
  A tape's `requires` also reads `f3d.inputTape.externalInputs` as
  `externalInputs`, which is still what a tape is written with.
- **The ground names its splat map.** `Heightfield(splatMap:)` is the path,
  relative to the level, of the picture whose red, green and blue lay
  ground layers one to three over the field, corner to corner; the section
  writes `splatMap` only when it has one, `region` keeps it and
  `LevelCells.join` puts it back. `HeightfieldGeometry.build(texcoords:
  HeightfieldTexcoords.field)` lays texture coordinates from nought to one
  across the field, the way that picture is read; `world`, the default,
  keeps them in metres as before.
- **A loop can hold its plugins to a device.** `EngineLoop(pluginDevice:)`
  hands a `PluginDevice` to its `PluginManager`, so a plugin whose
  `requires` or `nativeApis` the device does not meet is installed
  switched off, with `refusedBy` naming the key. Without one neither key
  is checked, as before.
- **The ground streams with the cells.**
  `LevelCells.split(level, grid, streamGround: true)` cuts the
  heightfield along the grid too: each cell's level carries the samples
  under it (`Heightfield.region`), sharing its border samples with its
  neighbours, and `join` lays the pieces back into the one field.
  `LevelCellManifest` (`LevelCells.manifest`) names the parts' files,
  `<level>.json` and `<level>@<cell>.json`, and the grid they were cut
  along, as `<level>.cells.json` holds it: `f3d.levelCells` v1
  (`LevelCellManifest.format`), in the envelope, keeping the keys it does
  not know at the top and inside `grid` and writing them back.
- **Breaking: `simFormats` gains two formats at its end,** `ruleFormat`
  (`f3d.rule`) and `LevelCellManifest.format` (`f3d.levelCells`). Every
  format before keeps its place; code that registers the list as a whole
  reads them as it reads the others.
- **A reading from outside crosses to an isolate.**
  `IsolateSimulation.feedExternal` hands an `ExternalStateInput` to the
  isolate's loop for its next step, as `InputState.feedExternal` does here,
  so it is on the isolate's tape with the step that takes it.
- **A level streams by cells.** `WorldCellGrid` keys a `WorldPosition` by the
  cell it lies in (columns, or cubes when `layered`), measures from a point
  to a cell and lists the cells within a radius, nearest first, in the
  shapes `CellStreamer` takes. `LevelCells.split` cuts a level into a
  shared part (level-wide settings, the sun, a brush wider than a cell, the
  ground) and a level per cell, each standing on its own; `join` puts them
  back without loss. `CellRunState`, one snapshot part, keeps what a run
  did in a cell while it is unloaded and puts it back when the cell comes
  in, and carries every cell's state, loaded or away, in a save.
- **Breaking: a frame-phase system that throws no longer throws out of
  `EngineLoop.frame`.** It is quarantined, listed in
  `EngineLoop.quarantinedSystems` and published as a `PluginFaulted`, as
  rc.2's contract said it would be from rc.3. A step-phase system still
  fails the step. The loop hears every `PluginFaultSource` among its
  registries and their companions, so the editor's events, which come
  with its pieces, are heard too.
- **Breaking: `EngineLoop.time` is a getter and a setter.** It was a field
  of the same type; every read and write compiles as it did, and a
  `VirtualTime` set there is journalled.
- **Sets and conditions run.** `configureSet` and `setSettings`; a
  system's `runIf` and its sets' conditions are asked before it runs, and
  the unordered-pair check reads sets.
- **Game time pauses, slows and survives a stall.** `VirtualTime` pauses,
  runs at a relative `speed` and clamps a hitch to `maxStepSeconds` before the
  speed; as `EngineLoop.time`, each change to its speed or pause is
  journalled at its step (`LoopVirtualTime`) and a replay makes it there.
  `timeScale` and a source's own scale multiply, and the docs now say so
  and which is journalled.
- **Rules raise and lower inside the step.** `f3d.rule` v1 (`RuleDocument`,
  `.f3d.rule`, in `simFormats`): a condition over probe readings in the
  expression language, its units checked when the file opens, with an
  optional clearing condition, a severity, a message and whether a person
  must acknowledge it. `RuleBook.install` runs the rules in the `publish`
  phase and posts `RuleTripped`, `RuleCleared` and `RuleAcknowledged`
  (`f3d.rule.tripped`, `f3d.rule.cleared`, `f3d.rule.acknowledged`, in
  the engine's namespace) on the step channel, so a replay trips the same rules at the same steps;
  where each stands is the world's `RuleStates`, so a rewind puts it back.
  An acknowledgement is input (`RuleBook.acknowledgement`, on the tape),
  and the probe's entity carries a published `RuleIndicator` whose
  `color` and `flash` a scene binding maps to a material.
- **A ladder carries an agent up a wall.** A level's `nav_link` entities
  (`NavLinkDef`, checked by `NavLinkKind`) are baked into the mesh as
  authored links beside the jumps: their ends `WorldPosition`s in the
  level and float32 relative to its origin in the bake, each with a
  `kind`, one way or both, priced at its length or its `cost`.
  `NavMesh.bake(offMeshLinks:)`, `bakeLevel` reading the level's,
  `NavMesh.unplacedLinks` for an end with no floor near it,
  `NavMeshRoute.crossings` naming the link of each jump, and an actor at
  the foot of an authored link carried to its far end. A route takes one
  whatever the body's reach; a mesh baked without one keeps its digest,
  and `rebake` places them again.
- **A building read from a glb routes on the engine's mesh.**
  `NavMesh.bake(triangles:)` and `rebake(triangles:)` take `NavTriangles`
  beside the brushes: float32 positions in the level's frame and indices,
  a face a floor when it faces up by its winding and is no steeper than
  the slope, every other face solid. A bake without triangles keeps its
  digest.
- **Arrive, pursue and flock.** `Steering.arrive` slows inside a radius
  and stops on the point, `Steering.pursue` leads a moving target by the
  time to reach it, `Steering.flock` adds separation, alignment and
  cohesion by `FlockWeights`; each answers the velocity a body wants in
  plan, the preferred velocity `Avoidance.velocity` takes.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a recorded run checks the simulation it is
played on.** `InputTapePlayback(demo, simulation:)` refuses a run recorded
on another one with a `ReplayException`, and a tape the run made itself
plays through `InputTapePlayback.tape`; that call is changed by hand. A
save keeps the plugins it requires, and a component row keeps the keys
its codec did not read. `InputState.value` is `magnitude`,
`BodyPose.rotation` is `orientation`, `dispose` is `close`, `tick` goes,
and an outside feed is a `DataSource`. `dart fix` and `migrate` rewrite
the rest.

- **Breaking: `EngineLoop.addSystem` takes a `SystemSettings`.** It
  follows `LoopRegistry.addSystem`: `after:` and `before:`, and the new
  `reads:` and `writes:`, are fields of `settings: SystemSettings(…)`.
  `migrate` moves the arguments.
- **Breaking: `NavGrid.cellAt` and `FlowField.walkingDistanceTo` name
  their argument `point`.** It was `world`, which is the doubles' word,
  for a position in the level's float32 frame. Only a positional name
  changed: a call reads as before.
- **Breaking: a `LevelLight` made with no intensity is as bright as its
  type.** The constructor defaulted every light to one pre-1.0 unit,
  5 790.6, lux for a sun and candela for a lamp: a point light made in code
  shone like ninety bulbs. It takes `defaultIntensityFor` its type now,
  15 000 lux for a directional light and an 800-lumen bulb for the others,
  as `LightNode` does. The number a level row without `intensity` means is
  `absentIntensity`, renamed from `defaultIntensity`, and a file reads as
  it did.
- **Breaking: a level's places are `WorldPosition`s, in doubles.**
  `Brush.center`, `EntityDef.position`, `LevelLight.position`,
  `Heightfield.origin`, `PlayerStart.position` and `PrefabInstance.create`'s
  `at` were float32 `Vector3`s, so a brush ten kilometres out came back from
  its file a millimetre off and an edit smaller than that was not written.
  They are three doubles now, read from and written to the same `[x, y, z]`
  every earlier build wrote: an rc.1 level reads, writes back unchanged and
  derives the same ids, and its baked lightmap and visibility table are
  still its own. A size, a direction and everything a level is built into
  (brush corners, colliders, nav meshes) stay float32, relative to an origin
  the code names: a collider takes `center.toVector3Relative(world.origin)`.
  The places are immutable; code that wrote into one puts a new row in the
  list. `migrate` widens a `Vector3` passed for one with `toWorldPosition()`
  and narrows one read where a `Vector3` is wanted.
- **An outside feed has a general name, `DataSource`.** A twin's
  telemetry or a dashboard's sensors extended `EduDataSource`, a lesson's
  word for it. `DataSource` is the same class under the name a feed is
  looked for by, with its doc written for one; `EduDataSource` stays.
- **Breaking: how far an action is pulled is its `magnitude`.**
  `InputState.value(jump)` answered 1.0 while `valueOf(jump)` answered
  `true`, two readings of one action under one word. The analogue reading
  is `magnitude`, with `magnitudes`, `setMagnitude` and `clearMagnitude`;
  `valueOf` stays the typed read every kind of action answers, as it is on
  `GameSettings` and `MaterialParameters`, and `held` the bool of a
  button. `dart fix` renames every use.
- **A dual axis is read as a copy.** `InputState.dualAxis` handed out the
  live vector for move, look and every other dual axis, while `moveAxis`
  beside it cloned, so a caller that scaled what it read moved the player
  on the next read. Every answer is a copy the caller owns.
- **Breaking: a breach's listeners subscribe.** `Breaches.onHole` and
  `onRestore` were fields holding one handler, so a navigation mesh's
  rebake and a game's sound took each other's place; each is a method that
  takes the handler and answers a `Registration`. `Actor.onDamage` is a
  final argument of the constructor, the actor system its one owner.
- **Breaking: `IsolateSimulation.advance` is `update`, and
  `RunStats.advance` and `Scoring.advance` are `step`.** A frame's time goes
  to `update` and a fixed step's to `step`; `advance` is playback's alone
  (`SequencePlayer`, `ManualTime`). `dart fix` renames the calls.
- **Breaking: `Scoring`, `Pace`, `Avoidance` and `EngineLoop` name their
  times in seconds, and `Scoring.step` is `growth`.** `Scoring.window`,
  `Scoring.remaining`, `Pace.window`, `Pace.tolerance`, `Pace.lost`,
  `Avoidance.timeHorizon` and `EngineLoop.longestFrame` end in `Seconds`,
  as every time held in a `double` does; how much a chain's multiplier
  grows is `growth`, since a number called `step` is a count of steps. The
  same values, and `dart fix` renames the fields and the arguments.
- **Breaking: `BodyPose.rotation` is `orientation`.** A body's saved pose
  speaks the body's dialect, as `RigidBody`, `RigidPose` and the native
  core do; `rotation` is a scene node's word. The record's file keeps its
  seven numbers, and `dart fix` renames the reads.
- **A name taken is a `NameTakenException` in the simulation's registries.**
  The loop's phases and systems, events, components, snapshot parts,
  fields, subsystems, probe samplers, questions, entity kinds and behavior
  kinds refused a name already taken with an `ArgumentError`, which reads
  as a bug in the caller; two plugins that both thought of one name are
  data a correct program meets, so it is a `PluginException` an install
  catches, naming what the name is and whose.
- **Breaking: one concept has one spelling.** A field of view is
  `fieldOfView` (where it was `fovY`, `yfov` or `fov`), a ray is cast with
  `rayCast` and half a size is `halfExtents`, as the rest of the engine
  names them: `CameraKey`, `CameraKey.fovY`. The same values under
  the one name; serialized keys are unchanged, and `dart fix` renames the
  calls, the arguments and the overrides.
- **Breaking: `EngineLoop.shiftsPhysics` is `carryWithOrigin`.**
  Everything that holds scene-space positions shifts its origin with
  `shiftOrigin(WorldPosition to)`; a holder carries a thing with its origin by `carryWithOrigin`,
  and a thing that follows a holder says `followOrigin(holder)`, answering a
  `Registration` either way: the floating origin had five verbs, one of
  them taking a delta of three doubles, and `followOrigin` pointed both
  ways.
- **Breaking: `ExitReachable.config` is `settings`, and `NavMesh.bake`,
  `bakeLevel`, `bakeLevelFor`, `NavMesh.config`, `NavLattice.of` and
  `JumpReach.of` name theirs `settings`.** A parameter or a field that holds
  a `…Settings` is named `settings`, as every other one is, where some were
  `tuning`, `config` or `options`: the same value under one name. `dart fix`
  renames the arguments and the fields.
- **Breaking: `SimulationHandle.dispose`, `IsolateSimulation.dispose` and
  `LocalSimulation.dispose` are `close`.** `dispose()` is synchronous, as
  Flutter's is, and an end that has to be waited for is `Future<void>
  close()`: a `Future` from `dispose` was left unawaited by every caller
  that wrote it in a widget's own `dispose`. `dart fix` renames the calls
  and the overrides.
- **Breaking: the ECS names a character a character and a rigid body a rigid
  body.** `Body`, the component holding an actor's `CharacterController`, is
  `CharacterBody`, and `Physical`, the one holding a `RigidBody`, is
  `RigidBodyComponent`; `ActorCodecs` names them. A save writes them under
  `body` and `physical`, as before. `dart fix` renames them.
- **Breaking: the ghost tools are named for ghosts.** `Recorder` is
  `GhostRecorder`, `Tape` is `GhostTape` and `Playback` is `GhostPlayback`:
  a recording of places, beside the `InputTapeRecorder`, `InputTape` and
  `InputTapePlayback` that replay a run, which a reader looking for "record"
  met second. `GhostTape` has one length, `seconds`;
  `GhostTape.durationSeconds` goes, and where the last sample landed is
  `poses.last.timeSeconds`. `PoseRecord.track` answers a `GhostTape`. `dart fix` renames the types.
- **`SaveRead.record`** is the save a `SaveFound` holds, or null for a
  `SaveNotRead`: for a caller that only resumes or starts fresh.
- **Breaking: a time in a `double` says seconds in its name.**
  `GhostFrame.time` is `GhostFrame.timeSeconds`, `PulseLight.period` is
  `PulseLight.periodSeconds`, `RunStats.elapsed` is
  `RunStats.elapsedSeconds`, `Tape.duration` is `Tape.durationSeconds`,
  `XrPlane.lost(… displayTime:)` takes `displaySeconds:`, `XrPlane.toInput(…
  displayTime:)` takes `displaySeconds:`, `XrPoseInput.toInput(…
  displayTime:)` takes `displaySeconds:` and `XrSceneMesh.toInput(…
  displayTime:)` takes `displaySeconds:`; the value and its unit are what
  they were. `dart fix` carries each rename out.
- **Breaking: `tick` goes.** `step` is the fixed simulation step, `update`
  the variable frame and `advance` playback: `BehaviorChildren.tick` is
  `BehaviorChildren.step`, `BehaviorComposite.tick` is
  `BehaviorComposite.step`, `BehaviorLeaf.tick` is `BehaviorLeaf.step`,
  `BehaviorTree.tick` is `BehaviorTree.step` and `Recorder.tick` is
  `Recorder.record`. `dart fix` renames the calls and the overrides.
- **Breaking: no public `late final` setter.** `EngineLoop.plugins` and
  `EngineLoop.snapshots` are getters over a private field: the setter they
  had worked once and threw the second time, and every read compiles as it
  did.
- **The loop names systems that touch one state unordered.** A system
  added with `reads:`/`writes:` is checked against the others of its step
  phase: `EngineLoop.unorderedAccess()` lists every pair where one writes
  what the other reads or writes and no `after`/`before` chain orders
  them, `validateOrder()` throws an `UnorderedAccessException` naming them,
  and a debug build throws it at the first step after the systems change,
  so a test that steps such a loop fails there. Subsystems declare their
  fields this way, and a genre's step writes `<genre>.simulation`
  (`GenrePlugin.simulationState`).
- **`InputTapeRecorder.truncate(steps)`** keeps the first `steps` entries,
  for a run rewound and gone on from there: the next entry writes the step
  the run takes instead of the one it left.
- **`dart run flutter3d_sim:bake_visibility` answers like `flutter3d
  visibility`.** It is the same command, kept for a project without
  `flutter3d_build`: `--help` prints the usage and exits 0, a `--cell` that
  is not a size above 0 exits 2 where it threw, and a level that is not
  one exits 1 with its path.
- **Breaking: a recorded run's playback checks the run itself.**
  `InputTapePlayback(demo, simulation: loop.simulationVersion)` takes the
  `Demo` and refuses a run recorded on another simulation with
  `ReplayException` before a step is played, so no replay can forget to
  ask, as eight did. `InputTapePlayback.tape(tape)` plays a tape as it is,
  for a tape the run made itself and for tests; `dart fix` rewrites the old
  call to it. `resimulate` refuses a run on another simulation than
  `HeadlessGame.simulation` as `ResimulationOnOtherSimulation`.
- **A save keeps the plugins it requires on the way through.**
  `SaveRecord.read` and `GenrePlugin.loopStateOf` carry
  `Snapshot.requires`, so a save holding a plugin's state is refused by
  name where the plugin is missing, instead of restoring without it and
  being written again requiring nothing. A save written without
  `requires` still restores. `Snapshots.versionOf` says the version a part
  captures at.
- **A component row keeps the keys its codec did not read.** A row read at
  its codec's version keeps what a later build added
  (`ComponentCodec.unreadIn`) and writes it back on the next save, its own
  keys winning; removing the component drops them.
- **A version past what a double holds is refused in the format's words.**
  `{"version": 1e999}` in a run, a tape or a save, and infinity in a
  component's version or `changedAt`, threw `UnsupportedError`; each is
  now the format's own exception, and `SaveRecord.read` still never throws.
- **A telemetry upload carries the whole run.** `TelemetryUpload.prepare`
  keeps the simulation, the level swaps, the loop changes, the events, the
  poses, the probes and the keys this build does not know, and drops only
  `recordedBy`; a consent whose time is not a string is refused as no
  consent rather than a `TypeError`.
- **Breaking: results that were records are final classes.** `Avoidance`,
  `BrushGeometry`, `HeatmapTrail`, `InputFrame`, `LevelRules`,
  `LightmapLayout`, `ResimulationRetraced`, `bracketFromTraces` and
  `firstDifferingPath` answered or held a record, which can never gain a
  field. Each answers a final class now, with the record's field names (a
  positional `$1` has a name of its own), `==` and `hashCode`. A field read
  compiles as before; a destructuring pattern names the class, and
  `flutter3d_build:migrate` rewrites the `$1` reads.
- **Breaking: no public signature names a record.** `AvoidanceNeighbor`,
  `BehaviorPathStep`, `BrushFace`, `ButtonPair` and `FocusPoint` were record
  typedefs, `JsonPost` answered a record, and `NavMesh.bakeLevelFor` took
  its bodies as `(radius, height)` pairs: a record can never gain a field.
  Each is a final class now with the record's field names, `==` and
  `hashCode`; `JsonPost` answers a `JsonAnswer` (`status`, `body`) and
  `bakeLevelFor` takes `NavBody`s (`radius`, `height`). A field read
  compiles as before; a record literal names the class, as a destructuring
  pattern does.
- **Breaking: what a component mixes in is a base mixin class.** `KeyHolder`
  changed: a type an outside author writes against is mixed in (`with`)
  rather than implemented, so a member a minor adds arrives with a body and
  breaks nobody. Write `with` where a class wrote `implements`; a class that
  mixes one in is `base` or `final`.

## 1.0.0-rc.1

- **Breaking: `MechanismEvents` is made by its world**, which keeps it as
  `events`; one made by hand was never filled.
- **Breaking: `Actor.onDamage` is handed the `Damage`.** It took the
  amount and who dealt it as two parameters; one object can tell a target
  more in a minor without breaking a handler. `migrate` wraps an old one.
- **A simulation's `applyInput` takes one `SeatInput`** (new here, moved
  from `flutter3d_app`, which still exports it), the seat and the input
  together: `LocalSimulation` and `SimulationSetup` took the two as
  parameters.
- **A snapshot names the plugins whose state it holds, and is refused
  where one is missing.** `Snapshot.requires` (new) lists the namespace of
  every plugin that added a part to the capture, or registered a component
  a body holds; `toJson` writes it in the envelope's `requires`, and
  `Snapshots.restore` refuses, naming them, a snapshot requiring a plugin
  the engine has not installed, where it skipped that state and the next
  save was written without it. A snapshot of the engine's and the
  application's own state requires nothing and is written as it was.
- **Through a plugin's view, `FieldRegistry.hostField` writes only the
  plugin's own field.** Another plugin's or the engine's comes back
  `readOnly`, and every field does to a plugin that touches only the view
  or tooling: a frame system could otherwise write the simulation past
  the field's declared writer.
- **A subsystem a plugin registers is switched on by a profile in its
  namespace, or the engine's.** One named by a bare profile the engine
  does not define (`fast`), or by another namespace's, is refused with a
  `PluginException`.
- **Breaking: a level material's glow is a colour and a strength.**
  `LevelMaterial.emissive` is a `LinearColor?` (null glows in the base
  colour, as every level did), and the number it was is `emissiveStrength`.
  The file is unchanged: its `emissive` key is still the strength, and a
  colour is the new optional `emissiveColor`. `LevelMaterial.parameters` is
  a `MaterialParameters`, the shape the renderer's material has, and
  `storedBaseColor` an `SrgbColor` rather than a `Vector4`.
- **Breaking: optional arguments are named.** `SnapshotFields.number`
  and `integer` take `orElse:`, `Tally.add` `howMany:`,
  `firstDifferingPath` `prefix:`, `OrderTunes.give` `arguments:`, and
  `BehaviorParameters.number` and `GivenOrder.number` `fallback:`; `dart
  fix` writes the names.
- **Breaking: every hook a game implements takes one context.** A
  parameter added to a hook would have broken every game written against
  1.0; a member added to its context breaks none. `Brain.onHurt` and
  `onNoise` take a `BrainHurt` and a `BrainNoise` (new), each with the
  `mind`; `Damageable.applyDamage` a `Damage` (new) with the `amount` and
  `from`; `EntityKind.validate` an `EntityCheck` (new) with the `entity`,
  `scope` and `out`, and `EntityKind.spawn` an `EntitySpawn` (new) with the
  `entity` and `context`; `LevelRule.check` a `LevelCheck` (new);
  `HeadlessGame.start` a `HeadlessStart` (new) with the `level`, `world`
  and `input`; `GenrePlugin.stepSimulation`, `publishEvents` and
  `restoreSimulation` a `GenreStepContext`, `GenrePublishContext` and
  `GenreRestoreContext` (new); `ActorStrides.strideOf`, `restore` and
  `gesture` an `ActorStride`, `ActorStridesRestore` and `ActorGesture`
  (new); `BehaviorComposite.tick` a `BehaviorCompositeTick` (new) with the
  `context` and the `children`; `TimeSource.elapsed` a `FrameSpan` (new)
  with `from` and `to`; and a `SimulationAnswer` a `SimulationQuestion`
  (new) with the `world` and the `arguments`. The contexts a hook is
  handed once a step or a frame (`ActorStride`, `BrainNoise`,
  `BehaviorCompositeTick`, `GenreStepContext`, `FrameSpan`) are owned by
  the caller and set before every call, so a step allocates nothing for
  them; a hook does not keep one past the call.
- **Breaking: a level's light is a `LightType` and its issues a
  `Severity`, from `flutter3d_foundation`.** `LevelLightType` and
  `LevelIssueSeverity` are gone; a level holds an area light now, and a
  plugin's own kind is written as the shape it is lit as. `XrPose` is the
  foundation's `RigidPose`, with `toInput` and `XrPoseInput.fromInput`
  where XR puts it on the tape.
- **Breaking: `Pose` is `GhostFrame`**, the name racing gave it: what a
  recording keeps of a moment, not a pose of the engine's.
- **Breaking: `Blackboard.fromJson` throws a `SnapshotFormatException`**
  for a row that is not a board, where it answered null.
- **Breaking: `TelemetrySent`, `BehaviorView` and a cutscene's keys are
  classes.** `TelemetrySent` is what a `TelemetrySink` an outside author
  writes returns, `BehaviorView` what a `BehaviorLeaf` is handed, and
  `CameraKey`, `ActorCue`, `SubtitleCue`, `SignalCue` and `FadeKey` what a
  sequence is read into: each was a record, which never gains a field.
  Same fields, read the same way; build one with its constructor.
- **Breaking: `Tolerance` is `GeometryTolerance`, and `SaveSchema` takes
  `migrations:` by name.** `Tolerance` is a Flutter physics type material
  exports; `dart fix` renames each use. Same constants.
- **A rewind that stays put can say where it is.** `EngineLoop.republish`
  reads the probes again and publishes the state as it stands, outside a
  step, so a scrub to a keyframe or a return to the present reaches the
  view before the next step.
- **Every name a plugin registers is in its namespace.** A component
  codec's id, an event, a loop phase, a system, an assimilation, a snapshot
  part (or the plugin's own id), a new entity kind (the level format's own
  words aside), a new behavior kind, a probe quantity and a question from a
  plugin outside the engine are refused at install unless they are
  `<namespace>.<name>`, with a `PluginException` naming both. Two plugins
  that both register `health` can no longer meet in a save file.
- **A plugin that touches only tooling is held to it.** The loop refuses a
  `PluginTouches.tooling` plugin a step phase, a step system, a step
  subscription and a subsystem, whether or not its profile runs it.
- **A placed thing keeps what its source said about it.**
  `PrefabAttributes` reads a row's own attributes (`attributes`) and a
  model row's attributes of its nodes by node path (`nodeAttributes`), as
  `flutter3d convert` writes USD's custom attributes; `findByAttribute`
  finds an element of an expanded level by one of them (`AttributeMatch`).
  Expanding an instance gives its own attributes to every row it becomes,
  its keys winning, so a pump placed as `P-101` is `P-101` on each of its
  parts. The engine reads none of them.
- **A digest reads the world, not the build that wrote it.** `StateDigest`
  folds the ABI stamp in a native world snapshot's header (byte 8, the
  writing core's `F3D_ABI_VERSION`) in as zero, so a bump of the core's ABI
  that steps the same bits no longer moves every checkpoint of a tape with
  native physics. Compatibility stays with `SimulationVersion` and with the
  snapshot reader's format check. Digests over native snapshots taken before
  this differ once; the repository's tapes are recorded again.
- **Breaking: `LightmapBaker` is `flutter3d_build`'s.** A lightmap is baked
  once before a level ships and no step reads the baker, so it moved to
  `package:flutter3d_build/lightmap.dart`, and the command with it
  (`flutter3d lightmap`). `Lightmap` and
  `LightmapLayout`, which the loader reads, stay here.
- **A headset's display time is a clock.** `TimeSource.display()`
  (`DisplayTime`) hands each frame the gap between the display times an XR
  runtime predicts, so the world drawn for a frame stands where it will be
  when the frame is shown; the fixed step is untouched.
- **A headset's poses ride the tape.** `XrPose` is a tracked pose as seven
  numbers of `ExternalStateInput`, under one spelling of sources
  (`XrPoseSources`: `xr.head`, `xr.left.grip`, `xr.right.aim`,
  `xr.left.hand.indexTip`), and `XrPoses` keeps the latest of each inside
  the step as a world resource, so a recorded session replays its poses
  bit for bit. `XrHand` and `XrHandJoint` (OpenXR's 26) are open sets.
- **Controllers and hands drive actions.** `XrActionSource` writes a
  frame's control readings (`XrControl`, `XrControlReading`) into a game's
  actions under source ids spelled as the action map spells its devices
  (`xr:right/trigger`), a button on its edges with its travel, an axis or a
  pair from a stick.
- **The room goes on the tape and into the collision world.** `XrPlane` and
  `XrSceneMesh` are written as external input (`xr.plane.<id>`,
  `xr.mesh.<id>`), and `XrSceneColliders` keeps a `CollisionWorld` in step
  with them inside the step: a plane is the box around it, a lost one is
  taken away, a mesh collides as its bounds. `XrPlaneOrientation` is open.
- **Fields and subsystems on the loop.** `EngineLoop.fields` and
  `EngineLoop.subsystems` implement `flutter3d_fields`' `FieldRegistry` and
  `SubsystemRegistry`, and a plugin reaches them through its host. A host
  field's values are made when it is declared, join the snapshots once a
  running subsystem writes them, and are copied for the view after every
  step. A subsystem runs in its phase only under a profile it is switched on
  by, and `simulationVersion` is composed from the ones that run, so a
  solver registered and left off moves no version and no digest of the
  default simulation.
- **A loop runs under a profile.** `EngineLoop(profile:)`, carried by
  `simulationVersion`, handed to plugins and, through `stageWorld`, to a
  physics world's properties; a `DeterminismCheck` runs only where the
  profile `isBitExact`.
- **Telemetry is input.** `InputState.feedExternal` and
  `externalThisStep`; `InputFrame.external` and `withExternal`, recorded
  and replayed with their step; `EngineLoop.addAssimilation` runs an
  `Assimilation` in the input phase. An `InputTape` writes the inputs beside
  its frames (`externalInputs`, `requires: [externalInputs]`), and a run
  lifts them to the top-level `externalInputs` run format 5 reserved,
  keeping entries a later build shaped as they were.
- **Probes.** `Probe` (a `ProbePoint`, a `ProbeSection` or the
  `ProbeBody` it is on; a quantity id in a unit; an optional `derived`
  expression, compiled once) is read after every step through a
  `ProbeSampler` (`ProbeSamplers`, `EngineLoop.probeSamplers`) or the
  body's material state, and published (`EngineLoop.probeReadings`,
  `PublishedState.probes`). `ProbeTrace` keeps a run's readings, and
  `Demo.probes` writes them under the reserved `probes`.
- **A level on the Earth, made of named substances.** `Level.geoOrigin`
  (handed to the world by `worldOver`) and `physicalMaterial` on
  `LevelMaterial`, `Brush` and `EntityDef`, the fields level format 5
  reserved; `Level.physicalMaterialIds` and `Level.requireMaterials`, which
  refuses an id no installed plugin declares, naming the plugin.
  `EntityDef.reservedKeys` holds `physicalMaterial`.
- **Contacts are events.** `ContactEvent` (`physics.contact`) carries a
  `StepContact` as plain values — the bodies by their world ids, the
  materials by catalogue id, point, normal, impulse, relative velocity and
  phase — with a codec, so it is digested on the tape and decoded on a
  view like `ActorHurt`. `declareSimulationEvents` declares it, and
  `ContactEvent.publishAll` publishes a step's contacts in order.
- **The step where a game runs its bodies raises what they touched.**
  `WorldStep` takes `raise`, where its events go, and `index` raises a
  `ContactEvent` for each contact the dynamics report once they have
  stepped. The platformer, the shooter and the racing game hand it their
  bus, so every genre with loose bodies publishes contacts, on either core.
- **A body's material state is a component.** `MaterialStateComponent`
  holds a `MaterialState` on an entity, registered and published on every
  `EngineLoop`; a quantity it cannot read, a plugin's or a later
  version's, is kept as written through saves, snapshots and the wire.
- **A level material carries its instance's values and their version.**
  `LevelMaterial.parameters` (a name to its components) and
  `LevelMaterial.materialVersion` (the version of the material they were
  written for, null for a level that predates material versions) read and
  write as optional keys of level format 5, so a loader can lift the
  values through the material's `updates` rather than read them under a
  newer meaning.
- **Breaking: `LevelIssueSeverity` and `ShadowCasting` are open sets.**
  Classes with constants rather than enums, so a severity or a shadow mode a
  later minor adds breaks no `switch`; the words a level writes are
  unchanged. `ActionKind`, `BehaviorStatus` and `SaveResolution`, new in
  this release, are open too, and `InputAction` and `Resimulation` are
  `abstract final` rather than sealed. `LevelPatchResult`, `SaveRead`,
  `SaveUpgrade`, `ServiceAnswer` and `TapeBisection` stay sealed, closed for
  good: each is the two answers of one question.
- **A data plugin's entity kinds are read here.**
  `package:flutter3d_sim/data_plugins.dart` has `entityKindsSection`, which
  an engine registers in its `DataSectionRegistry`, and `DataEntityKind`,
  moved from `flutter3d_plugin_runtime`, which no longer depends on this
  package. A declaration that does not read throws a
  `DocumentFormatException`.
- **Breaking: `StepSystems`, `StepContext`, `StepPhase`, `StepSystem` and
  `SystemRegistration` are gone.** A rule a game adds to a genre's step is
  a system in the engine's loop: `loop.addSystem('rule', LoopPhase.physics,
  (context) => …, after: [PlatformerPlugin.stepSystem])`, handed the
  `LoopContext` every system gets, and taken out by cancelling the
  `Registration` it returns. One registry, one context and one ordering
  rule for the engine's systems, a plugin's and a game's.
- **Breaking: level format 5.** A light's `intensity` is candela, or lux
  for a directional light (`LevelLight.intensity`), where it was a pre-1.0
  multiple; reading an older level multiplies it by that unit
  (`LevelLight.defaultIntensity`, about 5 790.6), and a light that never
  named one keeps the same strength. The keys `behaviours`, an entity's
  `behaviour` and a material's `texelsPerMetre` are spelled `behaviors`,
  `behavior` and `texelsPerMeter`, and `BehaviorsRead` reads `behavior`.
  A version-5 level may carry `geoOrigin` and `physicalMaterial`, kept as
  written. A level's `digestHex` and its lightmap's staleness hash are the
  ones it had at format 4, so every recorded run and baked lightmap still
  names it. The fixture is `test/fixtures/v5/first.level.json`.
- **Breaking: `Level.fogColor` and `LevelLight.color` are `LinearColor`s**,
  read at double precision, and `LevelLight` takes `color:` as one.
- **Breaking: `Level.world` is a `WorldPropertiesPatch` and
  `Level.renderSettings` a `RenderSettingsPatch`**, each written back as it
  was read; `worldOver` lays the world's patch over the game's world as
  before, and a renderer reads the settings from
  `renderSettings.toJson()`.
- **Breaking: `LevelLightType` is an open class** with the format's words
  (`wireName`), so a later kind of light does not break a `switch` over it;
  the light baker skips a kind it has no model of.
- **Breaking: results that may grow are classes.** `EntityRemap`,
  `Generated`, `SequenceRead`, `PlayerStart` (`playerStart`), `StepSpan`
  (`EntityTracks.span`) and `PreparedUpload` (`TelemetryUpload.prepare`)
  were records; their fields keep their names.
- **Breaking: `RoomDoor` takes named arguments**, and `FlowField.maxGoals`
  and `LightmapLayout.maxSize` are getters rather than constants.
- **`TimeSource` is the loop's clock**: `realTime`, `scaled`, a `LogTime`
  walking a log's timestamps, or `ManualTime` moved by hand.
  `EngineLoop.time` decides how much simulated time a frame drawn by
  `frameAtVsync` brings, and `FrameCadence` reads it for the refreshes it
  draws.
- **`Tunable<T>`** reads one tunable by its type (`Tunable.number`,
  `Tunable.whole`, `Tunable.flag`), over the `Tunables` table of numbers by
  name that an inspector, a tape and a data plugin speak; `Tunables.of`
  builds the table from them.

- **`Level` no longer takes `gravity:` or answers `gravity`.** Both were
  added on the way to 1.0 and deprecated at once in favor of the level's
  `world`: write `world: {'gravity': g}`, and read
  `worldOver(game).gravity`. A level file with a top-level `gravity` still
  lifts into `world` as before.

- **Breaking: a save from a newer codec is refused.** `EcsWorld.restore`
  throws a `SnapshotFormatException` naming a component or resource written
  at a version past the one this build registers, before it changes
  anything. It used to skip it, so a 1.1 save opened in 1.0 came up without
  those entities' state and the next save lost it for good. A codec'd
  resource the save does not hold is removed on restore: the origin stayed
  far after a rewind to before a shift.
- **A rewind keeps what changed when.** The loop's capture of its world
  (`WorldSnapshotPart`, part version 2) holds each component's change step
  (`EcsWorld.save(withChanges: true)`), so `query().changed<T>(since:)`
  answers on a resimulated step what it answered on the live one. Its digest
  leaves them out, so every recorded checkpoint still verifies. A build that
  reads part version 1 refuses a version-2 capture.
- **`.f3drun` version 5**, written by a run whose start carries those stamps
  or that has `externalInputs`. It also reserves `probes` and
  `externalInputs`, lists of objects stamped with a step, for the probes
  and external frames a later build writes. An external input may carry
  `sourceTime`, `receivedTime`, `quality` (`good`, `uncertain`, `bad`,
  `stale`, an open set), `tag` and `unit`. A top-level `parent`
  (`{digest, step}`) names the run a branch starts from. All of them are
  checked for shape and written back as read, and so is any top-level key
  this build does not know. A v4 run reads as before; the fixture is
  `test/fixtures/v5/run.f3drun`.
- **A share bundle hashes its level as a run does**: `Level.digestHex` of
  the level read, not the digest of the document as it came, so a run of a
  version-1 level can be shared. A bundle whose level this build cannot read
  is refused with the reason. A bundle or run that names the level by the
  document's own digest, as one written before 1.0.0-rc.1 does, still reads.
- **A level's digest is its content.** `Level.digestHex` no longer holds the
  format's version, so every stored `levelHash` moves once, and a format
  bump never moves it again.
- **`EngineLoop.restore` and `rewindTo` move the origin back properly**:
  every `onOriginShift` hook runs, and `OriginShifted` goes to the view on
  the frame channel. A rewind across a shift used to leave the particles,
  the audio and the scene in the frame it came from. The double-step check
  runs the hooks between its two runs too, so they no longer move twice.
- **A yawed prefab instance expands to the same bits everywhere.** It turns
  through `Portable.sinCos` rather than `Matrix3.rotationY`, which asked
  libm.
- **A genre with no run holds nothing** (`Snapshots.holdsNothing`), so the
  determinism check refuses an empty world beside a level-less genre
  instead of passing it trivially.
- **The events every genre shares are the engine's.** `actor.hurt`,
  `actor.died` and `sequence.signal` are declared by `app`, not by whichever
  genre installed first, and disabling that genre no longer takes them away
  from the others.
- **`LocalSimulation` drops what is submitted while a tape plays.** It used
  to fire on the first live step after the tape, and land on the recording
  as if it had been pressed then.
- **`EngineLoop.published` builds its first state** when something
  registered a listener before any step. A `LocalSimulation` does exactly
  that, so an `IsolateSimulation` published `PublishedState.empty` as its
  step 0.
- **`FrameCadence`**: a `cap` of nought, less or not finite is no cap, and so
  is a `refreshRate` of nought or less (it reads as not known). `cap` is a
  guarded getter and setter now, where it was a field. A display that drops
  from 120 to 60 Hz is measured in half a second, not eleven, and a late
  frame no longer pulls the rate down.
- **`PoseRecord.track` turns through the rotation matrix.** vector_math 2.4's
  `Quaternion.rotated` turns the other way, and a ghost yawed by `a` came
  back facing `-a`.
- **A level swap in a run is checked against the document as written.** The
  level's own version bump (3 → 4) had moved the digest of every swap
  recorded before it.

- **Breaking: this package re-exports nothing of another's.** The physics (all
  of 0.8's `flutter3d_physics`: `CollisionWorld`, `CharacterController`,
  `Collider`, `RigidBody`, the queries, the cloth and the fluids), the plugin
  API's loop and bus types (`LoopPhase`, `BusEvent`, `Flutter3dPlugin`,
  `SnapshotPart` and the rest), `Entity`, `SimulationVersion`, `Portable` and
  the vector crossings came through
  `package:flutter3d_sim/flutter3d_sim.dart`; a file that names them imports
  `flutter3d_physics`, `flutter3d_plugin_api` or `flutter3d_foundation`, and
  its package depends on it. `dart fix` adds the import and `dart run
  flutter3d_build:migrate` the dependency. A first game that wants one import
  takes `flutter3d_game`, which names `EngineLoop`, `InputState`, `Level` and
  `CollisionWorld` among its few.

- **`OpenKind`**, a kind that accepts a type and gives it no meaning: what
  an editor that knows no game, or a game walking a level it has no actors
  for, makes of every type a level names. It was declared twice, in
  `flutter3d_editor_core` and `flutter3d_game`.
- **The handle a view holds of a simulation is declared here**, beside the
  loop that implements it: `SimulationHandle`, `SimulationAnswer`,
  `SimulationQueryRegistry` and `SimulationCapabilityException` came from
  `flutter3d_plugin_api`, and `EntityKindRegistry` with them, the slot
  `EntityKinds` fills. The plugin API's other registry slots are no longer
  re-exported here: `DecoderRegistry` is `flutter3d_core`'s,
  `EditorRegistry` `flutter3d_editor_core`'s, `McpToolRegistry`
  `flutter3d_mcp`'s.
- **`standardStepRate` is the loop's**, defined beside `WorldTiming`; a
  world's properties no longer carry a step rate. `Portable` and the
  `vector_math` crossings are re-exported from `flutter3d_foundation`.
- **The loop finds a phase by its former name.** `LoopPhase.elements` is
  `LoopPhase.fields`; a system, a phase constraint or a data plugin that
  says `elements` lands in `fields`.

- **Breaking: a level's world is a block, and the format is version 4.**
  `Level.world` names what the level changes of the game's world —
  `gravity` (a vector, or m/s² down), `airTemperature`, `airPressure`,
  `airDensity`, `wind`, `medium` — and `Level.worldOver(game)`
  lays it over the game's, refusing an unknown medium with an
  `UnknownMaterialException`. A version-3 file's `"gravity": N` is read as
  `"world": {"gravity": N}`; `Level(gravity:)` and `Level.gravity` are
  deprecated. `Level.formatVersion` is 4, with its fixture.
- **`JumpReach.of(tuning, world:)`**: a navigation's jump arcs are baked at
  the world's gravity, so a level on the Moon plans the jumps it allows.
- **`EngineLoop(materials:)` and `EngineLoop.materials`**: the engine's
  `MaterialCatalog`, built-ins by default, reachable by a plugin as
  `host.registry<MaterialCatalog>()`.
- **Breaking: `LevelMaterial.baseColor` is a `LinearColor`.** A level file
  still stores the sRGB numbers it always did, read and written through
  `storedBaseColor`, so files and lightmap hashes do not change; a material
  made in code is `baseColor: LinearColor.fromSrgb(r, g, b)` of the old
  numbers. The package re-exports `LinearColor`.
- **Every genre's `headless` has one shape.** `GenrePlugin.headless` is a
  nullable constructor input on the base (`super.headless`), so code
  holding any genre asks the same question of all of them, and
  `headlessGamesOf(genres)` collects the blind games a telemetry or replay
  server steps, leaving out a genre the host gave none.
- **`IsolateSimulation`: the simulation in an isolate of its own.** An
  app hands `IsolateSimulation.open` a top-level factory that builds a
  `SimulationSetup` (the loop, how input reaches it, how much history it
  keeps) in the spawned isolate; the view gets the same `SimulationHandle`
  as `LocalSimulation`. Published states cross as `PublishedState.toWire`
  with their events already encoded, `submit`, `ask` and `rewindTo` cross as
  messages, and `query`, which takes a closure, is refused with a
  `SimulationCapabilityException`. The isolate steps on its own clock, or
  by `advance` with `ownsClock: false`. In a browser `open` refuses with a
  `SimulationCapabilityException`; `IsolateSimulation.isSupported` says
  which, and `SimulationSetup.local()` builds the same simulation here.
- **`RunLoop` puts a headless run on the loop's one path for state.** A
  `HeadlessRun` steps in the loop's `rules` phase and its save is a part of
  the loop's snapshots, so a tool rewinds and bisects it with
  `EngineLoop.capture`, `restore` and `rewindTo`.
- **`ReplaySide.loop` plays a tape through an `EngineLoop`**, rewinding by
  the loop's captures and playing by its tape playback; `bisectTapes` takes
  it as it takes a side made of functions. `EntityLayout.under` reads a
  layout inside a capture (`RunLoop.savePath`).
- **An actor publishes its `Gait`**: the stair its body climbed and
  whether it stands, published and never saved, so a save and its digest
  are unchanged. `PublishedActor` reads it as `steppedUp` and `isGrounded`.
- **Breaking: `ReplayRefused` is `ReplayException`** (decision H), with the
  same members.
- **Breaking: `EduDataSource` and `ActorStrides` are `abstract base
  class`es**: an adapter or strides of your own `extends` them and is
  `final` or `base`.
- **`simFormats` lists every format this package writes** — the level, the
  visibility table, the lightmap, a save, a run, the input tape, a shared
  run and a telemetry upload — for an engine's `FormatRegistry`;
  `Flutter3dView` registers it.
- **The input tape's format id is `f3d.inputTape`**, one style with the
  others; `f3d.input-tape`, what a tape was written under, still reads.
- **A snapshot field named like the envelope's keys is refused.**
  `Snapshot.toJson` throws an `ArgumentError` naming it instead of letting
  it overwrite `version` or `format`; the shape, and so every save's and
  every recorded run's digest, is unchanged.

- **A genre's run is part of the loop's snapshots, so a rollback restores
  it.** Each `GenrePlugin` adds a `SnapshotPart` under its plugin id that
  captures and restores its run through the new `captureSimulation` and
  `restoreSimulation` (every genre's own `save` and `restore`), and adds the
  run's world to the loop's `PublishedWorlds`. Before, the run lived outside
  the loop: `EngineLoop.rewindTo`, a rollback and the default
  `DeterminismCheck` covered an empty world and restored nothing.
  `loopStateOf` and `runStateOf` carry a run's own snapshot — a tape's start,
  its checkpoints — through the loop, so recorded tapes still replay.
- **A rewind always restores something.** `EngineLoop.rewindTo` throws a
  `StateError` when no state is given and none is kept, and `restore` throws
  for a snapshot that holds none of the loop's parts; `keep` keeps the state
  it starts from. The default `DeterminismCheck` refuses a loop whose
  snapshots hold nothing rather than passing it. `RewindBuffer.attach(loop)`
  keeps a buffer's keyframes as the loop's own captures.
- **Breaking: one way to register a component.** `EcsWorld.register`,
  `registerInPlace` and `exclude` are gone; `world.components.register`
  takes a `ComponentCodec` or an `InPlaceCodec`, with its version, and
  `components.exclude` says why a type is not saved. The actor components'
  codecs are `ActorCodecs`, and the body, the health and the facing are
  published, so a view reads an actor through `PublishedActor.read`. The
  migration guide shows each old call its codec.
- **Breaking: `StepSystems` orders by name, as the loop does.** `add` takes
  `label:`, `after:` and `before:` and sorts with `orderByConstraints`; the
  `order` number is gone, with `SystemRegistration.order`.
- **The boundary the view reads through is enforced.** A frame phase reads
  `LoopContext.published`, which the loop builds after every step once
  anything reads it; `LoopContext.world` throws there. The bus asserts that
  a step-channel event has a declared codec and hands the view the step's
  events encoded. `EngineLoop.queries` answers `SimulationHandle.ask`.
  `LocalSimulation.submit` queues every submission and hands them to the
  game before the recorders write the step (`EngineLoop.onStepInput`), so
  submitted input is on the tape.
- **One floating origin per world.** `EngineLoop.shiftsPhysics` moves the
  collision world with `CollisionWorld.moveOriginTo` and adds its origin to
  the snapshots, restored before the bodies written in it.
- **Every genre has the same shape.** The strategy has `StrategyPhases`,
  `StrategySimulation.systems` and `Match.publishTo`; the shooter and the
  strategy install default entity kinds; every genre's events carry a
  description.

- **Breaking: the cameras left the simulation.** `CameraRig`, `PhotoCamera`
  and `RigSettings` place a view, which no step reads, so they are
  `flutter3d_camera`'s now, beside the virtual cameras that turn the rig;
  this package no longer exports them. `dart run flutter3d_build:migrate`
  adds the dependency and the import. The lightmaps, the sequence player
  and a light's flicker look like the view's and stay: a lightmap is a
  level asset baked from the level's brushes, the sequence player steps in
  the simulation and directs its actors, and the flicker is level data the
  step reads.
- **`Level.parse` reads a level from its JSON text**, refusing text that is
  not JSON with a `LevelFormatException` like everything else a level reader
  refuses.
- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `BehaviorParams` is `BehaviorParameters`, `MovementTuning` is
  `MovementSettings`, `NavMeshConfig` is `NavMeshSettings`, `RigTuning` is
  `RigSettings`. Every settings class is `final` with a `const` constructor
  and a `copyWith` over every field; a nullable field is reset with
  `copyWith(clearX: true)`. `dart fix` carries the renames.
- **Breaking: public constants are lowerCamelCase, without the k prefix,
  as Effective Dart asks.** `kScale` is `irradianceScale`. The values are
  the same; `dart fix` carries the renames.
- **Breaking: a step's events are on the bus and only there.** `GameEvents`
  and `StepEvents` are gone, with `GenrePlugin.eventsOf` and
  `Cutscene.signals`. A simulation publishes each event onto the bus it was
  handed at the moment it happens, so nothing is buffered, capped or
  drained: `ActorSystem.events` and `SequencePlayer.events` are an
  `EventRegistry?`, and a genre hands its run the bus through
  `GenrePlugin.publishEvents`, which installs call when the run is set. A
  game subscribes with `onStep` or `onFrame`, or reads the whole step at its
  end from the new `StepEventSummary.events` through `EngineLoop.onStepEnd`.
  A simulation stepped by hand, a test's or a server's, publishes onto a
  `DirectBus`, which hands each event out as it is published. The events
  every genre shares are declared with codecs by `declareSimulationEvents`,
  which each genre calls as it installs: `ActorHurt` is `actor.hurt`,
  `ActorDied` is `actor.died` and `SequenceSignal` is `sequence.signal` (the
  signal's own name is `SequenceSignal.signal`). An event's `name` is now
  the name it is declared under, so its codec is what a run's event digest
  folds in; a run recorded before this reports its events as diverging at
  the first step with one.
- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `Automap.everythingRevealed` is `isEverythingRevealed`;
  `Blackboard.running` is `isRunning`; `Cutscene.played` is `wasPlayed`;
  `LevelDiff.presentationOnly` is `isPresentationOnly`;
  `Mover.reverseWhenBlocked` is `reversesWhenBlocked`;
  `MovingPlatform.reverseWhenBlocked` is `reversesWhenBlocked`; `Pace.behind`
  is `isBehind`; `RewindBuffer.keyframeDue` is `isKeyframeDue`;
  `SequencePlayer.finished` is `isFinished`; `TelemetryConsent.asked` is
  `wasAsked`; `TelemetryConsent.granted` is `isGranted`; `EngineLoop.paused`
  is `isPaused`; `SnapshotFields.flag` takes `{bool orElse}`. `dart fix`
  carries the renames.
- **Breaking: units in names (docs/CONTRACTS.md).** `StepTimeTrace` speaks
  seconds: `millis`, `meanMillis` and `worstMillis` are `seconds`,
  `meanSeconds` and `worstSeconds`, and `observe` takes seconds; a written
  trace keeps its milliseconds. A cutscene's `CameraKey.fov` is `fovY`, in
  radians, read from the file's degrees, and `SequenceView.cameraAt` (in
  `flutter3d_camera`) returns radians. `CameraRig.extraFov` is `extraFovY`.
- **Breaking: one verb per job.** A read that empties what it reads is
  `drain`: `TriggerVolume.takeOutcome` is `drainOutcome`. `Tunables.take` is
  `readFrom`, `KeyRing.take` is `add`, and `PrefabInstance.make` is `create`,
  the synchronous creation verb. `dart fix` carries them.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `analogueValues` is `analogValues`, `armour` is `armor`,
  `armourShare` is `armorShare`, `AvoidanceNeighbour` is
  `AvoidanceNeighbor`, `behaviour` is `behavior`, `BehaviourBrain` is
  `BehaviorBrain`, `BehaviourChildren` is `BehaviorChildren`,
  `BehaviourComposite` is `BehaviorComposite`, `BehaviourContext` is
  `BehaviorContext`, `BehaviourKinds` is `BehaviorKinds`,
  `BehaviourKindsRegistry` is `BehaviorKindsRegistry`, `BehaviourLeaf` is
  `BehaviorLeaf`, `BehaviourParams` is `BehaviorParameters`,
  `BehaviourPathStep` is `BehaviorPathStep`, `behaviours` is `behaviors`,
  `BehavioursRead` is `BehaviorsRead`, `BehaviourStatus` is
  `BehaviorStatus`, `BehaviourTree` is `BehaviorTree`, `BehaviourTreeRead`
  is `BehaviorTreeRead`, `BehaviourView` is `BehaviorView`, `centre` is
  `center`, `centreOf` is `centerOf`, `centreOfCell` is `centerOfCell`,
  `centreX` is `centerX`, `centreY` is `centerY`, `centreZ` is `centerZ`,
  `colour` is `color`, `defaultBehaviour` is `defaultBehavior`,
  `HasBehaviourTree` is `HasBehaviorTree`, `LightBehaviour` is
  `LightBehavior`, `maxNeighbours` is `maxNeighbors`, `metresPerTexture` is
  `metersPerTexture`, `neighbourAt` is `neighborAt`, `neighbourDistance` is
  `neighborDistance`, `neighbours` is `neighbors`, `texelCentre` is
  `texelCenter`, `texelsPerMetre` is `texelsPerMeter`. Only the Dart names
  changed: a file keeps the keys it was written with, and `dart fix`
  carries the renames.
- **Breaking: the simulation is an ECS run by `EngineLoop`, and a system
  reaches it as `LoopContext.world`.** `EcsWorld` implements the plugin
  API's `SimWorld` (queries with `having`/`without`/`changed`, resources,
  deferred commands) and files every component under a versioned
  `ComponentCodec`; the old `register`/`registerInPlace`/`exclude` build one.
  The type-parameter query is `queryOf<A>()` now, since `query()` is the
  builder. A save with nothing past version 1 writes the bytes it always did.
- **Breaking: `EngineLoop` takes `world:` (the `EcsWorld`) and `timing:`
  (the `WorldTiming` that was `world:`); `changeWorld` is `changeTiming`.**
  It owns `snapshots` (`Snapshots`, the world first), with `capture`,
  `restore`, `digest`, and `rewindTo(step, state:)` restores through them —
  or through a capture it kept (`keep`). `DeterminismCheck` with no functions
  uses the same snapshots.
- **What the view reads: `published`, `onPublished`, `LocalSimulation`.**
  After every step the loop builds a `PublishedState` while anybody listens;
  `LocalSimulation` is the in-isolate `SimulationHandle`.
- **A floating origin.** `EngineLoop.shiftOrigin` moves it, calls the hooks
  (`onOriginShift`, `shiftsPhysics` for a `CollisionWorld`) and publishes
  `OriginShifted`; the origin is in the world's snapshot while it is away
  from zero.
- **Breaking: `GameLoop` and `FixedStep` are gone, and so is the deprecated
  `ActorSystem.focusBody` setter.** `EngineLoop` is the one loop; `step`'s
  `focusBody:` and `foci:` name the body.
- **Breaking: `RunOutcome` and `MoverState` are classes with constants**, so
  a later minor can add one; a `switch` over them needs a default, and
  `RunOutcome.byName` reads a word back.
- **Breaking: `HeadlessGame`, `HeadlessRun`, `RestorableRun`, `OrderedGame`
  and `TelemetrySink` are `abstract base class`es with defaults.** A game
  `extends` them. `HeadlessRun.position` and `eye` are `WorldPosition`s
  (`eye` a getter, defaulting to `position`); `reading` has a default.
  `VersionedSimulation` is gone: `HeadlessGame.simulation` answers, null by
  default. `resimulate` takes the `physics` it replays on.
- **Breaking: a level names everything in it by an id (level format 3).**
  Every brush, light and entity carries an `id`, an entity's properties sit
  under `props` and a plugin's under `components.<namespace>`, and a prefab
  instance's overrides are keyed by id paths (`k3f9a2b1/oz6whrfj`) rather
  than by name or `#<index>`, so renaming or reordering an entity inside a
  prefab no longer silently retargets the overrides written against it. The
  top level of an entity row is the format's (`EntityDef.reservedKeys`), so
  a key added in a later minor cannot collide with a game's property. A
  level from before reads as it always did: ids are derived from what each
  row is (`LevelIds.derive`), the same on every load and platform, because a
  level's digest is what a recorded run is checked against; properties at
  the top of a row are taken as properties; and name paths are turned into
  id paths (`legacyOverridesToIds`). It is written back at version 3, with
  the format envelope (`Level.format`, `f3d.level`), keeping every key it
  does not know; the envelope is not part of `digestHex`. Things the editor
  adds get `LevelIds.fresh()`. `prefabSegment` takes the entity alone and
  answers its id, and `Level.fromJson` takes `understands:`, the plugin
  namespaces whose components a reader keeps.
- **A level written again as version 3 is not an edit.** `diffLevel`
  compares rows without their `id`, and a prefab instance's overrides by
  the place each id path reaches in its template, so a version 2 level
  whose ids were handed out fresh by a tool, rather than derived on load,
  patches in as nothing instead of replaying the run.
- **Breaking: what a level writes for a light type or a shadow mode is a
  table, not a Dart name.** `LevelLightType.wireName`/`fromWireName` and
  `ShadowCasting.wireName`/`fromWireName` hold the words, so a rename of the
  enum value cannot change a saved level or a lightmap's level hash. The
  words are the ones files already have.
- **Breaking: the level's readers throw the level's exceptions.** A
  heightfield section that is not one throws `LevelFormatException`, where
  it threw `dart:core`'s `FormatException` (and a malformed `origin` or a
  `heightfield` that is not an object, which used to read as absent, is now
  refused); a lightmap sidecar throws the new `LightmapFormatException`. The
  visibility table (`LevelVisibility.format`, `f3d.visibility`) and the
  lightmap (`Lightmap.format`, `f3d.lightmap`) declare their formats, and
  the table writes the envelope and keeps the keys it does not know.
- **Every file a run is made of says what it is.** A `.f3drun`
  (`Demo.format`, `f3d.run`), a save (`Snapshot.format`, `f3d.save`), a share
  bundle (`f3d.share`), a telemetry upload (`f3d.telemetry`) and an input tape
  (`f3d.input-tape`) start with the format envelope from
  `flutter3d_plugin_api` — `format`, `version`, `requires`, `generator` — and
  are read through their `FormatSpec`, which refuses another format's
  document, a newer version and a `requires` this build does not know, each
  with the sentence. The envelope is additive, so no version moved and a
  build from before still opens what this one writes. An input tape now
  always writes its version, 1 included.
- **Unknown top-level keys survive a read and a write** in a run, a share
  bundle, a telemetry upload and an input tape: `Demo.unknown`, and
  `FormatDocument.unknown` on the others, are written back as they came.
- **Breaking:** `ShareBundle`, `TelemetryUpload` and `InputTape` extend
  `FormatDocument`, and each constructor takes `unknown`. The pieces of a run
  throw their own `Flutter3dFormatException` instead of `dart:core`'s
  `FormatException`: `EventTraceFormatException`, `PoseRecordFormatException`,
  `SimulationVersionFormatException`, `LoopChangeFormatException` and
  `InputTapeFormatException`. Catch them by name, or catch
  `Flutter3dFormatException`.
- **The barrel shows the format types** — `FormatSpec`, `FormatDocument`,
  `FormatMigration`, `FormatRefusal`, `DocumentFormatException`, `FormatRegistry` — and
  `Flutter3dFormatException`, so a game catches and reads formats without a
  second import.
- **Breaking:** `DataSourceTraceFormatException`, `DemoFormatException`,
  `DigestTraceFormatException`, `LevelFormatException`,
  `SnapshotFormatException`, `StepTimeTraceFormatException` and
  `VisibilityFormatException` extend `Flutter3dFormatException` instead of
  implementing `Exception` directly, and so do `HeatmapFormatException`,
  `ReplayException`, `ShareFormatException` and
  `TelemetryUploadFormatException`, which are new in this release. The names
  and members are unchanged and every `on` clause that caught them still does;
  every exception the engine throws now hangs from `Flutter3dException` in
  `flutter3d_plugin_api`, in one of four families: format, capability, plugin
  and resource. The migration table marks them as nothing to do.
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

- **Actions have kinds, and a game declares them.** `InputAction` is the
  sealed family: `GameAction` is its button, `AxisAction` one number in
  `[-1, 1]` and `DualAxisAction` two, with `move` and `look` the two every
  game has (`moveAxis` and `lookDelta` answer for them). `InputState` gains
  `axis`, `dualAxis`, `valueOf`, `setAxis`, `setDualAxis` and their clears.
  `ActionSet` is what a game or a genre declares, with labels for a
  rebinding screen; `ActionKind` names the kind.

- **Tapes record action values, and old tapes still play.** An `InputTape`
  now has a `version`: 2 adds each step's axis and dual-axis values, and is
  written only when a run has any, so a `.f3drun` is written at 4 only then.
  A version-1 tape of a game whose axis used to be two buttons is upgraded by
  `ActionSet.upgradeTape` from the pair its declaration names, and
  `InputTapePlayback` takes the set to do it. Playback puts the move action at
  exactly the recorded value (`InputState.replayMoveAxis`) instead of summing
  the stick and the held directions again.

- **Breaking: `InputTapePlayback`** takes an optional `actions`. A call is
  unchanged; see the migration table.

- **A frame-rate cap on an even cadence** (`A1.5`). `FrameCadence` draws
  on every n-th refresh, n the refresh rate over the cap rounded up — sixty
  on a 120 Hz screen is every other refresh, fifty is every third — and
  counts refreshes from the vsync timestamps, so a missed one counts
  towards the next frame. `EngineLoop.cadence` and `frameAtVsync` run a
  frame only on the refreshes it draws on, handing that frame every second
  since the last one.

- **A level carries the render settings it asks for.** `Level.renderSettings`
  is the `renderSettings` section, settings by slot id as JSON, which
  `SettingsExtensions.fromJson` in `flutter3d_core` decodes against the
  slots a renderer's plugins added. It is kept as written, so an id no
  installed addon knows survives a save. Additive: a level without the
  section reads, writes and digests as before.

- **Prefabs, with overrides that nest.** A level's `prefabs` are templates
  of entities by id; an entity of type `prefab` is an instance of one, at
  its own place and facing, with `overrides` addressed by path
  (`top/bulb`) and key (`glow.strength`). A prefab may hold instances of
  other prefabs, and the override written nearest the level wins.
  `expandRecipes` expands instances too, so the loader, the validator and
  the bakes see the entities, and a change to a template reaches every
  instance. A prefab that contains itself is refused with its chain
  (`prefabCycle`); an override that names nothing is a validator warning
  (`prefabIssues`). `PrefabInstance`, `expandPrefabs`,
  `expandPrefabInstance`, `applyPrefabOverride`, `mergePrefabOverrides`
  and `prefabSegment` are the pieces an editor builds on.

- **Depth layers in the level document.** `Brush.depthLayer` and
  `LevelMaterial.depthLayer` say which layer a surface is drawn on, so road
  paint and the road never trade pixels. A brush without one takes its
  material's; `BrushSurface.depthLayer` carries the answer to the renderer,
  and brushes on different layers are never batched together.

- **Breaking: `Level.formatVersion` is 2.** Version 2 is prefabs and depth
  layers. Every version-1 level reads as before, and a level that uses
  neither is still written as version 1, so it opens in older builds too.
  Code that compared a document's version with `Level.formatVersion` to
  decide whether it reads should read every version up to it.

- **Games played by orders can be played blind.** `OrderedGame` sits beside
  `HeadlessGame` and lists a game's orders as `GameOrder`s. `OrderTunes`
  writes an order into the input as one-step tunables, so it goes on the
  tape with its step and replays with it.

- **A debug build can step twice to prove a step.** Hand `EngineLoop` a
  `DeterminismCheck` — how to capture, restore and digest the world — and,
  with assertions on, each checked step runs from a snapshot, the snapshot
  goes back, and the step runs again. The first system whose digests
  differ between the two runs is named, with the plugin that added it, in a
  `StepDivergence`: everything before it agreed, so it read something a step
  may not. A snapshot that leaves state out is reported as the snapshot's
  fault, and a subscriber that publishes or writes differently as a
  subscriber's. The second run is the real one: recorders, tapes and the
  frame channel see the step once. A release build never steps twice.

- **A behaviour tree's composites are open.** The six the reader owns
  (`sequence`, `selector`, `utility`, `invert`, `alwaysSucceed`,
  `cooldown`) run as before. A game adds its own with
  `BehaviorKinds.composite`: a `BehaviorComposite` that ticks its
  `BehaviorChildren` in whatever order it decides and keeps what it
  remembers in the actor's board, so it is in every snapshot. A document
  names it as it names the built-in ones, over `children` or one `child`. A
  composite cannot take a built-in composite's name or a leaf's, and a leaf
  cannot take a composite's. `BehaviorKindsRegistry` is the same table as
  the plugin host hands it out: a plugin's leaves, considerations and
  composites go when the plugin is switched off, and a standard kind it
  replaced comes back.

- **Levels, saves and the rest read every older version.** The level, the
  save's `Snapshot`, the share bundle, the telemetry upload and the lightmap
  read every version up to the one this build writes. The JSON formats lift
  an older document through a migration list before reading a field. Only a
  file from the future is refused, with a sentence saying to update. The
  lightmap read only its exact version before. Each format has a version 1
  fixture under `test/fixtures/v1/` that `format_fixture_test.dart` reads.

- **A run says which simulation it was recorded on, and carries its poses.**
  `Demo.simulation` is a `SimulationVersion` — the engine's number
  (`SimulationVersion.engineVersion`, 1) and a genre's. A patch never
  changes either; a minor that changes how a body moves bumps the one that
  owns the change. `Demo.refusalOn` and `Demo.checkSimulation` refuse a
  tape from another simulation with a sentence naming both, before a step
  is played (`ReplayException`). `Demo.poses` is a `PoseRecord` written
  beside the tape by a `PoseRecorder`: each named body's place and
  rotation every few steps, to a millimetre. It plays on any build, and
  `PoseRecord.track` turns one body into the ghost's `Tape`. Both fields
  are additive, so `Demo.formatVersion` stays 3. A run without a
  simulation is read as version 1. Older formats reach the current one
  through `Demo`'s migrator chain, and `test/fixtures/v1..v3/run.f3drun`
  hold one file per version. `VersionedSimulation` is the opt-in for a
  `HeadlessGame` that can say its number. `bin/f3drun_info.dart` prints
  both.

- **Breaking: `flutter3d_physics` is re-exported by name**: the world, the
  queries, the controller, the backends a game plugs in and what the fluid and
  cloth guides name. The helpers underneath (`stokesSpeed`, `orificeFlow`,
  `standardAtmosphere`) are `flutter3d_physics`'s.

- **Breaking: `ActorDirector`, `HasBehaviorTree`, `Damageable` and `Rider`
  can no longer be implemented outside their own library: each is an `abstract
  base mixin class` now, so a game or a test mixes it in (`with`) and its
  class is `final` or `base`. A member added to one in a 1.x release arrives
  with a body, which an `implements` could not have taken without breaking
  somebody. `HeadlessGame`, `HeadlessRun`, `RestorableRun` and `TelemetrySink`
  stay implementable, and say so.

- **`EngineLoop` owns the frame.** One call a frame runs the input, the
  fixed steps phase by phase (`input`, `movers`, `physics`, `elements`,
  `rules`, `publish`), the post-step, and the frame phases (`animate`,
  `audio`, `camera`, `render`, `ui`). Games and plugins add phases and
  systems with named `after`/`before` constraints, sorted at the next step
  boundary, with ties going to registration order. A cycle is an error that
  names its systems. Every demo and the Flame bridge run on it now, and
  the variable-step demos (Hollow, Reef, Water, the sandbox) step a fixed
  `dt` at the world's rate. `resetClock` forgets the time a level spent
  loading without announcing it as lost.

- **`GameLoop` is deprecated for `EngineLoop`.** Nothing in the repository
  uses it now. What a game's `onStep` did is a system in a step phase, and
  the recorders, the playback, the pause and the look spread over the steps
  behave as they did. It is removed in 2.0.0.

- **Time belongs to the world, and lost time is announced.** The step rate
  comes from a `WorldTiming` (60 Hz unless the world says otherwise). The
  time scale changes how many steps a real second runs, never `dt`.
  `CatchUp.announce` drops what a frame cannot run and `CatchUp.within`
  carries a bounded debt to later frames. Both publish `TimeLost` on the
  frame channel instead of dropping time silently.

- **A typed event bus with a step channel and a frame channel.** Step events
  reach every subscriber in a fixed order at the step's end and are digested
  per step. The frame channel does not show a resimulated step's events
  again: it reconciles them with what it showed, and `onRetracted` hears what
  a correction took back. `GameEvent` is a `BusEvent`, and
  `GameEvents.forwardTo` puts a genre's existing events on the bus without
  changing what its drain returns.

- **Plugins switch at a step boundary, and a run file remembers.** The loop
  owns a `PluginManager` and journals every change it makes (plugins, step
  rate, time scale) as a `LoopChange` with its step. `schedule` replays a
  journal. `Demo` carries `loopChanges` and an `EventTrace` of each step's
  event digest. The format goes to version 3, which is written only when a
  change alters the simulation. Every older run still reads, and a run with
  only a time scale or a view plugin in it is still written at the version
  it was before.

- **Entity kinds come from the plugins installed.** `EntityKinds` fills
  the plugin host's `EntityKindRegistry` slot: a genre plugin adds the
  kinds its levels name in `install`, and switching it off takes them out
  at the next step boundary. Two plugins claiming one type name are
  refused with both named. `registry()` is the `EntityRegistry` a level is
  validated and spawned against, the application's kinds first. Handed to
  the loop among its registries: `EngineLoop(registries: [EntityKinds()])`.

- **A level can name its world's gravity.** `Level.gravity`, m/s², read
  from a `"gravity"` key beside the fog and written back only when it is
  there, so a level that does not name one reads, writes and digests as
  before and plays under its game's own gravity. Nought is a level without
  gravity; a negative number is refused. `diffLevel` and `LevelPatch` count
  a change of it as a change to the simulation, not to the picture.

- **Levels from a seed and some rules (N11).**
  - `collapse` is wave function collapse over tiles.
  - `generateLevel` lays out rooms joined by corridors, with the player in
    one room and the exit in the farthest, held to `ExitReachable`. Off the
    thread with `generateLevelOffThread`.
  - `erodeThermally` and `erodeHydraulically` shape a `Heightfield`.

- **Decals, mirrors and camera screens in the level format.**
  `DecalKind`, `ReflectorKind` and `CameraScreenKind` each name a level
  material, and are refused when the material is missing or a number would
  make them nothing.

- **`RestorableRun`** marks a headless run that can be put back to a
  saved state, which `bisectTapes` needs on each side. The shooter's run
  implements it.

- **A run sent as telemetry keeps its physics**, so the server replays it
  on the backend it was played on.

- **The flow field follows breaches.**
  - `NavGrid.rebake` re-bakes the columns a hole changed and measures the
    room again. It produces the same grid as a full bake, cell for cell.
  - `Navigation.grid` can be replaced, and replacing it sweeps every field
    over the new grid.

- **`resimulate` refuses a run recorded on other physics.** It returns
  `ResimulationOnOtherPhysics` instead of reporting a divergence nobody
  could explain. It also attaches the run's backend to the world it
  replays in.

- **A recording says which physics it ran on.** `Demo.physics` is
  `'native'` or `'dart'`, and a replay runs on that backend; the two
  backends are not promised to agree with each other.

- **A level's tree reaches its monsters.** `SpawnContext.level` is the
  level being spawned, set by `spawnInto`, so a kind can resolve the names
  an entity gives. `HasBehaviorTree` is any brain that runs a tree, and
  `BehaviorBrain.pathOf` and `goalOf` read whichever brain it is.

- **A cutscene can ask an actor for a gesture.** A `play` cue names a
  clip; the actor stands, and on the cue's own step the player asks for it
  through `Mind.gesture`, `ActorSystem.gesture` and `ActorStrides.gesture`,
  which does nothing by default. Asked once, on that step, so a restore
  past it asks nothing again.

- **A loop can run steps now.** `GameLoop.runSteps` steps through the
  same door as `advance` — a tape being recorded gets each step, a tape
  being played gives one — without handing out any look or touching the
  clock, which is how a cutscene is skipped: its remaining steps run in
  one frame and a replay of the run steps them all. A cutscene camera's
  field of view is vertical degrees and forty-five unless a key says, the
  engine's own lens.

- **A level has cutscenes.** A `cutscene` entity carries its sequence
  document in its `sequence` property and `CutsceneKind` reads it for the
  game's step rate, reporting a document that does not read as a
  validation error with each problem. It spawns a `Cutscene` mechanism: a
  trigger, a button or a relay that names it starts it, it plays in the
  mechanisms' step, directs the actors while it plays and lets go at its
  end, plays once unless told otherwise, and is saved by name — a run
  restored mid-cutscene is the director again and steps on to the same
  bits. Its signals are drained from `Cutscene.signals`.

- **A cutscene directs actors.** A sequence's `actors` cues tell an actor
  by name to walk to a mark over the navigation mesh, look at a point,
  stand, or go back to its brain. `ActorSystem.director` takes an
  `ActorDirector`: an actor it directs neither thinks nor acts that step
  and is steered instead, and `SequencePlayer` is one, directing until a
  release or its end. Which cue an actor is under follows from the step,
  so a cutscene restored mid-walk steps on to the same bits.

- **A cutscene is a document played in the fixed step.**
  `Sequence.read` takes a camera's keys on a path, subtitles, a fade and
  signals, in seconds, and turns every moment into the step it falls on
  for the game's rate, refusing a document with every problem and where
  it is. `SequencePlayer` has one integer of state: each step it fires the
  signals that step reaches as `SequenceSignal` events, once each and in
  order, and a restore carries on without firing any twice. A skip is the
  rest of it stepped undrawn, which ends where watching it ends. What a
  cutscene shows, the camera on its path, the subtitles and the fade, is
  read off the player by `SequenceView` in `flutter3d_camera`, since a
  replay or a server steps a cutscene and never draws it: `Sequence` keeps
  the keys and `hasCamera`, and the player keeps the step.

- **A level keeps its behaviour trees.** `Level.behaviours` holds them by
  name as the documents `BehaviorTree.read` takes, written only when
  there are some; an entity names the one it runs in a `behaviour`
  property. `BehaviorsRead` is the `LevelRule` a game brings with its own
  `BehaviorKinds`: every tree reads, and every entity names a tree the
  level has.

- **A breach says what it broke.** `Breaches.onHole` is told the box of
  every hole as it is blown, after the brushes are cut, and
  `Breaches.onRestore` when a restore has put the walls back and blown the
  saved holes again — so whatever was baked from the brushes can follow.

- **A navigation mesh can have a part of it baked again.**
  `NavMeshSettings.tileSize` cuts the lattice into tiles, a region never
  crosses a tile's edge, and `NavMesh.rebake` bakes again only the tiles
  a change reaches, outlines their neighbours again against them and cuts
  the polygons again from every outline. The result is the changed level
  baked whole, digest for digest, on the mesh's own `NavLattice`, which
  `bake(lattice:)` takes. On the dungeon's levels at a quarter-metre
  lattice and four-metre tiles a broken wall is baked again in 2 to 5 ms,
  against 6 to 40 for the whole. Tiled, `maxEdgeError` stays under half a
  cell: a simplified edge then never crosses a cell's centre, so a floor
  reaching one cell into a tile is not simplified away and the mesh still
  covers exactly what the grid covers. Untiled meshes, the default, bake
  as before, digests and all. Refused for meshes with jumps or islands
  dropped.

- **One navigation mesh per width of body.** `ActorSystem.navMeshes`
  replaces the single mesh: a mesh is eroded by one radius, and a body
  wider than it was baked for was routed through gaps it does not fit.
  `navMeshFor` gives each body the narrowest mesh still as wide as it is,
  and none to a body wider than all of them. `NavMesh.bakeLevelFor` bakes
  a set from a roster's radii and heights, one per erosion, each for the
  widest and tallest body that shares it.

- **Finding which polygon a point is on no longer looks at all of them.**
  `NavMesh.polygonsAt` asks only the polygons indexed under the point's
  lattice column. On the platformer's ascent, 576 polygons, it went from
  most of a route's cost to a third of a microsecond, and a route across
  the level takes about twenty.

- **Actors walk past each other.** `Avoidance` is ORCA: each neighbour
  rules out the velocities that meet it within a horizon, each body takes
  half the turning, and the velocity picked is the one nearest the wanted
  one that every neighbour allows, or the one that breaks them least.
  `ActorSystem.avoidance`, when set, puts every living actor on the ground
  through it against the living actors within reach, nearest first. The
  wish it hands the controller points along the difference between the
  velocity picked and the body's own, as long as the speed picked, which
  is how the controller lands on a velocity rather than half turning
  towards it. Nothing is kept between steps. Null, the default, changes
  nothing.

- **A navigation mesh knows how high its floors are between its
  corners.** A floor and the ramp up from it can be one polygon, and its
  corners alone made the flat before the ramp a slope. The mesh keeps the
  floors a body may stand on, column by column, and `heightAt` answers
  with the column's floor nearest what the corners say. The floors are in
  `digest`, so every mesh's digest moved. A route's costs are 32-bit, as
  the web has them.

- **An actor walks to a point over a navigation mesh.**
  `ActorSystem.navMesh`, when set, is what `steerTowards`, and so the
  `goTo` leaf, routes over: to the next corner, and at a link's take-off
  a jump, asked for only once the body is running at the landing, since
  air control adds speed only along the wish. The route is found again
  every step from where the body is and nothing of it is kept, so a run
  restored mid-walk steps on to the same bits. A body that overshoots onto
  a floor's eroded rim routes back from `NavMesh.nearestPolygon`, and one
  at the end of a route that cannot arrive stops there. Null, the
  default, walks straight as before.

- **A navigation mesh can be baked with jumps.** `NavMesh.bake(jumps:)`
  scans the bake's own floors, in whole voxels, for the gaps, ledges and
  drops of at most `maxFall` that reach jumps, and keeps the shortest
  between each pair of polygons as a `NavMeshLink`. A floor's eroded rim
  is a run-up, not a gap, so no link crosses a floor a body already walks;
  something solid at the body's height is a ledge it lands on or a wall.
  `route(jumps:)` takes the links within the body's own reach and says in
  `NavMeshRoute.jumps` which legs are flights. A mesh baked without a reach
  has the digest it had before.

- **A navigation mesh finds the way across itself.** `NavMesh.route`
  runs A* over the polygons, entering each at the midpoint of the edge it
  was reached through, then pulls a string through the shared edges, so a
  body walks from corner to corner and every leg stays on the mesh.
  `costOf` prices a metre of each area, one or more, and infinity keeps a
  route off an area. A goal nobody can reach gives a route marked
  incomplete that ends at the point nearest it, on the polygon nearest
  it. Costs are counted in whole millimetres and ties go by the mesh's own
  order, so a route is the same on every machine. `polygonAt` picks, of
  the polygons over a point, the one whose surface is nearest its height;
  `heightAt` and `closestPointOn` read the surface.

- **What steps the animations is saved with the actors.** `ActorStrides`
  is an abstract class now, with `save` and `restore` doing nothing by
  default. `ActorSystem.save` writes its state beside the system's own,
  and `restore` hands it back with the actors as they now are. A rewind or
  a replay steps on to the same strides with no line in a game's save.

- **An actor's animation can walk its body.** `ActorSystem.strides`
  takes an `ActorStrides`. Once a step, for every actor, after its brain
  has acted, dead or alive, it is asked how far the actor's own stride
  carried it. The body is swept that far in place of its brain's wish.
  The simulation knows nothing of animation; a game answers through this.
  Null, the default, changes nothing.

- **A brush can say where it draws.** `Brush.drawOrder`, `drawOrder` in the
  document and written only when it is not nought, is the engine's
  `MeshNode.drawOrder` for level geometry: a water surface after the floor
  under it, a decal brush over a wall. Brushes at different places in the
  order are never one batch, since a batch draws as one; a breach keeps the
  order of the brush it cut.

- **A `.f3drun` carries the levels edited under the run.**
  `Demo.levelSwaps` holds each one as a `DemoLevelSwap`: the step it took
  effect before and the whole document, since the edited level exists in no
  asset a replay could look up. On reading, the document is checked against
  the hash written beside it, and swaps out of step order or past the end of
  the tape are refused. A run with swaps is written as format 2, so an older
  build refuses it instead of replaying it into a divergence; a run without
  any is still written as 1. `f3drun_info` lists the swaps.
- **`DigestTrace.forgetAfter`** drops the checkpoints after a step, for a
  run that was lived again from there.
- **`LevelPatch` carries an edit as the rows that changed.**
  `LevelPatch.between` matches brushes, lights and entities by the digest
  of each row (a deleted brush is one edit, not every row after it), takes
  materials by name and every other key whole. `applyTo` refuses a level
  other than the one the patch was made against, a row that is not the one
  it names, and a result that is not the level it was meant to make; when
  it applies, it says what changed without comparing the two documents.
  `LevelPatch.staleCode` is the error a game answers a refused patch with.
- **Behaviour trees and utility choices as data.** `BehaviorTree.read`
  takes a JSON document of `sequence`, `selector`, `utility`, `invert`,
  `alwaysSucceed`, `cooldown` and leaves, and answers a tree or every
  problem with where it is. Leaves and utility considerations are registered
  by kind in `BehaviorKinds`, which comes with the ones the engine's `Mind`
  can already do (`goToFocus`, `goTo`, `wait`, `seesFocus`, `check`, `set`,
  `markFocus`, …). `BehaviorBrain` runs a tree; everything it knows is a
  `Blackboard` component, so a snapshot or a rewind brings a decision back
  half made. A board ticked by another tree starts again rather than resuming
  at node numbers that now name something else.
- **`bisectTapes` finds where two runs part.** Each side is a
  `ReplaySide` — a start, a tape and the simulation's step, restore and
  capture — that keeps the states it has been asked for and plays on from
  the nearest. The search compares digests and reads the full snapshots
  once, at the step it names; it says whether that step's input differed,
  and through an `EntityLayout` which entity and component moved.
  `bracketFromTraces` narrows the search to one checkpoint interval of two
  `DigestTrace`s.
- **`EntityTracks`** reads a run as one lane per component of each entity,
  holding only the steps a value changed and closing a lane when the
  component goes. `EntityLayout.ecs` reads an `EcsWorld.save()`,
  `EntityLayout.rows` one row per entity. `RewindBuffer.oldestStep` is the
  left end of a scrubber.
- **A save says what version of the game wrote it, and an old one is
  migrated.** `SaveSchema` is a game's list of migrations, and its version is
  their count, so the version cannot move without one. `upgrade` brings an
  older run up and refuses a newer one, saying it is newer, rather than
  misreading it. `SaveRecord` is the save document: level, snapshot, schema,
  step and a digest of the run. `SaveRecord.read` never throws.
- **`resolveSaves` decides between two copies of a save** by digest and step,
  against the digest both last agreed on: the same run is in sync, a side
  still at the base lost to the one that moved, otherwise the further run
  wins, and two different runs equally far along go to the player.
- **A run leaves the machine only with the player's yes.**
  `TelemetryConsent` keeps the answer with the wording it was given to and
  when; a grant to an older wording does not count, and a damaged settings
  file reads as not asked. `TelemetryUpload.prepare` is the only way to build
  an upload and refuses without consent; it drops `Demo.recordedBy`, and the
  consent travels with the run so a server can refuse one that has none.
  `TelemetryUploader` checks consent on every send; `HttpTelemetrySink`
  posts through a `JsonPost` the caller hands in, so this package still
  imports no network.
- **`resimulate` plays a demo again and says what it did.** It checks the
  level hash, the starting state and every checkpoint, and returns a sealed
  `Resimulation`: the level changed, the start differs, the replay diverged
  (with the step), or it retraced, with the run, its outcome and a trail of
  positions.
- **`Heatmap`** bins trails into cells, counting samples and distinct runs,
  and marks where runs were lost. Its JSON is the playtest report's, so the
  editor reads both.

- **Photo mode's camera.** `PhotoCamera` flies with the world paused: look,
  tilt, zoom, and moves along its own axes with up being the world's. It is
  held on a tether round where the player stood, inside the level's box when
  there is one, and out of the walls by sweeping each move and sliding along
  what it meets. It starts by sweeping out from the player to where the game's
  camera was, so a chase camera left behind a wall does not start the photo
  there. `shouldPause` takes `photoMode`, which pauses whatever the pointer and
  the pad say, since both are flying the camera.

- **A level bakes into a navigation mesh as well as a grid.**
  `NavMesh.bake` and `NavMesh.bakeLevel` voxelise the brushes and the
  `Heightfield`, keep the floors an agent fits on and can step between
  (`NavMeshSettings`: height, step, radius, slope), erode them by the radius,
  cut them into regions, outline those, and cut the outlines into convex
  polygons with their neighbours and an area each. Unlike `NavGrid` it keeps
  a walkway and the floor under it, and walks up a ramp rather than reading
  it as a riser. Integers from the voxeliser on, so `NavMesh.digest` is the
  same on every platform; the VM and Chrome agree on six scenes, and the
  test holds them. The mesh is eroded by `NavGrid`'s own clearance rule and
  covers exactly the cells a flow field for the same body accepts. It is
  the first part of N2; the path search over it comes next.

- **A level can be shared behind a short code.** `ShareBundle` is a level
  document, its hash and optionally a `.f3drun` through it, refused when the
  run was recorded in another version of the level. `RunService` speaks the
  `v1/shares` routes over a transport the game hands in, so the package
  still has no dependency for it, and answers every call with `ServiceDone`
  or `ServiceRefused` rather than throwing. `cloud/server` speaks this
  protocol.
- **A number tuned while the game runs is on the tape.** `InputState.tune`
  sets a tunable for one step, `InputFrame.tunes` records it, playback
  applies it, and `Tunables` is the step's side: named values with defaults,
  taken from the input before the step reads them, saved into a snapshot so
  a rewind comes back with the old value. A run tuned as it was played
  replays like any other.
- **`firstDifferingPath` moved here from `flutter3d_net`**, which still
  exports it. **`RewindBuffer.keyframesAfter`** reads the snapshots held.

- **`diffLevel` says who has to act on an edit.** It compares two versions
  of a level part by part and splits the change: lights, materials, fog and
  music can be patched into a running scene; brushes, entities, the ground,
  recipes and the next level are the simulation's, and go through a timeline
  branch. Conservative on purpose: a brush that only changed material is
  still the simulation's, since its surface falls back to its material.
- **`RewindBuffer.rebaseAt`** makes one keyframe the oldest thing held, for a
  change to the world the snapshots do not carry.

- **`GenrePlugin<S>`, the shape every genre installs through.** Entity
  `kinds` and `replaceKinds`, the step as one named system
  (`systemName`, in `stepPhase`), the `simulation` being stepped with its
  events forwarded to the bus (`eventsOf`), `declareEvents`, an optional
  `headless` game, and an `uninstall` that lets go. The four genre plugins
  extend it, so a game and a tool hold any genre alike.

- **Two genres can speak one word.** `EntityKinds.add` shares a kind
  another plugin already added when it is the same kind (`==`, so one
  `const DoorKind()` however often it is written) and keeps it until the
  last holder lets go; a different kind under the type is still refused,
  naming both. `replace` and `replaceAll` put a kind over another one for
  as long as they are held and bring it back after. `holdersOf` lists who
  holds a type.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.1+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2` and `vector_math` 2.4.3, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.1

**Several things to chase, and one sweep to chase them by.**
`ActorSystem.step` takes `foci:`, a list of `FocusPoint`s, beside the single
`focus:` it always took. `FlowField.updateAll` and `Navigation.updateAll`
sweep from every goal at once and record which one each cell's route ends at
(`FlowField.sourceAt`, `Navigation.targetOf`), so each actor attends to the
focus nearest by walking at the cost of one sweep per class of body; without
navigation it is the nearest in a straight line. `Mind.focus`,
`focusBody` and `focusVelocity` are the attended one's, `Mind.focusIndex`
says which, and `ActorSystem.focusVelocityOf` reads any of them. A single
focus behaves exactly as before.

**Damage to a focus is counted per focus.** `ActorSystem.hurtFocus(body,
amount)` credits whichever focus owns the body that was hit and says whether
one did; `damageToFoci` has the totals by index and `damageToFocusThisStep`
remains their sum. `focusBody` is set by `step`, as it always was; setting
it by hand still compiles and is deprecated, since the next `step`
overwrites it.

**A save carries every focus.** One focus is written as `lastFocus`, as
before; several as `lastFoci`.

**An actor born during play can be built again from a save.** A snapshot
fills in a world that already exists, so an actor spawned after the level
loaded had nothing to be filled in when the save was loaded afresh.
`ActorSystem.spawn(entity:)` builds an actor under an entity a restore put
back, and `EcsWorld.vacant` says whether a slot is one: restore the
allocation, build each recorded actor under its own entity, restore again for
the numbers. Same index, same order, so a restored run thinks on the same beat
as the one that was saved.

**A rollback to before something was taken puts it back.** `Takeable.restore`
removed the trigger of a thing that had been taken and never re-added it, so a
rollback past a pickup left it drawn and untakeable for the rest of the run.

## 0.8.0

**A level can carry the recipe for a room in place of its brushes.** A
document's optional `recipes: [{kind, seed, params}]` list is read into
`Level.recipes` as `LevelRecipe`s and written back as it was, so an editor
that saves the level keeps the recipe. `expandRecipes(level)` turns them into
brushes, entities and lights, and everything that uses a level calls it: the
validator, the collision world, navigation, the lightmap bake and the
visibility bake, whose brush hash covers the expansion. `levelKits` has three
kits, each drawing its chances from `GameRandom` seeded with the recipe's
`seed`: `room` (walls with doorways cut in them, reflection probes and
optional clutter), `corridor` and `scatter`. A recipe no kit can build throws
a `LevelFormatException` naming it. A level without recipes reads, writes and
hashes as before.

**`LevelSketch` is the wall arithmetic the kits draw with.** It writes the rows
a document would, so a tool that generates level files can use the same code.
`roundDecimal` rounds on the exact binary value with ties to even, the rule
the shipped level documents were written with.

**`BrushGeometry.build(perBrush: true)` makes one surface per brush.** Each
`BrushSurface` then says which brush it is in `brush`, which is how a picture
can name the brush under a pixel. The default groups brushes by material as
before.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.1

**A level without fog comes back without fog.** `Level.toJson` wrote
`fogColor` even when the document never named one, and wrote the default back
through float32, so a hand-written level failed a round trip on that key.

**A level light's `castsShadow`, when absent, follows its type.** A
directional light casts and a point or spot light does not. The renderer now
reads the flag on the sun, and a level that never named it, `map_a.json`
among them, keeps its sun shadow. `toJson` writes the key only when it
differs from that default.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

* **Breaking. A `Demo` carries what a replay is verified against.** The
  constructor requires `levelHash`, `buildStamp` and `checkpoints`, a
  `DigestTrace`, beside the level name, the start and the tape, and takes
  `platform`, `recordedBy` and `dataSources` as optional. `Demo.fromJson`
  throws `DemoFormatException` for a file without the first three, so a demo
  written by 0.6.0 does not open; `formatVersion` is still 1. With them a
  reader can tell that the level changed since the recording, and a replay can
  be compared checkpoint by checkpoint against the run it claims to repeat.
  `Demo.fileExtension` is `.f3drun`.
  `DigestTrace` gained `toJson` and `fromJson` for this, with
  `DigestTraceFormatException`, and `Level.digestHex` and `contentDigestHex`
  produce the eight hex digits a `levelHash` holds.
* **A level's ground is in its collision world.** `Level.addTo` adds the
  level's `Heightfield` as one static `CollisionHeightfield`, placed so that a
  ray fired down lands where `heightAt` says the surface is. It added the
  brushes and nothing else before, so a level whose ground was a field drew a
  hill that a body fell through. A level with no field gets what it always
  got. `Heightfield.copyOfSamples` is new and is how the shape gets its
  numbers without sharing a list with a field that may be edited.
* **Ground in tiles, at a level of detail chosen by distance.**
  `HeightfieldTiles(field, tileCells:, levels:)` cuts a `Heightfield` into
  tiles a power of two cells wide and builds any tile at any level as a
  `BrushSurface`, level `l` keeping every `2^l`-th sample. Seams are closed
  with skirts: each tile edge is copied straight down, so a tile's triangles
  never depend on its neighbours and a gap two levels open has ground behind
  it. The skirt depth is measured, the furthest any level's edge strays from
  the full-resolution line, doubled. Normals come from the full-resolution
  field at every level, so a seam does not show as a change of shade.
  `TileLevelChooser` gives level `l` out to `nearest * 2^l` metres with a band
  of 0.15 either side of each threshold, and keeps what a tile had inside the
  band. Not built: geomorphing between levels and tile streaming.
* **`HeadlessGame` and `HeadlessRun`: a game as a tool that plays it blind
  needs one.** A run answers `step`, `save`, `outcome`, `position`, `eye`,
  `aim`, a one-sentence `summary` and a `reading` as data; a game names its
  `buttons`, its `registry()` and how to `start` a level. They sit here,
  beside `RunOutcome`, because the tools live above the genres and a genre
  package depends on neither a tool nor anything that draws. Before this a
  tool imported one genre and called its types.
* **A value from outside the simulation is an input to the step that read
  it.** `EduDataSource.sample(step)` is a named stream sampled once per fixed
  step, `SamplerDataSource` is the deterministic one this package can prove
  without a socket, and `DataSourceRegistry.replace` swaps a source under the
  same name from that call on. `resolveBindings` reads an entity's `bindings`
  against the registry and answers target path to value; what a target means
  is the host's decision. `DataSourceTrace` records those values a step at a
  time the way `InputTape` records a controller, rides in `Demo.dataSources`,
  and `firstStepWhere(path, test)` finds the first step a recorded reading
  satisfies a condition.
* **`StepTimeTrace`: what each step cost, keyed by step number.** `record`
  times one call with a `Stopwatch` and `observe` takes a duration measured
  elsewhere; `every` defaults to 1. A step number survives a replay on another
  machine and a timestamp does not, which is why `DigestTrace` is keyed the
  same way.
* **`remapEntitySave` carries an `EcsWorld` save across an edited level.** It
  rewrites a `save()` document from the entity indices it was written at to
  the ones a reloaded level hands out, matching by name, and reports the names
  it could not place in `dropped`. `EcsWorld` is unchanged, since `restore`
  already reads any document shaped like its own save. `Actor.name`,
  `ActorSystem.spawn(name:)`, `ActorSystem.byName` and
  `ActorSystem.nameList()` are where the names come from.
* **An entity with no position stops gaining one on save.** `EntityDef.toJson`
  wrote `at` unconditionally, and four level documents with a non-spatial
  entity came back from a round trip with an invented `[0, 0, 0]`. It is
  written when the source had it or when the position is not zero, the way
  `yaw` and `name` beside it already were.
* Still plain Dart. The floor on `flutter3d_physics` is `^0.7.0`. The archive
  carries `skills/flutter3d-sim-fixed-step/` for a coding agent, installed
  with `dart run skills@ get`.

## 0.6.0

* **A floor, and no code.** The step, the ECS, levels, navigation, saves and
  replays are byte for byte 0.5.2's. The one line that changed is the floor on
  `flutter3d_physics`, now `^0.6.0`, and it is stated for the reason it was
  stated before: ground is split across the two packages — `Heightfield` here is
  the data, `CollisionHeightfield` there is what a body stands on — so a
  resolver free to reach further back would hand a caller the first without the
  second.
* Still plain Dart. Nothing here imports Flutter, and a server replaying a run
  needs no SDK to do it.

## 0.5.2

Ground made of samples, and a crowd that walks over it.

* **`Heightfield`: the first sloped ground this level format has.** A `Brush` is
  a box, so until now the only slope a level could describe was the ramp a wedge
  makes. A field is `columns * rows` heights, `cellSize` metres apart, with an
  `origin` where sample `(0, 0)` sits, and it answers `heightAt`, `normalAt` and
  `slopeAt` about the ground rather than building anything.
  The answers are about **the triangles that are drawn, not a bilinear sheet**.
  Four samples make a quad and a quad is two triangles, so a quad is only flat
  when its corners agree; interpolating bilinearly instead describes a surface
  nobody draws, and at the centre of a cell the two differ by a quarter of
  `h00 + h11 - h10 - h01` — a unit hovering over one half of the quad and sunk
  into the other. So the field finds the triangle the point is in. The split is
  fixed at `(0,0)–(1,1)` and written down once, because a mesh builder that
  chose the other diagonal would draw ground this class does not describe and
  the only symptom would be a body standing slightly in the air.
  `slopeAt` reports radians from flat and refuses to say what is walkable — a
  tank and a scout disagree about the same hillside — and it reaches for
  `Portable.atan2` rather than `math.acos`, because `acos` is the platform's
  libm and the rule *a step asks no machine for an answer* is what keeps a run
  verified in a browser agreeing with the run a player made.
* **A level can carry one.** `Level.heightfield` is an optional section, read
  and written by `Heightfield.fromJson` / `toJson`. The heights travel as base64
  of a `Float32List`'s bytes, the way `LevelVisibility` carries its cells:
  sixteen thousand samples spelled out as JSON digits is a megabyte nobody reads
  and every editor reformats. The four numbers a person might edit by hand stay
  plain.
* **`HeightfieldGeometry` emits a `BrushSurface`**, not a new type. Terrain is
  not a brush, but what the type holds is plain arrays, and the twenty lines in
  `flutter3d_bridge` that interleave them into a vertex layout do not care where
  the triangles came from — so ground draws with no new code downstream. Its
  normals are averaged from central differences while `Heightfield.normalAt`
  returns the triangle's own: one answers what the ground looks like, the other
  what a body is standing on, and the disagreement is the point.
* **`NavGrid.bakeHeightfield`: a second source for the same lattice.** `bake`
  measures its grid from brushes and stamps each cell with the solid under it;
  ground made of samples has no brushes and its extent is the field's own, so
  the two share the cell format and nothing else. Steepness is what makes ground
  unwalkable here — `maxSlope` defaults to 0.698 radians, a hair under forty
  degrees — with `blocked` for the ground refused for a reason that is not its
  shape.
  **The step height is derived from the slope rather than taken from a level.**
  On terrain the rise between neighbouring cells is not a ledge, it is the
  hillside the slope test just allowed, so the default is the tallest rise the
  steepest walkable cell can have: `tan(maxSlope) * cellSize * 1.001`, which is
  0.42 m at the default half-metre cell. Left at the 0.4 a level's bake uses, a
  two-metre grid over ground of one part in five puts a rise of 0.4 against a
  limit of 0.4 and lets float rounding decide: 112 of 240 uphill moves survived
  the comparison and the rest were called walls. The derived height allows all
  240, and the half-metre bake all 4032 of its own.

## 0.5.1

* **`Portable`: the transcendental functions a step is allowed to call.**
  `sin`, `cos`, `sinCos`, `tan`, `atan`, `atan2`, `asin` and `exp`, built out of
  `+`, `-`, `*`, `/`, `sqrt` and the bytes of a double — all of which the
  specification pins — so two platforms cannot disagree about them. That is not
  a theoretical worry: `parity_test.dart` swept twelve `dart:math` functions
  over twenty thousand arguments under the VM and under Chrome, and only `sqrt`
  and `pow` gave the same bits. A car built on the rest replayed differently in
  a browser at twenty-three checkpoints of forty, which is a verifying server
  that cannot verify. It is forty of forty now.
  Accuracy is held to two units in the last place against `dart:math` by
  `portable_math_test.dart`, because portable and wrong is a physics bug no
  parity test could report.
* **`solver_parity_test.dart`: the rigid-body solver replays bit for bit**,
  in a browser and on the VM. Predicted — `flutter3d_physics` calls no
  transcendental — and measured anyway, because the three ways it could still
  have diverged are the broadphase's ordering, a long chain of non-associative
  additions, and a browser's `int` being a `double` under the spatial grid.
* `Motion.easeFactor`, `Interpolated` and the actor system's facing now call it
  rather than `dart:math`. `tool/structure.dart`'s new rule *a step asks no
  machine for an answer* is what keeps them there.

## 0.5.0

**Breaking.** A step can say what happened, and four types stop being closed.

* **`GameEvent` and `GameEvents`: what a step did, drained by whoever owns
  it.** A buffer rather than a stream, because a stream delivers on a later
  microtask and two simulations here reproduce a recorded run exactly — an
  event arriving between two steps is the one state no replay can reproduce.
  `ActorSystem` writes into the simulation's buffer at the moment of a death,
  so a monster killed by this step's shot lands after the shot that killed it;
  two lists read afterwards can only say that both occurred. `ActorHurt` is
  now the event rather than a value copied into one, and `ActorDied` says who
  caused it. `StepEvents.has` and `.count` answer the two questions every
  reader asks of a drained step.
* **`Difficulty`: four axes a genre applies where it decides.** What the player
  is hurt by, what their attacks are worth, how quickly the opposition reacts,
  and how much of the genre's help is on. A value class rather than an enum, so
  a game writes its own — or builds one from a slider, which a list of four
  cannot express. `opponentReaction` is a duration, so the harder settings have
  less of it.
* **`ActivationOutcome` is open**, and `abstract base`. Nothing ever switched
  over its three cases exhaustively, so sealing bought nothing and cost a game
  the ability to say what happened at its own door.
* **`StepSystem` takes a `StepContext`.** A function type is frozen the day it
  is published; the context carries `dt` and the phase, which the old shape
  could not, and can grow a field instead of breaking every system.
* **`Difficulty`, `Powers`, `Scoring` and `RunStats`.** Four pieces every genre
  wanted and at most one of them had written. Powers came out of the shooter,
  which keeps every question it answered and delegates the counting. Scoring is
  the question a tally cannot answer — what those counts were *worth*, and
  whether they came close enough together to be worth more. RunStats counts
  events, and counts nothing until a game says what to recognise.
* **`CharacterController.groundNormal`** — it measured the floor's normal to
  decide whether the body was standing on it and threw it away, so nothing
  above could tell a flat floor from a ramp.

## 0.4.2

* **A brush can say how it casts, not only whether.** `shadowCasting` in the
  document is one of `on`, `off`, `doubleSided` or `shadowsOnly` — the engine
  has had four modes since `ShadowCastingMode` was written and the format had
  two, so the two it could not ask for were the two it most needed: both faces
  recorded, for a wall one brush thick whose lit side and dark side are a
  metre apart, and a proxy that casts without being drawn. `Brush.castsShadow`
  is now the two-state view of `Brush.shadowCasting` and goes on meaning what
  it meant, an unknown word is refused with the four in the message, and a
  document that said nothing goes on saying nothing. Surfaces are batched by
  the mode rather than by the boolean, because a batch is the smallest thing
  that can answer.
* **A breach keeps the baked light on the walls it did not touch.**
  `Breaches.origins` says which authored brush each current brush was cut out
  of, and `BrushGeometry.build(origins:)` uses it to find the planned face a
  piece's face is part of and measure its place inside it —
  `LightmapLayout.uvOfPoint` and `isOnPlane` are that arithmetic. Before it,
  redrawing a level after one hole meant no atlas at all and every wall in
  every room fell back to flat ambient at once. The faces the blast itself
  made take the neutral texel, which is the one part of a breached wall
  nothing ever baked.
* **A level can ask to be reflected.** `EntityTypes.reflectionProbe` is the
  format's word for a point a room is reflected from, and
  `ReflectionProbeKind` is the kind that validates one: `radius`,
  `intensity`, `faceSize`, `levels`, `near` and `far` are all optional and
  each is refused where the renderer would otherwise assert on it at load.
  The two planes are resolved against the probe's own defaults before either
  is judged, so a document naming only a near plane past two hundred metres is
  refused here rather than at load: the far plane it did not name is still a
  far plane. Pure data to the simulation — nothing spawns and nothing is
  revealed — and
  a word a game has to put in its own vocabulary, so a game without probes
  reads the entity as unknown rather than growing a reflection it did not
  ask for.

## 0.4.1

* **Lightmaps.** `LightmapLayout` unwraps every visible brush face onto a
  planar atlas from the level alone, so the baker and the geometry agree
  without a table; `LightmapBaker` bakes the light the walls throw on each
  other by gathering — direct light with shadows through the level's own
  collision world, then bounces along cosine-weighted rays — seeded by the
  texel, so two bakes are the same bytes. `Lightmap` stores RGBM in RGBA8
  with a hash of the brushes, lights and materials, and
  `dart run flutter3d_sim:bake_lightmap` writes `<level>.lightmap.bin`.
  `BrushGeometry.build(lightmap:)` hands every vertex its second coordinate.
* **Jump links.** `NavGrid.bake(jumps:)` finds the gaps and ledges a
  `JumpReach` clears; a `FlowField` filters them by its own body's reach with
  the body's width added, relaxes them backwards at their distance plus two
  cells so a walk of equal length wins, and `jumpAt` says when the next step
  is a jump. `Navigation.jumpAhead` and `ActorSystem` take off through the
  controller's buffered request on the take-off cell.
* `Mind.heading`, for turning to face the way the field said.

## 0.4.0

* First release. It is `flutter3d_game`'s inside, moved out whole: the fixed
  step, the entity store, the level format and its validator, saves, demos and
  the rewind buffer, world logic, actors, navigation, the camera rig and the
  maths. Nothing changed behaviour; the imports moved and the package boundary
  is new.
* **Plain Dart, and that is the reason it exists.** A server that verifies a
  submitted run has to replay it through the same simulation the player ran,
  and a Flutter SDK in that container is a blocker rather than an
  inconvenience. `flutter3d_game` keeps the eight files that reached Flutter —
  the touch and keyboard widgets, the `MediaQuery` read, the diagnostics sink —
  and re-exports this package, so no existing program changes a line.
* The boundary is a check, not a comment: `the simulation names no Flutter` in
  `tool/structure.dart` scans `lib/`, `test/` and `bin/`.
* `StateDigest` and `DigestTrace` come with it — a 32-bit digest over the bits
  of a snapshot, computed the same way in a browser as in the VM, and a
  checkpoint trace that names the first step two runs disagree at.
* `dart run flutter3d_sim:bake_visibility` moves here from `flutter3d_game`,
  where it had never needed Flutter either.
