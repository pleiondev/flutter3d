/// One scene stepped on Rapier wherever the tests run, natively and in the
/// browser, and read back to the bit: a pile of turning boxes dropped on a
/// floor beside a sphere and a capsule, two seconds of it.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:flutter3d_physics/backend.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';
import 'package:vector_math/vector_math.dart';

/// The sha256 of [dropSceneBits] as the VM on this repository's Mac steps
/// it; the browser steps the same module to the same bits.
const String dropSceneDigest =
    'd4606a39b3630bde8fe9f5e9f2c0ecc729e2108b24599ccb89f11e29463e97bc';

/// The sha256 of [dropSceneBits], in hex.
String dropSceneDigestNow() =>
    sha256.convert(utf8.encode(dropSceneBits())).toString();

/// Every body's place, turn and velocity after the scene, each double as
/// the sixteen hex digits of its bits: the same text on the VM and in a web
/// build, where a double prints differently.
String dropSceneBits() {
  final world = CollisionWorld(backend: const RapierPhysics());
  world.addBox(Vector3(0.0, -0.5, 0.0), Vector3(40.0, 1.0, 40.0));
  final dynamics =
      const RapierPhysics().dynamics(DynamicsRequest(world)) as RapierDynamics;
  world.update();
  final bodies = <RigidBody>[
    for (var i = 0; i < 5; i++)
      dynamics.add(
        RigidBody(
          world: world,
          shape: CollisionBox(Vector3.all(0.25)),
          position: Vector3(0.07 * i, 0.4 + 0.55 * i, -0.03 * i),
          mass: 1.0 + i,
          canRotate: true,
        ),
      ),
    dynamics.add(
      RigidBody(
        world: world,
        shape: CollisionSphere(0.3),
        position: Vector3(1.5, 1.0, 0.0),
        mass: 2.0,
        canRotate: true,
      ),
    ),
    dynamics.add(
      RigidBody(
        world: world,
        shape: CollisionCapsule(halfHeight: 0.3, radius: 0.2),
        position: Vector3(-1.5, 1.2, 0.2),
        mass: 1.5,
        canRotate: true,
      ),
    ),
  ];
  for (var i = 0; i < 120; i++) {
    dynamics.step(1.0 / 60.0);
    world
      ..update()
      ..clearKinematicDeltas();
  }
  final bits = ByteData(8);
  String hex(double value) {
    bits.setFloat64(0, value);
    return '${bits.getUint32(0).toRadixString(16).padLeft(8, '0')}'
        '${bits.getUint32(4).toRadixString(16).padLeft(8, '0')}';
  }

  final text = <String>[
    for (final body in bodies)
      <double>[
        ...body.position.storage,
        ...body.orientation.storage,
        ...body.velocity.storage,
      ].map(hex).join(),
  ].join('\n');
  dynamics.dispose();
  return text;
}
