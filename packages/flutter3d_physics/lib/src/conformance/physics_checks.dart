import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show CapabilityException;
import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:vector_math/vector_math.dart';

import '../collider.dart';
import '../collision_shape.dart';
import '../collision_world.dart';
import '../combine_rule.dart';
import '../physics_backend.dart';
import '../query_filter.dart';
import '../rigid_body.dart';
import '../rigid_dynamics.dart';

/// One behaviour a [PhysicsBackend] is held to, run against a backend by
/// [run].
final class PhysicsCheck {
  /// A check called [name] that [_check] runs.
  const PhysicsCheck(this.name, this._check);

  /// What it checks, as a test is named by it.
  final String name;

  final void Function(PhysicsBackend backend) _check;

  /// Runs the check on worlds made with [backend]. Throws a
  /// [PhysicsCheckFailedException] when the backend does not do what it should, and
  /// a [PhysicsCheckDeclinedException] when it lacks what the check is about.
  void run(PhysicsBackend backend) => _check(backend);

  @override
  String toString() => 'PhysicsCheck($name)';
}

/// A check the backend did not pass, and what was seen.
final class PhysicsCheckFailedException extends CapabilityException {
  /// A failure saying [message].
  const PhysicsCheckFailedException(this.message);

  /// What was expected and what was seen.
  @override
  final String message;

  @override
  String toString() => 'PhysicsCheckFailedException: $message';
}

/// A check the backend was not asked, because it lacks what the check is
/// about: joints, or a motor on a kind of joint.
final class PhysicsCheckDeclinedException extends CapabilityException {
  /// Declined for [reason].
  const PhysicsCheckDeclinedException(this.reason);

  /// What the backend lacks.
  final String reason;

  @override
  String get message => 'declined: $reason';

  @override
  String toString() => 'declined: $reason';
}

/// One `QueryFilter` drives all four queries (`rayCast`, `sweep`,
/// `overlap`, `depenetrate`) on a world of the backend: its layers, its
/// ignored collider, its triggers and its predicate, each query's own
/// default for triggers kept where the filter leaves it.
const List<PhysicsCheck> queryFilterChecks = <PhysicsCheck>[
  PhysicsCheck('a query filter\'s layers hold on all four queries', _layers),
  PhysicsCheck(
    'a query filter\'s ignored collider holds on all four queries',
    _ignore,
  ),
  PhysicsCheck(
    'a query filter decides triggers, each query its default without one',
    _triggers,
  ),
  PhysicsCheck(
    'a query filter\'s predicate is asked by all four queries',
    _allow,
  ),
];

/// A body switched between dynamic and kinematic: frozen where it was made
/// kinematic, driven at its velocity and by nothing else while it is,
/// keeping that velocity when released, and pushing what it drives into.
const List<PhysicsCheck> bodyModeChecks = <PhysicsCheck>[
  PhysicsCheck('made kinematic, a falling body stops where it is', _freezes),
  PhysicsCheck(
    'a kinematic body moves at its velocity and nothing else moves it',
    _driven,
  ),
  PhysicsCheck(
    'released, a body keeps the velocity it was driven at, and falls',
    _released,
  ),
  PhysicsCheck(
    'a kinematic body pushes what it drives into and is not pushed back',
    _pushes,
  ),
];

/// A hinge and a slider driven by a `JointMotor` on a `JointPhysics`
/// backend: toward the motor's speed, no harder than its force, braking at
/// speed nought, coasting with the motor off; and a motor refused where
/// `motorTypes` does not name the joint.
const List<PhysicsCheck> jointMotorChecks = <PhysicsCheck>[
  PhysicsCheck('a motor is refused on a joint it cannot drive', _refused),
  PhysicsCheck(
    'a hinge turns under its motor, coasts without it and brakes at nought',
    _hinge,
  ),
  PhysicsCheck('a slider moves under its motor', _slider),
  PhysicsCheck('a motor pushes no harder than its force', _weak),
];

