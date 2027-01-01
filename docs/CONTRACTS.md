# The units contract

Every number the engine takes or gives has a unit, and in 1.0 it is the same
unit everywhere. This page is that promise. A public member whose unit is
not the one below says so in its name (`fieldOfViewDegrees` would, `fieldOfView` does not
need to) and in its doc comment, and a format that stores numbers refers to
this page rather than restating it.

It was item 29 of `tasks/1.0-scope-additions.md`, and §D.4 and §E.4 of
`tasks/1.0-api-review.md` apply it; `migrate` carries user code along. Where
the 1.0 API still falls short of a rule below, the rule says so rather than
pretending otherwise.

## Space

- **Lengths are metres.** A unit cube is one metre on a side, gravity is
  9.81 m/s², and a character is about 1.8 tall.
- **Y is up.** Gravity points down negative Y.
- **The frame is right-handed.** With X to the right and Y up, positive Z
  points towards the viewer, and a camera with no rotation looks down
  negative Z. glTF uses the same frame, so an imported model needs no
  conversion.
- **A front face winds counter-clockwise.** Seen from the side it faces, a
  triangle's corners go counter-clockwise, as in glTF, and back-face culling
  discards the rest. Every built-in shape is held to it by its signed
  volume ("winding is consistent and outward" in `flutter3d_core`'s
  `geometry_test.dart`).
- **A transform with a negative determinant flips the winding.** A mirror
  turns every triangle over on screen, so the renderer sets the clockwise
  front face for a node whose scene matrix mirrors
  (`MeshNode.isSceneMirrored`), and a mirrored copy shows the faces its
  original shows. `mirrored_tangent_test.dart` in `flutter3d_cpu` draws a
  node scaled by -1 in X against the same data mirrored on the CPU, and
  `occlusion_test.dart` in `flutter3d_core` holds the occlusion buffer to
  the same rule.
- **Angles are radians.** A field of view is `fieldOfView`, the vertical angle, in
  radians. A rotation is a quaternion or radians about an axis; there are no
  degrees in a signature. A widget that shows an angle to a person converts
  at the widget.
