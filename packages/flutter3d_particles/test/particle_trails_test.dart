/// A ribbon behind every live particle: followed for the particle's life,
/// left to fade when it dies, started afresh when the pool hands the
/// particle out again, and drawn as one mesh.
///
///     dart test test/particle_trails_test.dart
library;

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Straight up at two metres a second, for [lifetime] seconds.
ParticleEffect _rising({int count = 3, double lifetime = 1.0}) =>
    ParticleEffect(
      count: count,
      emitter: const ConeEmitter(speed: Range.exact(2.0), halfAngle: 0.0),
      lifetime: Range.exact(lifetime),
      size: const Range.exact(0.1),
      color: LinearColor.white,
    );

RibbonTrail _ribbon() => RibbonTrail(
  capacity: 32,
  lifetimeSeconds: 0.25,
  width: 0.1,
  spacing: 0.05,
  taper: false,
);

/// Steps [system] and [trails] by [frames] frames of a sixtieth.
void _run(ParticleSystem system, ParticleTrails trails, int frames) {
  for (var i = 0; i < frames; i++) {
    system.update(1.0 / 60.0);
    trails.update(1.0 / 60.0);
  }
}

void main() {
  test('every live particle drags its own trail, its head at the particle', () {
    // Mutation: key the trails by slot index rather than by particle, and a
    // death that swaps particles round hands one particle another's trail.
    final system = ParticleSystem(capacity: 16);
    final trails = ParticleTrails(system: system, trail: _ribbon);
    system.burst(_rising(), Vector3(-1, 0, 0));
    system.burst(_rising(count: 2), Vector3(1, 0, 0));
    _run(system, trails, 20);

    expect(trails.following, system.aliveCount);
    final head = Vector3.zero();
    for (var i = 0; i < system.aliveCount; i++) {
      final particle = system.aliveAt(i);
      final trail = trails.trailOf(particle)!;
      expect(trail.count, greaterThan(2), reason: 'it has been rising');
      trail.pointAt(trail.count - 1, head);
      expect(head.distanceTo(particle.position), lessThan(1e-9));
      // The tail is below the head, on the particle's own column.
      trail.pointAt(0, head);
      expect(head.x, closeTo(particle.position.x, 1e-9));
      expect(head.y, lessThan(particle.position.y));
    }
  });

  test('a dead particle\'s trail stays where it was laid and fades, then '
      'its slot is free again', () {
    final system = ParticleSystem(capacity: 4);
    final trails = ParticleTrails(system: system, maxTrails: 1, trail: _ribbon);
    system.burst(_rising(count: 1, lifetime: 0.25), Vector3.zero());
    _run(system, trails, 12);
    final trail = trails.trails.single;
    final laid = trail.count;
    expect(laid, greaterThan(2));

    // Dead after a quarter second: no particle, and the trail is let go of,
    // not moved.
    _run(system, trails, 6);
    expect(system.aliveCount, 0);
    expect(trails.following, 0);
    expect(trail.count, inExclusiveRange(0, laid + 6));

    // A new particle while the old trail is still fading finds no trail.
    system.burst(_rising(count: 1), Vector3(5, 0, 0));
    _run(system, trails, 1);
    expect(trails.dropped, 1);

    // Once the streak has gone, the slot follows a particle again.
    _run(system, trails, 30);
    system.burst(_rising(count: 1), Vector3(5, 0, 0));
    _run(system, trails, 3);
    expect(trails.following, 1);
  });

  test('a particle the pool hands out again starts a trail of its own', () {
    // Mutation: keep a reborn particle's old trail, and its first point
    // is a line from where the last one died.
    final system = ParticleSystem(capacity: 1);
    final trails = ParticleTrails(system: system, maxTrails: 2, trail: _ribbon);
    system.burst(_rising(count: 1, lifetime: 0.1), Vector3(-3, 0, 0));
    _run(system, trails, 5);
    final first = trails.trailOf(system.aliveAt(0))!;
    // Dies and, in the same frame, is born again far away.
    system.update(0.2);
    system.burst(_rising(count: 1), Vector3(3, 0, 0));
    trails.update(0.2);
    final again = trails.trailOf(system.aliveAt(0))!;
    expect(identical(again, first), isFalse);
    final p = Vector3.zero();
    for (var i = 0; i < again.count; i++) {
      again.pointAt(i, p);
      expect(p.x, closeTo(3.0, 1e-9));
    }
  });

  test('the trails draw as one mesh, each streak where its particle went', () {
    const width = 64, height = 32;
    final device = CpuDevice(
      width: width,
      height: height,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    // Eight pixels to the metre, looking down -z.
    final camera = CameraNode()
      ..projection = const OrthographicProjection(height: 4.0)
      ..setPosition(0.0, 0.0, 5.0);
    final system = ParticleSystem(capacity: 8);
    final trails = ParticleTrails(
      system: system,
      trail: () => RibbonTrail(
        capacity: 32,
        lifetimeSeconds: 2.0,
        width: 0.5,
        spacing: 0.05,
        taper: false,
      ),
    );
    final node = ParticleTrailsNode(device: device, trails: trails);
    system
      ..burst(_rising(count: 1, lifetime: 5), Vector3(-2, -1.5, 0))
      ..burst(_rising(count: 1, lifetime: 5), Vector3(2, -1.5, 0));
    for (var i = 0; i < 45; i++) {
      system.update(1.0 / 60.0);
      node.update(1.0 / 60.0, Vector3(0, 0, 5));
    }
    final renderer = Renderer.create(device: device);
    final result = renderer.render(
      width: width,
      height: height,
      scene: Scene()
        ..add(camera)
        ..add(node),
      views: <CameraView>[
        CameraView(camera: camera, clearColor: LinearColor.black),
      ],
      settings: RenderSettings(
        tonemap: false,
        bloom: const BloomSettings(enabled: false),
      ),
    );
    final frame = device.readHdrPixels(result.frame);
    double column(int x) =>
        <double>[for (var y = 0; y < height; y++) frame[(y * width + x) * 4]]
            .reduce(math.max);
    // x = ±2 m is 16 pixels either side of the middle.
    expect(column(width ~/ 2 - 16), greaterThan(0.3), reason: 'left streak');
    expect(column(width ~/ 2 + 16), greaterThan(0.3), reason: 'right streak');
    expect(column(width ~/ 2), lessThan(0.02), reason: 'nothing between');
  });
}