/// Friction and restitution combined by a body's `CombineRule`: by its own
/// number alone against the level when no side names one, by the geometric
/// mean of friction and the larger restitution between two bodies, and by
/// the rule a side names — the later of two — otherwise.
const List<PhysicsCheck> combineRuleChecks = <PhysicsCheck>[
  PhysicsCheck(
    'against the level a body bounces by its own number, or by its rule',
    _restitutionAgainstLevel,
  ),
  PhysicsCheck(
    'two bodies bounce by the larger number, or by the later rule',
    _restitutionBetweenBodies,
  ),
  PhysicsCheck(
    'against the level a body slides by its own number, or by its rule',
    _frictionAgainstLevel,
  ),
  PhysicsCheck(
    'two bodies grip by the geometric mean, or by their rule',
    _frictionBetweenBodies,
  ),
];

/// The pushes a game gathers with `RigidBody.applyForce` and `applyTorque`:
/// taken into the velocities by the next step, as `force · dt` of impulse,
/// and forgotten after it.
const List<PhysicsCheck> pushChecks = <PhysicsCheck>[
  PhysicsCheck(
    'a force gathered before a step pushes the body once, then is forgotten',
    _force,
  ),
  PhysicsCheck(
    'a torque gathered before a step turns the body once, then is forgotten',
    _torque,
  ),
];

/// Every check this version holds a backend to. A later version appends.
const List<PhysicsCheck> physicsBackendChecks = <PhysicsCheck>[
  ...queryFilterChecks,
  ...bodyModeChecks,
  ...jointMotorChecks,
  ...combineRuleChecks,
  ...pushChecks,
];

// MARK: - The stage

const double _dt = 1.0 / 60.0;

void _expect(bool held, String message) {
  if (!held) throw PhysicsCheckFailedException(message);
}

void _near(double actual, double expected, double tolerance, String what) {
  _expect(
    (actual - expected).abs() <= tolerance,
    '$what: expected $expected within $tolerance, saw $actual',
  );
}

/// A world of [backend] with a floor whose top face is at y = 0, and its
/// dynamics. In a vacuum: the reference has no air, and a check held on
/// every backend cannot have air drag a block on one of them.
(CollisionWorld, RigidDynamics) _stage(PhysicsBackend backend) {
  final world = CollisionWorld(
    backend: backend,
    properties: WorldProperties.standard.copyWith(airDensity: 1e-30),
  );
  world.addBox(Vector3(0.0, -0.5, 0.0), Vector3(40.0, 1.0, 40.0));
  final dynamics = backend.dynamics(DynamicsRequest(world));
  backend.attach(world);
  world.update();
  return (world, dynamics);
}

void _run(RigidDynamics dynamics, int steps) {
  final world = dynamics.world;
  for (var i = 0; i < steps; i++) {
    dynamics.step(_dt);
    world.update();
    world.clearKinematicDeltas();
  }
}

RigidBody _body(
  RigidDynamics dynamics, {
  required Vector3 at,
  CollisionShape? shape,

  /// In kilograms.
  double mass = 10.0,
  bool canRotate = false,
  bool kinematic = false,
  double? friction,
  double? restitution,
  CombineRule? frictionCombine,
  CombineRule? restitutionCombine,
  int layer = 1 << 0,
}) => dynamics.add(
  RigidBody(
    world: dynamics.world,
    shape: shape ?? CollisionBox(Vector3.all(0.25)),
    position: at,
    mass: mass,
    canRotate: canRotate,
    kinematic: kinematic,
    friction: friction,
    restitution: restitution,
    frictionCombine: frictionCombine,
    restitutionCombine: restitutionCombine,
    layer: layer,
  ),
);

// MARK: - Query filters

/// A world for the query checks: the floor, a wall at x = 3 on layer 2, a
/// kinematic body standing at x = 1.5 on layer 4, and a trigger at
/// x = 0.75. A ray from the origin along +x meets the trigger, the body and
/// the wall in that order; nothing is stepped.
final class _Queries {
  _Queries(PhysicsBackend backend) {
    final (world, dynamics) = _stage(backend);
    this.world = world;
    wall = world.add(
      Collider(
        shape: CollisionBox(Vector3(0.25, 1.0, 1.0)),
        position: Vector3(3.0, 1.0, 0.0),
        layer: 1 << 1,
      ),
    );
    trigger = world.add(
      Collider(
        shape: CollisionBox(Vector3(0.1, 1.0, 1.0)),
        position: Vector3(0.75, 1.0, 0.0),
        kind: ColliderKind.trigger,
        layer: 1 << 3,
      ),
    );
    body = _body(
      dynamics,
      at: Vector3(1.5, 1.0, 0.0),
      kinematic: true,
      layer: 1 << 2,
    ).collider;
    world.update();
  }

