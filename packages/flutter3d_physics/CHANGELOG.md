## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.

## 1.0.0-rc.3

- **Breaking (behaviour): a walk up a slope keeps its speed.** On the
  ground, `CharacterController` lifts its horizontal motion and velocity
  onto a walkable face it meets, where it stripped the part that ran into
  the face and the floor press with it: about 14 m/s² lost on a 14° ramp.
  Every API is unchanged; a run recorded over slopes walks differently, and
  `ground_parity_test` is re-recorded.
- **Physics backends are a table by name.** `PhysicsBackends` holds a
  `PhysicsBackendEntry` per backend a build or a recording can name: the
  reference `dart` from the start, the core and Rapier as their packages
  register them, and a package's own as `<package>.<name>` (a bare name
  from outside the engine is refused). An entry makes its backend from a
  `PhysicsBackendRequest` and says how to load it first; `lookup` answers
  null for a name nobody registered, and `unknown` says why in a sentence.
- **One `QueryFilter` drives every query.** A mask, an ignored collider,
  whether triggers count and an `allow` predicate, taken as `filter:` by
  `rayCast`, `sweep`, `depenetrate` and `overlap` beside their own
  parameters, a query meeting what both allow. Each query's default for
  triggers is in its doc: a ray, a sweep and a depenetration meet only what
  blocks, an overlap meets triggers too.
- **A body is frozen kinematic and let go.** `RigidBody.isKinematic` is a
  setter, and `kinematic:` a constructor parameter. Made kinematic a body
  stops and drops the push it had gathered; released, it keeps the velocity
  it was driven at. The save writes `kinematic` only while it is on, so every save and
  digest of a body that never switched is what it was.
- **A body names how its contacts combine.** `CombineRule` (the geometric
  mean, the average, the smaller, the product, the larger) as
  `RigidBody.frictionCombine` and `restitutionCombine`; one named wins over
  none, the later of two over the earlier, and with none a pair combines as
  it always did.
- **A joint takes a motor through the backend.** `JointRequest(motor:)`,
  `JointPhysics.motorTypes` and `JointPhysics.setMotor`, which refuses by
  default. `JointMotor` lives here now, so the one a game builds goes to any
  backend; `flutter3d_physics_native` still exports it.
- **Breaking: `RigidBody.inverseMass` is a getter.** It was a final field
  of the same type and answers 0 while the body is kinematic; every read
  compiles as it did.
- **A backend is held to the behaviour, not only the signatures.**
  `package:flutter3d_physics/conformance.dart` has the physics-backend
  conformance checks: `physicsBackendChecks`, in four lists (the query
  filter on all four queries, the kinematic switch, joint motors, the
  combine rules), each a `PhysicsCheck` a backend's tests run against it,
  declining with `PhysicsCheckDeclinedException` where it lacks joints or
  a motor.
  The reference passes every check it is asked.
- **A push reaches a backend that steps its own bodies.**
  `package:flutter3d_physics/backend.dart` exports `RigidBodyPushes`:
  `drainPushes(dt)` hands a backend the force and torque a game gathered
  with `applyForce` and `applyTorque`, as velocity, before its engine
  steps. `pushChecks` (a force and a torque pushing once, then forgotten)
  joins `physicsBackendChecks`.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, the liquids live in their world.**
`1.0.0-rc.1+1` of the same day already let a caller retire spilt
particles. Since then a liquid and a cloth take their world's gravity and
air, puddles form, a drop flies as one body, and a liquid's shapes are
solved once and shared between vessels. A collider is heard through a
subscription, `applyImpulseAt` is `applyImpulse(impulse, at:)`, a
setting's time is a `Duration`, and every `tuning` is `settings`.
`FluidWorld`, the cloth settings and a collider's listener are changed by
hand; `dart fix` and `migrate` rewrite the rest.

- **Breaking: `RigidBody.inverseInertiaWorld` is
  `inverseInertiaOriented`.** The tensor is turned by the body's
  orientation in the physics frame relative to the floating origin, not
  in world space, which is doubles. `dart fix` renames every use.
- **Breaking: the step's bookkeeping leaves the types a game holds.**
  `RigidBody.drainForces`, `integrateOrientation` and `updateSleep`,
  `CollisionWorld.refreshReporter` and `SweptContact.set` were the
  integrator's and the world's own steps, documented as nobody else's, on
  public types; they are the package's now. `CollisionWorld.reindex`,
  `clearKinematicDeltas` and `Collider.clearDelta`, which a hand-written
  step does call, are in `package:flutter3d_physics/backend.dart`.
  `CollisionWorld.update` stays where it was. The migration adds the
  import.
- **Breaking: `BodyForceContext.step` is `dt`, and `Dynamics.sleepAfter` is
  `sleepAfterSeconds`.** A step's length is `dt`, as every loop names it,
  and a time in a `double` says seconds in its name. The same values;
  `dart fix` renames them.
- **Breaking: `FluidWorld` and `LiquidBody` speak the world's
  vocabulary.** A `FluidWorld` is made in a `WorldProperties` and takes its
  gravity and its air from it, where it took a gravity of its own and fell
  back to the standard air; setting `world` changes both from the next
  step. Its step's length is `dt` and a frame is handed to `update`, where
  they were `step` and `advance`. A `LiquidBody`'s turn is `orientation`
  and its time `timeSeconds`, where they were `rotation` and `clock`.
- **Breaking: one concept has one spelling.** A field of view is
  `fieldOfView` (where it was `fovY`, `yfov` or `fov`), a ray is cast with
  `rayCast` and half a size is `halfExtents`, as the rest of the engine
  names them: `CollisionBox.raycast`, `CollisionCapsule.raycast`,
  `CollisionHeightfield.raycast`, `CollisionShape.raycast`,
  `CollisionShape.raycastBounds`, `CollisionSphere.raycast`,
  `CollisionWedge.raycast`, `CollisionWorld.raycast`, `WorldRays.raycast`.
  The same values under the one name; serialized keys are unchanged, and
  `dart fix` renames the calls, the arguments and the overrides.
