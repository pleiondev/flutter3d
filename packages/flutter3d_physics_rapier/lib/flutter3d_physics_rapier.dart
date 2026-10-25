/// Rapier as a flutter3d physics backend.
///
/// [RapierPhysics] is a `PhysicsBackend`: a world made with it
/// (`CollisionWorld(backend: const RapierPhysics())`) steps its bodies in
/// rapier3d, casts its rays and sweeps there, and joins its bodies with
/// Rapier's joints, hinges and sliders driven by a motor. The bodies stay
/// `flutter3d_physics`' `RigidBody` objects, so the character controller,
/// the queries and a game's code see them where Rapier put them, and the
/// same `QueryFilter`, kinematic switch, `JointMotor` and `CombineRule`
/// hold on it as on the reference — the physics-backend conformance
/// checks (`package:flutter3d_physics/conformance.dart`) say so in its
/// tests.
///
/// Ask [RapierPhysics.isAvailable] first: natively the library is built by
/// the package's hook, prebuilt where the release has one, by cargo where
/// Rust is installed; in the browser it is a WebAssembly module the package
/// carries, loaded once by [RapierPhysics.load].
library;

export 'src/rapier_dynamics.dart'
    show RapierDynamics, RapierWorldRays, RapierWorldSweeps;
export 'src/rapier_physics.dart';
