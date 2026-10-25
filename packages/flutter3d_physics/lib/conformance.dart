/// What every [PhysicsBackend] is held to beyond its signatures, as checks
/// a backend runs against itself.
///
/// The contract says what a backend must *have*; what it must *do* with a
/// `QueryFilter`, a body switched to kinematic, a `JointMotor`, a
/// `CombineRule` and a push gathered by `applyForce` is behaviour no signature carries, and a second backend
/// gets it subtly wrong in ways that read as a game's bug: a shot that
/// passes the layer it should stop on, a ragdoll that drifts while it is
/// frozen, a wheel its motor never turns, a ball that bounces off a floor
/// its rule says is dead, a thruster that pushes nothing. So the behaviour is executable: a backend's test
/// suite runs [physicsBackendChecks] and finds out.
///
/// ```dart
/// for (final check in physicsBackendChecks) {
///   test(check.name, () {
///     try {
///       check.run(const MyPhysics());
///     } on PhysicsCheckDeclinedException catch (declined) {
///       markTestSkipped('$declined');
///     }
///   });
/// }
/// ```
///
/// **Behaviour within a tolerance, not bits.** Every backend steps to bits
/// of its own, so a check asks what a player would see — the ray met the
/// wall, the frozen body stayed within a tenth of a millimetre, the wheel
/// turns at its motor's speed within five per cent — and the reference
/// `DartPhysics` passes every one of them, which is what keeps them fair.
///
/// **A check may decline**: one about joints on a backend that is not a
/// `JointPhysics`, or about motors on one whose `motorTypes` lacks the
/// joint, throws [PhysicsCheckDeclinedException] instead of failing, and the harness
/// says which backend declined and why. A failure throws
/// [PhysicsCheckFailedException] with what was seen.
///
/// **As stable as the main library**, and plain Dart with no dependency on
/// a test framework, so any harness runs it.
library;

import 'src/physics_backend.dart';

export 'src/conformance/physics_checks.dart'
    show
        PhysicsCheck,
        PhysicsCheckDeclinedException,
        PhysicsCheckFailedException,
        bodyModeChecks,
        combineRuleChecks,
        jointMotorChecks,
        physicsBackendChecks,
        pushChecks,
        queryFilterChecks;
