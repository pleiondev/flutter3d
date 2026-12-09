/// A ribbon left behind a moving point: laid by distance, faded by age,
/// turned to the eye, and drawn.
///
///     dart test test/ribbon_trail_test.dart
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// The vertex [i] of [out], as a position.
Vector3 _at(Float32List out, int i) {
  final at = i * RibbonTrail.floatsPerVertex;
  return Vector3(out[at], out[at + 1], out[at + 2]);
}

double _alpha(Float32List out, int i) =>
    out[i * RibbonTrail.floatsPerVertex + 15];

void main() {
  group('RibbonTrail', () {
    test('lays a point each time the head has gone the spacing', () {
      final trail = RibbonTrail(spacing: 0.1, capacity: 64);
      // A metre in centimetre steps: ten laid points, the head following.
      for (var i = 0; i <= 100; i++) {
        trail.moveTo(Vector3(i * 0.01, 0.0, 0.0));
      }
      expect(trail.count, inInclusiveRange(10, 12));
      final head = Vector3.zero();
      trail.pointAt(trail.count - 1, head);
      expect(head.x, closeTo(1.0, 1e-9), reason: 'the newest follows');
      final p = Vector3.zero(), q = Vector3.zero();
      for (var i = 1; i < trail.count - 1; i++) {
        trail.pointAt(i - 1, p);
        trail.pointAt(i, q);
        expect(q.x - p.x, closeTo(0.1, 0.011));
      }
    });

    test('standing still lays nothing', () {
      final trail = RibbonTrail();
      for (var i = 0; i < 50; i++) {
        trail.moveTo(Vector3(1.0, 2.0, 3.0));
      }
      expect(trail.count, 1);
      expect(trail.isEmpty, isTrue);
    });

    test('a point lives its lifetime and no longer', () {
      final trail = RibbonTrail(lifetimeSeconds: 0.5, spacing: 0.1)
        ..moveTo(Vector3.zero())
        ..moveTo(Vector3(1.0, 0.0, 0.0))
        ..moveTo(Vector3(2.0, 0.0, 0.0));
      expect(trail.count, 3);
      trail.update(0.3);
      expect(trail.count, 3);
      expect(trail.ageAt(0), closeTo(0.3, 1e-12));
      trail.update(0.3);
      expect(trail.count, 0);
    });

    test('full, it lets go of the oldest', () {
      final trail = RibbonTrail(capacity: 4, spacing: 0.1);
      for (var i = 0; i < 10; i++) {
        trail.moveTo(Vector3(i.toDouble(), 0.0, 0.0));
      }
      expect(trail.count, 4);
      final oldest = Vector3.zero();
      trail.pointAt(0, oldest);
      expect(oldest.x, 6.0);
    });

    test('turned to the eye, its width across the travel and the view', () {
      final trail = RibbonTrail(width: 0.4, capacity: 8, taper: false)
        ..moveTo(Vector3(-1.0, 0.0, 0.0))
        ..moveTo(Vector3(1.0, 0.0, 0.0));
      final out = Float32List(8 * 2 * RibbonTrail.floatsPerVertex);
      // Seen from above, it lies flat across z; seen from the side, across y.
      expect(trail.writeVertices(out, Vector3(0.0, 10.0, 0.0)), 2);
      var across = _at(out, 1) - _at(out, 0);
      expect(across.length, closeTo(0.4, 1e-6));
      expect(across.z.abs(), closeTo(0.4, 1e-6));
      trail.writeVertices(out, Vector3(0.0, 0.0, 10.0));
      across = _at(out, 1) - _at(out, 0);
      expect(across.y.abs(), closeTo(0.4, 1e-6));
    });

    test('lying on a normal, it ignores the eye', () {
      final trail = RibbonTrail(width: 0.4, normal: Vector3(0.0, 1.0, 0.0))
        ..moveTo(Vector3(-1.0, 0.0, 0.0))
        ..moveTo(Vector3(1.0, 0.0, 0.0));
      final out = Float32List(trail.capacity * 2 * RibbonTrail.floatsPerVertex);
      trail.writeVertices(out, Vector3(0.0, 0.0, 10.0));
      for (var i = 0; i < 4; i++) {
        expect(_at(out, i).y, closeTo(0.0, 1e-9));
      }
    });

    test('fades and narrows from the head to the tail', () {
      final trail = RibbonTrail(lifetimeSeconds: 1.0, width: 0.2, capacity: 8)
        ..moveTo(Vector3.zero())
        ..update(0.5)
        ..moveTo(Vector3(1.0, 0.0, 0.0));
      final out = Float32List(8 * 2 * RibbonTrail.floatsPerVertex);
      trail.writeVertices(out, Vector3(0.0, 10.0, 0.0));
      expect(_alpha(out, 0), closeTo(0.5, 1e-6), reason: 'half its life');
      expect(_alpha(out, 2), closeTo(1.0, 1e-6), reason: 'the head');
      final tail = (_at(out, 1) - _at(out, 0)).length;
      final head = (_at(out, 3) - _at(out, 2)).length;
      expect(tail, closeTo(0.1, 1e-6));
      expect(head, closeTo(0.2, 1e-6));
      // The room left over collapses onto the head: no stray triangle.
      for (var i = 4; i < 16; i++) {
        expect(_at(out, i), _at(out, 3));
      }
    });
  });

  test('a ribbon node draws its trail, bright at the head and gone at the '
      'tail', () {
    const width = 64, height = 16;
    final device = CpuDevice(
      width: width,
      height: height,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    // Four pixels to the metre, looking down -z; the trail runs along x.
    final camera = CameraNode()
      ..projection = const OrthographicProjection(height: 4.0)
      ..setPosition(0.0, 0.0, 5.0);
    final trail = RibbonTrail(
      lifetimeSeconds: 1.0,
      width: 1.0,
      spacing: 0.25,
      capacity: 64,
      taper: false,
      color: LinearColor(1.0, 1.0, 1.0, 1.0),
    );
    // Swept from left to right over a second, so the left end is oldest.
    for (var i = 0; i <= 60; i++) {
      trail
        ..update(1.0 / 60.0)
        ..moveTo(Vector3(-7.5 + 15.0 * i / 60.0, 0.0, 0.0));
    }
    final node = RibbonTrailNode(device: device, trail: trail)
      ..refresh(Vector3(0.0, 0.0, 5.0));
    final scene = Scene()
      ..add(camera)
      ..add(node);
    final renderer = Renderer.create(device: device);
    final result = renderer.render(
      width: width,
      height: height,
      scene: scene,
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
    final head = column(width - 4);
    final middle = column(width ~/ 2);
    final tail = column(2);
    expect(head, greaterThan(0.8), reason: 'the head is drawn, nearly whole');
    expect(middle, inExclusiveRange(0.3, head), reason: 'half faded');
    expect(tail, lessThan(0.15), reason: 'the tail has all but gone');
    // Across: a metre is four pixels, so the rows far off it stay black.
    expect(frame[(0 * width + width - 4) * 4], lessThan(0.02));
  });
}
