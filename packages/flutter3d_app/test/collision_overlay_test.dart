/// The collision world drawn over the scene: each collider where the
/// physics holds it, in the colour of what it is, and the last step's
/// contacts, on the software rasteriser's frame.
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter_test/flutter_test.dart';

const int _size = 64;

/// How many pixels of [frame] are within a few steps of [color] on screen.
int _pixelsOf(Uint8List frame, LinearColor color) {
  final shown = color.toSrgb();
  final want = <int>[
    (shown.r * 255).round(),
    (shown.g * 255).round(),
    (shown.b * 255).round(),
  ];
  var count = 0;
  for (var i = 0; i < frame.length; i += 4) {
    if ((frame[i] - want[0]).abs() <= 6 &&
        (frame[i + 1] - want[1]).abs() <= 6 &&
        (frame[i + 2] - want[2]).abs() <= 6) {
      count++;
    }
  }
  return count;
}

void main() {
  test(
    'the colliders and the contacts reach the frame, in their colours',
    () async {
      final world = CollisionWorld();
      // A floor, and a crate dropped onto it until they touch.
      world.addBox(Vector3(0.0, -0.5, 0.0), Vector3(4.0, 1.0, 4.0));
      final dynamics = Dynamics(world: world);
      dynamics.add(
        RigidBody(
          world: world,
          shape: CollisionBox(Vector3.all(0.25)),
          position: Vector3(0.0, 0.6, 0.0),
        ),
      );
      world.add(
        Collider(
          shape: CollisionSphere(0.4),
          position: Vector3(1.5, 0.5, 0.0),
          kind: ColliderKind.trigger,
        ),
      );
      for (var i = 0; i < 60 && dynamics.contacts.isEmpty; i++) {
        dynamics.step(1 / 60);
      }
      expect(dynamics.contacts, isNotEmpty);

      final it = cpuTestDevice(width: _size, height: _size);
      final camera = CameraNode()
        ..setPosition(0.0, 2.0, 5.0)
        ..lookAt(Vector3.zero());
      final scene = Scene()..add(camera);
      final renderer = Renderer.create(
        device: it.device,
        fallbackAlbedo: it.albedo,
        fallbackNormal: it.normal,
      );
      Future<Uint8List> frame() async {
        final result = renderer.render(
          width: _size,
          height: _size,
          scene: scene,
          views: <CameraView>[CameraView(camera: camera)],
          settings: const RenderSettings(),
        );
        return (await it.device.readback(result.frame)).buffer.asUint8List();
      }

      final bare = await frame();
      expect(_pixelsOf(bare, ColliderColors.solid), 0);

      final overlay = CollisionOverlay(world, dynamics: dynamics);
      final drawing = renderer.addDebugLines(overlay.draw);
      final drawn = await frame();
      // Mutation: draw nothing for a static collider.
      expect(_pixelsOf(drawn, ColliderColors.solid), greaterThan(10));
      expect(_pixelsOf(drawn, ColliderColors.trigger), greaterThan(5));
      // Mutation: skip the dynamics' contacts.
      expect(_pixelsOf(drawn, ColliderColors.contact), greaterThan(0));

      overlay
        ..colliders = false
        ..contacts = false;
      await frame();
      expect(renderer.debugDraw.isEmpty, isTrue);
      drawing.cancel();
    },
  );

  test('a collider is drawn where it is after the collision world and the '
      'scene shift their origins apart', () {
    final world = CollisionWorld()
      ..addBox(Vector3(1.0, 0.0, 0.0), Vector3.all(2.0));
    final lines = DebugDraw();
    CollisionOverlay(world).draw(lines);
    final before = lines.vertexBytes.buffer.asFloat32List(
      lines.vertexBytes.offsetInBytes,
    );
    final firstX = before[0];

    // The physics moves its zero ten kilometres out and carries the box with
    // it; the scene's stays. Mutation: draw the collider's float32 position
    // as a scene position.
    world.shiftOrigin(const WorldPosition(10000.0, 0.0, 0.0));
    lines.clear();
    CollisionOverlay(world).draw(lines);
    final after = lines.vertexBytes.buffer.asFloat32List(
      lines.vertexBytes.offsetInBytes,
    );
    expect(after[0], closeTo(firstX, 1e-2));
  });
}
