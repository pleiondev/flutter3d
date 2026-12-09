## 1.0.0-rc.4

- **A shader reload gives the old pipelines back.** `ParticleContributor`
  and `MeshParticleContributor` hand the pipelines `relinkShaders` drops to
  `PipelineHandle.dispose` once the frames in flight are done with them
  (`FramePacing.maxFramesInFlight` frames on), where they used to leave
  them to the collector, which on WebGL2 and wgpu is a driver object alive
  per reload. After a device loss (`forgetDeviceObjects`) they give nothing
  back.
- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.

## 1.0.0-rc.3

- **A full pool shows up in the frame.** `ParticleContributor` and
  `MeshParticleContributor` report the particles their pool turned away
  since the previous frame in `FrameResult.overflows`, under
  `ParticleContributor.overflowResource`; a reset pool starts counting
  again.
- **Particles bounce off what the camera saw.** `ParticleDepthCollision`
  stops particles against the depth the renderer last read back,
  `ParticleSystem.sceneDepth` (a `Renderer.createSceneDepthReading` reading, handed
  to affectors as `ParticleStep.sceneDepth`), turning the speed into the
  surface by `bounce`, taking `friction` off the speed along it, up to
  `thickness` metres behind it, and reporting a landing as a hit. A
  `.f3dfx` collision `"against": "depth"` reads into it (with `bounce`,
  `friction` and `thickness`) instead of being listed as unsupported; with
  no reading it passes through, as it drew before.
- **An effect document writes its sub-emitters.** An effect in a `.f3dfx`
  lists `subEmitters`, each a `trigger` (birth, trail, death, collision),
  the `effect` of the same document it sets off, `inheritVelocity` and,
  for a trail, `perSecond`; the parent's `ParticleEffect.subEmitters`
  holds the named effects, children built first. A name the document does
  not describe, or effects that set each other off in a ring, is refused
  with the effects named. The format is at version 3, which a version-2
  reader refuses rather than drawing the blast without its sparks; a
  document with no sub-emitters is still written at 2
  (`EffectDocument.writtenVersion`), so an rc.2 reader opens it, and
  versions 1 and 2 read as before.
- **Breaking: `EffectDocument.formatVersion` is 3.** A version-2 reader
  refuses an effect file with sub-emitters; one without them is still
  written at 2. Code that compared a document's version with the constant
  reads the newer number.
- **A pick names the particle under the cursor.** `ParticleContributor`
  answers `hitTest` with the nearest live particle whose disc (half its
  size round its centre) the ray crosses, and `MeshParticleContributor`
  with the nearest whose copy of the mesh's box it enters, each as a
  `ContributorHit` whose `part` is the `Particle` itself and whose
  `element` is its index in `aliveAt`. Neither is taken away by the
  section cut, which particles are not drawn through; a mesh in front
  hides them, as the depth test does on screen.
- **A firework's spark lays its trail and ends in its burst.**
  `ParticleEffect.subEmitters` lists `SubEmitter`s, each setting off an
  effect of its own from a particle: `SubEmitter.birth` once where it is
  born, `.trail` at `perSecond` while it lives, `.death` where its
  lifetime runs out and `.collision` each time an affector reports a hit
  through the new `ParticleStep.collide`, which `ParticlePlaneCollision`
  now calls on a landing faster than `restingSpeed`. Children start at
  the parent's place along its travel (the surface's normal for a hit),
  with `inheritVelocity` of its velocity and its source; they are made
  after the step that set them off, in pool order, so a seed still gives
  the same particles, and chains stop `SubEmitter.maxDepth` generations
  down. An effect with none steps as before.
- **`ParticleTrails` and `ParticleTrailsNode`: a ribbon behind every
  particle.** Sparks streak and fireworks leave lines: each live particle
  of a `ParticleSystem` drags a `RibbonTrail` of its own, tinted by the
  particle's colour, which stays where it was laid and fades once the
  particle dies. A particle the pool hands out again starts a fresh trail.
  The trails are a fixed set made once, and the node draws them all as
  one mesh. `ParticleSystem.aliveAt` reads the live particles for it.