  late final CollisionWorld world;
  late final Collider wall, trigger, body;

  static Vector3 get _origin => Vector3(0.0, 1.0, 0.0);
  static Vector3 get _along => Vector3(1.0, 0.0, 0.0);
  static final CollisionBox _probe = CollisionBox(Vector3.all(0.05));

  /// What a ray along +x meets under [filter], or null.
  Collider? ray(QueryFilter filter) {
    final hit = RayHit();
    world.rayCast(_origin, _along, 10.0, hit, filter: filter);
    return hit.collider;
  }

  /// What a small box swept along +x meets under [filter], or null.
  Collider? sweep(QueryFilter filter) {
    final hit = SweepHit();
    world.sweep(_probe, _origin, Vector3(5.0, 0.0, 0.0), hit, filter: filter);
    return hit.collider;
  }

  /// What a small box at [at] overlaps under [filter], the floor left out.
  List<Collider> overlap(Vector3 at, QueryFilter filter) {
    final out = <Collider>[];
    world.overlap(_probe, at, out, filter: filter);
    return out;
  }

  /// Whether a small box at [at] is pushed out of something under
  /// [filter].
  bool pushed(Vector3 at, QueryFilter filter) =>
      world.depenetrate(at, _probe.halfExtents, Vector3.zero(), filter: filter);
}

String _named(_Queries q, Collider? c) => switch (c) {
  null => 'nothing',
  _ when identical(c, q.wall) => 'the wall',
  _ when identical(c, q.body) => 'the body',
  _ when identical(c, q.trigger) => 'the trigger',
  _ => 'another collider',
};

void _meets(_Queries q, String query, Collider? seen, Collider? expected) {
  _expect(
    identical(seen, expected),
    '$query: expected ${_named(q, expected)}, met ${_named(q, seen)}',
  );
}

void _layers(PhysicsBackend backend) {
  final q = _Queries(backend);
  const wallOnly = QueryFilter(mask: 1 << 1);
  const bodyOnly = QueryFilter(mask: 1 << 2);
  _meets(q, 'a ray on the wall\'s layer', q.ray(wallOnly), q.wall);
  _meets(q, 'a ray on the body\'s layer', q.ray(bodyOnly), q.body);
  _meets(q, 'a sweep on the wall\'s layer', q.sweep(wallOnly), q.wall);
  _meets(q, 'a sweep on the body\'s layer', q.sweep(bodyOnly), q.body);
  final inBody = Vector3(1.5, 1.0, 0.0);
  _expect(
    q.overlap(inBody, wallOnly).isEmpty,
    'an overlap on the wall\'s layer met the body',
  );
  _expect(
    q.overlap(inBody, bodyOnly).contains(q.body),
    'an overlap on the body\'s layer missed it',
  );
  _expect(
    !q.pushed(inBody, wallOnly),
    'a depenetration on the wall\'s layer pushed out of the body',
  );
  _expect(
    q.pushed(inBody, bodyOnly),
    'a depenetration on the body\'s layer did not push out of it',
  );
}

void _ignore(PhysicsBackend backend) {
  final q = _Queries(backend);
  final passBody = QueryFilter(ignore: q.body);
  _meets(q, 'a ray', q.ray(const QueryFilter()), q.body);
  _meets(q, 'a ray ignoring the body', q.ray(passBody), q.wall);
  _meets(q, 'a sweep', q.sweep(const QueryFilter()), q.body);
  _meets(q, 'a sweep ignoring the body', q.sweep(passBody), q.wall);
  final inBody = Vector3(1.5, 1.0, 0.0);
  _expect(
    !q.overlap(inBody, passBody).contains(q.body),
    'an overlap ignoring the body met it',
  );
  _expect(
    !q.pushed(inBody, passBody),
    'a depenetration ignoring the body pushed out of it',
  );
}