- **Breaking: `CollisionWorld.moveOriginTo` is `shiftOrigin`, and
  `CollisionWorld.shiftsWithOrigin` is `carryWithOrigin`, answering a
  `Registration`.** Everything that holds scene-space positions shifts its
  origin with `shiftOrigin(WorldPosition to)`; a holder carries a thing with its origin by `carryWithOrigin`,
  and a thing that follows a holder says `followOrigin(holder)`, answering a
  `Registration` either way: the floating origin had five verbs, one of
  them taking a delta of three doubles, and `followOrigin` pointed both
  ways.
- **Breaking: `CharacterController.tuning` is `settings`.** A parameter or a
  field that holds a `…Settings` is named `settings`, as every other one is,
  where some were `tuning`, `config` or `options`: the same value under one
  name. `dart fix` renames the arguments and the fields.
- **Breaking: a cloth takes its world's gravity and air.** `ClothSettings`
  requires `gravity` and `wind`, and `WindSettings` requires `airDensity`,
  where they defaulted to the standard world's and a game whose world fell
  at 24 m/s² hung its cloth at 9.81 unless it found the default.
  `ClothSettings.of(world)` reads all three from a `WorldProperties`, and
  `ClothStep` requires its `settings`.
- **Breaking: a collider is heard through a subscription.**
  `Collider.onContact(listener)` answers a `Registration`, and
  `Collider.listeners` reads who hears it; the slot `Collider.listener`, its
  setter and the constructor's `listener:` go. A slot held one listener and
  the next one set replaced it silently, so a trigger and the Flame
  component wrapping it could not both hear one collider.
- **Breaking: `RigidBody.applyImpulseAt` is `applyImpulse(impulse, at:
  point)`, and a body takes a force.** The Dart core reads as the native
  one: `applyImpulse` takes an optional world point, and `applyForce` and
  `applyTorque` push a body for the next step, gathered between steps and
  taken as `force · dt` of impulse at the start of the step, where a steady
  push needed a `BodyForce`. `flutter3d_lints:migrate` rewrites
  `applyImpulseAt`. `LiquidBody.place` names its rotation `orientation`.
- **Breaking: a time in a `double` says seconds in its name.**
  `BodyForceContext.time` is `BodyForceContext.timeSeconds`,
  `FluidWorld.time` is `FluidWorld.timeSeconds`, `LiquidBody.place(… time:)`
  takes `timeSeconds:`, `ParticleFluid.capillaryTime` is
  `ParticleFluid.capillarySeconds`, `ParticleFluid.retire(… elapsed:)` takes
  `elapsedSeconds:` and `Puddle.age` is `Puddle.ageSeconds`; the value and
  its unit are what they were. `dart fix` carries each rename out.
- **Breaking: a setting's time is a `Duration`.**
  `MovementSettings.coyoteTime` is `MovementSettings.coyote` and
  `MovementSettings.jumpBufferTime` is `MovementSettings.jumpBuffer`, each a
  `Duration` where it was seconds in a `double`, in the constructor, in
  `copyWith` and as a field: `coyoteTime: 0.1` is
  `coyote: Duration(milliseconds: 100)`. `CharacterController` reads each
  as seconds when it starts the timer and counts it down in `double`
  seconds as before, so a run with the defaults is bit for bit what it
  was. `flutter3d_lints:migrate` rewrites the arguments.
- **Breaking: no public `late final` setter.**
  `CharacterController.collider`, `RigidBody.collider`,
  `TubeMeniscus.apexCurvature` and `TubeMeniscus.wallRise` are getters over
  a private field: the setter they had worked once and threw the second
  time, and every read compiles as it did.
- **The liquids have air.** A `FluidWorld` reads its `FluidAir` from the
  world's properties (temperature, pressure, the new humidity, wind):
  drops fall against a sphere's drag at their own size, streams bend in a
  crosswind, and open liquid evaporates — a vessel up its column and out
  of its mouth (Stefan's tube), a puddle off its surface (Hu and Larson),
  a drop off its sphere (Ranz and Marshall). Only the solvent leaves, and
  `FluidWorld.evaporated` keeps the count, so `volume` still finds every
  cubic metre. Only water has a vapour curve so far.
- **Laminar or turbulent by the Reynolds number.** A `Pipe` loses to
  Darcy's friction (`Pipe.frictionFactor`: 64/Re, Haaland for its
  `roughness`, a straight line through the transition), handed to the
  column's solver as an effective viscosity, so the core and the reference
  agree; a stream leaving above Re 2300 parts at Grant and Middleman's
  turbulent length (`Jet.intactLength`).