- **`RibbonTrail` and `RibbonTrailNode`: a band left behind a moving
  point.** A sword's swing, a comet's tail, a car's light streaks: a point
  is laid each time the head has gone `spacing` metres, each lives
  `lifetime` seconds, fading to nothing and narrowing when `taper` says,
  `width` metres across and turned to face the eye, or lying on a `normal`
  for a tyre mark or a wake. The node draws it as one mesh with room for
  the whole trail, its vertices rewritten in place each `update`, with
  `RibbonTrail.material` (unlit vertex colour, blended or additive, no
  depth written).
- **The particles take a linear fog** through `FogSettings.writeFogInfo`.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a particle system moves its origin as a
scene does.** `ParticleSystem.shiftOrigin` takes the `WorldPosition` the
origin moves to, where it took an offset as three doubles; that call is
changed by hand, with a TODO. `advance` is `update`, `ParticleSpin.rate`
is in radians a second, a time in a `double` ends in `Seconds`, and
`RenderView` is `CameraView`, which `dart fix` renames. A particle fogs as
the air at its own height does.

- **Particles draw on a device without 32-bit indices.** The quads'
  indices go to the pass as 16 bits while their vertices fit, where they
  were always 32-bit, which a device without `indexUint32` refused.

- **Breaking: `ParticleSystem.advance` is `update`.** A frame's time goes
  to `update`, which spends it in fixed sub-steps of `step`; `advance` is
  playback's alone. `dart fix` renames the calls.
- **Breaking: `Emission.remaining` is `remainingSeconds`.** A time in a
  `double` says seconds in its name; the same value. `dart fix` renames the
  field and the argument.
- **Breaking: `ParticleSystem.shiftOrigin` takes the `WorldPosition` the
  origin moves to, where it took the offset as three doubles, and the system
  keeps its `origin`.** Everything that holds scene-space positions shifts
  its origin with `shiftOrigin(WorldPosition to)`; a holder carries a thing with its origin by `carryWithOrigin`,
  and a thing that follows a holder says `followOrigin(holder)`, answering a
  `Registration` either way: the floating origin had five verbs, one of
  them taking a delta of three doubles, and `followOrigin` pointed both
  ways.
- **Breaking: `ParticleSpin.turnsPerSecond` is `ParticleSpin.rate`, in
  radians a second**, as every angle in the engine is: `turnsPerSecond: 1.2`
  is `rate: 1.2 * 2 * pi`, which `flutter3d_lints:migrate` writes. An effect
  document still writes whole turns under `turnsPerSecond`.
- **Breaking: a time in a `double` says seconds in its name.**
  `Particle.age` is `Particle.ageSeconds` and `Particle.lifetime` is
  `Particle.lifetimeSeconds`; the value and its unit are what they were.
  `dart fix` carries each rename out.
- **A particle above or below the eye fogs as the air there does.** Both
  contributors bind the height fog's falloff, and the stages integrate it
  along the ray, where a spark high over the camera fogged at the camera's
  density.
- **Breaking: results that were records are final classes.** `EffectRender`,
  `ParticleEffects` and `importSixWay` answered or held a record, which can
  never gain a field. Each answers a final class now, with the record's
  field names (a positional `$1` has a name of its own), `==` and
  `hashCode`. A field read compiles as before; a destructuring pattern names
  the class, and `flutter3d_build:migrate` rewrites the `$1` reads.
- **Breaking: `EffectPlace` and `SixWayChannel` are final classes**, where
  they were record typedefs a minor could never add a field to. The fields
  keep their names, with `==` and `hashCode`; an `EffectPlacer` returns an
  `EffectPlace(at: …, direction: …)` where it returned a record.
