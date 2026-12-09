import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Registration;
import 'package:flutter3d_physics/flutter3d_physics.dart';

import 'core/load.dart';
import 'native_cloth_simulation.dart';
import 'native_dynamics.dart';
import 'native_force_fields.dart';
import 'native_liquid.dart';
import 'native_world.dart';

/// The backend a build asks for, by its name in [physicsBackends]:
/// `--dart-define=FLUTTER3D_PHYSICS=dart` runs on the Dart reference,
/// `native` (or `core`, the default) on the core, `rapier` on Rapier once
/// the game has registered `RapierPhysics.entry`, and `<package>.<name>` on
/// a backend a package registered. A name nobody registered runs on the
/// core, and [PhysicsStart.fallbackBecause] names it. What a game passes to
/// [startPhysics] unless it has its own reason.
const String askedPhysics = String.fromEnvironment(
  'FLUTTER3D_PHYSICS',
  defaultValue: 'native',
);

/// The core's entry in [PhysicsBackends]: `native`, also asked for as
/// `core`. Made by trying a world, which is the first call that would find
/// a missing library or bindings for another ABI.
const PhysicsBackendEntry nativePhysicsEntry = PhysicsBackendEntry(
  name: 'native',
  aliases: <String>{'core'},
  create: _makeNative,
  load: _loadNative,
  isLoaded: _nativeLoaded,
);

PhysicsBackend _makeNative(PhysicsBackendRequest start) {
  NativeWorld().dispose();
  return NativePhysics();
}

Future<void> _loadNative(PhysicsBackendRequest start) =>
    loadPhysicsCore(threads: start.threads);

bool _nativeLoaded(PhysicsBackendRequest start) => physicsCoreLoaded;

/// The run's table of physics backends: the reference and the core from
/// the start; a game registers Rapier or a backend of its own here before
/// [startPhysics], and [askedPhysics] and a recording's `Demo.physics` are
/// looked up in it.
final PhysicsBackends physicsBackends = PhysicsBackends()
  ..add(nativePhysicsEntry);

/// The physics core as a [PhysicsBackend]: every world's bodies, character
/// moves and rays on it, through a [NativeDynamics] per world, every
/// cloth through a [NativeClothSimulation], and every liquid's waves,
/// streams and spilt particles through [NativeLiquid].
///
/// **With joints, constraints and shapes of a game's own**: it mixes in
/// [JointPhysics] (the core's fixed, spherical, revolute and prismatic
/// joints), [ConstraintPhysics] (a constraint applied as a
/// [NativeForceField] before each step) and [ShapePhysics] (a
/// shape of a game's own as the hull of its support points).
final class NativePhysics extends PhysicsBackend
    with JointPhysics, ConstraintPhysics, ShapePhysics {
  /// The core's backend. Making one loads nothing and checks nothing:
  /// [usePhysics] and [startPhysics] try a world first, and fall back to the
  /// Dart reference when the core will not start.
  NativePhysics();

  @override
  Set<JointType> get jointTypes => JointType.standard.toSet();

  static NativeJointType? _nativeJoint(JointType type) => switch (type) {
    JointType.fixed => NativeJointType.fixed,
    JointType.ball => NativeJointType.spherical,
    JointType.hinge => NativeJointType.revolute,
    JointType.slider => NativeJointType.prismatic,
    _ => null,
  };

  static NativeDynamics _native(RigidDynamics dynamics) => switch (dynamics) {
    final NativeDynamics native => native,
    _ => throw ArgumentError.value(
      dynamics,
      'dynamics',
      'not made by NativePhysics, so the core holds none of its bodies',
    ),
  };

  /// The core's hinges and sliders: its revolute and prismatic joints take a
  /// motor.
  @override
  Set<JointType> get motorTypes => _motorTypes;

  static final Set<JointType> _motorTypes = Set<JointType>.unmodifiable(
    <JointType>{JointType.hinge, JointType.slider},
  );

  @override
  JointHandle join(JointRequest request) {
    final JointRequest(:dynamics, :type, :a, :b, :anchor, :axis, :motor) =
        request;
    final native = _native(dynamics);
    final kind = _nativeJoint(type);
    if (kind == null) {
      throw ArgumentError.value(
        type,
        'type',
        'the core solves ${jointTypes.map((t) => t.name).join(', ')}',
      );
    }
    if (motor != null) _motorFits(type);
    final ha = native.handleOf(a);
    final hb = native.handleOf(b);
    if (ha == null || hb == null) {
      throw ArgumentError('both bodies have to be added to the dynamics');
    }
    final joint = native.native.createJoint(
      kind,
      ha,
      hb,
      anchor: anchor,
      axis: axis,
    );
    if (motor != null) native.native.setJointMotor(joint, motor);
    return JointHandle(type, joint.raw);
  }

  @override
  void unjoin(JointRelease request) =>
      _native(request.dynamics).native
          .removeJoint(NativeJoint(request.joint.id));

  @override
  void setMotor(JointMotorChange request) {
    _motorFits(request.joint.type);
    _native(request.dynamics).native
        .setJointMotor(NativeJoint(request.joint.id), request.motor);
  }

  void _motorFits(JointType type) {
    if (motorTypes.contains(type)) return;
    throw ArgumentError.value(
      type,
      'type',
      'the core drives ${motorTypes.map((t) => t.name).join(' and ')} '
          'joints with a motor',
    );
  }

  @override
  Registration constrain(ConstraintRequest request) {
    final native = _native(request.dynamics);
    final field = _ConstraintField(request.constraint, native, request.bodies);
    native.forceFields.add(field);
    return Registration(() => native.forceFields.remove(field));
  }

  @override
  String get name => 'native';

  @override
  ClothSimulation cloth(ClothMesh mesh) => NativeClothSimulation(mesh);

  @override
  FluidSolver get fluid => const NativeLiquid();

  /// What [attach] made for each world, so [release] can let it go.
  final Expando<NativeDynamics> _attached = Expando<NativeDynamics>(
    'the core attached to a world',
  );

  /// Takes over from what [attach] gave [world], if anything did: one
  /// core world per collision world.
  @override
  RigidDynamics dynamics(DynamicsRequest request) {
    final world = request.world;
    _attached[world]?.dispose();
    _attached[world] = null;
    return NativeDynamics(
      world: world,
      gravity: request.gravity,
      movesCharacters: true,
      castsRays: true,
    );
  }

  /// A [NativeDynamics] with no bodies, for its mover and rays: mirrored at
  /// the end of every `CollisionWorld.update`, never stepped.
  @override
  void attach(CollisionWorld world) {
    if (_attached[world] != null || world.characterMover != null) return;
    _attached[world] = NativeDynamics(
      world: world,
      movesCharacters: true,
      castsRays: true,
    );
  }

  @override
  void release(CollisionWorld world) {
    _attached[world]?.dispose();
    _attached[world] = null;
    for (final mirror in world.mirrors.toList()) {
      if (mirror is NativeDynamics) mirror.dispose();
    }
  }
}

