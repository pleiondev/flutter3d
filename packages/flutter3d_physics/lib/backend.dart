/// What the author of a step needs beyond `flutter3d_physics.dart`: the
/// bookkeeping a step does to a [CollisionWorld] and its colliders, in the
/// order it owes them.
///
/// **For whoever writes the step, not for a game.** `WorldStep` in
/// `flutter3d_sim`, a native world's dynamics and a test that steps a world
/// by hand re-index what moved, fire the overlaps and forget the step's
/// motion; a game that goes through `EngineLoop` never calls them, and they
/// are not on the types it holds. The integrator's own steps on a
/// `RigidBody` are the package's alone and are not here either; the pushes
/// a game gathered on one are (`RigidBodyPushes`), for a backend whose
/// engine steps the bodies.
///
/// **As stable as the main library.** This library is part of the
/// package's snapshot and follows the same strict semver through 1.x.
library;

export 'src/collider.dart' show ColliderStepping;
export 'src/collision_world.dart' show CollisionWorldStepping;
export 'src/rigid_body.dart' show RigidBodyPushes;