- **Breaking: what a component mixes in is a base mixin class.**
  `LightEmitter` changed: a type an outside author writes against is mixed
  in (`with`) rather than implemented, so a member a minor adds arrives with
  a body and breaks nobody. Write `with` where a class wrote `implements`; a
  class that mixes one in is `base` or `final`.
- **Breaking: `RenderView` is `CameraView`.** `MeshParticleContributor` and
  `ParticleContributor` changed with it. `package:flutter/rendering.dart`
  exports a `RenderView` too, the root of a render tree, so a file importing
  both had to hide one. `RenderViewSettings` is `CameraViewSettings` and
  `FrameView.ofRenderView` is `FrameView.ofCameraView`; `dart fix` renames
  them.

## 1.0.0-rc.1

- **Breaking: `ParticleGlow` is made by its emitter.** A `LightEmitter`
  keeps its own as `glow`; one made by hand belonged to no emitter.
- **Breaking: `Particle.color` is `Particle.linearRgba`.** The same
  `Vector4`, written in place by every affector, under a name that says it
  is a linear RGBA buffer rather than a colour value.
- **Breaking: an affector and an emitter take one context.**
  `ParticleAffector.apply` takes a `ParticleStep` (new: the particle and
  `dt`) and `ParticleEmitter.emit` a `ParticleBirth` (new: the particle,
  the origin, the direction and the random stream). A system owns one of
  each and sets it before every call, so a step allocates none; an
  affector or an emitter reads it during the call and does not keep it. A
  parameter added later would have broken every affector and emitter a
  game wrote; a field added to a context breaks none.
- **Breaking: `SixWayMaterial.emission` and `ambient` are `LinearColor`s**,
  black by default, set in place as the vectors were.
- **Breaking: `ParticleGravity` takes `acceleration:` by name.** An
  optional positional argument could never have had a named one beside
  it.
- **Breaking: an effect's colours are `LinearColor`s**, the engine's one
  colour type: `ParticleEffect.color`, `GradientKey.color`,
  `ParticleGradient.constant`/`.linear` and `ParticleColorOverLife`. The
  numbers mean what they did (linear, alpha as brightness), so
  `Vector4(1.0, 0.5, 0.2, 1.0)` becomes `LinearColor(1.0, 0.5, 0.2, 1.0)`
  and an effect can be `const`. A live `Particle.color` stays the `Vector4`
  the step writes in place.
- **Breaking: `Emission` takes named arguments** (`effect:`, `origin:`,
  `perSecond:`, `direction:`, `remaining:`).

- **Particles say where they draw** (`boundsFor` on `ParticleContributor`
  and `MeshParticleContributor`), so a near plane fitted under reversed
  depth fits a scene with particles in it and stops in front of the
  nearest one, rather than falling back to the camera's plane.
  `ParticleSystem.boundsOf(footprint)` is the box both answer with.

- **`ParticleSystem.followOrigin(scene)`, one handler per scene.** A system
  drawn by `Particles3D` and also followed through
  `Flutter3dEngine.followOrigin` moved twice on a shift; both now hold the
  system's one handler, which goes when the last of them is cancelled.

- **`effectsSection` reads a data plugin's `effects`.** Registered in the
  engine's `DataSectionRegistry`, it reads the `.f3dfx` documents a
  `.f3dplugin` names or carries and installs them into `ParticleEffects`;
  the plugin runtime no longer depends on this package to do it. The file
  format is unchanged.
- **Reads gravity and wind from `flutter3d_matter`** rather than through
  the physics: `WorldProperties` and `standardGravity` are what a world is
  made of, and a particle system needs no collision world.
- **`PlacedEvent` is declared in `flutter3d_foundation`**, which this
  package does not re-export: an event of the simulation
  (`ElementExploded` in `flutter3d_elements`) says where it happened
  without depending on the particles. Import it from the foundation. New
  in 1.0, so no 0.8 code names it.

