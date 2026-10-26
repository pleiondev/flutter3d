/// Rapier under `flutter3d_physics`' bodies: what the conformance checks do
/// not ask — contacts and their phases, a rewind to the bits, the shapes a
/// level is made of, the world's queries, joints, a lift, and letting go.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_physics/backend.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';
import 'package:flutter3d_physics_rapier/src/rapier_dynamics.dart'
    show RapierDynamicsNative;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'scenes/drop_scene.dart';

const double _dt = 1.0 / 60.0;

/// A world on Rapier with a floor whose top face is at y = 0.
(CollisionWorld, RapierDynamics) _stage() {
  final world = CollisionWorld(backend: const RapierPhysics());
  world.addBox(Vector3(0.0, -0.5, 0.0), Vector3(40.0, 1.0, 40.0));
  final dynamics =
      const RapierPhysics().dynamics(DynamicsRequest(world)) as RapierDynamics;
  world.update();
  return (world, dynamics);
}

void _run(RigidDynamics dynamics, int steps) {
  for (var i = 0; i < steps; i++) {
    dynamics.step(_dt);
    dynamics.world
      ..update()
      ..clearKinematicDeltas();
  }
}

RigidBody _box(
  RigidDynamics dynamics,
  Vector3 at, {
  double half = 0.25,
  double mass = 1.0,
  bool canRotate = false,
}) => dynamics.add(
  RigidBody(
    world: dynamics.world,
    shape: CollisionBox(Vector3.all(half)),
    position: at,
    mass: mass,
    canRotate: canRotate,
  ),
);