/// Why the run is on the backend it is on — what [startPhysics] answered.
///
/// A class rather than a record, so it can later say more about the start
/// (the core's version, what it was asked for) without breaking a reader.
final class PhysicsStart {
  /// A start on [backend]; [fallbackBecause] says why it is not the one
  /// asked for, null when the run is where it was asked to be.
  const PhysicsStart({required this.backend, this.fallbackBecause});

  /// The backend the run is on.
  final PhysicsBackend backend;

  /// Why the run is not on the backend it was asked for, or null when it
  /// is: the backend would not start and the run is on the Dart reference,
  /// or no backend has the name asked for and the run is on the core.
  final String? fallbackBecause;

  @override
  bool operator ==(Object other) =>
      other is PhysicsStart &&
      other.backend == backend &&
      other.fallbackBecause == fallbackBecause;

  @override
  int get hashCode => Object.hash(backend, fallbackBecause);

  @override
  String toString() =>
      'PhysicsStart($backend${fallbackBecause == null ? '' : ', fallback: $fallbackBecause'})';
}

/// What [usePhysics] chose, once it could; null until then.
PhysicsStart? _chosen;

/// Why the run is not on the backend it was asked for, or null when it is
/// — for a game to say so somewhere a player reporting a bug will see.
String? get physicsFallbackReason => _chosen?.fallbackBecause;

/// A name looked up: the entry it names, how it is started, and why it is
/// another entry than the one asked for, when it is.
typedef _Asked = ({
  PhysicsBackendEntry entry,
  PhysicsBackendRequest start,
  String? unknown,
});

/// [asked] in [backends]; a name nobody registered is the core (the
/// reference where the table has no core), with why.
_Asked _resolve(PhysicsBackends backends, String asked, int threads) {
  final start = PhysicsBackendRequest(asked: asked, threads: threads);
  if (backends.lookup(asked) case final entry?) {
    return (entry: entry, start: start, unknown: null);
  }
  return (
    entry: backends.lookup(nativePhysicsEntry.name) ?? PhysicsBackends.dart,
    start: start,
    unknown: backends.unknown(asked),
  );
}