- **Breaking: a particle system lives in a world.** `ParticleSystem.world`
  (a `WorldProperties`) gives `ParticleGravity()` its gravity and the
  particles their wind; `ParticleSystem.gravity` is a getter and setter over
  it rather than a field. `ParticleGravity.world(scale:)` falls by a multiple
  of the world's, and `ParticleDrag` slows a particle relative to the wind.
- **Breaking: a burst's place is named `at`, in scene space.**
  `ParticleSystem.burst`, `emit` and `emitTimed` call their positional
  place `at` where it was `origin` (no call names it) and say it is
  relative to `Scene.origin`. `burstInWorld`, `emitInWorld` and
  `emitTimedInWorld`, and `ParticleEffects.burstInWorld` and `emitInWorld`,
  take a `WorldPosition` and narrow it with `Scene.toScene`.
* **Breaking: `ParticleSystem.emitFor` is gone**, deprecated earlier in
  1.0. It emitted a whole frame's worth at once, so what it made depended on
  the frame rate: call `emit` with the rate and `advance(dt)`, which spends
  it across fixed sub-steps.
* **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `Emission.spent` is `isSpent`; `ParticleGlow.located` is `isLocated`;
  `Particle.alive` is `isAlive`. `dart fix` carries the renames.
* **Breaking: `ConeEmitter.halfAngleDegrees` is `halfAngle`, in radians**
  (docs/CONTRACTS.md): `25.0 * math.pi / 180.0` for what was `25.0`. An
  `.f3dfx` file keeps its `halfAngleDegrees` key; the reader converts.
* **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `centre` is `center`, `colour` is `color`, `randomiseStart` is
  `randomizeStart`. Only the Dart names changed: a file keeps the keys it
  was written with, and `dart fix` carries the renames.
* **`ParticleSystem.shiftOrigin`**: the particles' hook for a moving origin,
  every live particle moved the other way.
* **Breaking: `.f3dfx` is version 2, in the format envelope.** A document
  starts `{"format": "f3d.effect", "version": 2, ...}` (`EffectDocument.format`)
  instead of `{"f3dfx": 1}`. No effect key changed; a build from before looks
  for its version under `f3dfx` and refuses a version-2 file rather than
  misreading it. Version 1 documents still read, `f3dfx` and all, and are
  written back as version 2.
* **Breaking:** `EffectDocument` extends `FormatDocument`; its unknown keys
  are `unknown` (`extra` still answers the same map), and its constructor is
  no longer `const`. Every reader in the effect format throws
  `EffectFormatException` where it threw `dart:core`'s `FormatException`.
* **`EffectFormatException` is a `Flutter3dFormatException`**, under
  `Flutter3dException` from `flutter3d_plugin_api` with every other exception
  the engine throws.