void main() {
  test('the backend says what it is and what it joins', () {
    const rapier = RapierPhysics();
    expect(rapier.name, 'rapier');
    expect(rapier.jointTypes, JointType.standard.toSet());
    expect(rapier.motorTypes, <JointType>{JointType.hinge, JointType.slider});
  });

  test('a box falls by gravity and comes to rest on the floor', () {
    final (_, dynamics) = _stage();
    final box = _box(dynamics, Vector3(0.0, 2.0, 0.0));
    _run(dynamics, 6);
    // Half a g t² after a tenth of a second, to f32 and a step's order.
    expect(box.position.y, closeTo(2.0 - 0.5 * 9.81 * 0.01, 0.02));
    _run(dynamics, 120);
    expect(box.position.y, closeTo(0.25, 0.01));
    expect(box.velocity.length, lessThan(0.01));
  });

  test('a landing is told begun, held and ended', () {
    final (world, dynamics) = _stage();
    final box = _box(dynamics, Vector3(0.0, 0.6, 0.0));
    final phases = <ContactPhase>[];
    for (var i = 0; i < 40; i++) {
      _run(dynamics, 1);
      phases.addAll(dynamics.contacts.map((c) => c.phase));
    }
    expect(phases.first, ContactPhase.begin);
    expect(phases.skip(1), everyElement(ContactPhase.persist));
    final held = dynamics.contacts.single;
    expect(held.idA, lessThan(held.idB));
    expect(
      identical(held.b, box.collider) || identical(held.a, box.collider),
      isTrue,
    );
    // The floor was added first, so it is a, and the normal points out of
    // the box into the floor.
    expect(held.normal.y, closeTo(-1.0, 1e-3));
    expect(held.impulse, closeTo(9.81 * _dt, 0.05));

    box.collider.moveTo(Vector3(0.0, 3.0, 0.0));
    box.velocity.setZero();
    _run(dynamics, 1);
    expect(dynamics.contacts.map((c) => c.phase), <ContactPhase>[
      ContactPhase.end,
    ]);
    expect(dynamics.contacts.single.impulse, 0.0);
    expect(world.colliderOf(dynamics.contacts.single.idA), isNotNull);
  });

  test('a rewind restores the bits', () {
    final (_, dynamics) = _stage();
    final boxes = <RigidBody>[
      for (var i = 0; i < 4; i++)
        _box(dynamics, Vector3(0.1 * i, 0.5 + 0.6 * i, 0.0), canRotate: true),
    ];
    _run(dynamics, 20);
    final bodies = <Map<String, Object?>>[for (final b in boxes) b.save()];
    final state = jsonDecode(jsonEncode(dynamics.saveState()));
    String told() => dynamics.contacts
        .map((c) => '${c.idA}-${c.idB}#${c.feature} ${c.phase.name}')
        .join(', ');
    _run(dynamics, 1);
    final toldFirst = told();
    _run(dynamics, 39);
    final first = <String>[for (final b in boxes) '${b.save()}'];

    for (var i = 0; i < boxes.length; i++) {
      boxes[i].restore(bodies[i]);
    }
    dynamics.restoreState(state);
    _run(dynamics, 1);
    // Held contacts are told held after the rewind, not begun again.
    expect(told(), toldFirst);
    expect(toldFirst, contains('persist'));
    _run(dynamics, 39);
    expect(<String>[for (final b in boxes) '${b.save()}'], first);
  });

  test(
    'a save loads into a world staged afresh, its slots in another order',
    () {
      // The saved run: the floor and a lift stand before any body is added.
      final (worldA, a) = _stage();
      final liftA = worldA.add(
        Collider(
          shape: CollisionBox(Vector3(1.0, 0.1, 1.0)),
          position: Vector3(3.0, 0.5, 0.0),
          kind: ColliderKind.kinematic,
        ),
      );
      worldA.update();
      final boxesA = <RigidBody>[
        for (var i = 0; i < 3; i++)
          _box(a, Vector3(0.1 * i, 0.5 + 0.6 * i, 0.0), canRotate: true),
        _box(a, Vector3(3.0, 0.9, 0.0)),
      ];
      void rise(Collider lift) =>
          lift.moveTo(lift.position + Vector3(0.0, 0.5 * _dt, 0.0));
      for (var i = 0; i < 30; i++) {
        rise(liftA);
        _run(a, 1);
      }
      final saves = <Map<String, Object?>>[for (final b in boxesA) b.save()];
      final state = jsonDecode(jsonEncode(a.saveState()));
      final liftAt = liftA.position;

      // The load: a world built again, its bodies added before anything
      // stands, so Rapier hands out every slot differently.
      final worldB = CollisionWorld(backend: const RapierPhysics());
      final b =
          const RapierPhysics().dynamics(DynamicsRequest(worldB))
              as RapierDynamics;
      final boxesB = <RigidBody>[
        for (var i = 0; i < 3; i++)
          _box(b, Vector3(0.1 * i, 0.5 + 0.6 * i, 0.0), canRotate: true),
        _box(b, Vector3(3.0, 0.9, 0.0)),
      ];
      worldB.addBox(Vector3(0.0, -0.5, 0.0), Vector3(40.0, 1.0, 40.0));
      final liftB = worldB.add(
        Collider(
          shape: CollisionBox(Vector3(1.0, 0.1, 1.0)),
          position: liftAt,
          kind: ColliderKind.kinematic,
        ),
      );
      worldB.update();
      expect(
        b.slotOf(boxesB.first),
        isNot(a.slotOf(boxesA.first)),
        reason: 'the load must not have its slots in the saved order',
      );
      for (var i = 0; i < boxesB.length; i++) {
        boxesB[i].restore(saves[i]);
      }
      b.restoreState(state);

      String told(RapierDynamics d) =>
          d.contacts.map((c) => '#${c.feature} ${c.phase.name}').join(', ');
      for (var i = 0; i < 40; i++) {
        rise(liftA);
        rise(liftB);
        _run(a, 1);
        _run(b, 1);
        // Held contacts are told held, not begun again, on the first step.
        expect(told(b), told(a), reason: 'contacts at step $i');
      }
      expect(told(a), contains('persist'));
      expect(
        <String>[for (final body in boxesB) '${body.save()}'],
        <String>[for (final body in boxesA) '${body.save()}'],
      );
      // The crate rode the lift up in both.
      expect(boxesB.last.position.y, greaterThan(1.2));
      expect(
        (jsonDecode(jsonEncode(b.saveState())) as Map)['rapier'],
        (jsonDecode(jsonEncode(a.saveState())) as Map)['rapier'],
      );
    },
  );

  test('the shared scene steps to the bits the browser steps it to', () {
    // `web_test.dart` holds the WebAssembly module to the same digest.
    expect(dropSceneDigestNow(), dropSceneDigest);
  });

  test('two runs of one scene step to the same bits', () {
    String run() {
      final (_, dynamics) = _stage();
      final boxes = <RigidBody>[
        for (var i = 0; i < 6; i++)
          _box(
            dynamics,
            Vector3(0.05 * i, 0.4 + 0.55 * i, 0.0),
            canRotate: true,
          ),
      ];
      _run(dynamics, 90);
      return <String>[for (final b in boxes) '${b.save()}'].join();
    }

    expect(run(), run());
  });

  test('every shape a level is made of stands, and is landed on', () {
    final (world, dynamics) = _stage();
    world.add(
      Collider(
        shape: CollisionWedge(Vector3(1.0, 0.5, 1.0)),
        position: Vector3(-5.0, 0.5, 0.0),
      ),
    );
    final heights = Float32List(25);
    world.add(
      Collider(
        shape: CollisionHeightfield(
          heights: heights,
          columns: 5,
          rows: 5,
          cellSize: 1.0,
        ),
        position: Vector3(5.0, 1.0, 0.0),
      ),
    );
    world.update();
    final onField = _box(dynamics, Vector3(5.0, 2.0, 0.0));
    final sphere = dynamics.add(
      RigidBody(
        world: world,
        shape: CollisionSphere(0.3),
        position: Vector3(0.0, 2.0, 3.0),
      ),
    );
    final capsule = dynamics.add(
      RigidBody(
        world: world,
        shape: CollisionCapsule(radius: 0.2, halfHeight: 0.3),
        position: Vector3(0.0, 2.0, -3.0),
      ),
    );
    _run(dynamics, 120);
    expect(onField.position.y, closeTo(1.25, 0.02));
    expect(sphere.position.y, closeTo(0.3, 0.02));
    expect(capsule.position.y, closeTo(0.5, 0.02));
  });

  test('the world\'s rays and sweeps are cast in Rapier, bodies and all', () {
    final (world, dynamics) = _stage();
    expect(world.rays, isA<RapierWorldRays>());
    expect(world.sweeps, isA<RapierWorldSweeps>());
    final box = _box(dynamics, Vector3(2.0, 0.25, 0.0));
    _run(dynamics, 10);
    final hit = RayHit();
    expect(
      world.rayCast(Vector3(0.0, 0.25, 0.0), Vector3(1.0, 0.0, 0.0), 5.0, hit),
      isTrue,
    );
    expect(hit.collider, same(box.collider));
    expect(hit.distance, closeTo(1.75, 1e-3));
    expect(hit.normal.x, closeTo(-1.0, 1e-3));

    final swept = SweepHit();
    expect(
      world.sweep(
        CollisionBox(Vector3.all(0.1)),
        Vector3(-3.0, 1.0, 0.0),
        Vector3(0.0, -2.0, 0.0),
        swept,
      ),
      isTrue,
    );
    expect(swept.fraction, closeTo(0.45, 1e-3));
    expect(swept.normal.y, closeTo(1.0, 1e-3));
  });

  test('a ball joint keeps its pendulum\'s length, a fixed one its place', () {
    final (_, dynamics) = _stage();
    const rapier = RapierPhysics();
    final post = _box(dynamics, Vector3(0.0, 5.0, 0.0), mass: 0.0);
    final bob = _box(
      dynamics,
      Vector3(1.0, 5.0, 0.0),
      half: 0.1,
      canRotate: true,
    );
    rapier.join(
      JointRequest(
        JointType.ball,
        post,
        bob,
        dynamics: dynamics,
        anchor: Vector3(0.0, 5.0, 0.0),
      ),
    );
    final carried = _box(dynamics, Vector3(3.0, 5.0, 0.0), canRotate: true);
    final weld = rapier.join(
      JointRequest(
        JointType.fixed,
        post,
        carried,
        dynamics: dynamics,
        anchor: Vector3(3.0, 5.0, 0.0),
      ),
    );
    var lowest = double.infinity;
    for (var i = 0; i < 90; i++) {
      _run(dynamics, 1);
      if (bob.position.y < lowest) lowest = bob.position.y;
      expect(
        (bob.position - Vector3(0.0, 5.0, 0.0)).length,
        closeTo(1.0, 0.02),
      );
    }
    // It swung down through the bottom of its arc, a metre under the post.
    expect(lowest, closeTo(4.0, 0.03));
    expect(carried.position.y, closeTo(5.0, 0.01));

    rapier.unjoin(JointRelease(weld, dynamics: dynamics));
    _run(dynamics, 30);
    expect(carried.position.y, lessThan(4.0));
  });

  test('a joint is refused between dynamics of another backend', () {
    final world = CollisionWorld();
    final reference = Dynamics(world: world);
    final a = _box(reference, Vector3.zero());
    final b = _box(reference, Vector3(1.0, 0.0, 0.0));
    expect(
      () => const RapierPhysics().join(
        JointRequest(
          JointType.hinge,
          a,
          b,
          dynamics: reference,
          anchor: Vector3.zero(),
          axis: Vector3(0.0, 1.0, 0.0),
        ),
      ),
      throwsArgumentError,
    );
  });

  test('a lift carries the crate standing on it', () {
    final (world, dynamics) = _stage();
    final lift = world.add(
      Collider(
        shape: CollisionBox(Vector3(1.0, 0.1, 1.0)),
        position: Vector3(0.0, 1.0, 0.0),
        kind: ColliderKind.kinematic,
      ),
    );
    world.update();
    final crate = _box(dynamics, Vector3(0.0, 1.35, 0.0));
    _run(dynamics, 30);
    expect(crate.position.y, closeTo(1.35, 0.01));
    for (var i = 0; i < 60; i++) {
      lift.moveTo(lift.position + Vector3(0.0, 1.0 * _dt, 0.0));
      _run(dynamics, 1);
    }
    expect(crate.position.y, closeTo(2.35, 0.03));
  });

  test('a body taken out leaves the world and stops being stepped', () {
    final (world, dynamics) = _stage();
    final box = _box(dynamics, Vector3(0.0, 2.0, 0.0));
    dynamics.remove(box);
    expect(dynamics.bodies, isEmpty);
    expect(world.idOf(box.collider), isNull);
    _run(dynamics, 10);
    expect(box.position.y, 2.0);
  });

  test('attached, a world of no bodies casts in Rapier, movers and all', () {
    const rapier = RapierPhysics();
    final world = CollisionWorld(backend: rapier);
    world.addBox(Vector3(0.0, -0.5, 0.0), Vector3(40.0, 1.0, 40.0));
    final door = world.add(
      Collider(
        shape: CollisionBox(Vector3(0.1, 1.0, 1.0)),
        position: Vector3(10.0, 1.0, 0.0),
        kind: ColliderKind.kinematic,
      ),
    );
    rapier.attach(world);
    world.update();
    expect(world.rays, isA<RapierWorldRays>());
    rapier.attach(world);
    expect(world.mirrors.whereType<RapierDynamics>(), hasLength(1));

    final hit = RayHit();
    final from = Vector3(0.0, 1.0, 0.0), along = Vector3(1.0, 0.0, 0.0);
    expect(world.rayCast(from, along, 20.0, hit), isTrue);
    expect(hit.collider, same(door));
    // Moved between two updates, as a game moves a door: met where it is.
    door.moveTo(Vector3(4.0, 1.0, 0.0));
    expect(world.rayCast(from, along, 20.0, hit), isTrue);
    expect(hit.distance, closeTo(3.9, 1e-3));

    rapier.release(world);
    expect(world.rays, isNull);
    expect(world.mirrors, isEmpty);
    expect(world.rayCast(from, along, 20.0, hit), isTrue);
    expect(hit.collider, same(door));
  });

  test('let go, its world goes back to its own queries', () {
    final (world, dynamics) = _stage();
    dynamics.dispose();
    expect(world.rays, isNull);
    expect(world.sweeps, isNull);
    expect(() => dynamics.native, throwsStateError);
    dynamics.dispose();
  });
}