- **World positions are `WorldPosition`.** Three doubles, from
  `flutter3d_foundation`, because a position is the one quantity that grows
  with the level and float32 runs out of millimetres about ten kilometres
  from the origin. Local positions, directions, velocities, mesh vertices
  and anything in a GPU buffer stay `vector_math`'s float32 `Vector3`. The
  crossing is always relative to an origin someone names (the camera, a
  chunk): `WorldPosition.relativeTo` subtracts in doubles, and
  `toVector3Relative` beside it narrows the small difference.
  **Which signatures carry it.** What a level, a save or a network message
  holds a place in is a `WorldPosition`: `Brush.center`,
  `EntityDef.position`, `LevelLight.position`, `Heightfield.origin`,
  `PlayerStart.position`, `PrefabInstance.create`'s `at`, the editor's
  `ImportRequest.at` and `AssetPlacement.at`, and the loop's and the
  physics world's `origin` (`EngineLoop.origin`, `CollisionWorld.origin`,
  `WorldOrigin.at`, `EcsWorld.publishedPositions`, `HeadlessRun.position`
  and `eye`, `PublishedActor.origin`, the probe regions). Everything a level
  is *built into* at load, and everything that moves while the simulation
  runs, is float32 `Vector3` relative to the floating origin, for all of
  1.x: a brush's `min`, `max` and `halfExtents` (relative to
  `WorldPosition.origin`, the frame a level's geometry, nav meshes and
  visibility cells are built in), a prefab instance's expanded parts, the
  heights a `Heightfield` answers, a scene node's position, a collider's and
  a body's position, an actor's, a mechanism's and a fixture's, a nav query's
  points, a ray's origin, the editor's gizmo and picking vectors
  (`Editing.where`, `Handle`, `ListedPiece.at`), a lightmap's texels, the
  points of a `LineSetNode` and of `ModelLines`. A size
  or an extent (`Brush.size`, a fixture's `size`) and a direction
  (`LevelLight.direction`) are not positions and stay `Vector3` wherever
  they are: they do not grow with the distance from the origin. A doubles
  entry point for a runtime position arrives beside the float32 one as a
  new member, not as a change of type. The runtime positions count as the
  local positions above, and they stay exact only as far as the origin
  follows the camera.
  **It does by default:** `Flutter3dView` moves the loop's origin to the
  camera, rounded to whole metres, whenever the camera is more than
  `LoopSettings.originShift` from it (1000 m unless set; `null` turns it
  off). Within
  that kilometre float32 places a point to about a tenth of a millimetre.
  The shift happens between steps, so a recording replays it only when
  the run makes the same move itself.
  **The crossing names its origin.** A `WorldPosition` becomes a `Vector3`
  only through `toVector3Relative(origin)`, with the origin of the frame the
  vector is for: a collider or a body takes the collision world's `origin`
  (`brush.center.toVector3Relative(world.origin)`, which is what
  `Level.addTo` does), the level's own geometry and its bakes take
  `WorldPosition.origin`, and the view takes `Scene.origin` through
  `Scene.toScene`. A result comes back with `toWorldPosition(origin:)`. A
  level's places are immutable: an editor or a tool that moves one puts a
  new row in the list (`Editing.moveSelectedTo`, `Brush.fromJson` of the
  row with a new `at`).
  **The precision a twin gets: ± 0.02 mm at 5 km from the site origin,
  physics in float32 relative to the shifted origin.** A crate dropped
  until it rests, beside a bob on a hinge in the C core or a crate sliding
  to a stop in the Dart one (which has no joints), stepped for ten seconds
  at 60 Hz 5 km out along each axis and along all three, stays within
  0.02 mm of the same scene stepped at the origin in both physics cores,
  the Dart one under both profiles (measured: 0.006 mm in the C core,
  0.0004 mm in the Dart one). `far_origin_test.dart` in
  `flutter3d_physics_native` and `far_origin_physics_test.dart` in
  `flutter3d_sim` hold that bound. It assumes the scene is placed relative
  to the shifted origin, through `toVector3Relative`. A body placed in
  float32 at 5 km before the origin moved keeps the rounding it was placed
  with, up to a quarter of a millimetre, and a hinge's swing drifts by it:
  within 4 mm after ten seconds. A scene a kilometre from the shifted
  origin, as when the camera watches it from that far, stays within 2 mm
  over five seconds.
  Without the shift the same scene at 5 km is out by up to 41 mm.
- **A matrix is `vector_math`'s float32 `Matrix4`.** It is what a node's
  local and scene matrices, a camera's view and projection and every GPU
  upload take, and it stays: a double-precision matrix would change every
  signature that names one. `package:flutter/widgets.dart` exports
  another class of the same name, `vector_math_64`'s. The `flutter3d`
  facade exports the engine's, with `Aabb3`, `Frustum` and the vectors, so
  a file that imports both writes `hide Matrix4` on the Flutter import
  (`flutter3d_lints`'s `hide_flutter_matrix4` offers it) and crosses with
  `toFlutter()` and `toEngine()` where a widget's `Transform` meets a node.

- **A point cloud, an authored link and a streamed cell are placed by
  `WorldPosition`.** A `PointCloud`'s positions are float32 relative to
  `PointCloud.origin`, a `WorldPosition`. An authored navigation link
  (`nav_link`) holds its ends as `WorldPosition`s in the level, and the bake
  places them float32 relative to the level's origin, as brushes are
  rasterised. A streamed world's cells are keyed by integers measured in
  doubles from the grid's origin (`WorldCellGrid`), so a cell edge far from the
  origin is still exact.
- **A section plane keeps the half its normal faces** (n·p + d ≥ 0).
  `flutter3d_viewer_kit`'s `ViewSections` and the renderer's
  `ClippingSettings` share that convention, so `ViewSections.allPlanes` is
  handed over unchanged.

### Who owns a vector

`Vector3`, `Quaternion`, `Matrix4` and the rest of `vector_math` are
mutable, so every signature that hands one over also says who may write
into it. There are four cases, and the shape of the member says which
one applies:

- **A public `final` field is the owner's live state.** `RigidBody.velocity`,
  `Collider.position`, `CharacterController.position`: writing into one
  changes the object, and that is what the field is for.
- **A getter and an `…Of` query answer a copy the caller owns.**
  `RigidBody.position`, `RigidBody.orientation`, `PhotoCamera.eye`,
  `Actor.position`, `NativeWorld.velocityOf(body)`: writing into the answer
  changes nothing but the answer, and keeping it keeps a snapshot, not a
  view. A getter that reads per body on the engine's own inner loops has
  the live field beside it to read instead (`body.collider.position`).
- **A method's or a setter's vector parameter is read, never kept.** The
  callee copies what it wants to keep, into a field it owns (`setFrom`) or
  as a `clone()`, so a caller can pass the same scratch vector to every
  call.
- **A value type takes ownership of the vectors its constructor is
  given.** `RayQuery(this.origin)`, `ContactEvent(point: …)`,
  `const NativeHit(…)` keep the vectors they were built with rather than
  copies, so they stay `const` and read as declared; the caller hands the
  vector over and does not mutate it afterwards. A caller that means to
  keep writing into one passes a `clone()`.

The structure rule `a getter hands out a copy of a vector, and a parameter
is not kept` holds the first three, and holds this section to naming all
four. A vector the object keeps current itself is a field
(`CollisionBox.boundsHalfExtents`, `AudioListener.right`, `Runner.shove`,
`PosedMesh.bounds`). A cache refreshed when it is read cannot be one,
because reading a field runs no code: `SceneNode.sceneMatrix`, the other
scene-graph matrices and bounds, and `MorphState.growth` stay getters whose
docs say "live: the object's own cache, read-only by contract", and the
rule's exemption table names each with what the read refreshes. The table
also names the one `const` constructor that keeps its vector through its
initializer list. Assigning what a `MeshNode` draws (`mesh`, `skeleton`,
`morph`, `skinReach`), or writing a weight on its morph, invalidates its
bounds and every box derived from them; nobody calls `markBoundsDirty` for
that.

### Three spaces

A position is in one of three spaces, and a signature that takes or gives
one says which, in its parameter's name or its doc.

- **World space** is the level's own frame, in `WorldPosition`'s doubles. It
  does not move when the camera does, and it is what a save, a level file
  and a network message hold a place in: the level types' places listed
  under **World positions are `WorldPosition`**. A gameplay rule reads them
  there and runs, like physics, in float32 relative to the floating origin.
- **Scene space** is float32, relative to `Scene.origin`: the space every
  node's `sceneMatrix` is in, the camera's view is built in, and the GPU
  draws in. `Scene.toScene(position)` takes a world position there,
  subtracting in doubles first, and `Scene.toWorld` brings a point back;
  `Scene.shiftOrigin` moves the origin and everything in scene space with
  it. The renderer's extension API is in scene space throughout:
  `PassContributor.boundsFor`, `SceneEncodeRequest`'s
  `cameraPosition` and `viewProjection`, `ContributorFrame.viewProjection`
  (whose `origin` names the scene's), `ContributorLights.bind`, `DebugDraw`'s
  lines, `MeshOverlay`, and the particles' bursts and emissions
  (`ParticleSystem.burst`, `ParticleEffects.burst`, `PlacedEvent.at`).
- **Local space** is a node's own frame, relative to its parent's
  transform: a node's position, a mesh's vertices, an `InstancedMeshNode`'s
  instance transforms. A node at the root with no transform of its own has
  local space equal to scene space.

**A name says its space.** A member named `world…` takes or answers a
`WorldPosition` or a `WorldRay` (`SceneNode.worldPosition`,
`setWorldPosition`, `DebugDraw.addWorldLine`, `Raycaster.worldRayIn`). A
scene node's matrices and bounds are in scene space and named so:
`sceneMatrix`, `inverseSceneMatrix`, `readScenePosition`, `matrixVersion`,
and on a mesh `sceneBounds`, `sceneBoundsCenter`, `sceneBoundsRadius`,
`sceneNormalMatrix` and `isSceneMirrored`. A pose's joint matrices are in
the model's space, `AnimationPose.modelMatrices`. The structure rule `a
member named world answers a WorldPosition` holds every published snapshot
to it.

**Where a person places something in the world, there is a world entry
point** beside the scene-space one, and it converts through
`Scene.toScene`, never by narrowing the doubles first:
`DebugDraw.addWorldLine` (measured from `DebugDraw.origin`, which the
renderer sets to the drawn scene's origin each frame),
`ParticleSystem.burstInWorld`, `emitInWorld` and `emitTimedInWorld`, and
`ParticleEffects.burstInWorld` and `emitInWorld`. The renderer's own
internals (its passes, its buffers, the frame graph) stay in scene space
and do not take a `WorldPosition`.

## Time

- **Seconds, as a `double`, in the simulation.** A step's `dt`, a cooldown,
  an animation's length and a replay's timestamps are seconds. A `double`
  that holds a time says so in its name: `…Seconds`, or `dt`, `seconds` or
  `timeSeconds`. A value a step reads as data (a `…Def`, a `…Rule`, a bus
  effect, a brain) keeps its time this way.
- **A setting or a widget takes time as a `Duration`**, as does a clock the
  platform owns (an animation controller, a vsync timestamp, a frame-time
  budget the renderer measures against the wall clock). A `Duration` needs
  no suffix. The class that reads it converts once, where the value comes
  in, and nothing a step runs reads one: `RunnerSettings.coyote` is a
  `Duration`, and the runner holds it as seconds from its constructor on.
  What a document or a tape writes stays as it is, and its reader converts.
- **An animation fade is a `Duration` named `fade`.** `AnimationGoal.fadeTo`,
  `AnimationGraphLayer.fadeTo`, `AnimationLayer.fadeTo` and
  `AnimationTransition.fade` all take one. An animation graph file keeps
  the crossfade in seconds under `duration`, and its reader converts.
- **One verb per clock.** `step(dt)` is the fixed simulation step (or one
  step of a session that steps), `update(dt)` the variable frame, and
  `advance(seconds)` playback: an animation, a sequence or a manual time
  source moved along its own timeline. `tick` is none of them. A number
  called `step` is an `int`, a count of steps; a span is `dt`, and an
  increment has a name of its own (`growth`). The structure
  rules `time is stepped, updated or advanced, and a double time says
  seconds` and `a setting or a widget takes time as a Duration` hold these
  over every published snapshot, and read a field's doc as well as its name.
- **A measurement may be integral microseconds; a budget is a `Duration`.**
  What the engine reports having measured (a pass's GPU time, a frame's CPU
  time) may be an `int` of microseconds named `…Micros`, while a budget or a
  threshold a caller sets (`AdaptiveQualitySettings.budget`,
  `RenderSettings.frameWorkBudget`) is a `Duration`.
- **A step is counted, not timed.** Code that has to be repeatable reads the
  step number and the fixed `dt`, never a clock.
- **How many steps a frame brings is the loop's `TimeSource`'s answer**:
  real time, real time scaled by a factor, a log's timestamps, or a manual
  clock moved by hand. It changes how often the world steps, never `dt`.
- **`EngineLoop.timeScale` and the clock's own scale multiply.** A frame
  runs `time`'s seconds × `timeScale`; `timeScale` and a `VirtualTime`
  that is `time` are journalled (`LoopTimeScale`, `LoopVirtualTime`),
  `TimeSource.scaled` is not; all of them pace the run and none changes
  the step.
- **Markers are pushed.** `AnimationPlayer.onMarker` and
  `AnimationGraph.onMarker` tell each marker in clip order, once per pass
  of the playhead, including a loop's wrap and both legs of a ping-pong.
  A marker on a step's boundary belongs to the step that starts on it.
  Seeking, playing a clip and restoring a graph pass none. During a
  crossfade only the clip or state being entered is heard.
- **State from outside enters as input, on a live step.**
  `InputState.feedExternal` puts an `ExternalStateInput` (a sensor's
  reading, a log's line, a headset's pose) on the next step's input and its
  tape. While the input is muted, which it is while a timeline replays,
  scrubs or bisects a tape, a reading fed is dropped, not held: one that
  landed then would be written into the past. A source whose readings
  arrive on their own clock queues them and drains the queue into
  `feedExternal` from `EngineLoop.onStepInput`, which runs at the start of
  every live step and never during a replay, so each reading reaches the
  first live step after it arrived.
- **A tape records the input its step reads.** A game built on
  `HasFixedStep` that records runs overrides `createEngineLoop` to put the
  loop over the input state its step reads; a tape over the mixin's
  default input records nothing.

- **A run's new parts keep their run.** A spring chain (`SpringBoneGoal`)
  moves only on its graph's steps, using sums, products and square roots,
  and the graph's snapshot carries every bone end, so a run restored from
  a snapshot swings on identically. Contact sounds are a function of the
  contact events and the steps before them: `ContactSounds` draws no
  randomness and its table's sounds carry no `rateVariance`, so a replayed
  tape plays the same cues. A rule document's states (`RuleStates`) are
  part of the snapshot, and an acknowledgement is input, so a rewind or a
  replay raises and lowers the same rules at the same steps. A streamed
  cell's run state crosses its unload through the snapshot
  (`CellRunState`), so a save, a rewind or a replay covers cells that are
  not loaded.
- **Animated grain is a function of `Renderer.frameIndex` and the
  pixel**, so a frame renders the same on every run.

## Mass and force

SI throughout: kilograms, newtons, newton-seconds for an impulse, pascals
for pressure, kilograms per cubic metre for density. A world's gravity, air
and sea are read from the world, not written as literals (the structure rule
`a world's gravity, air and sea are read from the world` holds that).

**Friction is one coefficient.** A body has a single μ, not a static and a
kinetic one: the solver limits a sliding contact's tangential impulse to μ
times its normal impulse, and a body at rest is held by the same μ. Two
bodies meeting take the geometric mean of their two μ and the larger of
their two restitutions, in the reference `Dynamics` and in the C core alike,
unless the material catalogue holds a measured pair for their materials
(`MaterialCatalog.contact`). A material's static and kinetic coefficients
are both kept in its entry, and the kinetic one is the μ (`MechanicalProperties.friction`).

**A pair combines friction and restitution by the `CombineRule` a side
names**: one over none, the later in `CombineRule.values` of two. With none
named it combines as above (the geometric mean of μ and the larger e
between bodies, the body's own numbers against the level), so a world
naming no rule keeps every digest. Rules are set-up state and are not
saved.

**`RigidBody.isKinematic` switches a body between pushed and driven.** Made
kinematic it stops (both velocities zeroed, gathered pushes dropped);
released, it keeps the velocity it was driven at. Both backends keep this
rule, and a save carries the switch only while it is on.

**A world's four queries take one `QueryFilter`** beside their own
parameters and meet what both allow: masks together, neither ignored
collider, both predicates. A ray, a sweep and a depenetration meet only
what blocks and an overlap meets triggers too, unless the filter's
`triggers` says otherwise. `JointPhysics.setMotor` refuses by default; a
backend lists what it drives in `motorTypes`.

### World properties

What a world is made of is one value, `WorldProperties` in
`flutter3d_matter`, held by the world (`CollisionWorld.properties`) and
read there by everything in it. The engine's defaults are written once, in
`standard_world.dart`; **a game sets its own world where it stages it** (the
platformer's gravity is 24 m/s², the racing game's 20), and a level's
`world` block overrides any of it on top, field by field.

| Property | Unit | Default | Who reads it | How a level overrides it |
| --- | --- | --- | --- | --- |
| `gravity` | m/s², a vector | 9.81 down y (`standardGravity`) | rigid dynamics (both backends), characters (`MovementSettings.gravity` when null), navigation's jump arcs, particles (`ParticleGravity()`), cloth, liquids, debris, ragdolls, a car's tyre grip (μ·g), a swimmer's buoyancy, weirs and depths | `"world": {"gravity": [x, y, z]}`; a single number is m/s² down y, as the scalar `"gravity"` of level format 3 was |
| `airTemperature` | K | 293.15 (`standardAirTemperature`) | the air's density, the speed of sound, heat (what a pool fills at, what cools a body) | `"airTemperature": 253.15` |
| `airPressure` | Pa | 101 325 (`standardAtmosphere`) | the air's density, a depth gauge, a lung | `"airPressure": 70000` |
| `airDensity` | kg/m³ | derived: ρ = p M / R T, 1.204 at the defaults (`airDensityAt`) | drag and lift on bodies, cloth, embers, a car's air drag | `"airDensity": 0.02`, only to override the derivation |
| `wind` | m/s, a vector | none | bodies' drag, cloth, particles, smoke and fire | `"wind": [3, 0, 0]` |
| `medium` | a material's id | `f3d.air` | what a body moving through the world is dragged and lifted by (`mediumDensity`) | `"medium": "f3d.seawater"`; a medium no installed plugin declares refuses the level, naming the plugin |
| speed of sound | m/s | derived: 343 at 293.15 K, as √T (`speedOfSoundAt`) | a listener's Doppler shift | through `airTemperature` |

A world's properties are part of the simulation: the dynamics' saved state
carries them, so a rewind puts back the world a snapshot was taken under,
and a change mid-run replays the same.

**How often a world is stepped is not one of its properties.** The step
rate is the loop's: `WorldTiming` (60 steps a second, `standardStepRate`,
unless a game says otherwise) in `flutter3d_sim`, journalled like any
change to the simulation. A world carried a `stepRate` until 1.0.0-rc.1
that nothing read; a document that still has the key reads, the key passed
over.

### Physical materials

A substance's properties are one entry, `PhysicalMaterial`, in the engine's
`MaterialCatalog` (`flutter3d_matter`), by an id namespaced as a format's
is: `f3d.<name>` for the engine's own (`Materials`), `<namespace>.<name>` for
a plugin's, added through `host.registry<MaterialCatalog>()` or a data
plugin's `physicalMaterials` list (and `materialPairs`; its `materials`
is the material language's shaders). Everything that needs a substance — a liquid's
preset, the core's heat presets, a world's medium, a collider's material —
is a view of an entry, and the C core reads the built-ins from a header
generated from the catalogue. Numbers are quoted at 20 °C and one standard
atmosphere unless an entry's `temperature` and `pressure` say otherwise, and
each group names its `source`.

| Group | Property | Unit |
| --- | --- | --- |
| `mechanical` | `density` (bulk, for a granular material) | kg/m³ |
| | `youngsModulus`, `yieldStrength`, `tensileStrength`, `hardness` | Pa |
| | `poissonRatio` | none |
| | `staticFriction`, `kineticFriction` (against itself; the kinetic is the μ), `restitution`, `rollingResistance` | none |
| `fluid` | `viscosity` (dynamic) | Pa·s |
| | `surfaceTension` | N/m |
| | `bulkModulus` | Pa |
| `thermal` | `specificHeat` | J/(kg·K) |
| | `conductivity` | W/(m·K) |
| | `volumetricExpansion` | 1/K |
| | `meltingPoint`, `boilingPoint`, `ignitionTemperature`, `autoignitionTemperature` | K |
| | `latentHeatOfFusion`, `latentHeatOfVaporization`, `heatOfCombustion` | J/kg |
| | `emissivity`, `radiantFraction` | none, 0–1 |
| `acoustic` | `absorption`, per octave band 125–4000 Hz | none, 0–1 |
| | `speedOfSound` | m/s |
| | `impedance` | Pa·s/m (rayl) |
| `optical` | `refractiveIndex` (n_D), `abbeNumber` | none |
| | `absorption`, linear red, green, blue | 1/m |
| | `metalReflectance` (F0), linear red, green, blue; `roughnessMin`, `roughnessMax` | none, 0–1 |
| `electrical` | `resistivity` | Ω·m |

A pair of materials may be measured as a pair (`MaterialPair`: friction,
restitution, rolling resistance, and a liquid's contact angle on a solid in
radians), which wins over the rule above. A material is written to a file in
the envelope as `f3d.physicalMaterial`, version 1, its unknown keys kept, so
a level or a `.f3d` section can hold one; a data plugin's `physicalMaterials`
list holds the same body without the envelope.

## Colour

- **Linear unless the name says sRGB.** The engine's colour type is
  `LinearColor` from `flutter3d_foundation`: red, green, blue and alpha in
  linear light, unclamped above 1 for emissive and HDR values, with straight
  (not premultiplied) alpha.
- **sRGB is an encoding, applied at the edges.** A colour a person picked,
  a hex code or a texture marked sRGB is decoded with the exact sRGB transfer
  function (`LinearColor.fromSrgb`); the frame is encoded once, at the end.
  A parameter that takes sRGB values says `srgb` in its name.
- **A colour slot (base colour, emissive) works in linear light**: it
  decodes a texture from sRGB unless the texture's `TextureColorSpace` is
  linear — recorded by its upload (`colorSpace:`) or
  `TextureColorSpace.assign`, linear by itself for a KTX2 of floats and for
  a format whose sampler decodes sRGB — and reads that one as it stands. A
  texture nothing assigned is sRGB.
- **Flutter's `Color` appears only in widgets.** `flutter3d` converts it with
  `color.toLinear()` and back with `linearColor.toColor()`.
- **A colour in a signature is a `LinearColor`, not a vector.** A level's
  fog and light colours, an effect's colours, a gradient's keys, a black
  body's colour, a sky preset's colours, a ring's outline and the blend
  constant all take or answer one. A colour shown to a person is an
  `SrgbColor` (`LinearColor.toSrgb`), with value equality and `toLinear`.
  A live particle still writes its `Vector4` in place, and the software
  backend's and the modeller core's colours are still vectors until they
  move.

## Light

Photometric units, so a scene lit from a datasheet or a physically based
renderer looks the same here.

- **A directional light is in lux** (lumens per square metre at the surface
  it falls on): about 100 000 for direct sun, 1 000 to 10 000 for an overcast
  day.
- **A point, spot or area light is in candela** (lumens per steradian): about
  100 for a 1 200 lm bulb. An area light's is its intensity along its normal.
- **Lumens are allowed as a constructor**, converted to candela once: a point
  light's candela is its lumens over 4π, a spot light's over the solid angle
  of its cone, and an area light's over π, because a flat Lambertian emitter
  of normal intensity I sends πI lumens into its hemisphere.
- **A literal below 50 passed to a light's `intensity` is flagged** (the
  structure rule `a light's intensity is lux or candela, not the pre-1.0
  unit`): it is almost always a pre-1.0 number. A light meant to be that dim
  says its unit in a comment on the line.
- **Ambient light is in lux**, the illuminance it puts on a surface from every
  side: `Scene.ambientIntensity`, `Atmosphere.ambientIntensity`.
- **A sky's sun disc is in lux** (`SkySettings.sunIntensity`), as
  `Atmosphere.sunIntensity` and a directional light are: the disc shows the
  luminance a white surface in that light would, `E/π` nits.
- **A physical sky's sunlight is in lux** (`PhysicalSky.sunIlluminance`), and
  the sky it draws is luminance: lux times a scattering coefficient per metre
  times a phase function per steradian is nits. (Before 1.0-rc.1 it was
  drawn π too dark; `PhysicalSky.illuminanceLux`, its meter, read the same
  before and after.) The disc is the sun's angular radius, 0.2666°, the one
  the soft shadows use (`ShadowSettings.sunAngularRadius`).
- **Emissive is in nits** (cd/m²): `RenderMaterial.emissiveStrength` is the
  luminance an emissive of white shines at, and a colour at its share. A file's
  strength (glTF's `KHR_materials_emissive_strength`, a `.fmat`, a level) is a
  plain multiple and is converted where the material is made.
- **A reflection probe's `intensity` is a ratio**, the light it measured times
  it, and so has no unit.
- **Exposure is a linear factor; EV100 is the camera's.** What turns those
  absolute values into an image is a photographic exposure, and that is
  `PhysicalCamera`: an aperture, a shutter and a sensitivity, whose `ev100`
  is the exposure value in stops at ISO 100 and whose `exposure` is the
  linear factor it makes. `RenderSettings.exposure` (default
  `RenderSettings.defaultExposure`, 1.6, the reference camera's: f/4, 1/60 s,
  ISO 100, about EV 9.9), `CameraViewSettings.exposure`, and the
  `exposure` that `FrameResult` and `PhotoCaptureReport` report, are that
  factor, never an EV100. A number written as one (`exposure: 12` for an
  overcast EV 12) is a factor of twelve and a white frame. To expose for a
  camera, hand its factor over:
  `settings.copyWith(exposure: PhysicalCamera.atEv100(12).exposure)`, or
  `PhysicalCamera.ev100ForExposure(x)` for the EV100 a factor stands for.
  **One exposure per picture.** A frame is exposed at `RenderSettings.camera`'s
  factor when it has a camera (and `physicalCamera` is on), and at
  `RenderSettings.exposure` when it has none, never at the product of both
  (`RenderSettings.cameraExposure`). A texture view is exposed at its own
  `CameraViewSettings.exposure` when it sets one, and otherwise as a frame
  drawn with its settings, or the frame's, would be, so a monitor or a
  mirror shows the scene as bright as the screen does.
  `FrameResult.ev100` reports in EV100. The renderer's own scale, in which
  shaders work, is not an API value anywhere but one: a stage that adds
  light to `hdr_color` reads it as `FrameContext.nitsPerHdrUnit` ("Frame
  resources a stage reads" below).

Before 1.0, light intensity was in an engine unit where 1.0 was
1843.2 cd/m² of luminance and π times that in lux. (The reference camera
draws 1843.2 cd/m² at 1.6, past white; its white is 1152 cd/m².) A pre-1.0 light, ambient or
sun-disc number times `LightNode.legacyUnit` (about 5 790.6), and a pre-1.0
emissive strength times `RenderMaterial.defaultEmissiveStrength` (1 843.2), is the same light
now, so a picture does not change when a project moves. A level of format 5
writes its lights in candela, and its sun in lux; the lift from format 4
multiplies by that unit, and a light that never named its strength keeps
meaning the same one. **A light given no intensity is the sun or a bulb**,
the same on `LightNode` and `Light3D` (`LightNode.defaultIntensityFor`): a
directional light, `Light3D.sun()` among them, is 15 000 lux
(`LightNode.sunIlluminance`), and a point, spot or area light, as
`Light3D.lamp()`, an 800-lumen bulb (`LightNode.lampLumens`) over the solid
angle it covers, about 63.7 cd for a point. `LightNode.legacyUnit` is a
conversion factor and nobody's default.

- **Specular anti-aliasing is on by default.**
  `RenderSettings.specularAntiAliasing` widens the metal-rough lobe by the
  screen-space variance of the interpolated normal; a surface whose normal
  does not turn across a pixel draws the same bits either way.
- **A turned environment.** `Scene.environmentRotation` turns the scene's
  own environment about +Y (positive carries +Z towards +X) and
  `environmentIntensity` scales its share over `ambientIntensity`; neither
  applies to a reflection probe. The turn travels as the fraction of
  `FragInfo.frame_params.w`, so a stage reads the levels as
  `floor(frame_params.w)`.
- **Display-referred surfaces.** A material with `displayReferred`
  reaches the screen past the exposure, the tone curve and the grade. It
  is drawn after the scene against the scene's depth and laid over the
  finished picture, premultiplied over, encoded to sRGB and nothing else.
  It adds nothing to the bloom or the exposure meter. A frame that holds
  one draws one sample a pixel and says so in
  `FrameResult.antiAliasing.msaaDeclined`. `PhotoAlpha.glow` keeps a
  cut-out's alpha and raises it to the brightest channel where light lies
  over the transparent background.
- **The models beyond `LightingModel.builtIn`** (subsurface, cloth, hair,
  terrainLayers, grass, and the shadow catcher) are read by name in any
  document. The five D49 and D50 add carry their numbers in a slot-table
  block of their own (D21) and are each an optional shader need: a project
  lists `shaders: [cloth]` (and so on) to carry them.

## Sound

- **A gain is a linear amplitude factor.** `gain` (`SoundDef.gain`,
  `VoiceStart.gain`, `BusMix.gain`, `AudioEmitter.audibleGain`) and a
  bus's `volume` (`Mixer.setVolume`, `BlendedLoop.update(volume:)`)
  multiply the samples: 1 leaves a sound as recorded, 0 is silence, and
  0.5 is half the amplitude, about −6 dB, not half the power. A volume is
  the player's slider, clamped to `[0, 1]`; a gain may exceed one. A
  slider that should feel even to the ear maps its position through
  `decibelsToGain` itself.
- **A level in decibels says so in its name**: `…Decibels`
  (`DuckRule.depthDecibels`, `thresholdDecibels`, `silenceDecibels`), and
  `decibelsToGain` and `gainToDecibels` convert, 20·log10 of the
  amplitude. No name spells it `Db`. The rule `a gain is linear, and a
  level in decibels says Decibels` reads every snapshot for the spelling
  and every doc that says decibels for the name.
- **`rate` is a playback-speed ratio**, 1 the file's own speed, 2 an
  octave up and twice as fast; it is not a pitch shift that keeps the
  length. A doppler shift is a factor on it.
- **`pan` is −1 (hard left) through 0 to 1 (hard right)**, played by an
  equal-power law (`EqualPowerPanner.gains`).
- **`muffle` is a fraction from 0 (clear) to 1 (heard through a wall)**,
  which a backend that filters turns into a low-pass cutoff in hertz
  (`…Hz`) and one that cannot ignores.
- **Distances are metres**, as everywhere (`Attenuation.reference` and
  `maximum`), and an attenuation curve answers a linear gain.
- **`priority` is an `int` ordering**, larger first, that only breaks ties
  when there are more sounds than voices.
- **Time is seconds or a `Duration`** under the rules of "Time" above: a
  mixer's `update(dt)` takes the seconds that passed.

- **SoLoud mixes the bus tree itself** and plays `ReverbEffect` on
  SoLoud's freeverb: one send per voice on native platforms; on the web,
  one freeverb over the whole output at the strongest send. A voice
  already playing when the first reverb appears plays dry until it
  restarts.

## Files

A format that stores numbers stores them in these units and says so: an
imported asset carries a `units` header, and the format envelope (§D.1 of
the review) names the version of this contract it was written against. A
reader that meets another unit converts at the reader, never in the engine.

- **`when:` in pipeline documents.** A node of an `f3d.pipeline` and an
  entry of its `offWhen` hold for a frame whose facts match every key of
  their `when` (`tier`, `backend`, `view`, `eye`); a key a reader does not
  know makes the condition not hold and is kept through a save. Both are
  optional fields of version 2, which a 1.0 reader keeps as unknown and
  writes back. A conditional node that runs per view runs for the views
  its condition holds for and draws nothing for the others.

### The envelope

Every JSON document the engine writes as a file of its own, one a person, a
tool or a later build may open, starts with the same four keys:

```json
{"format": "f3d.level", "version": 3, "requires": [], "generator": "flutter3d"}
```

That covers the levels, saves, runs and tapes, materials, effects, plugins,
settings and action maps, the save-slot index, the cloud-save state and the
telemetry answer, a voxel world, a best run, `convert --report` and
`--json`, and the build's own caches. Three kinds of JSON are not files of
their own and do not carry it:

- **A document inside another**, which the outer one versions: a save's
  `run`, a level's entities, a project's manifest inside `.f3dproj`. A
  nested document that can also stand alone (a voxel world, an input tape)
  carries the envelope in both places.
- **Wire messages**: MCP tool answers and VM service extension answers are
  versioned by their server's schema version and snapshotted (below), not
  by an envelope. Network messages are versioned by the protocol a
  `PeerRoom` hello names (3.x), not by an envelope; see "The network wire"
  below.
- **A binary or non-JSON file**, whose envelope is its own magic and version
  word: `.f3d`, `.f3dproj`, `.f3dsplat`, `.f3dtrace`, the F3SB shader bundle,
  a lightmap, and the material language's optional `f3dmat <N>` line.
  `FormatSpec.enveloped` is false for these.

A build's cache (`f3d.assetCache`, `f3d.materialCache`) carries the envelope
too, but a cache from any other layout reads as empty and is rebuilt: for a
cache that is the safe answer, and the one place a version is matched
exactly.

`format` is what the document is (`f3d.<kind>` for the engine's formats,
`<namespace>.<kind>` for a plugin's). `version` is that format's own number,
not the engine's. `requires` names what a reader has to understand to open
the document at all, a plugin's component namespace for example, so an older
reader refuses instead of dropping it. **An engine feature in `requires` is
`f3d.<kind>.<feature>`** (`FormatSpec.requirement`), a vocabulary the engine
reserves: a key a 1.x minor adds to an engine format whose loss would draw
or play the document wrong is written with one, only when the document uses
it, and the format is not bumped, so an older reader refuses that one
document with 'update flutter3d' and opens every other. 1.0 has three:
`f3d.level.heightfield` (a level with ground), `f3d.pipeline.when` (a
pipeline with a node's `when` or an `offWhen` list) and
`f3d.inputTape.externalInputs`, read as the older `externalInputs` a tape is
still written with. An effect's sub-emitters predate the rule and bump
f3dfx to 3. A save (`f3d.save`) requires the
namespace of every plugin whose snapshot part or component it holds, and
the engine restoring it answers that from the plugins it has installed,
refusing with their names where one is missing (`Snapshot.requires`).
Every path that builds a save from another keeps its `requires`; a run's
state taken out of one part (`GenrePlugin.runStateOf`) requires nothing,
since the loop's capture names the plugins of every part. A save written
without `requires`, by an rc build, restores as it is. A recorded run is
replayed only on the simulation it names, plugins and subsystems included:
`InputTapePlayback` checks the full `simulationVersion` itself and refuses
another with a `ReplayException`.
A material naming a plugin's lighting model requires that plugin: a
`.fmat` lists its namespace in `requires`, a `.f3d` names the model in the
plugin's namespace (`acme_ink.Ink`) in its `materialLighting` record, a
`.f3dproj` names it the same way in a material's `lightingModel`, and a
reader whose lighting models hold none of the plugin's refuses any of the
three, naming it, rather than drawing the material with another model.
`generator` is who wrote it. YAML
configuration says the same with `format: 1`.

The rules a reader keeps:

- **A 1.x engine reads every 1.x file.** Older versions are lifted through a
  chain of migrations, one step per version, and each version has a fixture
  the structure check counts.
- **A newer file is refused with a sentence** naming both versions. It is
  never read halfway, and a reader never answers null for it.
- **A number a reader takes from a document is a finite whole number**
  where it counts something (`FormatSpec.wholeNumber`): `{"version": 1e999}`
  is refused with the format's own exception, never an `UnsupportedError`.
- **Unknown keys are kept.** A document opened and saved by an earlier minor
  keeps what a later one added: every top-level key, and every key inside
  the nested objects an editor or an engine tool rewrites: a level's
  brushes, lights, entities, materials, prefabs and heightfield, a
  pipeline's nodes, a plugin's phases, events and systems, and a bookmark
  shelf's bookmarks and each one's orbit (`FormatDocument.nestedUnknownIn`).
  From 1.0 this is a rule, not a list a minor extends: a nested object an
  engine editor or tool starts rewriting keeps its unknown keys in the
  release that starts rewriting it.
  `flutter3d_build/test/unknown_keys_survive_test.dart` opens every
  enveloped engine format through its own reader and writer with a later
  key at the top and in each of these, and a format without a row fails it.
  A component row read at its codec's version keeps the keys the codec
did not read, written back on the next save. A section of
  a binary container is kept the same way: `.f3d` and `.f3dproj` write back
  every section of a kind they do not know.
- **The shapes from before the envelope read as version 1:** `{"version": N}`,
  a format's own key (`{"f3dfx": 1}`, `{"f3dplugin": 1}`), an id the format
  lists as an alias, or no version at all.
- **Words written to a file come from explicit wire tables**, never from a
  Dart identifier's `.name`, so renaming a type in a major does not change a
  file.

`FormatSpec` (`flutter3d_foundation`) and `FormatRegistry`
(`flutter3d_plugin_api`) are the code side of this: each format declares
its id, suffixes, version, migrations and fixtures once, and a plugin's
formats go through the same registry. Ids are
`f3d.<kind>` in lowerCamelCase (`f3d.inputTape`, `f3d.frameCapture`,
`f3d.materialLanguage`); an id a file was written under before keeps
reading through `FormatSpec.aliases`. `Flutter3dView` builds the registry
from `coreFormats` and `simFormats` and the formats it is handed
(`gameFormats` from `flutter3d_game`), and a plugin asks the loop for it.

### The frame graph snapshot

`FrameGraphSnapshot.toJson` writes `{"format": "f3d.frameGraph", "version":
1, "passes": [...], "skipped": [...], "outputs": [...]}`: what
`ext.flutter3d.render.graph` and the MCP tool `render.graph` answer, and
what a bug report carries. A pass that ran has `name`, `reads` and
`writes` (each a name to the version it read or produced) and `keeps`; a
pass that did not has `name`, `reason`, `reads` and `writes` by name, and
for a quarantined one `owner` (worded for a person), `plugin` (the id of
the plugin that placed it, absent for the application's) and `error`.

It grows as `PassSkip` does, so its readers keep what they do not know:

- **A reason a later minor adds is read and kept by name.**
  `SkippedPassSnapshot.reason` is null for it and `reasonName` holds the
  word, written back as it was.
- **A key a later minor adds is ignored**, at the top and in each pass.
- **A newer `version` is refused** with a sentence naming both; a minor
  adds keys and reasons without moving it.

### Binary containers

`.f3d` and `.f3dproj` are a header and a directory of sections, each entry
a kind, an offset, a length, a count and, from `.f3d` version 2 and
`.f3dproj` version 3, a flags word whose size the header names. A reader
steps over a kind it does not know and a writer keeps it, so a section a
later minor adds survives a save by an earlier one. All 32 flag bits mean
the same in every 1.x reader (`F3dSectionFlags`):

- **bit 0, must-understand**: a reader that does not know the kind refuses
  the file, naming it;
- **bit 1, safe-to-copy**: a writer whose tables changed under the section
  (an edited model) keeps it; one without the bit is dropped there, since
  it may name records by an index the edit moved;
- **bits 2–15, ignorable**: a reader that does not know one reads on;
- **bits 16–31, must-understand-if-set**: a flag that changes how a
  section's bytes read; a reader refuses a section it knows carrying one it
  does not.

A writer moves to the flagged version only for a file holding a flagged
section, so a file without one is the bytes an earlier reader opens. A
directory entry is at most 256 bytes. Every section kind either format
writes is in the directory of a committed fixture, which the structure
check reads.

The F3SB shader bundle is a build artifact, never a file a plugin ships: a
plugin package ships `.f3dmat` sources, the application's build compiles
them for the backends it targets, and a bundle compiled by another Dart
SDK is refused as stale. The engine's bundle is refused on the Dart version
always and, when the running application and the bundle's stamp both know
it, on the Flutter engine revision.

The physics core's world snapshot (`F3DS`, major 1) is a file a 1.x core
keeps reading: the 1.0 bytes, in floats and in doubles, are committed and
restored and stepped to a recorded digest, and a snapshot from the doubles
build restores in the floats one, rounded.

### The network wire

Every message the engine puts on a peer wire and every message its relay
sends is in `packages/flutter3d_net/api/flutter3d_net.wire`: the keys that
tell it apart (`"f3d": "rollback"`, `"tag": "hello"`) and the keys it
carries, with the addresses the relay answers at, and a golden JSON for each
under `test/fixtures/wire/v<major>/`. The file is written by hand and a test
holds the code's messages to it. Within a protocol major the wire only
grows: a message may gain a key, never lose or change one, which the
structure check holds against the base the major was recorded with. A game's
own messages are its own, in the channel it opens on a `PeerRoom`.

**The floor of protocol 3 is 3.1.** The published `1.0.0-rc.1` spoke 3.0,
whose relay and party messages were bare where 3.1 puts them under `f3d`.
Every 1.x machine and relay refuses 3.0 as it refuses another major, with a
sentence naming 3.1 (`WireHello.lowestProtocolMinor`); from 3.1 on, two
minors of the major play together at the lower of the two.

WebRTC carries reliable messages on the ordered, retransmitting channel
`f3d.reliable` and unreliable ones on the unordered `f3d.unreliable`, which
never retransmits (in a browser it may, until `flutter_webrtc` passes the
setting). Its signalling is `{"f3d": "signal", "v": 1, …}`, and a peer
signalling another `v` is refused.

### Platform channels

A platform channel the engine opens is named `dev.flutter3d/<name>`
(`dev.flutter3d/cloud_saves`, `dev.flutter3d/gamepad/events`) and keeps its
name and its messages within a major. `pad_input` and
`flutter3d_pointer_lock` carry the engine's number and its pin, and catch
`MissingPluginException` on every call, so a native side that lacks a method
answers instead of throwing.

### Rule documents

**`f3d.rule`** is the rule document (`RuleDocument` in `flutter3d_sim`,
`.f3d.rule`, v1): conditions over probe readings in the expression
language, units checked when read, with an optional clearing condition, a
severity (an open set; an unknown one is kept and ranks as an alarm), a
message and an acknowledgement. `RuleBook` raises and lowers rules in the
`publish` phase and posts `f3d.rule.tripped`, `f3d.rule.cleared` and
`f3d.rule.acknowledged` on the step channel. An acknowledgement is input
(`flutter3d.rule.acknowledge`, tagged with the rule id). The probe's entity
carries the published `flutter3d.ruleIndicator` component, whose numeric
fields a `bindings:` entry maps to material parameters. The event names
`f3d.rule.*`, in the engine's namespace, and the system names
`flutter3d.rules` and `flutter3d.rules.acknowledge` are the engine's.

### Streamed levels

**`f3d.levelCells`** is a streamed level's cell manifest
(`LevelCellManifest` in `flutter3d_sim`, `<level>.cells.json`, v1): the
level's name, the grid it was cut along (`size`, `origin`, `layered`), the
cells that have a file and whether the ground streams with them. Unknown
keys at the top and inside `grid` are kept and written back.

**`strings`** is an optional top-level key of `f3d.level`, owned by
`flutter3d_game_ui`: the level's own string table,
`{language: {key: words}}`, read by `GameStrings.inLevel`. An entry that
is not a language and a row that is not text are kept and written back,
not refused, and a lookup falls through them to the next language and
then to the key. The core never uses this key for anything else.

### Wasm render modules

**Wasm render nodes arrived in ABI 3** (`wasmRenderAbi`), and the host
runs ABI 1 to 3; the minimum stays 1 through 1.x. **One counter numbers
both kinds of module**: a step module and a render module read the same ABI
number, which moves once for an import either may use. What they are is fixed
for 1.x:

- **A render module is told apart by the `.f3dplugin` section that
  declares it**, never by its exports: a module under `wasmRender`
  (`WasmRenderSpec`) is decoded as a render module, under `wasm` as a step
  module, and checked at decode. A step module is `i32` only and exports
  `f3d_step`; a render module may compute in `f32` (no `i64`, `f64` or
  `v128`), exports `f3d_render_node(i32 frame, i32 view)` and needs no
  `f3d_step`. Each kind is refused the other's imports, by name. A step
  module that exports a function named `f3d_render_node` is not read for
  it, and every `f3d_` export is the host's from the ABI it arrived in
  (`wasmExportSince`).
- **A render module runs in an instance of its own**, never a step
  system's, and nothing it keeps is part of a save or the run's digest: a
  client that draws and a server that never does stay one run. Its fuel is
  counted per frame (`WasmLimits.fuelPerFrame`, in instructions) on a
  runtime that meters (`WasmRuntime.isMetered`), which the interpreter
  does; a trap switches its step's node off with the plugin named, and it
  is not called again. **The browser's runtime counts no fuel**: there a
  frame's call is timed instead, and one that takes longer than
  `WasmRenderNode.frameTimeLimit` (50 ms unless the host says) is a trap
  once it returns. A call that never returns hangs the page.
- **Render commands are imports with scalar arguments** (`param`,
  `param_floats`, `draw`, `time`, `view_size`, `light_code`, each since 3).
  **Bulk data is `(ptr, len)` in the module's memory**, copied by the host
  during the call and never kept. **Resources are named by their index in
  the declaration** (`parameters`, `lights`), as a step module's fields
  are. A render module drives one render step of its own document, written
  in the material language, through the plugin API's `RenderProgram`.
- **An import's signature is part of its name**: the ABI vocabulary
  (`packages/flutter3d_plugin_runtime/api/wasm_abi.vocabulary`) records
  every import and export with its signature, `field_get (i32,i32)->i32`,
  and a changed signature is a dropped word, refused as one.
- **Its memory is held to one rule on every runtime**, the one a browser
  can keep: a render module that imports `param_floats` exports its
  memory, and a render module with a memory declares its maximum, within
  its limits' `memoryPages`. The first two are refused at decode and the
  third when its node is made, by name, on the interpreter as in the
  browser, so a module that runs on one runs on the other.
- A render node has no I/O and needs no permission of its own. A file of
  the plugin's own directory is not checked.
- **A file from a URL is pinned.** Every file a `.f3dplugin` fetches over
  the network is read only as the bytes its document pins: a Wasm module or
  an expression system by its own `sha256`, any other file (a material, an
  effect's source) under the document's `integrity` map, path to SHA-256,
  64 lowercase hex digits. An unpinned remote file, and one whose bytes
  hash to something else, refuses the plugin at load. Plain `http:` is
  refused except from localhost.
- **A key is read from the version that brought it.** A top-level key the
  format introduces in version N is read only from documents of version N
  or later (`DataSections.runtimeKeysSince`); an older document's copy
  stays in `extra` and is written back, so junk an old file carried cannot
  gain a meaning.
- **`WasmRuntime.maxAbi` is the highest ABI a runtime links**, 3 unless it
  says more; a module above it is refused at install, naming both. A
  runtime from outside written against 1.0 stays right when the engine
  brings ABI 4.

- **A Wasm module may carry `f3d.abi_hash`**, a custom section with the
  hash of the ABI it was linked against; a module whose hash this engine
  does not reproduce is refused at decode (`WasmModule.decode`).

### Tools and the command line

MCP tools and VM service extensions are snapshotted (`api/*.mcp`,
`api/*.vm`) with their input and output schemas. A rename keeps the old name
as an alias until the next major: a call to it is answered, `tools/list`
does not offer it, and the snapshot holds it as an `alias` line. An alias
is only ever a name a release published (the structure rule *an MCP alias
is a name a release published*): a tool added since is written under the
name it is published with, so it brings no alias. Each server announces
its schema version, and the VM extensions one between them
(`vmSchemaVersion`); **on both surfaces the minor moves on any addition** (a
tool, an extension, a parameter, a result key) and the major on a break,
held to the snapshots' diff against the last release tag by
`tool/api/test/wire_versions_test.dart`. **What a refusal says is not a contract**: a
tool that declines answers with `isError` and a sentence, and the sentence
may be reworded in any release. A client that has to tell refusals apart
waits for the `refusal` code `structuredContent` gains in 1.1 (`badArgument`,
`paused`, `notFound`, `permission`, `refused`) rather than matching words.

The `flutter3d` command's subcommands, flags and exit codes (0 ok,
1 failed, 2 usage, 3 refused or out of date, 4 would overwrite) are
snapshotted in `packages/flutter3d_build/api/flutter3d_build.cli`, and its
`--json` output starts with the envelope, `"format": "f3d.cli"` and a
`version` of its own, with each subcommand's keys snapshotted beside the
help text. The release rule reads the snapshot for every subcommand, flag,
exit code and `--json` key, nested ones included: one gone since the last
release tag needs a `**Breaking:**` entry, so within 1.x the JSON only
grows. Tests hold the snapshot to the code: every option a parser reads is
in its usage and the reverse, and each `--json` command's printed keys are
the ones committed.

Every command answers the same situation the same way. `-h`, `--help` and
`flutter3d help <command>` print the usage to stdout and exit 0. An option
the command does not take exits 2, with the usage on stderr, `create` and
`migrate` included. A file, directory or pubspec that is not there exits 1.
`init --check` exits 3 when changes are pending and 1 when `hook/build.dart`
was edited by hand, which no run of `init` would make current.
`flutter3d --version` prints the package's version.

**The command line 1.0 promises** is these and nothing else:

- `flutter3d` and each subcommand under `dart run flutter3d_build:<command>`
  (`decode_worker` for `decode-worker`). `flutter3d visibility` and
  `flutter3d decode-worker` are the level visibility bake and the web decode
  worker; `dart run flutter3d_sim:bake_visibility` and
  `dart run flutter3d_core:decode_worker` keep working with the same
  options and exit codes, for a project without `flutter3d_build`.
- The four MCP servers' entry points: `dart run flutter3d_mcp:editor_mcp`,
  `:model_mcp`, `:project_mcp` and `dart run flutter3d_build:plugin_mcp`.
- `dart run flutter3d_lints:migrate [--dry-run] [--json] [--automatic]
  <project>`, which `flutter3d migrate` calls, although the lints' Dart API
  is outside the promise: its usage, exits and `--json` keys are
  snapshotted in `packages/flutter3d_lints/api/flutter3d_lints.cli` under
  the same rule, it answers help, an unknown option and a missing project
  as every command does, and its `--json` is one `f3d.cli` document
  (`files`, a report a file), whose newer `version` `flutter3d migrate`
  refuses with a sentence.

**Outside the contract**, published and usable but free to change in a
minor: `flutter3d:skills`, `flutter3d_sim:headless_run` and
`:f3drun_info`, `flutter3d_model_core:export`, `flutter3d_net:relay`, and
`flutter3d_impeller:build_shaders` and `:build_shader_bundle`, this
repository's own shader builders.

**What a project generated from 1.0 relies on.** The files `create` and
`init` write belong to the project once written; the template's text
(`main.dart`, the README, the tests) is not a contract. Four things are:

- `hook/build.dart`: every text a release of `init` wrote stays init's own,
  so `init --check` and `doctor` never call a project's untouched hook
  edited. `init_test` keeps the list, and a release only adds to it.
- The `flutter3d_plugins:` pubspec block discovery reads (`plugin`,
  `shaders`, and an application's `with`, `without` and `set`), and the
  older `flutter3d:` key, read until 2.0.
- `lib/plugins.g.dart` and the `installedPlugins` it declares.
- The layout: sources in `assets_src/`, what the build writes in
  `flutter3d_generated/`, a material at `assets_src/<path>.f3dmat` compiled
  to `flutter3d_generated/<path>.f3dshaders`. `flutter3d_generated/shaders/`
  is the engine's bundle and the plugins' materials, and a project material
  under `assets_src/shaders/` is refused. An asset is identified by its
  path under `assets_src/` throughout 1.x; a stable id may be added beside
  the path in a minor, never in its place.

The version constraints a template writes come from each package's own
version at that release, held to the pubspecs by a test.

**Build configuration.** `flutter3d_assets.yaml` (`f3d.assets`) refuses a
key it does not read, so a key added in 1.x arrives with a new `format`
version, held by a structure rule: an older build then says "update
flutter3d_build" rather than "unknown key". From `format: 2` a rule also
carries a plugin's own settings, keys spelt `<pluginId>.<setting>`: the
build reads none of them and hands the matching rule's to that plugin's
importer (`ImportRequest.settings`), so a plugin's import settings never
need a new format; one whose id is no installed plugin package is a
warning in the build's log, and one under format 1 is refused with the
format that reads it. A model decoder reads the project's import
settings only through `ModelDecodeContext.settingsOf(<its pluginId>)`;
the asset build hands it the `<pluginId>.<option>` keys of the manifest
rule that matched the file. The hook's `user_defines`, under
the project's own package name, are `textures`, `deviceClasses` and
`fullShaders`; a
`textures` or `deviceClasses` value that is not one of the choices fails the
build naming them, and a key the hook does not read is a warning in the
build's log.

**What of the build is a contract.** Each package's `api/<package>.build`
lists it, and a break of any line since the last release tag needs a
major and a `**Breaking:**` entry (CONTRIBUTING, "The build is a contract
too"):

- the keys a hook reads under `hooks: user_defines:`, whose name they are
  under (the project's for `flutter3d_build`'s hook body, the package's own
  for `flutter3d_wgpu`'s `multiview`), each key's type and, for a closed
  set, every value it accepts;
- the paths under `flutter3d_generated/` and `assets_src/` the build
  writes and the engine loads: `flutter3d_generated/shaders/` and the
  engine bundle in it (`flutter3d.f3dshaders`, the browser backends'
  `flutter3d.<section>.f3dshaders`, `engine_glsl.json`), a plugin's
  material at `shaders/<material>.f3dshaders`, and a model or material at
  its source's path with `.f3d` or `.f3dshaders`;
- the `dart run <package>:<name>` entry points listed under "The command
  line 1.0 promises" above, and the `flutter3d` command's surface in
  `api/flutter3d_build.cli`.

**Not a contract**, free to change in any release: the text of a refusal
or a warning (a `BuildError`'s message, the sentence naming an unread
key), the order a build logs in, the files it keeps for itself under
`.dart_tool/` and the hook's output directory (its cache), the code assets a package's own hook
builds for its own bindings (`src/wgpu_bindings.dart`), and which source
files a build declares as its dependencies. A project that sets a key no
release of the hook reads, an old name after a major's rename among them,
gets the unread-key warning, never silence.

**Goldens.** `flutter3d_testing`'s references are what the software
rasteriser draws. A minor release may change that picture, saying so under
a `**Picture:**` label in its CHANGELOG with the cause; a patch never does.
The default `channel: 8` of `expectMatchesGolden` is frozen for 1.x. A
missing reference is recorded locally and fails where `CI` is set in the
environment.

The engine keeps five reference sets, one per device: Impeller, the
software rasteriser, WebGL2, WebGPU and the wgpu drawing device (recorded on
Metal, checked on lavapipe). A minor release keeps each set or names the
scene it moved under **Picture:**.

**The conformance badge** is judged once: `runPluginConformance` writes
`<package>.conformance.json` (`f3d.conformance`) with the badge
`earnsBadge` gave, and `plugin.report` and the plugin catalogue read it. A
plugin's pubspec says `conformance: conformant@1.0`, naming the suite.

## The shader ABI

What a backend's shaders, and a plugin's stages, agree on with the engine
(D21, D22, D26, D27 and amendment 5 of the field review). A backend
written outside this repository reads it beside
`package:flutter3d_shaders/backend.dart`, which holds the same contract as
code.

### Entry points

A backend's bundle answers to every name in `requiredShaders`
(`package:flutter3d_shaders/flutter3d_shaders.dart`), generated from
`shaders/flutter3d.shaderbundle.json` and checked against it by a test:
19 vertex stages and 86 fragment stages at the time of writing. A backend
that computes answers to `computeShaders` too (`PrefixSum` and the three
`SplatSort*` stages, which it may leave out). The names are stable within a
major; a minor may add one, never rename or drop one, and the renderer
takes a stage a minor adds as optional ("A stage the engine adds in a
minor", below).

- Vertex: `MeshVertex`, `MeshSkinnedVertex`, `MeshInstancedVertex`,
  `MeshLightmappedVertex`, `FullscreenVertex`, the three `Velocity*Vertex`,
  `PolylineVertex`, `ParticleVertex`, `ParticleMeshVertex`, `ImpostorVertex`,
  the three `Sky*Vertex`, `DebugLineVertex`, `CausticPhotonVertex`,
  `ShadowTileResetVertex` and `VertexTextureProbeVertex`.
- Fragment: the lighting models and their `*Opaque` variants (`Unlit`,
  `Lambert`, `BlinnPhong`, `Pbr`, `PbrLayered`, `Toon`), the engine's own
  surfaces (`Xray`, `PlanarReflection`, `Normals`, `Impostor`, `Splat`,
  `SplatHashed`, the six `Particle*`), the shadow stages (`ShadowDepth`,
  `ShadowDistance` and their `*Masked`, `ShadowTransmittance`, `ShadowCopy`,
  `EvsmFilter`, `ShadowTileReset`, `CausticSurface`, `CausticPhoton`), and
  the frame's full-screen stages (`Composite`, the bloom chain, `Decal`, the
  velocity, temporal, depth-of-field and motion-blur chains, `Reflections`,
  `Ssao`, `ContactShadow`, `VolumetricFog`, `LightShafts`, the anti-aliasing
  and upscale stages, `Luminance`, `DepthPyramid`, `ObjectId` and the rest);
  the manifest is the list.

`stageBindings` says which uniform blocks and samplers each compiled stage
keeps, and a draw binds by it; `uniformBlocks` gives every block's members,
offsets and sizes as std140 laid them out. Both are generated after every
shader change and both only grow in a minor.

**Eight blocks a draw on WebGPU.** Every engine fragment stage drawn over
the mesh vertex stage binds at most 8 uniform blocks, every one with a
dynamic offset, on WebGPU. The section cut is carried in FragInfo's last
members (`clip_params`, `clip_planes`, `clip_box`), declared in every
variant, and only `DepthPredraw` and `ObjectId` bind a `ClipInfo` block. A
pair over the adapter's dynamic limit still draws: the blocks past it
take a fixed offset in a bind group made for the draw.

**Checked, not only promised.** `packages/flutter3d_shaders/api/flutter3d_shaders.abi`
holds the whole ABI one fact a line: each entry point and its kind, each
stage's blocks, and its samplers with the GLSL type each is declared as
(`sampler2D`, `samplerCube`), each member with its offset, byte length,
element count and type, each engine vertex stage's inputs in order with
the `VertexFormat` the engine's buffer carries each in, and the varyings
both ways: a vertex stage's `out`s and a fragment stage's `in`s in
declaration order, which is their location where the source states none,
and a fragment stage's colour outputs. The ABI is the one every target
shares: an attribute only Impeller's OpenGL ES target declares
(`f3d_vertex_index`, `f3d_instance_index`) is that backend's own. The
package's test keeps the file current (`dart run tool/abi_snapshot.dart`
writes it), and the structure rule *the shader ABI only grows* fails on any
line of the base that is gone: a dropped stage, a removed or reordered
member, a moved offset, a renumbered vertex input, a varying inserted
before another, a sampler turned from a 2D texture into a cube. It also
fails on a file that lacks one of those kinds of fact, since a fact the
file never had cannot be lost. Adding lines is a minor. A base is recorded
again at each tag; only a major may drop one of its lines.

**Every stage is GLSL ES 3.00 on OpenGL ES.** Impeller's OpenGL ES path
compiles every engine stage as GLSL ES 3.00, and `flutter3d_impeller`'s
`gles_language_test` holds that through glslang: it compiles each stage
with the bundle's own GLES flags and fails on any text glslang refuses or
that asks for `GL_EXT_shader_texture_lod`. A material's bundle is built at
the same version, since a 1.00 stage and a 3.00 stage do not link, and an
OpenGL ES 2 context compiles neither. Integer arithmetic and local arrays go through
`lib/int_ops.glsl` and `lib/polygon.glsl`, which expand to the original
text on every other target. The stages leave `gl_FragDepth` out there, so
the static-shadow copy would carry colour without depth, and that path
does not list `DeviceFeature.fragmentDepth`. On a device without it the
renderer keeps no atlas of static casters: every caster is drawn into each
redrawn directional shadow tile, which is exact and slower, and a dynamic
caster behind a static one cannot overwrite its shadow. The conformance
check *a fragment stage writes the depth it is stored at* holds the
feature with pixels where it is listed and declines where it is not.

**The base is the tag's.** Tagging a release records the base from the
tagged commit, as one step of the tag beside the API baseline
(`dart run api_snapshot:abi_base v1.0.0-rc.1` in `tool/api`, committed after
the tag); its first line names the tag and commit, and the rule *the ABI
and vocabulary bases are the tag's* holds it to that tag's files, so a base
edited by hand afterwards is caught. A base is recorded from the working
tree (`--working-tree`) only before the first `v1.*` tag: once one exists,
the rule refuses a working-tree base, and a base naming a tag that had no
such file says so on its first line ("which has no vocabulary file"). The
bases are rc.1's
now: the shader ABI is the tag's file, whose sampler lines predate the
kind at their end and are held by the same line with any kind; the three
vocabularies, which arrived after the tag, are written from the tag's own
parser in a checkout of it. What the next candidate changes on purpose
against them, the American spelling of the scene colour copy and the GLSL
words a material takes in every version, is listed with its reason in
`abiBaseBreaks` (`tool/structure/repository.dart`) until the next tag's
bases are recorded.

**Array lengths are part of it.** A member's line holds its element
count, so growing an array moves that line and every later offset:
**8 forward lights a draw** (`FragInfo.light_*`) **and 16 decals a draw**
(`DecalInfo.*`) are fixed through 1.x. More lights come through the light
list, more decals through more draws (`DecalSettings.decalsPerDraw`), and a
larger array is a new block in a minor, never a longer one.

### The defines

The engine's GLSL is compiled with these, each set by the stage that
includes the shared headers, never by the backend:

| Define | What it does |
|---|---|
| `F3D_OPAQUE` | the opaque variant of a lighting model: no reachable `discard` |
| `F3D_DEBUG_VIEWS` | the debug twin of a lit stage: `WriteDebugView` and its call compiled in |
| `F3D_LAYERED` | `pbr.glsl` with the glTF layers (`PbrLayered`) |
| `F3D_MEDIUMP` | colour arithmetic in `mediump` where a stage allows it |
| `F3D_LTC` | the area-light lookup of `ltc.glsl` |
| `F3D_TEXTURE_TRANSFORM` | a map's transform read at the sampler |
| `F3D_SOFT_PARTICLE` | a particle stage that fades into the scene's depth |
| `F3D_NO_LIGHT_LIST` | a stage that gathers no lights declares no light list |
| `F3D_NO_POINT_SHADOW` | a stage that samples no cube shadow declares none |
| `F3D_NO_METALLIC_ROUGHNESS_MAP` | a stage that reads no metal-rough map declares none |
| `F3D_NO_SURFACE_BUFFER` | a stage drawn into one attachment writes no surface buffer |
| `F3D_NO_FOG` | a stage that applies no fog declares no `FogInfo` |

A material written in the material language sets two of them and no
other: a material without a `light` block gathers no lights, so its stage
is emitted with `F3D_NO_LIGHT_LIST` and `F3D_NO_POINT_SHADOW`, as
`unlit.frag` is; one with a `light` block is emitted for the engine's lit
headers as they are.

**The debug views are a stage of their own.** A lit stage the renderer
draws every frame is compiled without them; its twin `<stage>Debug` defines
`F3D_DEBUG_VIEWS` and is otherwise the same text (`pbr_debug.frag` beside
`pbr.frag`, `pbr_opaque_debug.frag` beside `pbr_opaque.frag`). The
renderer draws a lit draw through the twin of the stage it would have used
only while a debug view is on for it, the frame's or its subtree's own.
The opaque variant has a twin of its own rather than borrowing the plain
stage's: a reachable `discard` changes what the compiler makes of the rest,
and the lit side of a wipe moved by a few pixels without one. A stage with
no twin draws as itself and shows no view. A material lit by the standard
model is compiled with its twin, `<name>Debug`, by the build and at run
time alike; a material that writes its own lighting shows no view and has
none.

**A stage the engine adds in a minor is optional at `Renderer.create`.**
The renderer requires a frozen set, the engine stages a 1.0 bundle
carries (`_rendererStages10` in `renderer.dart`; a test holds every stage
the renderer requires to it), and refuses a library without one of those
with `MissingShaderStageException`. A stage added in 1.x is resolved as
optional: a library built against an earlier 1.x answers null, the
feature that stage draws is off, and a warning names it. The debug twins
(`<stage>Debug`) were the first such stages. A backend whose compiler the
build hands the engine's GLSL, or that compiles at run time, carries a new
stage without a release; one that ships a prebuilt bundle draws without
the feature until it is rebuilt.

### A material's own blocks and textures

A plugin's lit model may bind more than the engine's five textures and its
blocks (D21). Its source declares them, `uniform(Hair) vec3 tint = …;` for
a member of a block of its own and `texture fur;` for a texture of its own,
and its `MaterialSlotTable` lists them in a fixed order: `MaterialParams`
first when the material has a uniform of its own, then its blocks in the
order they are first named, then its textures in declaration order. The
emitted GLSL declares each block as `uniform <Name> { … } f3d_block_<Name>;`
(`MaterialParams` as `material_params`) and each texture as `uniform
sampler2D material_<name>;`. A backend binds them:

- **by name** where its bindings are named: Impeller, WebGL2, the software
  backend;
- **by number** on WebGPU: the material's own blocks and textures take the
  bindings after the engine's in the material's group, in the table's order.
  WebGPU numbers them when the build packs the stage; at run time a material
  with blocks or textures of its own is refused and built from
  `assets_src/` instead.

The renderer binds each block from `RenderMaterial.parameters`, the members
that belong to it, and each texture from `RenderMaterial.extraTextures`
under its binding name. **Every slot is bound on every draw**: a member the
material leaves unset is bound at the default its source declares
(`MaterialBlockMember.defaultValue`) — in the fragment stage, the material's
own vertex stage and its instanced and lightmapped variants alike — and a
texture it names none for at a white texel, so a material written before a
model grew a member draws the same on every backend. The render check
`render.litModelDefaults` holds each backend to it. **A full-screen stage
too**: `FullscreenEffect.material` binds its `MaterialParams` at the
source's defaults (`FullscreenEffect.parameters`), the surface buffer when
it reads `sceneDepth`, and refuses a texture of its own that nothing names;
a render step from data that samples a texture of its own is refused until
the format can name one. A full-screen stage's `uv` counts from the top of
the picture on every backend, WebGL2's bottom-up targets included: samples
of `scene` and the surface buffer are turned back to storage there, and a
texture of the stage's own is sampled at `uv` as written.

**The budget.** One stage binds at most 16 textures, 16 samplers and 12
uniform blocks, the engine's bindings and the material's own together
(`MaterialStageBudget`): WebGPU's guaranteed minimums, where a texture is a
texture and a sampler, and the tightest of the five backends. A lit model's
stage carries the engine's lighting bindings (the shadow maps, the
irradiance, the light list, the material maps it reads), so its own
textures and blocks get what those leave: **3 textures and 4 uniform blocks
of its own (`MaterialParams` included), in every 1.x**
(`MaterialStageBudget.materialTextures` and `materialUniformBlocks`). The
engine's bindings in a material-language lit stage with every feature on
stay within the budget less that share, which a test holds; a later lit
feature packs into a texture the stage already reads rather than taking a
material's room. Every build and every `RuntimeShaders` call that has the
engine's headers counts each stage from the GLSL it emitted, on every
backend, and refuses one over the budget, naming the stage and the count
(`MaterialStageBudget.problemOfGlsl`); the WebGPU section writer counts its
packed stages too. The material fails on its author's machine and not at
its first draw on a phone's browser. A WebGPU device is opened with the adapter's
own stage limits, which may be higher; a bundle counts only on the
minimums.

### How the material language grows

A new input, builtin or reserved name arrives with a new `f3dmat <N>`, and
a source of an older `N` keeps every name it had: each input carries the
version it arrived in (`MaterialInput.since`) and each builtin too
(`materialBuiltinVersions`), and a name is taken from a declaration or a
`let` only where the source's version has it. The block names a material
cannot use are frozen at 1.0.0 (`materialReservedBlockNames`) together with
a shape the engine keeps for later blocks, `F3d…` and `…Info`, which a
material's own block was never allowed; a block the engine adds in a minor
is named in that shape, so `uniform(Hair)` stays a material's to use.

**GLSL's words are taken in every version.** A `let`, a `uniform` and a
full-screen stage's texture are written into the stage under their own
names, so none may be a keyword or a word reserved for future use of GLSL
4.60 (with its Vulkan words) or GLSL ES 3.00 (`filter`, `input`, `shared`,
`sampler3D` …): a material binding one never compiled on a GPU, so the
parser refuses it in every version, with the sentence it gives any name
the generated stage already uses.

**Checked, like the ABI.** Each language's vocabulary is a file of one
word a line, each ending in the version it arrived in:
`packages/flutter3d_core/api/material_language.vocabulary` (keywords,
inputs, outputs, builtins, types, the engine's texture bindings and block
names, the names and prefixes a source cannot bind),
`packages/flutter3d_shaders/api/kernel_language.vocabulary` and
`packages/flutter3d_plugin_runtime/api/wasm_abi.vocabulary` (the imports
and exports, the newest ABI and the oldest a host runs, which stays 1
through 1.x). Each package's test keeps its file current, and the
structure rule *a language's vocabulary grows only with its version* holds
it to the base recorded at the tag (`tool/api/abi_base/`, recorded as the
ABI's is): every line of the base stays, and a line new since carries a
version above the base's newest. So a minor that adds an input or an
import under a version 1.0 read is caught before a 1.0 build refuses the
source using it by an unknown name instead of by its version.

**The expression language has a version too**, `expressionLanguageVersion`
(1 in 1.0), and every builtin says the version it arrived in
(`ExpressionBuiltin.since`). A word is added with a new version, never
under one, and with a version bump of every format that embeds the language
(`f3d.rule`, physical laws, data plugins, experiments), so a 1.0 reader
refuses a newer document by its version rather than by an unknown name.
`packages/flutter3d_foundation/api/expression_language.vocabulary` lists
the words, and its base is recorded at the tag with the others.

**A version a release read does not grow.** The published 1.0.0-rc.1
(2026-10-14) reads `f3dmat 3`, so the injection points a material sets in
the engine's PBR model, which landed after it, are `f3dmat 4`:
`lighting standard;`, the `surface` block, the `standard` input and the
names `StandardLight`, `ShadeSurfaceHook`, `ShadeLightHook` and
`F3dLightTypeHook`, which a version 3 source may still bind. That release
refuses a version 4 file by its version, and every version 3 file it read
reads the same here; the fixtures are `v4/rim_glow.f3dmat` and
`v4/sheen_standard.f3dmat`.

The kernel language grows the same way, under its own `kernel <N>`. Every
word its parser reads as its own (a declaration, a statement, a type, a
builtin, a binding's kind, access or format) carries the version it
arrived in, and a source of an older version keeps that word as a name for
a binding or a local; calling it there is refused with the version it
needs. There is no exception: version 2's `atomic…` words are names in a
version 1 source, as 1.0.0-rc.1 read them, and a word of version 3 or later
is taken only in a source of its own version, so the version that brings
workgroup memory and barriers reads every kernel written before it.

### Two languages, two readers

A `.f3dmat` file is read by the material parser (`parseMaterial` in
`flutter3d_core`), whose version is the file's first line, `f3dmat <N>`.
Its `compute` kind is not a second compute language: it is sugar for a
texture computed texel by texel, which `lowerMaterialCompute` writes in the
kernel language, so it runs wherever a kernel runs and is computed one way.
A kernel source, a `ComputeStep`'s or a skinning hook's, is read by the
kernel parser (`ComputeKernel.parse` in `flutter3d_shaders`), whose version
is the line `kernel <N>`, after the `f3dmat <N>` line where a file has
both. Each language moves its own number; neither one's version says
anything about the other's.

**What a `.f3dmat` holds.** At most one block of the material language,
first (`material`, `fullscreen` or `compute`), and after it only `compute`
blocks of the kernel language. `parseMaterial` reads the first block and
refuses anything else after it with a sentence and the line and column
where it starts: a second `material`, a `fullscreen`, a word nobody reads.
The kernel parser reads the kernels and skips a `material` or `fullscreen`
block beside them, and refuses every other top-level word. Both grammars
open a `compute` block the same way; the kernel parser names the material
language's form when the block declares a `uniform` or a `param`, which
only that form has, and refuses any other word it does not read with what
it expected.

### What a refusal says

The material language, the kernel language and the Wasm plugin ABI refuse
what they cannot read with a sentence: the material language's with the
line and column in the source, the kernel language's with its own, a
module's naming the import or the export. **The wording is not part of the
contract.** A minor may say it better, and an editor, an MCP tool or a test
that needs to tell one refusal from another matches the exception's type
and its line and column, not its text. Stable codes beside the sentence
(`f3dmat.E012`) arrive in a 1.x minor, as an addition.

### Light codes

The light row the lit stages read (four `vec4`s a light: position and type
code, colour and intensity, direction and range, cone or half-height) codes
its type in the first `vec4`'s `w`: directional 0, point 1, spot 2, area 3;
the engine's later types take codes below 16. A light type of a plugin's own
(`LightTypeHook`, registered with `LightTypes`) takes a code from 16 up,
handed out once per renderer in registration order, and its hook fills the
row. **The engine's lit stages skip a light whose code is 16 or more**; a
lighting model of the plugin's own written in the material language reads
the code and the row in its `light` block, from version 3: `lightKind` (the
code) and `lightParams` (the row's last `vec4`). Such a block gathers its
lights through the material's own loop, which hands it a plugin's light
with the direction to it, n·l and its colour times its intensity, and no
falloff or shadow of the engine's: the block computes its own from
`lightParams`. Because codes are handed out per renderer, a material names
its types instead, `lighttype tube = acme.tube;`, and its block reads `tube`
as one for a light of that type; the renderer fills the code
(`LightTypes.codeNamed`, `LightingModel.lightTypeMembers`), minus one where
no hook packs the type.

### Vertex layouts

A material called `<name>` has its own vertex stage, `<name>Vertex`, which
reads the standard vertex (`VertexLayout.standard`). Its skinned half,
`<name>VertexSkinned`, reads joints and weights beside it; its instanced
half, `<name>VertexInstanced`, the instance's rows, colour and four numbers
in a second buffer stepped per instance (`MeshVertexLayouts.instanced`);
its lightmapped half, `<name>VertexLightmapped`, the level's baked
coordinate. The instance's record (`InstancedMeshNode.floatsPerInstance`):
the record is 20 floats for all of 1.x; more per-instance data arrives as
a second buffer with its own stride, through a new member. A material lists the halves it ships
(`LightingModel.vertexVariants`); the others are drawn through the
engine's. A `vertex` block written in the material language ships all four
from version 3, each with the engine's inputs in the engine's order, and
the depth and shadow passes draw an instanced caster through its instanced
half; an older source's instanced and lightmapped draws keep the engine's
stages, as they always had. These layouts are frozen within 1.x: a stage
built against 1.0 reads the same attributes at the same places, **every
attribute 32-bit floats of its input's width** (`float32x3` for a `vec3`),
packed in declaration order. The `.abi` writes each attribute's format
(`vertex MeshVertex format 4 color float32x4`), and a test holds the
engine's layouts to those lines, so a colour packed into four bytes in a
minor would fail there rather than under every `SkinningHook` written
against 1.0.

That promise is about these four: the four layouts above do not change in
1.x; a minor may add a further layout (a compact vertex) as a new stage
variant a material opts into, and a hook learns a mesh's layout through
its context; a mesh with no stated layout is standard.

### Decal stages

A decal of a plugin's own (`DecalNode.lighting`) is painted through a
full-screen stage with `Decal`'s interface: the `DecalInfo` block (sixteen
decals a draw), `decal_texture_0` to `decal_texture_3`, `surface_texture`
and `albedo_texture`, and two terms by `DecalInfo.params.w`: nought for the
factor multiplied in, one for the light added. `DecalSettings.decalsPerDraw`
and `picturesPerDraw` cut the draws within those limits, and the sixteen a
draw are fixed through 1.x, as the eight forward lights are ("Array lengths
are part of it" above).

### Skinning hooks

A `SkinningHook` (D22b) skins the meshes it claims into a buffer the
scene draws. It is placed with `RenderHooks.addSkinningHook` as a
`ComputeStep` is, by the hardware layer: on the device drawing the frame
and then the CPU, and never on the sidecar, whose vertices would reach the
drawing device only through the host. A hook asks for no placement, and
one nothing can place is reported by the frame as `PassSkip.unsupported`.

- **What it writes.** For each claimed mesh, `SkinningContext.output`: the
  mesh's vertex count in `VertexLayout.standard` (position, normal,
  texture coordinate, tangent, colour; the skinned layout without joints
  and weights). The step writes `FrameResourceIds.skinnedVertices` before
  the shadows, and the scene reads it, drawing each claimed mesh from its
  buffer through the unskinned vertex stage.
- **Where it lives.** Placed on the drawing device, the hook's kernels
  write the drawing device's buffer and the vertices never leave the GPU.
  Placed on the CPU, they write a buffer of the CPU device, which is
  copied into the drawing device's buffer from host memory: an upload,
  never a readback of the drawing device.
- **The host shape.** A `HostSkinningHook` answers `skin` with the
  vertices in the mesh's own layout, as `SkinBlend.vertices` holds them,
  and its `record` uploads their standard part. `LinearBlendSkinning` is
  the engine's own CPU skinning in that shape.
- **What it does not change.** The shadow passes, the pick pass and
  instanced draws skin with the engine's stage; a device that makes no
  buffers draws every mesh as the engine skins it.

### A backend's material compiler

A backend compiles the material language into its section of a material's
`ShaderBundle` with a `MaterialCompiler` (D26): it names its backend and its
section, says whether it compiles while a game runs, and takes one
`MaterialCompileRequest` (the source, the stages the engine's emitter
wrote as GLSL, the engine's headers, and backend options by name) to a
`MaterialCompileResult`, or refuses with a `MaterialCompileException` saying
why. A `MaterialCompilerRegistry` finds it by backend id, exactly: the
compiler's `backend` is its device's `GraphicsDevice.backendId` (a
`BackendId`: `BackendId.values` for the engine's own five; a backend from
outside gives its own, as a constant), and `BackendId.normalize` maps only
the engine's own spellings to theirs. An undotted `BackendId` is the
engine's, now and in every minor; a backend outside the engine takes
`<package>.<name>`, and `BackendId.normalize` never reads a dotted name as
an alias. A wrapper device answers `presented` with the device it passes
its calls to, and a registry's presenter for a backend shows a wrapped
device of it.
`RuntimeShaders` asks the compiler of the backend the game runs on, before
the engine's own three run-time paths. The project's shader build
(`runShaderBuild`, handed the registry) asks every compiler it holds for a
backend from outside the engine for its section of the engine's bundle,
handed the engine's stages as GLSL with the engine's headers and an empty
source, and of every plugin material's bundle; a project whose only GPU
backend is from outside gets its bundle with that section alone. The
engine's three GPU sections and the `flutter3d.stamp` section are written
by the build's own tools, and a compiler naming one of them is not asked.
Two backends never write one section.

**The engine keeps seven section names**
(`MaterialCompilerRegistry.reservedSections`): `impeller`, `webgl`, `webgpu` and `material`, each
written by the compiler of the engine's backend of that id (`cpu` for
`material`), and `kernel`, `flutter3d.stamp` and `d3d12`, which no
compiler writes; `d3d12` is reserved since 1.0 for the engine's own
Direct3D 12 writer. The registry refuses a compiler of any other backend
naming one with a `NameTakenException`, and the build refuses a
`flutter3d_backend:` marker naming one with a `PluginDiscoveryException`
naming the package, so a backend from outside writes a section of its
own and never loses it to the engine.

**A section without a dot is the engine's.** The seven names above are
the ones it writes today; every other undotted name is kept for it too.
A material compiler from outside names its section `<package>.<name>`
(`flutter3d_backend_null.null`, `acme_vk.vulkan`), and
`MaterialCompilerRegistry.add` and the build's `flutter3d_backend:`
discovery refuse an undotted one. A backend made from `flutter3d create
--kind backend` gets the dotted id `<package>.<name>` from the start
(`NullDevice.id` is `flutter3d_backend_null.null`).

**The build finds a compiler from outside by itself.** A backend package
declares it under `flutter3d_backend:` in its pubspec (`backend`, its
`backendId`; `section`, its `bundleSection`; `compiler`, a Dart file that
runs it through `runMaterialCompiler`), which the `--kind backend`
template writes. `runShaderBuild` (behind the build hook and
`flutter3d shaders`) and `runMaterialBuild` discover those markers among
the project's dependencies (`PluginDiscovery.backendCompilers`) and run
each compiler as a process against the project's package config
(`ProcessMaterialCompiler`), so the build never imports a backend it has
not heard of. `runShaderBuild(registry:)` still takes a registry, which
replaces discovery, for a tool holding compilers in process. A backend may
also ship its section in a bundle of its own, or compile at run time
(`compilesAtRunTime`).

`compileStage` (`package:flutter3d_shaders/compile.dart`, with glslang and
naga on the machine) hands a backend a stage's SPIR-V and its text in a
`ShaderTarget`: WGSL, MSL, HLSL or GLSL, or the SPIR-V alone.

**What a GPU backend's compiler accepts.** Every construct of the language
versions it claims, or it refuses the whole material by name with a
`MaterialCompileException`; it never compiles part of a material, or a
construct its device cannot draw into something else. The engine counts
the budget before it asks: a material past it is refused naming the stage
and the count, and no compiler is handed it. The corpus the language holds
a compiler to runs on the null backend
(`examples/flutter3d_backend_null/test/material_compiler_corpus_test.dart`):
the version 1 to 3 fixtures, a light row read by type, blocks and textures
of a material's own, a full-screen stage, every texture of its own a lit
model may have, and the budget refusal; each reaches the compiler with
every stage it becomes, and the section it answers is what a device loads.

### Stages agree before a device sees them

The bundle writer reads every pipeline's stages as `StageInterface`s
(`StageInterface.fromGlsl`, after includes are resolved, or a backend's
reflection) and holds them to each other with `checkStageAgreement`
(amendment 5): every varying the fragment stage reads is written by the
vertex stage with the same type, and the same location where both state
one; every attribute the vertex stage reads is in the vertex layout the
pipeline is drawn with, with the same type; and a uniform block both stages
declare has the same members in the same order. Each mismatch is a
`StageMismatch` naming both stages and what each declares, and the writer
refuses the bundle with them: a build error with names, not a crash on one
backend at the first draw.

- **A kernel of language 3 places a barrier only where every invocation of
  a workgroup reaches it by the same way**; the parser refuses any other,
  so every kernel it reads compiles on every GPU, and the CPU runs a
  workgroup with a barrier in step.

### Frame resources a stage reads

A render node or a full-screen stage of a plugin's reads the frame's
resources by name (`FrameResourceIds`, every one `f3d.<name>`). Every
resource below is readable; five say what their channels hold, and those
encodings are part of the contract and frozen within 1.x: a minor may add
a resource, and may freeze one marked *not frozen*, never change what the
channels of a frozen one hold. A resource marked *readable, encoding not
frozen* may be read and ordered against, and what its texels hold may
change in a minor. The structure rule *every frame resource says what it
holds* keeps this table to `FrameResourceIds`.

**An encoding that may change carries a number.**
`FrameResourceIds.encodingOf(id)` answers each engine resource's encoding
revision, 1 for every one in 1.0 but `f3d.object_ids`, which is 2 since
1.0.0-rc.3. A frozen resource stays at 1 through
1.x. A minor that changes what an unfrozen resource holds moves its
number by one, in the same release, with a CHANGELOG line saying what the
texels hold now; the table above says which revision its sentence
describes once there is more than one. A node that reads an unfrozen
resource for its texels checks the number it was written for and
declines, with a reason, on one it does not know, rather than reading a
new layout as the old. A name the engine does not produce (a plugin's own
resource) answers null. `f3d.object_ids` moved first, to revision 2 in
1.0.0-rc.3, when an instanced batch's copies were numbered.

| Resource | What it holds |
|---|---|
| `f3d.hdr_color` | The scene's light, linear, unbounded and **before exposure**, in the renderer's light scale: one unit is `FrameContext.nitsPerHdrUnit` nits (1 843.2), so a stage adding light of `L` nits adds `L / nitsPerHdrUnit`. Alpha is not read. |
| `f3d.surface_buffer` | `rg` the world normal of the nearest opaque surface, octahedral-encoded (`EncodeOctahedral` in `lib/color.glsl`: the normal over its L1 norm, the lower hemisphere folded over the diagonals, then `* 0.5 + 0.5`), `b` its perceptual roughness, `a` its depth along the view axis in metres. All four are **zero where nothing was drawn**. A debug view (`RenderSettings.debugView`) may take `rgb` over; `a` stays the depth. Read it nearest: a filter averages two encoded normals into a third that is none of them. How precise `a` is: the surface buffer's depth is half-float metres along the view axis: it caps at 65 504 m and steps about 8 m at 10 km; a plugin samples it as a float and assumes no precision, and a minor may store it more precisely. |
| `f3d.velocity` | `rg` how far the pixel moved on screen since the last frame, **now minus then, in UV units** (nought to one from the top left); zero where nothing was drawn and on a view with no past. Produced while `RenderStep.velocity` is on and something reads it, a placed node's read included. |
| `f3d.frame` | The finished picture, display-referred sRGB after tone mapping: what an effect at `afterTonemap` and after it reads and writes. |
| `f3d.skinned_vertices` | A buffer for each mesh a `SkinningHook` claims: its vertices in `VertexLayout.standard` without joints and weights, as "Skinning hooks" says. Produced only while a hook is placed. |
| `f3d.albedo_buffer` | Readable, encoding not frozen: each surface's own colour, the scene pass's third attachment, present only when a pass reads it. |
| `f3d.ao` | Readable, encoding not frozen: ambient occlusion, at half the scene's resolution. |
| `f3d.bloom` | Readable, encoding not frozen: the bloom pyramid. |
| `f3d.computed_vertices` | Readable, encoding not frozen: what the frame's compute workloads wrote for the scene to draw, a water's surface or particles to instance. |
| `f3d.contact_shadow` | Readable, encoding not frozen: the short march toward the sun, at the scene's resolution. |
| `f3d.cube_shadow` | Readable, encoding not frozen: the point lights' cube atlas, drawn this frame. |
| `f3d.cube_shadow_static` | Readable, encoding not frozen: the point lights' cube atlas, baked. |
| `f3d.depth_pyramid` | Readable, encoding not frozen: the surface buffer's farthest depth over blocks of it, while `RenderSettings.occlusion` is `OcclusionMode.hiZ`. |
| `f3d.irradiance_atlas` | Readable, encoding not frozen: the irradiance field's atlas as the GPU keeps it. |
| `f3d.local_exposure` | Readable, encoding not frozen: the local exposure, at an eighth of the frame, while `RenderSettings.localExposure` is on. |
| `f3d.luminance` | Readable, encoding not frozen: the scene's log luminance at a fixed small size, while auto exposure is on. |
| `f3d.object_ids` | Readable, encoding not frozen, **revision 2**: which node drew each pixel, on a frame something asked to pick from. RGBA8, the id in r + g·256 + b·65536, zero for nothing. Ids are runs handed out in the order drawn: one for a mesh, one a copy for an `InstancedMeshNode`, its instance `i` at the batch's first id plus `i` (revision 1 gave a batch one id). A batch whose run would pass 16,777,215 takes one id. |
| `f3d.outline_mask` | Readable, encoding not frozen: the colour each marked node is ringed in, while the high-contrast look is on. |
| `f3d.node_mask` | Readable, encoding not frozen: each node's `MeshNode.maskColor` where the scene shows it, as data (not display-encoded), alpha one there and transparent black elsewhere; drawn only on a frame where a placed node reads it and something is marked (`FullscreenEffect(readsNodeMask: true)`). |
| `f3d.planar_reflections` | Readable, encoding not frozen: the mirrored pictures of the scene's planar reflectors. Read for its order: what reads it draws after them. |
| `f3d.reflection_probe_<n>` | Readable, encoding not frozen: the filtered cube of the scene's `n`th reflection probe (`FrameResourceIds.reflectionProbe`). |
| `f3d.render_textures` | Readable, encoding not frozen: what the scene's `RenderTexture`s were drawn into. Read for its order: each picture is its texture's own. |
| `f3d.scene_color` | Readable, encoding not frozen: the scene as the opaque half left it, at its own size and five halvings side by side, on a frame with a transmissive draw. |
| `f3d.shadow_map` | Readable, encoding not frozen: the directional light's shadow map. |
| `f3d.shadow_moments` | Readable, encoding not frozen: the directional map as blurred exponential moments, for the `evsm` filter. |
| `f3d.temporal_history` | Readable, encoding not frozen: the temporal resolve's history at the output's size, kept across frames. |

The full-screen inputs of the material language read the same encodings
(`sceneDepth` is the surface buffer's `a`, a million where it is zero).

### What a frame turned away

**Every bounded resource that turns something away lists it in
`FrameResult.overflows`** (since 1.0.0-rc.3): a `ResourceOverflow` with
the resource's name, its capacity and how many it dropped, one entry a
resource a view, the largest count where it was reported twice. The
renderer's own caps (lights, point-shadow rows, fog volumes), a contributor
through `RenderServices.reportOverflow` and a Wasm render program through
`RenderProgramFrame.reportOverflow` all report into the same list. A held
frame repeats the list of the frame it holds, and a frame where everything
fits reports an empty one. The names are part of the contract; a new cap
adds a name, as an addition.

## Views

What a `Flutter3dView` (and `Scene3D` over it) promises about when it draws,
what it shows, and what two of them may share.

- **When a view draws is a `FrameDemand`**, an open class:
  `FrameDemand.continuous` (the default) draws on every display refresh,
  stepping the loop before each; `FrameDemand.onRequest` draws a frame when
  the view is built again or when `Flutter3dEngine.requestFrame()` is
  called, and a requested frame draws as a rebuilt one does: the scene as
  it stands, with nothing stepped and no frame callback called. A minor may
  add reasons to draw as further `FrameDemand`s, without a new field.
  `requestFrame` on a view that draws continuously, or on one that has
  gone, does nothing and is not an error.
- **Motion holds a view that draws on request.** While at least one
  `Registration` from `Flutter3dEngine.keepDrawing()` is live, a view on
  `FrameDemand.onRequest` draws and steps on every refresh exactly as
  `continuous` does; when the last is cancelled it draws one frame more,
  showing where the last step left the scene, and draws on request again.
  The holds are counted, cancelling one twice is cancelling it once, a
  hold on a view that has gone does nothing, and under `continuous` holds
  change nothing. The built-in widgets hold for motion that goes on with
  time (`OrbitCamera3D` while dragged and while a fling spins, `Model3D`
  while its clip plays, `Particles3D` while particles are in the air) and
  ask for one frame for a change made once (a scroll, a model landing).
- **A view whose drawn alpha is below 1 shows what is behind it,
  premultiplied**, on all four presenters (Impeller, WebGL2, WebGPU, the
  CPU's): the frame's colour is already multiplied by its alpha, which is
  what a multisampled edge over a transparent clear resolves to. A clear
  colour is written to the frame as given, so a transparent background is
  `LinearColor(0, 0, 0, 0)` and a translucent one gives its colour
  premultiplied. The alpha mode travels on the frame's `TextureDescriptor`
  beside its colour space, premultiplied by default; a capture is opaque
  unless asked otherwise (`capturePhoto(alpha: PhotoAlpha.keep)`, which
  keeps the coverage premultiplied and writes a PNG of straight alpha).
- **Two live views may borrow one `Renderer`, and one `Scene` may be drawn
  by two views**, each through its own camera and `CameraView`: the frame
  the renderer answers is the view's own until that view's next frame.
  Views of different sizes on one renderer make it resize its targets on
  every frame, so they are better given a renderer each over one device.
  **On the web each view shows its device's frame on a canvas of its
  own** (WebGPU configures a context per canvas, WebGL2 copies the frame
  onto the view's canvas), so one device shows in any number of views,
  under the browser's cap on live contexts, and the picture never takes
  the keyboard focus.
- **Under a `Flutter3dScope`, every `Flutter3dView` whose `DeviceSettings`
  name no device, renderer or registry borrows the scope's one device and
  one renderer** and draws on its one ticker, held to the scope's
  `frameRateCap`. Models read through the scope's `ModelAssetCache` are
  read and uploaded once per source and disposed when evicted. When the
  scope starts over on a device, every view under it starts again and
  `onCreated` is called again.
- **Asynchronous loads speak `AssetLoadState`.** A `ResourceCache` load
  moves queued → loading → (decoded) → uploaded or failed, streamed on
  `loadStates`; why a load failed is said once through the cache's
  `IssueSink` and to whoever awaited it, never in the state.
- **A hot swap keeps the last version that loaded.** Every file a swap
  refuses (bundle, model, image, environment, material source, pipeline
  document, level) keeps its previous version and is named with the
  reason in `HotSwapReport.refused`; a level rebuilt by a swap keeps the
  run's state through `EngineLoop.capture`/`restore`.
- **A `Model3D` handed an `asset` never disposes it**, and an
  `Anchored3D`'s position is a `WorldPosition`, narrowed to the scene's
  float32 space only when drawn. `Anchored3D`, and `ActorHud` and
  `ActorHealthBar` built on it, draw under a `Scene3D` or in an
  `AnchorLayer3D` laid over a bare `Flutter3dView` or `SceneSurface`,
  which hands them the scene and camera and places them with the same
  projection, occlusion and clamping; `AnchorLayer3D.occluded` answers in
  place of the occlusion ray, as the dungeon's health bars ask the level's
  collision world. Hover never reaches `onTap`: a pointer
  hovering a `Mesh3D` or `Model3D` is told enter, move and exit per widget
  through `onHover`, and a long press goes to `onLongPress`.
- **A `Flutter3dView` with no `RuntimeShaders` among its registries builds
  one for its device's backend**; one the application hands it is used
  instead, and `Flutter3dEngine.runtimeShaders` is whichever is in use.
- **Reduce motion is honoured by default.** While the platform asks for
  less motion (`MediaQuery.disableAnimations`) a `Model3D`'s clip holds
  where it is and a `Particles3D` emits nothing and holds what it has, as
  decorative motion should; `respectReduceMotion: false` on either plays it
  anyway, for motion that carries meaning.
- **A frame is the layout's size times the pixel ratio by default**
  (`DeviceSettings.canvasSize`, `CanvasSize.layout`, capped by its
  `maxPixels`), and a browser's canvas takes the frame's size, so a resize
  is a frame of the new size; `CanvasSize.fixed` holds a size of the
  application's, stretched to the layout.
- **Which settings a frame is drawn with.** A view's
  `ViewSettings.settings` is what every frame is drawn with;
  `ViewSettings.camera` is the settings of the view through the camera.
  When `camera.settings` is given it overrides `settings` for that view
  drawn alone (the first view of a `render` call decides the frame's
  settings).

- **A section cut is discarded where the surface is read**, on every
  backend. `RenderSettings.clipping` cuts colour, the depth pre-draw and
  the pick, and `Raycaster.clipping` answers the same on the host. A node
  the cut reaches is drawn through its lighting model's full stage rather
  than the opaque variant, so the variants keep their early depth; shadows
  are not cut in 1.0. A tap on a view casts with the view's cut, so it
  passes through what the cut took away.
- **Eye-dome lighting** (`PointCloudContributor.eyeDome`, off by default)
  shades a point by the points of its own cloud, at its centre, on the
  host; it is identical on every backend.
- **A billboard is turned on the host** before each view's list is
  built, so a ray or a pick meets the card where the last view turned it.
- **An orthographic lens with `pixelsPerUnit` is resolved at the pixel
  size of the view it is drawn into**, which the renderer tells the
  camera before each frame (`CameraNode.drawnProjection`).
- **The NaN tracer's report.** A `ValueTracer` installed on a renderer
  checks every resource a pass writes immediately after that pass and
  before its texture can return to the pool; `ValueTrace.first` is the
  earliest pass in the frame's order that left a NaN, an infinity, or a
  value outside the range given by the tracer's own `ranges`, else the
  writer's `FrameGraphBuilder.declareRange`, else
  `ValueTracer.engineRanges`. A resource the backend cannot read back as
  floats is reported in `unchecked` with its reason, never as clean.
  Without assertions the tracer checks nothing unless `releaseBuilds` is
  set.
- **The parity probe draws the frame on the software reference** from the
  same scene, with copies of its meshes and textures on the software
  device for that one render and the scene restored before it returns;
  what it cannot copy it names in `notMirrored` and leaves out, and never
  draws from another device.
- **The viewer reads the network unregistered.** `ModelViewer3D` reads an
  `http:`/`https:` `source` with its own `NetworkAssetSource`, unless the view's
  `ModelDecoders` registers that scheme, which then wins.
- **A video texture is one handle.** `VideoTexture.texture` is the same
  handle for the whole stream; a frame written while the previous one is
  in flight is dropped, never queued; a YUV frame given a renderer is
  drawn into it through the `VideoPlanes` stage by the same equation the
  host conversion uses, where the device writes textures in their own
  format; a browser's `<video>` element is copied into it on the GPU
  through `PlatformTextures.overwriteFromPlatformImage`; frames a native
  platform holds on the GPU arrive through `PlatformTextures` in a minor.
  On the web a device is `PlatformTextures<JSObject>` and lists the
  `PlatformImageKind`s it takes; an object of another kind is refused with
  a `DeviceResourceException`.
- **XR asks the room through the base.** `XrSession.hitTest` is on the base
  and refuses `XrCapability.hitTest` by default; every runtime that casts
  rays into the room (WebXR now, ARKit and ARCore in a minor) answers this
  one call, nearest first, with the hit's pose +y along the surface normal;
  an empty answer means nothing was hit, a refusal means the runtime cannot
  look.
- **A device reading is the platform's own.**
  `DeviceReading.thermalPressure` is on ADPF's headroom scale (1.0 is
  severe throttling) on every platform, null where nothing is reported,
  and read at most once a second.
- **An immersive XR frame is the swapchain's size.** While an immersive
  session runs, `Flutter3dView` draws its frame at the swapchain's per-view
  size times the view count, not at the widget's size. Under
  `SimulationPlacement.isolate`, each XR frame's external readings reach
  the placed simulation's loop before the step that takes them.
- **A multiview pass places each view through its own matrix.** A pass
  may carry `viewTransforms`, one clip-space matrix per view of its mask;
  the device applies each to the position the vertex stage writes in that
  view, after the stage. Without them, a stage places each view itself
  through its view index.
- **Multiview changes how a stereo frame is drawn, never what.**
  `RenderSettings.multiview` (off by default) draws the views as the
  per-viewport path draws them, except that what a stage computes from the
  camera besides the position is the first view's. A frame it cannot serve
  draws a viewport at a time and says why in `FrameResult.multiviewDeclined`.
- **Multiview is a build of wgpu natively, never Impeller.** WebGL2 with
  `OVR_multiview2`, and the wgpu device in an application built with
  `flutter3d_wgpu`'s `multiview` user define on a Vulkan, Metal or
  Direct3D 12 adapter that draws two views, list `DeviceFeature.multiview`;
  Impeller cannot (flutter_gpu has no 2D array texture, layered target or
  view index). A multiview pass on wgpu draws views 0 to n-1 without a gap.
  `xrDevices()` opens wgpu for a headset only where it has multiview, and
  the platform's own device elsewhere.
- **The room hides the scene where it is nearer.** An AR session that asks
  for `depthOcclusion` hides the scene wherever the room's depth
  (`EnvironmentDepth`: metres along the view axis, nought or infinity where
  unmeasured) is nearer than the surface buffer's, in the view the depth
  was measured from, colour and alpha together.
- **A draw range is a window of one buffer.** `MeshNode.drawRange` draws
  `count` indices from `first` through the HAL's index window on every
  backend. The colour, motion, outline and pick passes draw that window,
  and the shadow passes draw `shadow` when it is given. A window past the
  end is drawn to the end. A ranged node is never batched or
  cluster-culled. What a node's `drawRange` does not draw is not hit: the
  pick pass draws the same window, and `Raycaster` tests only the
  triangles and instances in it.
- **A line's width is pixels or metres.** `LineSetNode` and `ModelLines`
  hold float32 points in their node's space; the width is pixels, or
  metres with `PointSizing.scene`, read by `PolylineVertex` from
  `viewport.w` and `viewport.z`. Nought in both is the polyline as it was.
- **Sub-emitted particles replay.** They are made after the step that set
  them off, in pool order, from their own emission's random stream, so the
  same seed and the same steps give the same particles.
- **A material's time is the frame's.** A version 5 material's `time`,
  `deltaTime` and `frame` are the frame's `MaterialTime`; a view fills it
  from its `TimeSource`, and settings that hold none read the renderer's
  own clock.
- **A checking device sees what a node touches.** On a `ValidatingDevice`,
  the renderer declares each frame-graph node's bound reads and writes
  around its execute, so a node that touches a graph resource it did not
  declare, or writes one it declared only read, is a
  `HalContractViolation` naming the node.
- **A scene depth reading is last frame's.** A `SceneDepthReading` is the
  depth one full-frame view saw last frame, reduced to 256×128 cells; it
  answers nothing for what was hidden, off view, or moved since, and is
  dropped when the scene's origin moves.
- **Feature edges come from the geometry.** `RenderSettings.edges` draws
  the creases and rims of opaque meshes that kept their source data, found
  once per mesh by `findFeatureEdges`, as renderer-owned line sets in the
  scene pass only. They are never in the scene graph, never picked, and
  never cast shadows. Off by default.
- **A patterned line's stages share one block.** `PolylineVertex` and
  `PolylinePatterned` read one `MaterialParams` (`viewport`, `pattern`); the
  renderer writes the view size and the frame's time into both.
  `LightingModel.pbrLayeredFull` draws no point-light shadow and no
  lightmap, which is how it fits in sixteen samplers.
- **The editor's undo covers the ground's paint.** Each step restores
  `Editing.terrainLayers` with the level, and a mask held there is never
  painted in place.

## Names

The units above are half of what a name promises; the other half is how it
is spelled and what its verb means. Item 28 of
`tasks/1.0-scope-additions.md` settled these for 1.0, and the structure
rules hold them over every published API snapshot (`tool/structure/naming.dart`).
`dart fix` carries each rename made for them, from the migration table.

- **American spelling in identifiers**, as Flutter and Dart spell theirs:
  `color`, `center`, `meter`, `behavior`, `gray`, `normalize`, `isCanceled`.
  The docs may stay British. A word written into a file keeps its spelling
  until the format's version moves it — a tool's `boundsCentre` — because a
  file is read by the reader's wire table, never by a Dart name. Level
  format 5 moved its keys (`behaviors`, `behavior`, `texelsPerMeter`), and
  its lift reads the British ones of format 4. The shader ABI's entry
  points, block members and samplers are identifiers too, bound by name on
  three backends (`SceneColorCopy`, `LayerInfo.scene_color`), and a rule
  reads `api/flutter3d_shaders.abi` for British words as it reads the Dart
  snapshots.
- **No public type takes a name Flutter exports.** A widget file imports
  `widgets.dart` or `material.dart` beside the facade, and those are built
  from `foundation`, `rendering` and `services`, so a type of ours named
  like one of theirs needs a `hide` there: the engine's camera onto a
  viewport is `CameraView` (Flutter's `RenderView` is a render tree's
  root), a credits table's section is `LicenseSection`. A collision kept
  with a reason is one with `dart:ui` or `dart:io` only (`Scene`, `Link`),
  which a game imports under a prefix to reach beneath Flutter.
- **No public signature names a record.** What a caller reads (a return
  type, a field, a getter), what it passes (a parameter, a callback's
  argument), a type argument and a typedef are `final` classes with named
  fields, `==` and `hashCode`, so each can gain a field in a minor; a
  record never can. A joint takes a `JointMotor`, not `(speed: …,
  maxForce: …)`, a body's collision filter is a `CollisionFilter`, and a
  workgroup's three axes are a `WorkgroupId`: no list lets a record stand,
  however fixed its shape looks. What an outside author
  implements is a base class, or a
  base mixin class to mix in beside a superclass of its own, so a member a
  minor adds arrives with a body.
- **A subscription answers a `Registration`.** No public field or setter
  holds a function a second subscriber would replace: a listener is added
  with a method that answers a `Registration` (`Renderer.addDebugLines`,
  `Breaches.onHole`, `RunSession.listen`), a function one owner hands in
  is a final constructor argument, and a call that starts something
  answers the `Registration` that stops it, never a closure. A strategy
  a class consults for an answer is listed with its reason.
- **A creation callback is `onCreated`** on every widget of the engine's,
  handed what that widget made (`Flutter3dView`'s engine, `Scene3D`'s
  controller).
- **One teardown verb per type.** `dispose()` ends an object's life, and
  `close()` is for a connection or a stream (a socket, a feed, a writer of
  rows, an HTTP client); a `close()` answers a `Future` when IO must finish
  before it returns (`AudioBackend.close`, `DesktopInput.close`). The
  structure rule checks only the verb; which of the two a type means is
  read in review. A handle a graphics device
  made has one owner, who disposes it once: a second `dispose` asserts in a
  debug build, a disposed handle used again is named by `debugCheckLive` in
  a debug build, and the device's own `dispose` ends every handle it made
  (the whole contract is on `GraphicsDevice`). A `stop()` beside `dispose()`
  is a state transition (`start()` may follow it) and its doc says so, as
  `PointerLock.release()` is the other half of `capture()`. A synchronous
  `release()` that ends its object counts as a teardown verb and is
  `dispose()`; a frame-graph node's is called by the registration that put
  it in the frame, when that is cancelled.
- **Creation verbs.** `create` is synchronous (the GPU's `create…Async` is the
  asynchronous variant of a synchronous one); a device or a session is
  opened (`open`, asynchronous); an asset is loaded, bytes are decoded, text
  is parsed. A read that empties what it reads is `drain`. `make`, `take`
  and `get` are not verbs here, except the ECS's own `get`/`set`.
- **Units are not in names** unless the unit is not the contract's: no
  `Degrees`, `Deg`, `Millis` or `Ms`. A field of view is `fieldOfView`, in radians.
  A file that stores degrees or milliseconds keeps them, and its reader and
  writer convert.
- **A boolean reads as a question**: a getter starts with `is`, `has`,
  `can`, `uses`, `supports`, `did` or `was`, or is a third-person verb
  (`castsShadow`). A settings field stays bare (`enabled`). No `bool`
  parameter is positional: `setDepthWrite(enabled: false)` says what `false`
  means.
- **Constants are lowerCamelCase**, as Effective Dart asks: `f3dVersion`,
  not `kF3dVersion`.
- **Settings.** A settings type is `…Settings` (a HAL type is
  `…Descriptor`; a declaration made to a registry, such as `FormatSpec` or
  `ToolSpec`, is `…Spec`). It is `final`, its constructor is `const`, and
  its `copyWith` takes every field the constructor sets. **A nullable field
  is reset with a `clear…` flag**: `settings.copyWith(clearLabel: true)`,
  because `copyWith(label: null)` cannot tell "keep it" from "remove it".
  The flag beats a sentinel `Object?` parameter because the field keeps its
  type, and it beats a `T? Function()` wrapper because setting a field stays
  `copyWith(label: 'x')`.
- **Every public number says its unit in its doc**, or that it has none (a
  fraction, a ratio, a count). The rule counts the numbers that do not yet,
  per package, and the count only comes down.
- **A mask is 32 bits.** Render layers (`SceneNode.layerMask`,
  `CameraView.layerMask`), light channels (`lightChannels`,
  `LightNode.channels`) and collision layers (`Collider.layer` and `mask`)
  are 32-bit masks on every platform, bit 0 the default layer. Every layer
  is `RenderLayers.all`, `LightChannels.all` or `Layers.all`,
  `0xFFFFFFFF`; a bit above 31 is no layer. No public default is `~0`,
  which is 64 bits on the VM and 32 on the web: the rule `a mask is 32
  bits, and no public default is ~0` reads every snapshot for it.
- **The compile-time defines a build may set are part of the contract.**
  They are `FLUTTER3D_PHYSICS` (the name of the physics backend a build asks
  for, looked up in the backend table `physicsBackends` of
  `flutter3d_physics_native` and read as `askedPhysics`: `dart`, `native`
  (also `core`, the default), `rapier` once a game adds
  `RapierPhysics.entry`, or a package's own `<package>.<name>`; a name
  nobody registered runs on the core and `physicsFallbackReason` names it),
  and `FLUTTER3D_TIMINGS` and `FLUTTER3D_TIMINGS_WINDOW` (the frame timing
  log and its window). A define keeps its name and meaning for all of 1.x;
  bare backend names are the engine's (`PhysicsBackends.engineNames`), and a
  recording names its backend as the table does (`Demo.physics`), so a
  replay that cannot have that backend refuses rather than playing on
  another.
- **Engine names of 1.0 are frozen, later ones are `f3d.<name>`.** The bare
  data-plugin sections (`DataSections.engineSectionNames`), build steps
  (`BuildStep.builtIn`) and backend ids (`BackendId.values`) of 1.0 stay as
  they are; a section, step or backend the engine adds later is
  `f3d.<name>`; an outsider's is `<package>.<name>`, and
  `BackendId.normalize` never aliases a dotted id. The build notes a
  project's bare or `f3d.` step, and `doctor` notes a plugin manifest
  naming an undotted backend outside the five.
- **`point` is a scene point, `position` a place in the world.** A hit's
  scene-relative `Vector3` is `point` (`HitResult`, `PickResult`,
  `ContributorHit`, `PointHit`, `ModelViewerTap`) and its `WorldPosition`
  is `position`; the copy of a batch or the point of a cloud is
  `instanceIndex`.
- **`ModelViewer3D` speaks the package's words**: `source`,
  `semanticsLabel`, `placeholder`, `clearColor`; its docs name the
  `<model-viewer>` attributes they stand for.
- **Five singletons are process-wide, and only five.** `Gamepad.instance`,
  `GamepadPlatform.instance`, `PointerLock.instance`,
  `PointerLockPlatform.instance` and `HotSwap.instance` hold what there is
  one of per process (a platform channel, a federated plugin's platform
  interface, hot reload); the engine reads each through a reference a test
  replaces. `HotSwap.instance.deviceClass` is set once at start. The
  structure rule's list, `processWideSingletons`, names each with its
  reason.

## Plugins

What an outside author's plugin may name, take and rely on, beside the
units and the files above.

### Namespaces (D23)

- **Every name a plugin registers is `<namespace>.<name>`**, its namespace
  being its id up to the first dot: a component, an event, a phase, a
  snapshot part, a field, a subsystem, a quantity, an MCP tool, a render
  step, a lighting model. Bare names and `f3d.` names are the engine's.
- **A plugin's namespace is the name of the package that ships it.** A
  plugin id is lower case letters, digits, `_` and `.`, starting with a
  letter; the part before the first dot, its namespace, is the name of the
  package that ships it. `f3d` is refused as a namespace to every plugin
  from outside the engine (`PluginManifest.idProblem`), as the engine's
  areas are. Ids have no `-`: `acme-ink` is no package name, spells no
  shader identifier and would share an asset scheme with `acme_ink`.
- **The engine's own anchors, frame resources and render steps are
  `f3d.<name>`** (`f3d.after_bloom`, `f3d.scene_color`, `f3d.color_grade`),
  lower case with underscores, since `f3d.pipeline` version 2. A file
  written before names them without the prefix and with spaces
  (`after bloom`); a version 1 pipeline is lifted to the new words, and
  `RenderAnchor.named`, `RendererSteps.named` and `anchorNamed` find an old
  word too. A word without a dot was always the engine's, which is what
  makes the renaming mechanical. A frame's pass names are reports, not
  registrations, and keep their spelling. The structure rule `a render name
  carries its namespace, f3d. for the engine` holds both halves.
- **A lighting model is `<namespace>.<Name>`, its shader `<namespace>__<Name>`.**
  A shader's entry point cannot carry a dot, so the stage is the same word
  with the dot made `__` (`LightingModel.shaderNameOf`), and its vertex
  stages follow (`acme_ink__InkVertex`). `__` is refused in a plugin id and
  in a model's own name, which keeps the two spellings one to one. A
  `.f3dmat` source names its material bare (`material Ink`); the namespace
  is the plugin's that ships it. A file names the model by
  `LightingModel.name`; the `<namespace>_<Name>` a file wrote before reads
  as the registered model it meant, and the built-in models keep their bare
  names (`Pbr`).
- **The engine's rights go by list, never by prefix.**
  `PluginManifest.engineNamespaces` is the packages this repository
  publishes, and published at 0.8.5; a package that is never published
  (`flutter3d_demo_content`) is not on it. Every engine plugin is named
  after the package that ships it, as every other plugin is
  (`flutter3d_post.bloom`). The ids of 0.8's never-published
  `flutter3d_addon_*` plugins are read as the ids of today
  (`flutter3d_addon_light.bloom` as `flutter3d_post.bloom`), and no plugin
  from outside may take one of those namespaces. A data or Wasm plugin is
  never the engine's, whatever its document says. The list is checked
  against who ships the plugin: the generated `plugins.g.dart` names the
  package that marks each plugin (`PluginGroup.marked`), and
  `PluginManager.installAll` refuses an id in one of
  `PluginManifest.engineNamespaces` that another package marks.
  Conformance holds the same when `PluginHarness.package` is given.
- **The engine's areas are frozen at 1.0.0.** `PluginManifest.reservedAreas`
  (`light`, `level`, `physics` and the rest) cannot be a plugin's
  namespace, and the set does not grow in a 1.x minor: an area added later
  would refuse a plugin already installed under that name. An area a minor
  brings goes under `f3d.`: an MCP tool `f3d.<area>.<tool>`, an event
  `f3d.<area>.<name>`, a VM extension `ext.flutter3d.f3d.<area>.…`, or a
  name with an upper-case letter, which no plugin id can have. The
  application's own MCP tools are refused an area as their namespace too.
- **A simulation profile's name is its identity** on every tape and hello,
  so a plugin's profile is `<namespace>.<name>` and bare names are the
  engine's: a subsystem a plugin registers under a bare profile the engine
  does not define, or another namespace's, is refused.
- **An asset scheme is a plugin's namespace with `-` for `_`**, or that and
  `-<name>` (`acme-frost-pak`), and never one of
  `AssetSources.reservedSchemes` (`http`, `https`, `file`, `asset`, `data`,
  `blob`, `package`, `hub`, `f3d`), a set frozen at 1.0.0.
- **A manifest key a minor after 1.0 gives a meaning to is read only from a
  manifest whose `apiVersion` is that minor or later**
  (`PluginManifest.manifestKeysSince`, empty in 1.0); an older manifest
  keeps it in `extra`, unread and never refused. Keys an outside tool adds
  are `<package>.<key>`; `doctor` notes a bare unknown key.

### The plugin API's number

`PluginApiVersion.current` is what a plugin is refused against when it
needs a newer minor than the engine provides. Its minor moves in the
release that adds anything a plugin can call: a member of
`flutter3d_plugin_api`, `flutter3d_fields` or `flutter3d_plugin_runtime`,
or of a registry another package hands a plugin (`RendererSteps`,
`ModelDecoders`), or of a hook a plugin implements or a context object one
is handed (the hook table of `flutter3d_plugin_api`'s API.md and the types
`hookContextTypes` lists in `tool/structure/repository.dart`); `McpTools` and the tool values are the plugin API's own,
in `tools.dart`, beside no server. A structure rule compares those
snapshots with the last 1.x release and fails while the number has not
moved. A plugin writes the number it was written against as a literal,
`PluginApiVersion(1, 0)`, never `current`.

**The package's own number is the engine's.** `flutter3d_plugin_api` is
released in lockstep with the engine, as every other package on the
engine's number is: each engine package pins its siblings, this one
included, to its own minor (`'>=1.3.0 <1.4.0'`), and a plugin constrains
it with a caret on the oldest minor it uses (`^1.3.0`). Two numbers do two
jobs: the package version says which release a member arrived in and is
what pub resolves, and `PluginApiVersion` is what an engine checks a
plugin against at install. SUPPORT.md says which packages are off the
engine's number and why.

### What a plugin may touch

- A plugin's view of the fields writes only a field that plugin declared,
  and only while it touches the simulation; anything else comes back read
  only.
- A hook an outside author implements, and a callback one writes, takes
  one context object that can gain members, made by the engine for the
  call: never an object the application holds too, such as its settings,
  a view or the device, whose members grow for their own reasons. The
  exceptions, the hooks handed one value and the types declared contexts
  are named with their reasons in `tool/structure/repository.dart`
  (`hookParametersAllowed`, `hookValueParameters`, `hookContextTypes`).
- The registries a plugin is handed and the host are the engine's to
  implement; the section "Implemented by the engine only" names them. A
  subclass outside the engine is not covered by semver. A test stands in
  for them with `PluginTestHost` and its `TestLoop`, `TestEvents`,
  `TestComponents` and `TestSnapshots`, which the engine keeps compiling.
- A system's `reads` and `writes` name the state it touches, and the
  engine's loop names every pair in one step phase where one writes what
  the other touches and neither is ordered against the other. **A system
  that declares no reads or writes is never checked**: an empty
  declaration says nothing, and is read as nothing.
- **A system that throws.** A step-phase system that throws fails the step
  loudly: the exception leaves `EngineLoop.step`, and the step is not
  carried on as if nothing happened, because a step a replay cannot
  reproduce is worse than one that stops; its error reaches whoever ran
  the step, after a `PluginFaulted` with `quarantined` false. A frame-phase
  system that throws is quarantined: the engine's loop leaves it out of
  every later frame, runs the rest of the frame, lists it in
  `EngineLoop.quarantinedSystems` and publishes a `PluginFaulted` on the
  frame channel. Re-adding the system, or switching its plugin off and on,
  lets it run again. A run condition that throws counts as its system
  throwing. Switching plugins at a step boundary never loses the boundary to a
  throw: an `uninstall` that throws switches its plugin off anyway (its
  registrations are withdrawn after `uninstall` returns or throws),
  `PluginStatus.reason` and `error` say what it threw, and the rest of the
  batch is applied and journalled.
- A Wasm module's saved state has one shape whichever runtime wrote it:
  memory and the exported mutable globals by name, with what only the
  interpreter reaches kept apart and out of the digest. A runtime that
  counts no fuel is refused a simulating module under a bit-exact profile.
- **A manifest's `backends` are `BackendId`s**: the meaning of each entry
  is the backend whose device answers that `GraphicsDevice.backendId`.
  The engine's own are `cpu`, `impeller`, `webgl`, `webgpu`, `wgpu`
  (`BackendId.values`); an outside backend's is its own constant. The key
  is read through `BackendId.normalize`, so `WebGL2`, `webgl2` and `webgl`
  are one backend, and `runsOn` compares both sides normalised. A view
  that draws tells its plugins the device's id as `PluginHost.backend` and
  installs a plugin whose `backends` leave that device out switched off,
  with the reason.
- **A run condition** (`SystemSettings.runIf`, `SystemSetSettings.runIf`)
  is asked each time its system is about to run. In a step phase it is
  part of the simulation and reads no clock. A system held back keeps its
  place in the order.
- **A render node that throws is quarantined, and its first failure is
  reported once**, through `RendererSteps.onFault`, as a `PluginFaulted`.
  The engine's loop republishes every such report from a
  `PluginFaultSource` among its registries and their companions on the
  frame channel.
- **A pass contributor that throws is quarantined too, and the frame goes
  on.** Whatever the engine asks it (`encode`, `boundsFor`, `hitTest`,
  `encodeReactive`, or a getter it reads first), a throw leaves it out of
  the rest of that frame and every frame after; it is reported once, as a
  `PluginFaulted` of kind `contributor` naming its `contributorName`, and in
  `FrameResult.contributorFailures`. Adding it again lets it draw.
- **An editor listener that throws costs only its own hearing.** Its
  plugin is reported as a `PluginFaulted` of kind `listener`, whose
  subject is the event's name, never quarantined; the listeners after it
  still hear the event.
- **Only render nodes are told of a restore in 1.0.** A contributor, a
  workload, a field upload or a skinning hook a plugin adds is not; a
  minor may give them a `restored` with an empty default body.
- **After a device loss, the renderer calls `RenderNode.restored` on every
  node placed through `RendererSteps`**, in placement order, application
  nodes first. It does so once `recoverFromLoss` has re-run the
  `deviceResources` recipes, and when `Renderer.create(replacing:)` takes
  the nodes over (`sameDevice` false on a new device). A node that throws
  there is quarantined.
- **A plugin manifest reads `optionalDependsOn`** (installed first when
  present; a missing or switched-off one leaves the plugin installed and
  strands nothing), **`conflicts`** (the plugin that names the conflict is
  left switched off, `PluginStatus.refusedBy` `conflicts`, whichever came
  first; enabling into a conflict throws naming the key), **`requires`**
  (device features by `DeviceFeature.name` and limits as `name>=n`, held
  to the `PluginDevice` the host hands the manager; without one nothing is
  checked; a `Flutter3dView` holds every plugin's `requires` and
  `nativeApis` to the device it opened, and an `EngineLoop` built without
  `pluginDevice` checks neither), **`permissionReasons`** (one sentence per permission the
  plugin asks for, shown wherever the permission is, a reason for an
  unasked permission refused) and **`nativeApis`** (the API under a
  backend, lower case, beside `backends`, never new backend names).
  `PluginManifest.reservedKeys` is empty at 1.0.0-rc.3; a key added later
  is reserved first and read only by the version that gives it meaning.
  `<package>.conformance.json` carries the manifest the checks were judged
  on under `manifest` (optional in version 1); `doctor` and
  `plugin.report` show it, and `doctor` reports a plugin whose `conflicts`
  names another installed plugin as a problem.
- **An editor says what happens to its document through
  `EditorEventRegistry`.** Selection changed, document opened, about to be
  saved, saved and closed, play started and stopped, undo and redo, each
  an `EditorEvent` named by a stable word and heard through a
  `Registration` scoped to the plugin; listeners hear in install order,
  the application's first, and one that throws is reported and costs no
  other listener its event. `document.saving` comes before the document
  is written and only for a save the editor will make. The MCP editor
  server answers the same events to an agent through `editor.events`.

### Implemented by the engine only

These types are `base` classes the engine implements and a plugin, a
system or a view calls. A member they gain in a minor arrives with a
default body. A call grows by a field of a settings object where it takes
one, and otherwise by an optional named parameter a caller may leave out.
Every call written against 1.0 keeps compiling. A class outside the engine
that extends one of them is not covered by semver: a new parameter of an
abstract method is one its override must add.

- `flutter3d_plugin_api`: `LoopRegistry` (`addSystem` grows by a field of
  `SystemSettings`; `addPhase` and `addAssimilation` by named parameters),
  `EventRegistry`, `ComponentRegistry`, `SnapshotRegistry`,
  `DataSectionRegistry`, `SceneBindingRegistry`, `EditorHintRegistry`,
  `EditorEventRegistry`, `PluginHost`, `PluginScope`, `SimWorld`, `SimCommands`, `SimQuery`,
  `LoopContext`, `AssimilationContext`, `RenderProgramFrame`,
  `EventDigestSink`.
- `flutter3d_fields`: `FieldRegistry`, `SubsystemRegistry`.
- `flutter3d_sim`: `SimulationQueryRegistry`, `SimulationHandle` (the
  engine implements it in this isolate or in another).
- `flutter3d_elements`: `ElementFields`.

The contexts in this list (`LoopContext`, `AssimilationContext`,
`RenderProgramFrame`) only gain members; the engine makes them and hands
them to a system, which never implements one. `addSystem` is the call
rc.3 grew (`runIf`, `inSet`): it takes `SystemSettings` from rc.2 on, a
`final` class with a `const` constructor (`after`, `before`, `reads`,
`writes`, `runIf`, `inSet`), so that growth is a field and breaks nobody;
`configureSet` takes a `SystemSetSettings` of its own from the start.

## Where the surface grows in 1.x

A shape published in 1.0 that a later feature needs to widen says here
how it widens, so the feature arrives as an addition. Each sentence is
the member's doc as well; the vertex layouts, the instance record and
the surface buffer's depth say theirs in the sections above.

### Views and frames

- **Picking.** `Renderer.pick(PickRequest)` answers a `PickResult`, and
  `pickPixel` is its node. A minor adds what a pick reports about a mesh
  (a normal, a radius) as fields of `PickResult` and `PickRequest`,
  never as a second pick method. **`PickResult` names a mesh and only a
  mesh**: what a contributor draws (a splat, a point of a cloud, anything a
  `PassContributor` encodes) answers from the same pick as a
  `ContributorHit` in the `ContributorHits` handed as
  `PickRequest.contributors`. The frame that answers the pick asks each
  active contributor's `PassContributor.hitTest(ContributorHitContext)`
  along the ray through the point and fills the holder nearest first
  before the pick's future completes. A request without one asks no
  contributor, and a contributor that does not override `hitTest` is never
  hit. `PickResult.depth` is how far along the pick's ray the surface is,
  from the near plane (the measure `ContributorHit.distance` uses), and
  `PickResult.point` is that point in scene space and `PickResult.position`
  the same place in the world, a `WorldPosition`. Both are read off
  the frame that answered the pick through the `ObjectIdDepth` stage,
  which writes each surface's depth on the view axis beside its id in a
  second RGBA8 target, and both are null with a bundle that has no such
  stage. `ContributorHit` (contributor, node, element, distance,
  point, part, clippable, occludable) and `ContributorHitContext`
  (which carries the frame's `clipping`) grow by optional fields and
  members. The frame holds a contributor's hit to the picture: a hit the
  section cut takes away is dropped unless `clippable` is false, a hit
  behind the mesh under the point is dropped unless `occludable` is
  false, and a hit with neither a distance nor a point is kept.
  Particles and `MeshOverlay` answer with `clippable` false, as they are
  drawn uncut; what an overlay draws through the model is not
  `occludable`; splats are not cut, as they are drawn whole.
  `SceneEncodeRequest` grows by optional fields (`layerMask`, `meshes`,
  `cullMode`, `overrideMaterial` since rc.3), each null drawing what rc.2
  drew. An instanced batch answers
  as the batch, with `PickResult.instanceIndex` naming the copy; `Raycaster`
  answers the same copy as `HitResult.instanceIndex`, and a point of a
  `PointCloudNode` through `Raycaster.intersectPoints` as `PointHit.instanceIndex`.
- **A photo's rows.** `capturePhoto` hands each block to `onRows` as a
  `PhotoRows`. A minor adds what a block of rows carries (its format, its
  alpha mode, a frame index) as fields of `PhotoRows`.
- **A tap.** `Tap3D.onTap`: a minor adds what a tap carries here
  (pressure, buttons, the device kind); hover and drag arrive through
  callbacks of their own and never reach `onTap`.

### Assets and data

- **The network.** The engine never registers a source for `http` or
  `https` in the shared `ModelDecoders` table; it ships a network source
  the application registers under the scheme it chooses, and a widget of
  the engine that reads the network uses its own instance and registers
  nothing.
- **The engine's network source.** `NetworkAssetSource` sends its headers
  only to the file's own origin and refuses a reference inside the file
  that leaves it; a byte range a server ignores is cut from the whole file,
  never a different answer; `NetworkAssetCache` keeps a whole file only
  when the server gave a validator, and its entries live in the reading
  isolate.
- **Meshes.** `MeshData` is a triangle list for all of 1.x; lines and
  points are `ModelDocument.lines`, a member of their own, as `splats`
  is, never a topology field a 1.0 writer or hook would read as
  triangles. The glTF writer writes them back as LINES and POINTS
  primitives; strips and loops come back as the segments the loader made
  of them.
- **A field's grid.** `FieldTransform.cellSize` is the spacing on all
  three axes; a minor may add per-axis spacing and an orientation, and
  `cellSize` then throws for a transform that has them, so a 1.0 reader
  fails loudly instead of mis-sampling.
- **A place on the Earth.** `GeoOrigin.frame`: `frame` names
  east-north-up for all of 1.x; a minor adds other frames (an Earth-fixed
  globe) as an instance member and the document's `frame` key, which a
  1.0 reader already refuses by name.
- **Readback.** `readbackFormats` are the formats every device reads
  back, unchanged in 1.x, and `GraphicsDevice.readback` answers RGBA8 for
  all of them. `readbackLevel`, taking a `TextureCopyLocation` and an
  extent, answers the texture's own texels for `readbackFormats` on every
  device; float and depth formats are refused by
  `DeviceFeature.floatReadback` and `depthReadback`, both reserved since
  1.0.0-rc.2, until a device lists them.

## A bridge to a package at 0.x

A 1.x package names a type of another package in its API only where that
type is the point: a Flame component, a `SoLoud` a game already holds. A
type of a package at 0.x is one whose next minor may change it, so a 1.x
signature that names it would break with it and no major of ours would
say so. One 1.x package does it on purpose, a bridge whose own minor
follows its counterpart's:

- `flame_flutter3d` takes `tiled`'s `TiledMap`, `TiledObject` and
  `TileLayer`, the map a Flame game loaded through `flame_tiled`.

Four packages whose signatures cannot leave such types out are outside
the 1.0 promise: `flame_multiplayer_dashwire` (`dashwire`'s
`WireConnection`), `flutter3d_lints` (a `Plugin` of
`analysis_server_plugin`, and the analyzer's `CompilationUnit`),
`flutter3d_editor_play` (`vm_service`) and `flutter3d_education_lti`
(pointycastle's and dart_jsonwebtoken's keys). They carry the engine's
number like every package that names a sibling, so the number says which
engine release each goes with; SUPPORT.md names them, and each type that
puts one outside is a reasoned entry of `thirdPartyTypeAllowed`
(`tool/structure/repository.dart`).

Each constrains its counterpart to one 0.x minor, and when the counterpart
moves to its next minor the bridge releases a minor of its own that
follows it; a user upgrading one upgrades the other. Everything else wraps
a 0.x type in one of its own (`PadDevice` over `pad_input`, `ToolSpec`
over `dart_mcp`). A structure rule reads which package declares each
third-party type a 1.x snapshot names, and a type of a 0.x package needs
the bridge's entry in `zeroThirdPartyFollows`
(`tool/structure/repository.dart`) saying so.