* **1.0.0 is a promise: strict semver from there.** This release candidate
  already keeps it. A patch fixes bugs and
  breaks nothing, a minor adds, and a break waits for a major. The whole
  public API is stable, with no experimental exceptions, and is held to the
  snapshot in `api/`. A deprecated name stays until the next major and for
  at least six months, and says what replaces it.
  [CONTRIBUTING.md](https://github.com/pleiondev/flutter3d/blob/main/CONTRIBUTING.md#the-api-is-a-snapshot)
  has the rules, and
  [SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md)
  says which releases get fixes and on which platforms.

* **Breaking: sparks fall by their world's gravity.** `ParticleGravity()`
  with no acceleration pulled particles down at a 9.8 of its own; it now
  reads `ParticleSystem.gravity`, the world's, which a game sets from its
  world (`NativeWorld.gravityMagnitude`, a level's gravity) and which is
  `standardGravity` for a system nobody gave one. Each step hands it to the
  live particles as `Particle.gravity`. `ParticleGravity.acceleration` is a
  `double?` now, null for the world's; an effect that names an acceleration
  keeps it, as a look. The dungeon's splinters and splashes and the racing
  circuit's tyre drops and bow spray, which wrote the 9.8 out, fall by their
  worlds' 9.81 now, **which moves their frames: the dungeon's and the
  racing demo's goldens with those particles in them are re-recorded before
  the release.**

* **Effects can be written as data.** A `.f3dfx` document (`EffectDocument`,
  `f3dfx` 1, with a fixture) describes effects in this package's own terms:
  the emitter, the count, the lifetime, size and colour, the affectors in
  order (gravity, the world's or a number of its own; drag, wind,
  turbulence, colour and size over life, gradients and curves with their
  eases, spin, and a floor to land on), how it is drawn (billboard, mesh or
  six-way sheet, its blend, texture, flipbook and softness), a standing
  rate, and the bus events it goes off on. An effect read from a document
  is the same simulation as the one written in Dart, particle for particle;
  the dungeon's blast, torch, splash, splinters and sparks are written in
  both and tested against each other. `ParticleEffects` is the registry a
  game or a `.f3dplugin` installs documents into, and an event that
  implements `PlacedEvent` places the effects it starts. Collision against
  the scene's depth is read and reported as unsupported: a simulation on
  the CPU has no depth to read, and `ParticlePlaneCollision` is the floor it
  can do.

* **The six-way smoke baker lives beside the sheet it bakes.**
  `bakeSixWay`, `smokePuff`, `SixWaySheet` and `SixWayField` moved here from
  `flutter3d_build`, so a game bakes its smoke as it starts, on any
  platform, with no build tool among its dependencies.

* **Particles through an orthographic camera fog by depth.** Every particle
  stage measured its fog from the eye's position and a mesh particle lit
  its faces by how squarely they faced it; through an orthographic lens the
  eye is only where the camera was put along its axis, so a particle off
  the axis came out foggier and a shard dimmer than the same one on it. The
  contributors now bind the view axis and the lens, and the stages measure
  from the eye's plane and against the axis.

* **Height fog, as thick as it is at the camera.** Both contributors hand
  their stages `FogSettings.densityAt` the camera's height rather than the
  density at the fog's base, so a height fog does not leave particles fogged
  as though they stood on the ground.

* **Particles follow a shader reload.** `ParticleContributor` and
  `MeshParticleContributor` drop their pipelines when the renderer relinks,
  through `flutter3d_core`'s `PassContributor.relinkShaders`.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.1+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2` and `vector_math` 2.4.3, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.1

* **A mesh particle can take light away.** `MeshParticleContributor` takes a
  `blend`, additive by default as before, and `MeshParticleContributor.darkening`
  is the other one worth having: the background times one minus the
  particle's colour, so dark smoke and soot are particles too. Adding can
  only brighten, and a game that wanted a black puff drew it a scene node
  per shard. Multiplication is commutative, as addition is, so the pool is
  still one unsorted draw. The fragment stage is unchanged: it was already
  handing back colour times alpha, and the blend decides what that means.

## 0.8.0

* **Smoke can be lit by the lights around it.** `ParticleContributor` takes
  `sixWay`, a `SixWayMaterial`: two textures holding six pictures of one puff,
  each lit from one side (right, top and back with coverage in `positive`;
  left, bottom and front with emission in `negative`), plus an `emission`
  colour and an `ambient` term. The new `ParticleSixWay` stage mixes the six
  by where each of the scene's lights really is, so a puff is bright on the
  side facing a lamp, dark in its own shade, and glows at its thin edges with
  a light behind it. The lights are the ones the renderer would give a mesh
  of the particles' bounds: the eight slots, the light list, and the clustered
  cells in a clustered view. Null, the default, keeps the additive stages and
  every existing frame as they were. `N6`
* **What a six-way draw costs.** It blends "over" what is behind it, so the
  live particles are sorted farthest first along the camera's forward every
  frame; the pool is still one draw. `ParticleSystem.writeQuads` takes
  `farthestAlong` for that sort, and `ParticleSystem.boundsInto` gives the
  sphere the lights are asked for with. The sheet is read with the camera's
  right and up, so a particle with a `rotation` turns its picture and not its
  lighting. It needs the `ParticleSixWay` stage from `flutter3d_shaders` 0.8.0.
* **`importSixWay` repacks a sheet exported in another channel layout** into
  the two textures, described by a `SixWayLayout` of `SixWayChannel`s, and
  turns each flipbook cell upright without reordering the cells.
  `flutter3d_build` has a baker that makes a sheet from a density field, so a
  project can have smoke without an asset.
* **Particles mark the pixels they cover for the temporal resolve.** They
  write no velocity of their own, so the resolve reprojected the wall behind a
  moving ember and kept nine tenths of it, and the ember showed at a fraction
  of its brightness. `ParticleContributor.encodeReactive` now draws each live
  particle into the reactive mask through the `ReactiveSprite` stage, by the
  disc's falloff or the sprite's alpha times the particle's alpha, and the
  resolve trusts its history less there. It runs only while
  `TemporalSettings.reactive` in `flutter3d_core` is above nought, which is
  off by default, and costs one more draw of the pool when on. `R4`

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.1

**Released with the rest of the stack at 0.7.1.** Nothing in this package
changed. The release it resolves against builds from pub.dev again and no
longer crashes Metal on the first unlit draw.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

* **A burst can light something.** `ParticleSystem.burst` takes an optional
  `source`, and a `LightEmitter` passed there has its glow fed by the burst's
  particles, then fades and leaves the measured set on its own. Before this a
  burst's particles were born belonging to nobody, so a muzzle flash or an
  explosion cast no light however bright its colour was, while the skill in
  this package said it did. Existing calls are unchanged.

* **`flutter3d_particles_core` is back inside, and Flutter is out.** The
  simulation had been split off so a headless caller could bake a
  `ParticleSystem`; the two contributors stayed here because they imported
  Flutter, for a `debugPrint` inside an `assert` and for `flutter3d`'s barrel.
  They import `flutter3d_core` now and report a missing shader stage through
  `dart:developer`'s `log`, so the whole package is plain Dart and
  `flutter3d_model_core` depends on it directly. The public API is the same;
  an importer of `package:flutter3d_particles_core` names
  `package:flutter3d_particles/flutter3d_particles.dart` instead.

* **The pubspec follows.** `flutter: sdk` and the dependency on `flutter3d`
  are gone, and the package depends on `flutter3d_core` `^0.7.0` and
  `flutter3d_hardware` `^0.7.0`. An application that reached `flutter3d` only
  because this package brought it has to name it itself. The tests run under
  `dart test`. The archive carries `skills/flutter3d-particles-one-draw-call/`
  for a coding agent, installed with `dart run skills@ get`.

## 0.6.0

* **Floors, and no code.** One pool, one draw call, whatever is in it — byte for
  byte 0.5.0's. `flutter3d` and `flutter3d_hardware` are now floored at
  `^0.6.0`, which is the pair this package's single batch was compiled against.

## 0.5.0

**Breaking.** An ease carries its curve.

* **`KeyEase` is a value class holding the shape it applies.** Opening the list
  alone would have been useless — `easeShape` would have had no branch for a
  game's own ease. A game writes `const KeyEase('bounce', _bounce)` and every
  curve and gradient samples it without this package having heard of it.

## 0.4.0

* No changes of its own; the version moves with the workspace, whose sibling
  constraints name a single release. The README's closing section now says
  what the engine around this package is.

## 0.3.0

* No changes of its own. The workspace is released as a set, in the order
  `ARCHITECTURE.md` §16 gives, so this package's version moves with the rest
  and its constraints on its siblings move with it.

## 0.2.0

* A pool, emitters, modifiers and a contributor that draws every live particle
  in one instanced call, on any backend the engine has.
* A particle can be a light source and can carry a texture.