void _triggers(PhysicsBackend backend) {
  final q = _Queries(backend);
  const meet = QueryFilter(triggers: true);
  const pass = QueryFilter(triggers: false);
  _meets(q, 'a ray, by default', q.ray(const QueryFilter()), q.body);
  _meets(q, 'a ray meeting triggers', q.ray(meet), q.trigger);
  _meets(q, 'a sweep, by default', q.sweep(const QueryFilter()), q.body);
  _meets(q, 'a sweep meeting triggers', q.sweep(meet), q.trigger);
  final inTrigger = Vector3(0.75, 1.0, 0.0);
  _expect(
    q.overlap(inTrigger, const QueryFilter()).contains(q.trigger),
    'an overlap, by default, missed the trigger',
  );
  _expect(
    !q.overlap(inTrigger, pass).contains(q.trigger),
    'an overlap passing triggers met the trigger',
  );
  _expect(
    !q.pushed(inTrigger, const QueryFilter()),
    'a depenetration, by default, pushed out of the trigger',
  );
  _expect(
    q.pushed(inTrigger, meet),
    'a depenetration meeting triggers did not push out of the trigger',
  );
}

void _allow(PhysicsBackend backend) {
  final q = _Queries(backend);
  final notBody = QueryFilter(allow: (c) => !identical(c.other, q.body));
  _meets(q, 'a ray refusing the body', q.ray(notBody), q.wall);
  _meets(q, 'a sweep refusing the body', q.sweep(notBody), q.wall);
  final inBody = Vector3(1.5, 1.0, 0.0);
  _expect(
    !q.overlap(inBody, notBody).contains(q.body),
    'an overlap refusing the body met it',
  );
  _expect(
    !q.pushed(inBody, notBody),
    'a depenetration refusing the body pushed out of it',
  );
}

// MARK: - The kinematic switch

void _freezes(PhysicsBackend backend) {
  final (_, dynamics) = _stage(backend);
  final body = _body(dynamics, at: Vector3(0.0, 5.0, 0.0));
  _run(dynamics, 20);
  _expect(
    body.velocity.y < -1.0,
    'the body did not fall: velocity ${body.velocity}',
  );
  body.isKinematic = true;
  _expect(body.velocity.length == 0.0, 'the switch kept its velocity');
  final frozenAt = body.position;
  _run(dynamics, 60);
  _expect(
    (body.position - frozenAt).length < 1e-4,
    'the frozen body moved from $frozenAt to ${body.position}',
  );
  _expect(
    body.velocity.length < 1e-4,
    'the frozen body moves at ${body.velocity}',
  );
}

void _driven(PhysicsBackend backend) {
  final (_, dynamics) = _stage(backend);
  final body = _body(dynamics, at: Vector3(0.0, 2.0, 0.0), kinematic: true);
  body.applyImpulse(Vector3(0.0, 100.0, 0.0));
  _expect(body.velocity.length == 0.0, 'an impulse moved a kinematic body');
  body.velocity.setValues(0.0, 0.0, -1.2);
  _run(dynamics, 60);
  _near(body.position.y, 2.0, 1e-4, 'its height, with gravity on');
  _near(body.position.z, -1.2, 0.01, 'how far it was driven in a second');
}

void _released(PhysicsBackend backend) {
  final (_, dynamics) = _stage(backend);
  final body = _body(dynamics, at: Vector3(0.0, 5.0, 0.0), kinematic: true);
  body.velocity.setValues(3.0, 0.0, 0.0);
  _run(dynamics, 30);
  _near(body.position.x, 1.5, 0.01, 'how far half a second drove it');
  _near(body.position.y, 5.0, 1e-4, 'its height while driven');
  body.isKinematic = false;
  _near(body.velocity.x, 3.0, 1e-9, 'its velocity on release');
  _run(dynamics, 10);
  _expect(
    body.position.x > 1.9,
    'released, it did not fly on: x = ${body.position.x}',
  );
  _expect(
    body.position.y < 5.0,
    'released, it did not fall: y = ${body.position.y}',
  );
}

void _pushes(PhysicsBackend backend) {
  final (_, dynamics) = _stage(backend);
  final crate = _body(dynamics, at: Vector3(1.0, 0.25, 0.0));
  final pusher = _body(dynamics, at: Vector3(0.0, 0.3, 0.0), kinematic: true);
  _run(dynamics, 30);
  final crateFrom = crate.position.x;
  pusher.velocity.setValues(1.0, 0.0, 0.0);
  _run(dynamics, 60);
  _near(pusher.position.x, 1.0, 0.01, 'the pusher\'s x after a second');
  _expect(
    crate.position.x - crateFrom > 0.3,
    'the crate was not pushed: from $crateFrom to ${crate.position.x}',
  );
}

