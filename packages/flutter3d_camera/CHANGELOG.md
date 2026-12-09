## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.

## 1.0.0-rc.3

**Nothing in this package changed since 1.0.0-rc.2.** This version
goes up with the rest of the engine.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a time says its unit.** A time held in a
`double` ends in `Seconds` (`OrbitFraming.lookAheadSeconds` and the rest),
`ImpulseShake.advance` is `update`, and a concept with two spellings has
one. `dart fix` renames every use.

- **Breaking: `ImpulseShake.advance` is `update`.** A frame's time goes to
  `update`, and `advance` is playback's alone. `dart fix` renames the calls.
- **Breaking: `OrbitFraming.lookAhead` is `lookAheadSeconds`.** A time in a
  `double` says seconds in its name; the same value. `dart fix` renames it.
- **Breaking: one concept has one spelling.** A field of view is
  `fieldOfView` (where it was `fovY`, `yfov` or `fov`), a ray is cast with
  `rayCast` and half a size is `halfExtents`, as the rest of the engine
  names them: `CameraRig.extraFovY`, `CameraShot`,
  `CameraShot.fovY`, `ChaseFraming`, `ChaseFraming.baseFovY`,
  `ChaseFraming.fovYPerSpeed`, `ChaseFraming.maxFov`,
  `FirstPersonFraming`, `FirstPersonFraming.fovY`,
  `FollowFraming`, `FollowFraming.fovY`,
  `GroupFraming`, `GroupFraming.fovY`,
  `LookAtFraming`, `LookAtFraming.fovY`,
  `OrbitFraming`, `OrbitFraming.fovY`,
  `OverheadFraming`, `OverheadFraming.fovY`. The same values
  under the one name; serialized keys are unchanged, and `dart fix` renames
  the calls, the arguments and the overrides.
- **Breaking: a time in a `double` says seconds in its name.**
  `ImpulseShake.time` is `ImpulseShake.timeSeconds`; the value and its unit
  are what they were. `dart fix` carries each rename out.

## 1.0.0-rc.1

- **A cutscene's picture is read here.** `SequenceView` (new) is made once
  for a `Sequence` and turns its keys into what a frame shows: `cameraOf`
  puts the eye and the point it looks at, in metres, on curves through the
  keys and returns the vertical field of view in radians, `fadeOf` says how
  dark the screen is from 0 to 1, and `subtitleOf` what is being said, each
  for the step a `SequencePlayer` reached and `alpha` of the way to the
  next. An editor scrubbing a sequence without a player asks by the step
  with `cameraAt`, `fadeAt` and `subtitleAt`. The player stays in
  `flutter3d_sim` with the step, the signals and the actors it directs,
  which is all a replay or a server reads of a cutscene.

- **Breaking: a framing takes one `FramingStep`.** `CameraFraming.frame`
  takes a `FramingStep` (new) with the shot to write into and `dt`, which
  the camera owns and sets before every frame, so a frame allocates none
  and a minor can hand a framing more without breaking one written
  against 1.0.
- **Breaking: `CameraRig`, `PhotoCamera` and `RigSettings` are this
  package's**, moved from `flutter3d_sim`, which no longer exports them: a
  camera places a view and no step reads it, so the rig sits beside the
  virtual cameras that turn it. Import `package:flutter3d_camera/flutter3d_camera.dart`;
  `dart run flutter3d_build:migrate` adds the dependency and the import.
- **Breaking: the package is `flutter3d_camera`**, renamed from
  `flutter3d_addon_camera` before it was ever published, and its library is
  `package:flutter3d_camera/flutter3d_camera.dart`. `dart run
  flutter3d_build:migrate` moves the dependency and the imports. The
  plugin's id is `flutter3d_camera` too, where it was
  `flutter3d_addon_camera`; a run recorded under the old id reads as
  naming the new one.
- **Breaking: a field of view is `fovY`**, in radians: `CameraShot.fov` and
  every framing's `fov` are `fovY`, and `baseFov` and `fovPerSpeed` are
  `baseFovY` and `fovYPerSpeed` (docs/CONTRACTS.md).
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `recentre` is `recenter`, `recentreAbove` is `recenterAbove`,
  `travelling` is `traveling`. Only the Dart names changed: a file keeps
  the keys it was written with, and `dart fix` carries the renames.
- **One camera system, many cameras.** `VirtualCamera` is a framing carried
  out by the engine's `CameraRig`, with a priority and an on switch.
  `CameraDirector` makes the highest enabled one live, a tie going to the one
  switched on last, and blends to the next by `CameraBlend`: a cut, an ease, a
  straight line, or a curve of the game's own, chosen per pair of cameras, per
  camera, or by default. A blend interrupted halfway goes on from the shot on
  screen rather than jumping back.

- **Framing by targets.** `FollowFraming` and `LookAtFraming` with dead zones
  and per-axis damping, and `GroupFraming`, which keeps several weighted
  subjects in the picture by fitting them to the narrower field of view.

- **The genres' cameras, as presets.** `ChaseFraming`, `OrbitFraming`,
  `OverheadFraming` and `FirstPersonFraming` are the racing, platformer,
  strategy and shooter cameras with their numbers and arithmetic unchanged;
  the four genre packages now build their cameras on them.

- **Clear of the walls, blended too.** Each camera's rig keeps itself out of
  the walls; the director does the same for a blended shot, which can pass
  through a wall neither camera is in.

- **Impulse shake seeded by the step.** `ImpulseShake` adds decaying gradient
  noise, nought at the moment of the blow, felt less with distance and scaled
  by the player's motion setting. Its noise is chosen by the step and the
  event's place in it, so a replay shakes the way the run did.

- **A plugin in the frame phase `camera`.** `CameraPlugin` places the
  director once a displayed frame and shakes it from events on the bus's
  frame channel through an `ImpulseTable`, as a view plugin on plugin API
  1.0.

- **`OrbitFraming`'s `pitch` and `yaw` are ordinary parameters**, copied
  into private fields, not private parameters (`this._pitch`), which put a
  private name in the API and needed the newest language version to call.
  Callers pass them as before.