- **A drop's edge holds it, by the surface it is on.** `SolidSurface` reads
  a liquid's angle and its hysteresis from the catalogue's pairs, a wall
  says what it is made of (`JetObstacle.surface`, `PlaneObstacle(surface:)`,
  glass for a vessel's), and a drop stays put while its weight along the
  wall is under Furmidge's σ·w·(cos θr − cos θa).
- **A drop flies as one body.** Liquid under the capillary length, and
  particles that leave every wall, are a `LiquidDrop` (`ParticleFluid.drops`,
  drawn among `positions`): a sphere's drag and evaporation, held or
  sliding on a wall, run together with the drops it meets, particles again
  where it lands wider than the capillary length. `inject(asParticles:)`
  lays liquid straight onto a wall; what is short of a particle is let go
  as a droplet instead of waiting in the bank for ever; `retire` takes
  drops at rest too (`RetiredParticles.drops`). `ParticleFluid.concentrations`
  says what the particles and drops carry between them, to draw them the
  colour of it.
- **Puddles.** `PuddleSurface` on a `FluidWorld`'s `puddles` takes what
  lands as `Puddle`s, one body each: a cap at the surface's angle or a
  puddle 2ℓc·sin(θ/2) deep, spreading as Huppert's gravity current,
  running together, evaporating.
- **A liquid's shapes solved once, for every vessel alike, and faster.**
  A cross-section's modes and a meniscus depend on their request alone
  (`SurfaceModesRequest`, `MeniscusRequest`) and are kept in
  `LiquidShapeCache.shared`, so a bench's tubes solve them once between
  them. The modes factor the Laplacian once as a band instead of conjugate
  gradients for every Lanczos step; the meniscus finds its curvature by
  Illinois false position and shoots two Runge–Kutta steps a sample. Where
  they are worked out is a `LiquidShapeSolver`'s (`FluidWorld.shapes`): at
  once by default, or elsewhere by one that answers later, which a world
  under a bit-exact profile refuses.
- **Stokes's torque.** A body turning in a liquid is slowed by 8πμR³ω on
  the sphere of its volume, implicitly about its own axes.
- **Gravity from place to place.** `FluidWorld(field:)` takes a
  `GravityField`: `AttractorGravity` (a uniform part and `Attractor`s,
  μ/r² outside and a uniform ball inside) or `SampledGravity`, a field of
  `f3d.gravity` of the shared field contract, which `writeField` also
  writes. Each vessel levels across its own gravity and each drop falls by
  the gravity where it is.
- **Breaking: `CollisionBox.boundsHalfExtents` and
  `CollisionWedge.boundsHalfExtents` are public `final` fields**, the same
  vector as `halfExtents`, where a getter answered it. A box and a wedge
  are their own bounds, so the broadphase reads the live vector and a read
  compiles as before.
- **Breaking: results that were records are final classes.** `MeshVessel`,
  `RevolvedVessel`, `VesselShape`, `VesselVolumes`, `circularWeir`,
  `orificeFlow` and `overCircularLip` answered or held a record, which can
  never gain a field. Each answers a final class now, with the record's
  field names (a positional `$1` has a name of its own), `==` and
  `hashCode`. A field read compiles as before; a destructuring pattern names
  the class, and `flutter3d_build:migrate` rewrites the `$1` reads.
- **Breaking: `JetSample` is a class.** A point of a stream as `Jet.runs`
  answers it is a final class with the record's `position`, `direction`,
  `across`, `wide` and `thick`, `==` and `hashCode`, so it can gain a field
  in a minor. A field read compiles as before; a destructuring pattern
  names the class.
- **Breaking: what a component mixes in is a base mixin class.**
  `CollisionListener` changed: a type an outside author writes against is
  mixed in (`with`) rather than implemented, so a member a minor adds
  arrives with a body and breaks nobody. Write `with` where a class wrote
  `implements`; a class that mixes one in is `base` or `final`.
- **Spilt particles can be retired.** `ParticleFluid.retire` takes out the
  particles a caller's test has held true of for a given time, a puddle
  lying on a bench, say, and hands back where they were and what they
  carried as `RetiredParticles` (new). A solve that only ever gained
  particles only ever got slower: spilt again and again, a chemistry bench
  went from sixty frames a second to one. `ParticleFluid.retired` counts
  what was taken out, and `FluidWorld.volume` still includes it. Additive:
  nothing that worked against 1.0.0-rc.1 changes.

## 1.0.0-rc.1

- **A contact's ids read back.** `CollisionWorld.colliderOf(id)` is
  `idOf` the other way, null once the collider has left, and
  `RigidDynamics.bodyOfId(id)` (a member with a default body, so every
  backend has it) is the body, so a game gets from a `ContactEvent` to the
  collider, its `userData` and its body on either core.
- **Breaking: a collision listener is told one `CollisionContext`.**
  `CollisionListener.onCollisionStart`, `onCollision` and `onCollisionEnd`
  take a `CollisionContext` (new) with `self` and `other`, where they took
  the two colliders; the world reuses one, so a step's contacts allocate
  nothing for it. `flutter3d migrate` rewrites an override to read `self`
  and `other` from it.
- **Breaking: every hook a backend implements takes one context.**
  `PhysicsBackend.dynamics` takes a `DynamicsRequest`,
  `RigidDynamics.push` a `CharacterPush`, `CharacterMover.move` a
  `CharacterMove`, `WorldRays.raycast` a `RayQuery`, `WorldSweeps.sweep` a
  `SweepQuery`, `ClothSimulation.step` a `ClothStep`,
  `JointPhysics.join` and `unjoin` a `JointRequest` and a `JointRelease`,
  `ConstraintPhysics.constrain` a `ConstraintRequest`,
  `PhysicsConstraint.forceOn` a `ConstraintForce` and
  `JetReceiver.receive` a `JetLanding`, all new. A parameter added to any
  of them later would have broken every backend written against 1.0; a
  member added to a context breaks none. The ones asked per character,
  per query, per body or per parcel are reused by their caller, so a step
  allocates nothing for them.
- **`JetObstacle.touch` answers an `ObstacleTouch`**, a class with the
  record's `normal` and `depth`, so an obstacle somebody mixes in can say
  more in a minor.
- **A material's loss factor is impact damping.** In a world whose profile
  is not bit-exact (`WorldProperties.profile`), `Dynamics` bounces a
  contact with no more than `restitutionOfLossFactor` of the lossier
  side's `InelasticProperties.lossFactor`: η = 2ζ, and a spring and
  dashpot of damping ratio ζ gives back exp(−πζ/√(1 − ζ²)) of its
  approach. It only takes from a restitution, never adds to one. Under the
  deterministic profile the loss factor is not read and every step is the
  bits it was.
- **The accurate profile, in the Dart engine.** `Dynamics`, `ClothSettings`
  and `FluidWorld` take a `SimulationProfile` (deterministic by default, its
  steps and saves unchanged), and `RigidDynamics.profile` says which one a
  backend steps under. Under `SimulationProfile.accurate`, a body nothing
  pushes on flies the step on its laws in doubles (`Dynamics.exactStateOf`,
  saved with the dynamics' state). A sheet is integrated by an adaptive
  Dormand–Prince integrator: rigid edges are held by Lagrange multipliers
  and compliant ones are springs. A floating body's push is its velocity's
  equation integrated through the step. `pendulum_period_test.dart`,
  `projectile_test.dart` and `orbit_test.dart` hold it to analytic answers.
  The README says what it covers and what it does not.
- **`BodyForce`**, a force that is a law of a body's state (a planet's
  pull, a spring, a field), in `Dynamics.forces`. It is read once a step
  under the deterministic profile and at every integrator stage under the
  accurate one, through one `BodyForceContext`.
- **A sheet hangs in its world's air and its material.**
  `WindSettings.airDensity` (standard air by default) scales the wind's drag
  (`effectiveDrag`), and `ClothSettings.inWorld` sets it from the world. It
  also takes a `material:` and a `state:` and gives the sheet that material's
  friction. `ClothMesh.particleMassOf` weighs a grid's particles by a
  material's density.
- **A liquid at its temperature.** `LiquidBody.state` and
  `mediumInState`, `FluidMedium.material` and `FluidMedium.at(state)`: what
  floats in a liquid is lifted and dragged by its density and viscosity at
  the liquid's state. With no state, or at the reference state, the numbers
  are the catalogue's to the bit.
- **`Dynamics` catches a contact the step the native core does.** A pair
  is looked for as far as its bodies move in the step (the core's
  speculative reach, held to ten metres), the solver lets the gap close
  and no more, and a pair it stopped short that was closing fast enough
  bounces as it would have. A body nothing pushed on falls as the core's
  four substeps have it fall, three eighths of a step of gravity times the
  step less than added whole, and once it has moved a pair still apart
  that would cross in a quarter step is slowed to close it then, as the
  core's last substep does. The two report a contact's beginning on the
  same step. Every run on the reference moves: recorded digests of it are
  recorded again.
- **A step says what it touched.** `RigidDynamics.contacts` (empty by
  default) lists the last step's contacts as `StepContact`s: the two
  colliders and their world ids, the face, where they met, the normal, the
  impulse over the step, the velocity they met at before gravity or a
  contact acted, and a `ContactPhase` (`begin`, `persist`, `end`, an open
  class). `Dynamics` fills it, sorted by the world's ids so every backend
  reports the same order; a sleeping pair persists and a removed body ends
  its contacts. A contact is a value: its vectors are handed out new on
  every read. Its point is the middle of the two's manifold, as the native
  core reports it, and in contact means within `contactSlop` (five
  millimetres, a constant the native core's header is written from) or
  pushed on by the solver, whatever `Dynamics.slop` a game tunes the
  correction to. Nothing the solver computes moves.
- **Breaking, against the earlier rc.1 snapshot only:** `StepContact.point`,
  `.normal` and `.relativeVelocity` are getters that hand out a new vector,
  and `ContactLedger` is no longer exported: only the reference's own
  dynamics tells phases with it. Neither existed in 0.8.5.
- **`Dynamics.saveState` keeps the last step's contacts**, so a run
  restored and stepped tells the phases the run it was saved from would; a
  save from before it begins every contact of the next step, as it did.
- **Breaking: `CollisionShape` is an `abstract base class`, no longer
  `sealed`.** A shape of a game's own extends it directly and says its
  bounds, its planes and its support; every pair method defaults to the GJK
  walk (`convexOverlap`), ground to the field's prisms, a ray to the
  bounding box and `inertia` to the solid bounding box. A `switch` over the
  shapes needs a default case. `CustomShape` stays as the one-function way
  in, and `ShapePhysics` says which backends run such a shape in their own
  core.
- **Breaking: `Collider.world` is read-only**, set by `CollisionWorld.add`
  and cleared by `remove`. `Collider.material` is final, given at
  construction.
- **`CharacterMoved` and `JetDrop` are final classes**, not record
  typedefs, so a field added in a minor breaks no `CharacterMover` written
  outside and no code reading a drop. A mover builds
  `CharacterMoved(position:, grounded:, velocity:, …)`; what it leaves out
  is nothing met.

- **`FluidMedium.oil` is gone**; it was `oliveOil` under the name it had
  on the way to 1.0.

- **A face too steep to stand on is a wall.** `CharacterController`
  strips a move into such a face along its horizontal normal when the body
  is not falling, so walking or jumping into a steep slope no longer
  carries the body up it; falling onto one, it still slides down.
- **A platform closing on a body no longer flips it through the floor.**
  `CollisionWorld.depenetrate` lets a static's push win over a mover's on
  the same axis, and checks a push that only a mover made against the
  statics where it would leave the body. Pushes between two statics, or
  between two movers, still both apply.

- **Breaking: what a world is made of moved to `flutter3d_matter`**, which
  this package does not re-export; a file that names it imports that
  package: `WorldProperties`, the material catalogue
  (`PhysicalMaterial`, its groups, `MaterialPair`, `MaterialCatalog`,
  `Materials`), the standard world and the constants of nature. The audio
  core and the particles read them from there without the collision world.
  `WorldProperties` no longer carries a step rate, which nothing read: the
  rate is the loop's `WorldTiming`, and `standardStepRate` is
  `flutter3d_sim`'s.
- **`Portable` and the crossings into `vector_math`** (`toVector3Relative`,
  `toWorldPosition`, `toLinearColor`, `toVector3`, `toVector4`) are
  `flutter3d_foundation`'s, beside `WorldPosition` and `LinearColor`; this
  package no longer exports them, nor `WorldPosition`. `flutter3d_sim` and
  `flutter3d_core` still hand them out.

- **New: one catalogue of physical materials, the single source of every
  substance's numbers.** `PhysicalMaterial` (an id, a name, a
  `MaterialPhase`, the temperature and pressure its numbers are quoted at)
  carries optional groups — `MechanicalProperties`, `FluidProperties`,
  `ThermalProperties`, `AcousticProperties`, `OpticalProperties`,
  `ElectricalProperties` — each in SI and each naming its `source`.
  `Materials` holds the engine's own under `f3d.*`: water at 20 °C (998.2
  kg/m³, 1.002 mPa·s, 72.8 mN/m, 4182 J/(kg·K)), seawater, glycerol,
  ethanol, olive oil, honey, mercury at 20 °C (13 546 kg/m³, 1.55 mPa·s),
  molten basalt, air, steel, aluminum, copper, gold, glass, concrete,
  brick, granite, marble, ice, the woods and the fuels of the core's heat
  presets, rubber, ABS, polyethylene, sand, soil and cotton.
  `MaterialCatalog` is a `PluginRegistry`: one per engine, a plugin's
  materials under `<pluginId>.<name>`, `MaterialPair` for a measured pair
  (friction, restitution, rolling resistance, a liquid's contact angle),
  `contact(a, b)` for the rule two materials meet by, and
  `UnknownMaterialException` naming the plugin an unknown id needs. A
  material has a versioned JSON codec, `f3d.physicalMaterial` version 1,
  unknown keys kept.
- **New: `WorldProperties`, what a world is made of** — gravity, the air's
  temperature and pressure (its density derived by the ideal gas unless
  set), wind and the medium (a material's id) — held by
  `CollisionWorld.properties` and read there by everything in the world.
  `speedOfSoundAt` and `airDensityAt` join the standard world, and `physical_constants.dart` has `stefanBoltzmann`,
  `molarGasConstant` and their kin, written once.
- **New: one reference body.** `referenceBodyMass` (73 kg, ICRP 89) and
  `SegmentMassShares` (de Leva, 1996).
- **New: `ClothSettings.inWorld`**, a cloth that falls by its world and
  flaps in its wind.
- **Breaking: `Dynamics.gravity` is the world's.** It was a field the
  dynamics defaulted to 22 m/s² beside characters at 24; it is a getter on
  `world.properties`, and `Dynamics(gravity:)` sets the world's. A game sets
  its world's gravity where it stages. The saved state carries the world,
  so a rewind restores the gravity it was saved under.
- **Breaking: `MovementSettings.gravity` is `double?`**, null for the
  world's gravity; it defaulted to 24. `CharacterController.gravity` is what
  a character falls by.
- **Breaking: `FluidMedium.water`, `glycerol`, `ethanol` and `mercury` are
  `static final` views of the catalogue**, and `FluidMedium.oil` is
  `oliveOil` (the old name deprecated). Mercury's numbers are its 20 °C ones.
  `FluidMedium.of` makes one of any material.
- **`Collider.material` and `RigidBody(material:)`**: a body made with a
  material takes its friction and restitution unless it gives its own, and
  two materials meet as the catalogue says in `Dynamics`. The constructor
  of `Collider` and of `RigidBody` gained the parameter (`friction` and
  `restitution` are now `double?`, defaulting as before).
- **One origin call per world.** `CollisionWorld.origin` and
  `moveOriginTo(WorldPosition)` replace `shiftOrigin(dx, dy, dz)`, the same
  two the native core's world has, and `originPart` makes the origin a part
  of the loop's snapshots, put back before the bodies written in it.
- **`ConstraintPhysics.constrain` returns a `Registration`**, the engine's
  one shape for "until taken back". `ShapePhysics` is documented as the
  marker it is, and a joint's anchor as origin-local.

- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `MovementTuning` is `MovementSettings`. Every settings class is
  `final` with a `const` constructor and a `copyWith` over every field; a
  nullable field is reset with `copyWith(clearX: true)`. `dart fix` carries
  the renames.
- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `FreeSurface.quiet` is `isQuiet`; `FreeSurface.settled` is `isSettled`;
  `Jet.flowing` is `isFlowing`; `RayHit.hit` is `didHit`; `SweepHit.hit` is
  `didHit`; `Contact.touching` is `isTouching`. `dart fix` carries the
  renames.
- **Breaking: `LiquidLayer.take` is `withdraw`.**
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `centre` is `center`. Only the Dart names changed: a file keeps
  the keys it was written with, and `dart fix` carries the renames.
- **Breaking: there is no `PhysicsBackend.current`.** The backend belongs to
  the world: `CollisionWorld(backend:)`, read as `world.backend`; a
  `FluidWorld` takes `backend:` for its solver.
- **Breaking: `PhysicsBackend`, `RigidDynamics`, `CharacterMover`,
  `WorldRays`, `WorldSweeps`, `ClothSimulation` and `FluidSolver` are
  `abstract base class`es with defaults, and `WorldMirror` a base mixin.**
  `PhysicsBackend` has `cloth` and `fluid` with the reference as default, so
  `ClothPhysics`, `FluidPhysics` and their extensions are gone; a solver
  overrides only what it does on its own.
- **Capabilities a backend mixes in: `JointPhysics`, `ConstraintPhysics`,
  `ShapePhysics`**, with an open `JointType`.
- **Breaking: `CustomShape`, a shape of a game's own.** `CollisionShape`
  stays sealed and gains this sixth case: a convex shape given by its support
  function, overlapping every other shape through the GJK walk
  (`convexOverlap`). A `switch` over the shapes names it.
- **Breaking: `ColliderKind` is a class with constants** (`static`,
  `kinematic`, `trigger`, and `blocks`); a `switch` over it needs a default.
- **The origin can move.** `CollisionWorld.shiftOrigin` moves every collider
  and every point registered with `shiftsWithOrigin` (a character's) the
  other way.
- **`WorldPosition` and `LinearColor` meet `vector_math`** in
  `flutter3d_foundation`, beside the two types. `position.toVector3Relative(origin)` subtracts in
  doubles before narrowing to float32, and `vector.toWorldPosition(origin: …)`
  widens back; `LinearColor` converts to and from `Vector3` and `Vector4`.
  Each crossing names its origin, because a silent narrowing would undo what
  the double type is for.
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

- **The world's speed of sound has a home.** `standardSpeedOfSound`, 343 m/s
  in dry air at `standardAirTemperature`, joins gravity and the air in
  `standard_world.dart`. Audio reads it for doppler instead of writing the
  number again.

- **`Dynamics`' 22 m/s² is no longer said to be the character
  controller's.** It never was: a `MovementSettings` falls at 24, and the
  platformer demo's crates fell at 22 beside a runner falling at 24. The
  demo now hands its dynamics the run's gravity, the level's or
  `Runner.runGravity`, so crates and runner fall alike, **which moves the
  platformer's tapes (`test/tapes/ascent.f3drun`, the site's
  `platformer.f3drun`) and its goldens: they are re-recorded before the
  release.** The default itself stays for the games that rely on it.

- **Breaking: `JetObstacle` and `JetReceiver` can no longer be implemented
  outside their own library: each is an `abstract base mixin class` now, so a
  game or a test mixes it in (`with`) and its class is `final` or `base`. A
  member added to one in a 1.x release arrives with a body, which an
  `implements` could not have taken without breaking somebody. `VesselShape`
  is an `abstract base class`. The backend interfaces (`PhysicsBackend`,
  `RigidDynamics`, `CharacterMover`, `ClothPhysics`, `ClothSimulation`,
  `FluidPhysics`, `FluidSolver`, `WorldRays`, `WorldSweeps`, `WorldMirror`)
  stay implementable, and say so.

- **A world's numbers are written once.** `standardGravity` (9.81 m/s²),
  `standardGravityVector`, `standardAirTemperature` (293.15 K),
  `standardAirDensity` (1.204 kg/m³) and `standardAtmosphere` (101 325 Pa)
  are what a world is when nobody says otherwise, each with its source,
  and the same numbers the C core's new world starts with. `ClothSettings`,
  `LiquidBody` and `fallTime` default to `standardGravity` rather than a
  9.81 of their own; a game hands them its world's. 9.81 rather than
  9.806 65 because 9.81 is what every recorded run was made under, so
  nothing recorded moves.

- **Pipes and floating bodies are on the run's backend too.** `FluidSolver`
  gains `flowPipes(PipeFlow)`, the column in each pipe driven by the
  pressure across it and held back by its friction, and
  `pushBodies(FloatPush)`, a floating body lifted by what it displaces and
  slowed by drag; `FluidWorld` steps both through its solver, and
  `Pipe.step` and `FloatingBody.push` take a `solver` like the rest. The
  pressures at a pipe's ends and how much of a body is under the surface
  are worked out in Dart on both backends; on the reference everything
  steps exactly as before. A `FluidSolver` written outside this package
  needs the two new methods.

- **Liquids come from the run's backend.** A `FluidWorld` steps its waves,
  streams and spilt particles on a `FluidSolver`, which is
  `PhysicsBackend.current.fluid` when the world is made unless it is given
  one: the core's on a run that is on it, `DartFluid` otherwise. The
  solver moves one step's state in place, as `ParticleMotion`,
  `ParcelFlight` and `ModeRinging` records; how much liquid is where, what
  is dissolved in it, and what a vessel catches stay in Dart on both. A
  backend with a fluid of its own implements `FluidPhysics`, and `fluid` is
  an extension, as `cloth` is. `Jet`, `ParticleFluid`, `LiquidBody.step`
  and `FreeSurface.step` take a `solver` too, the reference by default, and
  on it they step exactly as before.

- **Cloth comes from the run's backend.** `PhysicsBackend.current
  .cloth(mesh)` makes a `ClothSimulation`, which steps the `ClothMesh` in
  place as `stepCloth` does, so a page that draws from `mesh.positions`
  reads the same arrays on either backend. `DartCloth` is the reference's,
  `stepCloth` and nothing else. A backend with a cloth of its own says so by
  implementing `ClothPhysics`; `cloth` is an extension rather than a member
  of `PhysicsBackend`, so a backend a test writes needs nothing new.

- **Sweeps can be cast elsewhere.** `WorldSweeps`, set as
  `CollisionWorld.sweeps`, handles every `sweep` that has no
  `ContactFilter`. A filter is a Dart function that has to be asked about
  each contact, which the core cannot do, so filtered sweeps stay on the
  world's own walk.

- **`PhysicsBackend`, one for the whole run.** It produces a world's
  dynamics and can attach its character moves and rays to a world.
  `PhysicsBackend.current` is set once by the game and read by everything
  that makes a world. `DartPhysics`, the reference, is the default until a
  game sets something else.

- **One rule for a jump that does not clear a platform solid from above:
  it falls back through.** The controller no longer pushes the body out of
  such a platform when it overlaps one, as the physics core does not.
  `CollisionWorld.mirrors` keeps a world's copies, such as the physics
  core's, up to date at the end of every `update`.

- **One-way platforms as a rule, rays elsewhere.**
  `CharacterController.fromAboveLayers` and `dropThrough` say one-way
  platforms as a rule the body keeps on either backend. They are a floor
  from above and nothing from below or the side. `CollisionWorld.rays`
  takes a `WorldRays` that answers every `raycast` not asking for
  triggers. `CollisionWorld.revision` counts colliders joining and leaving.
  A character moved by a mover is not pushed out of overlaps by its box:
  its volume is the mover's.

- **A world can say who moves its characters.**
  `CollisionWorld.characterMover` takes a `CharacterMover`. When one is
  set, `CharacterController` keeps everything its step decides: speed,
  friction, gravity, the jump, coyote time, being carried. It hands the
  mover only the geometry: sliding, the step, the slope, keeping to the
  ground. A body whose `solidFilter` asks about each contact keeps its own
  sweeps. Null, the default, is the controller as it was.

- **A character can be walked by its animation.**
  `CharacterController.step(drivenBy:)` takes a displacement along the
  floor in place of a wish to accelerate towards, such as root motion
  handed over by an animation graph. The body moves at that speed, swept
  as any move is: it stops at a wall, climbs a step, falls off an edge and
  jumps as before. Without it, nothing changes.

- **Bodies are stepped through `RigidDynamics`.** `WorldStep`, the games,
  the crates and the Flame bridge hold the interface, and `Dynamics`
  implements it unchanged. `flutter3d_physics_native`'s `NativeDynamics`
  is the other implementation. A character's push is `Pusher`, the same
  code `Dynamics.push` ran, now shared, so a crate is shoved the same
  whichever steps it. `CollisionWorld.movers` lists the moving colliders,
  as `statics` lists the still ones. `saveState()` and `restoreState()`
  carry what a backend holds beyond its bodies through a save: nothing
  for `Dynamics`.

- **Drops let go on top of each other spread instead of flying apart.**
  A stream lets go of its drops at one point step after step, so
  `ParticleFluid` laid each lump exactly on the last. A coincident pair
  counts whole in each other's density, but the kernel has no gradient at
  nought, so the constraint read heavily compressed with nothing to part
  along and λ = −C / |∇C|² ran away: the chemistry bench's overflowing flask
  threw thirty thousand particles eleven metres up. Coincident particles now
  part along a direction set by the pair, and each substep first takes the
  compression it starts with out of the positions alone (pre-stabilisation),
  so overlap is never turned into speed. `velocities` reads each particle's.

- **No wave stands steeper than Stokes' limit.** `FreeSurface` breaks a
  mode higher than a fourteenth of its wavelength: the linear modes knew no
  bound, and a vessel turned sixty-seven degrees in a step laid its old
  level out as a thirty-four millimetre wave that threw most of it over the
  lip.

- **An upright, overfull vessel runs over its edge, outwards.** Over every
  part of a level lip at once, the outward pulls cancelled: the spill left
  from the middle of the mouth with no speed and fell back in, round and
  round. It leaves over the stretch passing most, no wider than the mouth.

- **A body can turn, if it is built to.** `RigidBody` has an `orientation`,
  an `angularVelocity`, an inertia tensor in its own axes
  (`inertiaLocal`, `inverseInertiaLocal`) and one in the world's
  (`inverseInertiaWorld`), plus `applyImpulseAt` and `applyTorqueImpulse`.
  `inertiaFor(shape, mass)` gives the principal moments of a box, a sphere
  and a capsule; a wedge and a heightfield are taken as their bounding box.
  Only a body built with `canRotate: true` turns, because every shipped
  level was tuned against crates that do not tip. The others have an
  inverse inertia of zero and step exactly as before. A turning body
  keeps its angular momentum rather than its angular velocity, which is
  the gyroscopic term taken implicitly: a box spun off its principal axes
  for ten seconds holds L to within 1e-4. `angularDamping` is zero by
  default. No contact turns a body yet, and the collider stays
  axis-aligned. `save()` writes the orientation and spin only for a body
  that can turn, so saved levels and their digests do not change.
  `readQuaternion` reads one back.
- **The step has trigonometry it may call.** `src/portable_math.dart`
  holds `sin`, `cos`, `sinCos`, `atan`, `atan2`, `asin` and `acos` built
  from fdlibm's kernels out of IEEE arithmetic alone, for the hinge
  angles and cone limits that come next. It is not exported: `Portable`
  is `flutter3d_foundation`'s, and a step imports it from there.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.2+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2` and `vector_math` 2.4.3, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.8.2

* **A ball no longer shows through the cloth draped over it.** A sphere and
  a capsule pushed each particle to their radius plus
  `ClothSettings.collisionThickness`, and the flat triangles between the
  particles sagged back inside by their sagitta: a sheet of 0.09 m
  cells on a 0.2 m ball had its triangle edges 0.35 mm inside the ball, and
  the ball's facets showed through. Each particle is now pushed far enough
  that the widest of its own triangles, measured where the sheet stands at
  the start of the step, keeps its nearest point half a thickness clear of
  the surface, and never closer than a whole thickness as before. The
  nearest point is the circumcentre of an acute triangle and the middle of
  the longest edge of an obtuse one. On that sheet the edges now rest
  6.2 mm above the ball. Only spheres and capsules are measured for. `pushParticleOutside` and
  `pushOutsideObstacle` take the width as `span`; zero keeps the old answer,
  and boxes, wedges and heightfields ignore it.

## 0.8.1

* **A sheet resists shear.** `ClothMesh.grid` built edges along rows and
  columns and nothing across a quad, so every quad could fold flat into a
  rhombus. A square sheet dropped on a ball stretched its corners into strands
  that reached the floor, and what lay on the floor spread into a blot with no
  straight edge. The grid now carries both diagonals of every quad as
  `ClothMesh.shearPairs`, solved with `ClothSettings.shearCompliance` (5e-2 by
  default, soft enough that the sheet still follows a sphere). A `ClothMesh`
  built by hand without them shears as it did.
* **A sheet no longer passes through itself.** Nothing kept one part of a
  sheet out of another, so a square dropped on a ball folded its corners
  under itself on the floor and the two layers ran into each other, drawn as
  a flat grey triangle and flickering patches. Each particle is now a sphere
  of `ClothSettings.selfCollisionThickness` (the mesh's mean rest edge by
  default) that the others are pushed out of inside the iteration loop,
  except those already that close in the rest shape, which
  `ClothMesh.restPositions` keeps. The close pairs come from a spatial hash
  and are gathered again only once a particle has moved half a skin, so on
  an 80×80 sheet at 12 substeps and 4 iterations a step costs 7 to 9% more
  (33.6 to 35.9 ms falling, 37.4 to 40.6 folded). On by default;
  `ClothSettings.selfCollision: false` turns it off.

## 0.8.0

**Moves with the stack to 0.8.0**, whose `flutter3d_hardware` changes
`PassEncoder.bindTexture` to return `bool` and makes every backend forget its
bindings at `bindPipeline`. Nothing in this package changed.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.4

- **Cloth meets a sphere and a capsule as themselves.** Every obstacle pushed a
  particle out through its `expandedPlanes`, which is exact for a box and a
  wedge and the bounding cube for a sphere and a capsule: a sheet dropped on a
  ball draped over a box. A heightfield answered no planes at all, and the
  plane walk pushed by nought times infinity — every particle NaN.
  `pushParticleOutside` is new and answers per shape, in doubles; a sphere and
  a capsule are their nearest surface point, a heightfield the ground under
  the particle. `pushOutsideObstacle` keeps its signature.
- **A draped sheet no longer blows up.** Contacts were resolved once after the
  constraint sweep, and with `iterations: 1` a sheet wrapped round a ball
  pumped itself from half a metre a second to NaN in about thirty steps —
  with or without wind. Contacts are solved inside the iteration loop now, as
  XPBD and Flex do, and `iterations` defaults to 2.
- **Wind is a force, relative to the cloth.** It was added to a position as a
  velocity — several hundred times its value at eight substeps, and growing
  with the substep count — and ignored the cloth's own velocity, so a sheet in
  a one-metre-a-second wind reached forty. It is `Δx = F·w·h²` on the air's
  velocity relative to each triangle, bounded so a drag cannot reverse it in a
  substep. A scene tuned against the old wind needs a `drag` in the ones where
  it had tenths.
- **`ClothSettings.friction`**, new: position-level Coulomb friction against
  obstacles, measured against a particle's push summed over the substep's
  iterations, so the iteration count does not decide how much it holds. Zero,
  the default, slides as before.
- A heightfield obstacle holds cloth only over its own footprint. Past the
  edge its height is the edge's, which a body walking off the map wants and a
  hem hanging over the side would catch on.
- **`damping` says what it does**: a fraction per substep, which it always was,
  not per step.
- A particle is no longer rounded to single precision through a `Vector3` for
  every obstacle, and the solver allocates nothing per substep.

## 0.7.1

**Released with the rest of the stack at 0.7.1.** Nothing in this package
changed. The release it resolves against builds from pub.dev again and no
longer crashes Metal on the first unlit draw.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

**Breaking.** Accepted `flutter3d_cloth`, because a package that only ever
reacted to this one's own `CollisionShape`s and depended on nothing else had
no boundary left to justify standing apart — an XPBD solver, not a second
layer of physics. `ClothMesh`, `ClothSettings`, `ClothObstacle`,
`pushOutsideObstacle` and `stepCloth` now live under `src/cloth/` and export
through this package's own barrel; `flutter3d_cloth` itself is gone from the
workspace. It was never published, so there is nothing to discontinue on
pub.dev.

**What that is, for a reader who never saw the other package.**
`stepCloth(mesh, settings, dt, obstacles:)` advances a `ClothMesh` in place by
`ClothSettings.substeps` XPBD substeps, 8 by default: gravity, `WindSettings`
and damping go into a predicted position, the structural and bending
constraints are solved against it with multipliers reset each substep, and
particles are pushed out of each `ClothObstacle`. `ClothMesh.grid` builds a
rectangular sheet. An obstacle is a `CollisionShape` and a position, tested
through `expandedPlanes`, which is right for a box, a sphere, a capsule and a
wedge and gives a `CollisionHeightfield` its bounding box and not its surface.
Every loop walks a typed array by index, so the same state, settings and `dt`
give the same output.

**Nothing else moved.** Shapes, the broadphase, queries and the character
controller are byte for byte 0.6.0's, and the package still depends on
`vector_math` and no sibling. The archive carries a skill for a coding agent,
`skills/flutter3d-physics-walking-and-queries/`, installed with
`dart run skills@ get`.

## 0.6.0

* **No code, and no floor to move.** `lib/` is byte for byte 0.5.1's — the
  heightfield collision shape that arrived there is unchanged — and this package
  depends on no sibling, so nothing in its pubspec had to follow the set. It
  takes the set's number because `flutter3d_sim` and both games above it now
  floor at `^0.6.0`, and a floor is only worth stating if it names a
  combination that was built.
* Nothing added to the sealed hierarchy of collision shapes, so nothing
  downstream has a new `switch` arm to write.

## 0.5.1

**Ground is a collision shape, and the joins in it are not surfaces.**

* **`CollisionHeightfield`.** A field of samples a body walks on: the fifth
  shape, and the first that is not one convex solid. It comes in through
  `CollisionShape.partsIn`, which hands a query the convex pieces near it —
  one prism per triangle — so every sweep, push and ray is the closed-form
  plane walk the world already had, several times over. A sweep against ground
  costs four times a sweep against a brush and a step of a walking body nearly
  seven; `tool/ground_cost.dart` is the measurement.
* **`CollisionShape.partSeams`, which is what makes it walkable.** Where two
  triangles meet, each prism ends in a vertical face the other continues
  through. Reported, it is a wall nobody drew and a body that catches on the
  ground every metre. The shape names those faces and `CollisionWorld` refuses
  a contact on one.
* **A sweep's normal is no longer always an axis.** It stopped being one when
  the wedge arrived and the documentation had not caught up; ground makes it
  the ordinary case. Comparing `normal.y` against a walkable limit is still
  right, and treating the vector as an axis and a sign is not.
* **A capsule is swept as a capsule.** Growth is now the moving shape's own
  support function rather than the box around it, so a walking body no longer
  catches a shoulder on a corner it should round. Against the six faces of a
  box the two answers are identical, so nothing in a level of brushes moved.
* **Depenetration splits its push into components.** The deepest push in each
  of six directions is what stops a body on a seam being lifted twice, and it
  used to file a slanted normal's whole depth under one axis — so a body on a
  ramp was lifted short of the way out, every step, for as long as it stood
  there.
* **`contactBetween` knows about ground**, because the bounding-box fallback
  for a field of samples is the size of the map: every crate on the level would
  have been reported a hundred metres deep inside one solid.

## 0.5.0

**Breaking.** The contact filter takes one object.

* **`ContactFilter` is `bool Function(SweptContact)`.** A function type is
  frozen the day it is published, so telling a filter the contact point or how
  far along the sweep it happened would have broken every filter anybody had
  written. `tool/filter_cost.dart` says what it cost: 1.932 microseconds a step
  became 1.953, and the `late`-field version that would have cost 1.997 is what
  the object avoids. The number is written into the benchmark beside it.
* **`CharacterController.groundNormal`.** The probe that decides whether a body
  is standing on something reads a normal to do it and discarded it, so a
  caller that wanted to know which way the floor tilts had to sweep again for
  what this had just measured. Straight up while airborne rather than null, so
  arithmetic on it needs no branch.

## 0.4.0

* No changes of its own; the version moves with the workspace, whose sibling
  constraints name a single release. The README's closing section now says
  what the engine around this package is.

## 0.3.0

* No changes of its own. The workspace is released as a set, in the order
  `ARCHITECTURE.md` §16 gives, so this package's version moves with the rest
  and its constraints on its siblings move with it.

## 0.2.0

* Collision shapes, a broadphase grid, ray and overlap queries, and a capsule
  character controller that walks slopes, steps and ramps.
* Rigid bodies with mass, gravity, impulses, pushing and rest — no rotation
  yet, and the character controller stays kinematic on purpose.
* No Flutter and no renderer in it, which is the boundary the package exists to
  keep: it runs under `dart test`.