// MARK: - Joint motors

JointPhysics _joints(PhysicsBackend backend) {
  if (backend is! JointPhysics) {
    throw PhysicsCheckDeclinedException('${backend.name} has no joints');
  }
  return backend as JointPhysics;
}

void _drives(JointPhysics joints, JointType type, String backend) {
  if (!joints.jointTypes.contains(type) || !joints.motorTypes.contains(type)) {
    throw PhysicsCheckDeclinedException(
      '$backend drives no ${type.name} with a motor',
    );
  }
}

/// A kinematic post, standing still, and a wheel beside it on a hinge
/// about y through the wheel's centre, or on a slider along x, out of the
/// floor's way. Kinematic rather than of no mass: not every backend holds
/// a body of no mass.
(RigidDynamics, RigidBody, JointHandle) _jointed(
  PhysicsBackend backend,
  JointType type, {
  JointMotor? motor,

  /// In kilograms.
  double mass = 10.0,
}) {
  final (_, dynamics) = _stage(backend);
  final post = _body(dynamics, at: Vector3(0.0, 3.0, 0.0), kinematic: true);
  final wheel = _body(
    dynamics,
    at: Vector3(1.0, 3.0, 0.0),
    mass: mass,
    canRotate: true,
  );
  final joint = _joints(backend).join(
    JointRequest(
      type,
      post,
      wheel,
      dynamics: dynamics,
      anchor: Vector3(1.0, 3.0, 0.0),
      axis: type == JointType.hinge
          ? Vector3(0.0, 1.0, 0.0)
          : Vector3(1.0, 0.0, 0.0),
      motor: motor,
    ),
  );
  return (dynamics, wheel, joint);
}

void _refused(PhysicsBackend backend) {
  final joints = _joints(backend);
  final (_, dynamics) = _stage(backend);
  final a = _body(dynamics, at: Vector3(0.0, 3.0, 0.0), kinematic: true);
  final b = _body(dynamics, at: Vector3(1.0, 3.0, 0.0));
  const motor = JointMotor(speed: 1.0, maxForce: 10.0);
  if (joints.motorTypes.isEmpty) {
    final type = joints.jointTypes.first;
    final joint = joints.join(
      JointRequest(
        type,
        a,
        b,
        dynamics: dynamics,
        anchor: Vector3(0.5, 3.0, 0.0),
        axis: Vector3(0.0, 1.0, 0.0),
      ),
    );
    var refused = false;
    try {
      joints.setMotor(JointMotorChange(joint, motor, dynamics: dynamics));
    } on UnsupportedError {
      refused = true;
    }
    _expect(refused, 'a backend with no motors took one');
    return;
  }
  final undriven = <JointType>[
    for (final type in joints.jointTypes)
      if (!joints.motorTypes.contains(type)) type,
  ];
  if (undriven.isEmpty) {
    throw PhysicsCheckDeclinedException(
      '${backend.name} drives every joint it has',
    );
  }
  final type = undriven.first;
  var refused = false;
  try {
    joints.join(
      JointRequest(
        type,
        a,
        b,
        dynamics: dynamics,
        anchor: Vector3(0.5, 3.0, 0.0),
        motor: motor,
      ),
    );
  } on ArgumentError {
    refused = true;
  }
  _expect(refused, 'a ${type.name} was made with a motor');
  final joint = joints.join(
    JointRequest(
      type,
      a,
      b,
      dynamics: dynamics,
      anchor: Vector3(0.5, 3.0, 0.0),
    ),
  );
  refused = false;
  try {
    joints.setMotor(JointMotorChange(joint, motor, dynamics: dynamics));
  } on ArgumentError {
    refused = true;
  }
  _expect(refused, 'a ${type.name} took a motor through setMotor');
}

