/// `ParticleDepthCollision`: particles stopped against the depth the camera
/// last saw, read back through `Renderer.createSceneDepthReading` — drawn by the
/// software backend through a real renderer, whose depth pyramid is the
/// one the GPU backends reduce and read.
///
///     dart test test/depth_collision_test.dart
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A renderer over a floor whose top is at y = 0, a camera above and behind
/// looking down at it, and a frame drawn: what a reading is taken of.
final class _Stage {
  _Stage() {
    camera = CameraNode()
      ..setPosition(0.0, 3.0, 4.0)
      ..lookAt(Vector3(0.0, 0.0, 0.0));
    scene = Scene()
      ..add(camera)
      ..add(
        MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3(40.0, 1.0, 40.0)).build(),
          ),
          RenderMaterial(
            lighting: LightingModel.unlit,
            baseColor: LinearColor.fromSrgb(0.5, 0.5, 0.5, 1.0),
          ),
        )..setPosition(0.0, -0.5, 0.0),
      );
    renderer = Renderer.create(device: device);
  }

  final CpuDevice device = CpuDevice(
    width: 64,
    height: 48,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  late final CameraNode camera;
  late final Scene scene;
  late final Renderer renderer;

  /// Draws a frame and lets the readback it asked for land.
  Future<void> draw() async {
    renderer.render(
      width: 64,
      height: 48,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: const RenderSettings(bloom: BloomSettings(enabled: false)),
    );
    await Future<void>.delayed(Duration.zero);
  }
}

/// One particle dropped from a metre over the floor and stepped [seconds]
/// at sixty a second, against [depth]; its height after every step.
List<double> _drop(SceneDepthReading? depth, {double seconds = 1.5}) {
  final system = ParticleSystem(capacity: 4, seed: 3)..sceneDepth = depth;
  system.burst(
    const ParticleEffect(
      count: 1,
      emitter: SphereEmitter(speed: Range.exact(0.0)),
      lifetime: Range.exact(10.0),
      size: Range.exact(0.05),
      color: LinearColor(1.0, 1.0, 1.0),
      affectors: <ParticleAffector>[
        ParticleGravity(),
        ParticleDepthCollision(bounce: 0.5, friction: 0.2),
      ],
    ),
    Vector3(0.3, 1.0, 0.2),
  );
  final heights = <double>[];
  for (var t = 0.0; t < seconds; t += 1.0 / 60.0) {
    system.update(1.0 / 60.0);
    heights.add(system.aliveAt(0).position.y);
  }
  return heights;
}

void main() {
  test('the reading says where the floor is, and which way it faces', () async {
    // Mutation: leave the depth pyramid off unless hi-Z occlusion is on, and
    // an open reading never gets a frame's depth.
    final stage = _Stage();
    final depth = stage.renderer.createSceneDepthReading();
    expect(depth.hasReading, isFalse);
    expect(depth.sample(Vector3.zero()), isNull);
    await stage.draw();
    await stage.draw();
    expect(depth.hasReading, isTrue);
    expect(depth.readings, greaterThan(0));

    final under = depth.sample(Vector3(0.2, -0.1, 0.3))!;
    expect(under.behind, greaterThan(0.0), reason: 'below the floor');
    expect(under.surfacePoint.y, closeTo(0.0, 0.05));
    expect(under.normal.y, greaterThan(0.95));
    final over = depth.sample(Vector3(0.2, 0.5, 0.3))!;
    expect(over.behind, lessThan(0.0), reason: 'above it');
    // Behind the camera, and off the side of the view, nothing was seen.
    expect(depth.sample(Vector3(0.0, 3.0, 8.0)), isNull);
    expect(depth.sample(Vector3(30.0, 0.0, 0.0)), isNull);
  });

  test(
    'a dropped particle lands on the floor the camera saw and bounces',
    () async {
      // Mutation: return from `ParticleDepthCollision.apply` without turning
      // the velocity, and the particle falls through the floor.
      final stage = _Stage();
      final depth = stage.renderer.createSceneDepthReading();
      await stage.draw();
      await stage.draw();

      final through = _drop(null);
      expect(through.last, lessThan(-2.0), reason: 'no reading, no floor');

      final heights = _drop(depth);
      expect(heights.reduce((a, b) => a < b ? a : b), greaterThan(-0.08));
      expect(heights.last, closeTo(0.0, 0.08));
      // Bounced: after first coming down it rose again before settling.
      final landed = heights.indexWhere((h) => h < 0.05);
      expect(landed, greaterThan(0));
      expect(
        heights.skip(landed).reduce((a, b) => a > b ? a : b),
        greaterThan(0.1),
      );
    },
  );

  test('a landing is a hit a collision sub-emitter fires on', () async {
    final stage = _Stage();
    final depth = stage.renderer.createSceneDepthReading();
    await stage.draw();
    await stage.draw();
    const splash = ParticleEffect(
      count: 5,
      emitter: SphereEmitter(speed: Range.exact(0.0)),
      lifetime: Range.exact(5.0),
      size: Range.exact(0.02),
      color: LinearColor(1.0, 1.0, 1.0),
    );
    final system = ParticleSystem(capacity: 64, seed: 1)..sceneDepth = depth;
    system.burst(
      const ParticleEffect(
        count: 1,
        emitter: SphereEmitter(speed: Range.exact(0.0)),
        lifetime: Range.exact(5.0),
        size: Range.exact(0.05),
        color: LinearColor(1.0, 1.0, 1.0),
        affectors: <ParticleAffector>[
          ParticleGravity(),
          ParticleDepthCollision(),
        ],
        subEmitters: <SubEmitter>[SubEmitter.collision(splash)],
      ),
      Vector3(0.0, 1.0, 0.0),
    );
    for (var i = 0; i < 90; i++) {
      system.update(1.0 / 60.0);
    }
    // At least the landing's splash; a slide along a floor whose facing the
    // reading has a little off may strike a second.
    expect(system.aliveCount, greaterThanOrEqualTo(1 + splash.count));
    expect((system.aliveCount - 1) % splash.count, 0);
  });

  test('a closed reading is no longer read for, and a system with it passes '
      'through', () async {
    final stage = _Stage();
    final depth = stage.renderer.createSceneDepthReading();
    await stage.draw();
    final readings = depth.readings;
    expect(readings, greaterThan(0));
    depth.close();
    await stage.draw();
    expect(depth.readings, readings);
    expect(depth.hasReading, isFalse);
    expect(_drop(depth).last, lessThan(-2.0));
  });

  test('the origin moving drops the reading until the next frame', () async {
    final stage = _Stage();
    final depth = stage.renderer.createSceneDepthReading();
    await stage.draw();
    expect(depth.hasReading, isTrue);
    stage.scene.shiftOrigin(WorldPosition(10.0, 0.0, 0.0));
    await stage.draw();
    // The frame after the shift dropped it; its own reading landed after.
    expect(depth.readings, greaterThan(1));
  });
}
