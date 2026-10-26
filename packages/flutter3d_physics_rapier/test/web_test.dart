// Rapier in the browser: the same crate as a WebAssembly module, loaded
// through `dart:js_interop`, held to every physics-backend conformance
// check, stepping the shared scene to the bits the native library steps it
// to, and rewinding to the bits.
//
//     dart test -p chrome test/web_test.dart
//     dart test -p chrome -c dart2wasm test/web_test.dart
@TestOn('browser')
library;

import 'dart:convert';

import 'package:flutter3d_physics/backend.dart';
import 'package:flutter3d_physics/conformance.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'scenes/drop_scene.dart';

void main() {
  // The test runner serves the package root one up from the test's page.
  setUpAll(() => RapierPhysics.load(url: '../web/f3d_rapier.wasm'));

  test('the module loads once and speaks this side\'s surface', () async {
    expect(RapierPhysics.isAvailable, isTrue);
    await RapierPhysics.load(url: 'nowhere');
    expect(RapierPhysics.isAvailable, isTrue);
  });

  test('the shared scene steps to the native library\'s bits', () {
    expect(dropSceneDigestNow(), dropSceneDigest);
  });

  test('a rewind restores the bits, joints and contacts and all', () {
    final world = CollisionWorld(backend: const RapierPhysics());
    world.addBox(Vector3(0.0, -0.5, 0.0), Vector3(40.0, 1.0, 40.0));
    final dynamics =
        const RapierPhysics().dynamics(DynamicsRequest(world))
            as RapierDynamics;
    addTearDown(dynamics.dispose);
    world.update();
    final boxes = <RigidBody>[
      for (var i = 0; i < 3; i++)
        dynamics.add(
          RigidBody(
            world: world,
            shape: CollisionBox(Vector3.all(0.25)),
            position: Vector3(0.1 * i, 0.5 + 0.6 * i, 0.0),
            mass: 1.0,
            canRotate: true,
          ),
        ),
    ];
    void run(int steps) {
      for (var i = 0; i < steps; i++) {
        dynamics.step(1.0 / 60.0);
        world
          ..update()
          ..clearKinematicDeltas();
      }
    }

    run(20);
    final saves = <Map<String, Object?>>[for (final b in boxes) b.save()];
    final state = jsonDecode(jsonEncode(dynamics.saveState()));
    run(40);
    final first = <String>[for (final b in boxes) '${b.save()}'];
    for (var i = 0; i < boxes.length; i++) {
      boxes[i].restore(saves[i]);
    }
    dynamics.restoreState(state);
    run(40);
    expect(<String>[for (final b in boxes) '${b.save()}'], first);
    expect(
      dynamics.contacts.map((c) => c.phase),
      contains(ContactPhase.persist),
    );
  });

  for (final check in physicsBackendChecks) {
    test(check.name, () {
      try {
        check.run(const RapierPhysics());
      } on PhysicsCheckDeclinedException catch (declined) {
        markTestSkipped('$declined');
      }
    });
  }
}