void _hinge(PhysicsBackend backend) {
  final joints = _joints(backend);
  _drives(joints, JointType.hinge, backend.name);
  final (dynamics, wheel, joint) = _jointed(
    backend,
    JointType.hinge,
    motor: const JointMotor(speed: 2.0, maxForce: 100.0),
  );
  _run(dynamics, 60);
  _near(wheel.angularVelocity.y, 2.0, 0.1, 'the spin its motor drove');
  _near(wheel.position.x, 1.0, 0.01, 'the hinge\'s pin, x');
  _near(wheel.position.y, 3.0, 0.01, 'the hinge\'s pin, y');

  joints.setMotor(JointMotorChange(joint, null, dynamics: dynamics));
  _run(dynamics, 30);
  _expect(
    wheel.angularVelocity.y > 1.5,
    'with the motor off it did not coast: ${wheel.angularVelocity.y} rad/s',
  );

  joints.setMotor(
    JointMotorChange(
      joint,
      const JointMotor(speed: 0.0, maxForce: 1000.0),
      dynamics: dynamics,
    ),
  );
  _run(dynamics, 60);
  _near(wheel.angularVelocity.y, 0.0, 0.05, 'the spin a braking motor left');
}

void _slider(PhysicsBackend backend) {
  final joints = _joints(backend);
  _drives(joints, JointType.slider, backend.name);
  final (dynamics, wheel, _) = _jointed(
    backend,
    JointType.slider,
    motor: const JointMotor(speed: 0.5, maxForce: 100.0),
  );
  _run(dynamics, 60);
  _near(wheel.velocity.x, 0.5, 0.05, 'the speed its motor drove');
  _near(wheel.position.x, 1.5, 0.1, 'how far a second took it');
  _near(wheel.position.y, 3.0, 0.01, 'its height on the slider');
}

void _weak(PhysicsBackend backend) {
  final joints = _joints(backend);
  _drives(joints, JointType.hinge, backend.name);
  final (dynamics, wheel, _) = _jointed(
    backend,
    JointType.hinge,
    motor: const JointMotor(speed: 2.0, maxForce: 0.01),
    mass: 100.0,
  );
  _run(dynamics, 60);
  _expect(
    wheel.angularVelocity.y.abs() < 1.0,
    'a motor of 0.01 N·m spun a 100 kg wheel up to '
    '${wheel.angularVelocity.y} rad/s in a second',
  );
}

// MARK: - Combine rules

/// The highest a ball dropped two metres onto the level, or onto a heavy
/// slab of [floorRestitution], rises after its first bounce: well over half
/// a metre for a lively pair, under a third of one for a dead one. A slab
/// that can move, not a body of no mass: the reference meets one of those
/// as nothing, and the C core refuses it.
double _bounce(
  PhysicsBackend backend, {
  required double restitution,
  CombineRule? rule,
  double? floorRestitution,
  CombineRule? floorRule,
}) {
  final (_, dynamics) = _stage(backend);
  if (floorRestitution != null) {
    _body(
      dynamics,
      at: Vector3(0.0, 0.25, 0.0),
      shape: CollisionBox(Vector3(2.0, 0.25, 2.0)),
      mass: 1000.0,
      restitution: floorRestitution,
      restitutionCombine: floorRule,
    );
  }
  final rest = floorRestitution == null ? 0.25 : 0.75;
  final ball = _body(
    dynamics,
    at: Vector3(0.0, 2.0 + rest, 0.0),
    shape: CollisionSphere(0.25),
    mass: 1.0,
    restitution: restitution,
    restitutionCombine: rule,
  );
  _run(dynamics, 50);
  var highest = double.negativeInfinity;
  for (var i = 0; i < 50; i++) {
    _run(dynamics, 1);
    if (ball.position.y > highest) highest = ball.position.y;
  }
  return highest - rest;
}

void _lively(double rise, String what) =>
    _expect(rise > 0.5, '$what did not bounce: it rose $rise m');

void _dead(double rise, String what) =>
    _expect(rise < 0.3, '$what bounced: it rose $rise m');

void _restitutionAgainstLevel(PhysicsBackend backend) {
  _lively(
    _bounce(backend, restitution: 0.8),
    'a ball of restitution 0.8 on the level',
  );
  _dead(
    _bounce(backend, restitution: 0.8, rule: CombineRule.min),
    'a ball of restitution 0.8 naming min on the level',
  );
}

