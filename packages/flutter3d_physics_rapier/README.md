# flutter3d_physics_rapier

[Rapier](https://rapier.rs) as a physics backend for flutter3d. A world made with `RapierPhysics` steps its bodies in rapier3d, casts its rays and sweeps there, and joins its bodies with Rapier's joints. The bodies stay `flutter3d_physics`' `RigidBody` objects, so the character controller, the queries and a game's own code see them where Rapier put them.

```dart
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';

final backend = RapierPhysics.isAvailable ? const RapierPhysics() : const DartPhysics();
final world = CollisionWorld(backend: backend);
final dynamics = backend.dynamics(DynamicsRequest(world));
final crate = dynamics.add(RigidBody(world: world, shape: CollisionBox(Vector3.all(0.5)), position: at));
```

## What it does

- **Bodies**: dynamic, kinematic and immovable, switched between dynamic and kinematic at any time under the rule `RigidBody.isKinematic` states; boxes, spheres and capsules as themselves, height fields as triangle meshes, wedges and a game's own convex shapes as the hull of their support points.
- **The level**: every collider that is not a body stands in Rapier, fixed or moved to where it is each step at the speed it moved, so a lift carries a crate and a door pushes one.
- **Queries**: `CollisionWorld.rayCast` and `sweep` go to Rapier when they can, with the `QueryFilter`'s layers and ignored collider; what needs Dart (a predicate, triggers, an overlap, a depenetration) stays the world's, as `QueryFilter` says.
- **Joints**: fixed, ball, hinge and slider (`JointPhysics`), the hinge and the slider driven by a `JointMotor` from `JointRequest(motor:)` or `setMotor`. Two jointed bodies do not collide.
- **Combine rules**: friction and restitution by `CombineRule`, flutter3d's, written into every contact Rapier solves, so a pair combines as it does on the reference: the body's own number against the level, the geometric mean of friction and the larger restitution between two bodies, and a named rule over none.
- **Contacts**: `RigidDynamics.contacts` with their phases (begun, held, ended), by the world's ids.
- **Rewind and load**: `saveState` and `restoreState` carry Rapier's whole world, warm starts and sleep included, so a run restored steps on to the same bits, in the dynamics that saved or in ones staged afresh with the same bodies and level, as a loaded game is.
- **Pushes**: what `applyForce` and `applyTorque` gathered goes into the velocity Rapier is handed before each step, as the reference takes it.

The physics-backend conformance checks (`package:flutter3d_physics/conformance.dart`) hold it to the same behaviour as the reference; its test suite runs every one.

## What it does not do

It steps to bits of its own: the same on every platform (Rapier is built with its enhanced determinism), but not the reference's nor `flutter3d_physics_native`'s, so a recording replays only on Rapier. Cloth and liquids stay the reference's. A measured pair in the world's material catalogue does not override the rules here yet.

## In the browser

The same crate runs as a WebAssembly module, `web/f3d_rapier.wasm`, which imports nothing. Load it once before the first world; until then `RapierPhysics.isAvailable` is false:

```dart
await RapierPhysics.load(); // fetched from assets/packages/flutter3d_physics_rapier/web/
```

It steps to the same bits as the native library: the test suite steps one scene on the VM and in Chrome (dart2js and dart2wasm) and holds both to one digest.

## Building

There is nothing to build by hand when a prebuilt library exists for the target: the package's hook fetches the one the release pins, checking its sha256. Where there is none, the hook builds `native/` with cargo, if a Rust toolchain is installed (`rustup target add` the target first, for a phone). With neither, it says why and builds nothing, and `RapierPhysics.isAvailable` is false.

`dart run tool/build_prebuilt.dart <out>` builds the release's files for every target this machine can link and prints the table the hook checks them against.

The browser has no build hook, so the module is carried in the package: `dart run tool/build_wasm.dart` rebuilds it (`rustup target add wasm32-unknown-unknown` first) and must be run after any change to `native/src/lib.rs`.