PhysicsStart _choose(_Asked asked, PhysicsBackend Function() make) {
  final unknown = asked.unknown;
  PhysicsStart chosen;
  try {
    final backend = make();
    assert(
      backend.name == asked.entry.name,
      'the entry ${asked.entry.name} made a backend called ${backend.name}',
    );
    chosen = PhysicsStart(backend: backend, fallbackBecause: unknown);
  } on Object catch (e) {
    chosen = PhysicsStart(
      backend: const DartPhysics(),
      fallbackBecause: unknown == null ? '$e' : '$unknown; $e',
    );
  }
  return _chosen = chosen;
}

/// The run's backend, chosen the first time anything asks and the same
/// every time after: the one [asked] names in [backends] (the core by
/// default), unless it will not start. Synchronous, so the code that
/// stages a world can ask it.
///
/// **In the browser the core has to be fetched first** — [startPhysics]
/// does that — and until it is, this answers the reference without
/// choosing it, so a later [startPhysics] still can.
///
/// The backend is tried, not assumed: the core makes and frees a world,
/// which is the first call that would find a missing library or bindings
/// for another ABI — and either is a fallback rather than a crash at the
/// first step.
PhysicsBackend usePhysics({
  String asked = askedPhysics,
  PhysicsBackends? backends,
}) {
  if (_chosen case final PhysicsStart chosen) return chosen.backend;
  final a = _resolve(backends ?? physicsBackends, asked, 1);
  if (!a.entry.isLoaded(a.start)) return const DartPhysics();
  return _choose(a, () => a.entry.create(a.start)).backend;
}

/// Chooses the run's backend again, now: the one [asked] names in
/// [backends] where it can be had, the reference where not. For code that
/// plays a recording back on what it was recorded on (`Demo.physics`) and
/// cannot wait: a replay in an isolate of its own, whose backend starts as
/// the reference. Natively the core needs nothing loaded; in the browser it
/// has to be, by [startPhysics], or this falls back.
///
/// **Compare the answer's name with the recording's.** A name nobody
/// registered answers the core, and a backend that will not start answers
/// the reference; [physicsFallbackReason] says which. A replay on another
/// backend than the recording's proves nothing, so the caller refuses it.
PhysicsBackend choosePhysics(String asked, {PhysicsBackends? backends}) {
  final a = _resolve(backends ?? physicsBackends, asked, 1);
  return _choose(a, () {
    if (!a.entry.isLoaded(a.start)) {
      throw StateError(
        identical(a.entry, nativePhysicsEntry)
            ? 'the core is not loaded'
            : '${a.entry.name} is not loaded',
      );
    }
    return a.entry.create(a.start);
  }).backend;
}

/// [startPhysics] unless the run's backend is chosen already: what code
/// that opens a level calls, so the first level starts the physics and the
/// rest find it as the first left it.
Future<PhysicsStart> preparePhysics() async => _chosen ?? await startPhysics();

/// Loads the backend [asked] names in [backends] where it has to be loaded
/// — the browser's module — and chooses the run's backend as [usePhysics]
/// does, choosing again if something chose before: what a game's `main`
/// calls first, and what a test calls to start from a known backend.
///
/// [probe] runs before the backend is made, for a test of the fallback.
Future<PhysicsStart> startPhysics({
  String asked = askedPhysics,
  int threads = 1,
  void Function()? probe,
  PhysicsBackends? backends,
}) async {
  _chosen = null;
  final a = _resolve(backends ?? physicsBackends, asked, threads);
  if (a.entry.load case final load?) {
    try {
      await load(a.start);
    } on Object catch (e, stackTrace) {
      return _choose(
        a,
        () => Error.throwWithStackTrace(StateError('$e'), stackTrace),
      );
    }
  }
  return _choose(a, () {
    probe?.call();
    return a.entry.create(a.start);
  });
}

/// A [PhysicsConstraint] as a force field on the core's bodies.
final class _ConstraintField extends NativeForceField {
  _ConstraintField(this.constraint, this.dynamics, this.bodies);

  final PhysicsConstraint constraint;
  final NativeDynamics dynamics;
  final List<RigidBody> bodies;

  /// The one context every body of every step is handed in.
  final ConstraintForce _force = ConstraintForce();

  @override
  String get name => 'constraint.${constraint.name}';

  @override
  void apply(NativeForceContext context) {
    for (final body in bodies) {
      final handle = dynamics.handleOf(body);
      if (handle == null || !context.contains(handle)) continue;
      _force
        ..body = body
        ..dt = context.dt
        ..out.setZero();
      constraint.forceOn(_force);
      context.addForce(handle, _force.out);
    }
  }
}
