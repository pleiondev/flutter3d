/// The collision world as one of the engine's debug overlays: a level
/// loaded with a renderer draws its colliders and contacts whenever
/// `RenderSettings.debug` asks for them, on either physics backend.
///
/// Each test was written by breaking what it covers; the mutation is named.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_physics/backend.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

const int _size = 64;

/// A level of one wall, its top face at y = 3.
Level _level() => Level.fromJson(<String, Object?>{
  'version': 1,
  'materials': <String, Object?>{
    'wall': <String, Object?>{
      'color': <double>[0.2, 0.2, 0.2],
    },
  },
  'brushes': <Object?>[
    <String, Object?>{
      'material': 'wall',
      'at': <double>[0.0, 1.5, -1.5],
      'size': <double>[4.0, 3.0, 1.0],
    },
  ],
  'lights': <Object?>[
    <String, Object?>{
      'type': 'point',
      'at': <double>[0.0, 4.0, 2.0],
      'color': <double>[1.0, 1.0, 1.0],
      'range': 8.0,
    },
  ],
});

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
  for (final physics in <PhysicsBackend>[
    const DartPhysics(),
    const RapierPhysics(),
  ]) {
    test('on ${physics.runtimeType}, a loaded level\'s colliders and contacts '
        'are drawn when the debug settings ask, and not otherwise', () async {
      final it = cpuTestDevice(width: _size, height: _size);
      final renderer = Renderer.create(
        device: it.device,
        fallbackAlbedo: it.albedo,
        fallbackNormal: it.normal,
      );
      final loaded = await const LevelLoader().build(
        _level(),
        device: it.device,
        registry: EntityRegistry(<EntityKind>[]),
        physics: physics,
        renderer: renderer,
      );
      final camera = CameraNode()
        ..setPosition(0.0, 4.0, 6.0)
        ..lookAt(Vector3(0.0, 2.0, -1.5));
      loaded.scene.add(camera);

      Future<Uint8List> frame(DebugDrawSettings debug) async {
        final result = renderer.render(
          width: _size,
          height: _size,
          scene: loaded.scene,
          views: <CameraView>[CameraView(camera: camera)],
          settings: RenderSettings(debug: debug),
        );
        return (await it.device.readback(result.frame)).buffer.asUint8List();
      }

      // Registered by the load itself: no wiring of the app's own.
      // Mutation: `build` not attaching the overlay when given a renderer.
      final colliders = await frame(
        const DebugDrawSettings(colliders: true),
      );
      expect(_pixelsOf(colliders, ColliderColors.solid), greaterThan(10));

      // Mutation: the attached overlay drawing whatever the settings say.
      await frame(const DebugDrawSettings());
      expect(renderer.debugDraw.isEmpty, isTrue);

      // A crate dropped on the wall's top until the backend reports the
      // touch, and the dynamics handed to the level's overlay.
      final world = loaded.collision;
      final dynamics = physics.dynamics(DynamicsRequest(world));
      dynamics.add(
        RigidBody(
          world: world,
          shape: CollisionBox(Vector3.all(0.25)),
          position: Vector3(0.0, 3.4, -1.5),
        ),
      );
      world.update();
      for (var i = 0; i < 120 && dynamics.contacts.isEmpty; i++) {
        dynamics.step(1 / 60);
      }
      expect(dynamics.contacts, isNotEmpty);
      loaded.showColliders(renderer, dynamics: dynamics);

      // Mutation: contacts drawn with the colliders alone switched on.
      final onlyColliders = await frame(
        const DebugDrawSettings(colliders: true),
      );
      expect(_pixelsOf(onlyColliders, ColliderColors.contact), 0);
      // Mutation: skip the dynamics' contacts.
      final both = await frame(
        const DebugDrawSettings(colliders: true, contacts: true),
      );
      expect(_pixelsOf(both, ColliderColors.contact), greaterThan(0));

      // Mutation: `showColliders` leaving the first overlay registered —
      // a second set of lines over the first.
      final lines = renderer.debugDraw.lineCount;
      loaded.showColliders(renderer, dynamics: dynamics);
      await frame(const DebugDrawSettings(colliders: true, contacts: true));
      expect(renderer.debugDraw.lineCount, lines);

      // Mutation: `dispose` leaving the overlay on the renderer.
      loaded.dispose(it.device);
      await frame(const DebugDrawSettings(colliders: true, contacts: true));
      expect(renderer.debugDraw.isEmpty, isTrue);
    });
  }

  test('the settings carry the two overlays as the other six', () {
    const off = DebugDrawSettings();
    expect(off.anyEnabled, isFalse);
    expect(const DebugDrawSettings(colliders: true).anyEnabled, isTrue);
    expect(const DebugDrawSettings(contacts: true).anyEnabled, isTrue);
    expect(off.copyWith(colliders: true).colliders, isTrue);
    expect(off.copyWith(contacts: true).contacts, isTrue);
    expect(
      off.copyWith(colliders: true),
      isNot(off.copyWith(contacts: true)),
    );
  });
}