void _restitutionBetweenBodies(PhysicsBackend backend) {
  _lively(
    _bounce(backend, restitution: 0.0, floorRestitution: 0.8),
    'a dead ball on a lively body, by the larger',
  );
  _dead(
    _bounce(
      backend,
      restitution: 0.0,
      rule: CombineRule.min,
      floorRestitution: 0.8,
    ),
    'a dead ball naming min on a lively body',
  );
  _dead(
    _bounce(
      backend,
      restitution: 0.0,
      rule: CombineRule.min,
      floorRestitution: 0.8,
      floorRule: CombineRule.average,
    ),
    'min against average, the later winning,',
  );
  _lively(
    _bounce(
      backend,
      restitution: 0.0,
      rule: CombineRule.min,
      floorRestitution: 0.8,
      floorRule: CombineRule.max,
    ),
    'min against max, the later winning,',
  );
}

/// How fast a block thrown along the floor at 3 m/s still moves a second
/// later: near its speed on a frictionless pair, stopped on a gripping one.
double _slide(
  PhysicsBackend backend, {
  required double friction,
  CombineRule? rule,
  double? floorFriction,
}) {
  final (_, dynamics) = _stage(backend);
  if (floorFriction != null) {
    _body(
      dynamics,
      at: Vector3(0.0, 0.25, 0.0),
      shape: CollisionBox(Vector3(20.0, 0.25, 2.0)),
      mass: 1000.0,
      friction: floorFriction,
    );
  }
  final block = _body(
    dynamics,
    at: Vector3(-5.0, floorFriction == null ? 0.25 : 0.75, 0.0),
    mass: 1.0,
    friction: friction,
    frictionCombine: rule,
  );
  _run(dynamics, 20);
  block.velocity.setValues(3.0, block.velocity.y, 0.0);
  _run(dynamics, 60);
  return block.velocity.x;
}

void _slides(double speed, String what) =>
    _expect(speed > 2.5, '$what gripped: it slowed to $speed m/s');

void _grips(double speed, String what) =>
    _expect(speed < 0.5, '$what slid on at $speed m/s');

void _frictionAgainstLevel(PhysicsBackend backend) {
  _slides(_slide(backend, friction: 0.0), 'a frictionless block on the level');
  _grips(
    _slide(backend, friction: 0.0, rule: CombineRule.max),
    'a frictionless block naming max on the level',
  );
}

void _frictionBetweenBodies(PhysicsBackend backend) {
  _slides(
    _slide(backend, friction: 0.0, floorFriction: 1.0),
    'a frictionless block on a gripping body, by the geometric mean,',
  );
  _grips(
    _slide(backend, friction: 0.0, rule: CombineRule.max, floorFriction: 1.0),
    'a frictionless block naming max on a gripping body',
  );
}

// MARK: - Pushes

/// A body falling through the air, far above the floor, with nothing to
/// meet for the steps a push check takes.
RigidBody _aloft(RigidDynamics dynamics, {bool canRotate = false}) =>
    _body(dynamics, at: Vector3(0.0, 20.0, 0.0), canRotate: canRotate);

void _force(PhysicsBackend backend) {
  final (_, dynamics) = _stage(backend);
  final body = _aloft(dynamics);
  // A hundred newtons on ten kilograms for one step: a sixtieth of ten
  // metres a second squared, along x, where gravity does nothing.
  body.applyForce(Vector3(100.0, 0.0, 0.0));
  _run(dynamics, 1);
  const expected = 100.0 / 10.0 * _dt;
  _near(body.velocity.x, expected, expected * 0.01, 'its speed after a push');
  _run(dynamics, 5);
  _near(
    body.velocity.x,
    expected,
    expected * 0.01,
    'its speed five steps after the push, which no step may take again',
  );
}

void _torque(PhysicsBackend backend) {
  final (_, dynamics) = _stage(backend);
  final body = _aloft(dynamics, canRotate: true);
  // Ten newton-metres about y for one step, on a cube whose moment there is
  // m·(w² + d²)/12.
  body.applyTorque(Vector3(0.0, 10.0, 0.0));
  _run(dynamics, 1);
  final expected = 10.0 / body.inertiaLocal.y * _dt;
  _near(
    body.angularVelocity.y,
    expected,
    expected * 0.02,
    'its spin after a torque',
  );
  _run(dynamics, 5);
  _near(
    body.angularVelocity.y,
    expected,
    expected * 0.02,
    'its spin five steps after the torque, which no step may take again',
  );
}
