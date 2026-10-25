/// `ProbeBox` — `F1`: where a boxed probe reaches and how its weight falls
/// across the blend band.
///
///     dart test test/engine/probe_box_test.dart
library;

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('the weight is one inside, falls over the band, nought outside', () {
    final box = ProbeBox(size: Vector3(4.0, 2.0, 4.0), blendDistance: 0.5);
    expect(box.weightAt(Vector3.zero()), 1.0);
    // Half a band in from the +X wall.
    expect(box.weightAt(Vector3(1.75, 0.0, 0.0)), closeTo(0.5, 1e-6));
    // The nearest wall decides: a point deep in x but near the ceiling.
    expect(box.weightAt(Vector3(0.0, 0.9, 0.0)), closeTo(0.2, 1e-6));
    expect(box.weightAt(Vector3(2.1, 0.0, 0.0)), 0.0);
    // No band is a hard edge.
    expect(ProbeBox(size: Vector3.all(2.0)).weightAt(Vector3(0.99, 0, 0)), 1.0);
  });

  test('the size and the centre are copies', () {
    final size = Vector3.all(2.0);
    final box = ProbeBox(size: size);
    size.x = 9.0;
    expect(box.size.x, 2.0);
    expect(box.volume, 8.0);
  });

  test('a probe asks its box where it stands and how it is turned', () {
    final probe = ReflectionProbeNode(
      box: ProbeBox(
        size: Vector3(8.0, 4.0, 2.0),
        center: Vector3(2.0, 0.0, 0.0),
      ),
    )..setPosition(10.0, 0.0, 0.0);
    final scene = Scene()..add(probe);
    expect(scene.probes, contains(probe));
    // The box runs from x 8 to 16 and z -1 to 1, around (12, 0, 0).
    expect(probe.boxWeightAt(Vector3(15.5, 0.0, 0.0)), 1.0);
    expect(probe.boxWeightAt(Vector3(12.0, 0.0, 1.5)), 0.0);
    expect(probe.boxTurn, closeTo(0.0, 1e-12));

    // A quarter turn about +Y swings the offset and the long side round:
    // local +X is scene -Z, so the centre is at (10, 0, -2) and the box runs
    // along z.
    probe.setRotationYawPitchRoll(math.pi / 2, 0.0, 0.0);
    expect(probe.boxTurn, closeTo(math.pi / 2, 1e-6));
    expect(probe.boxWeightAt(Vector3(10.0, 0.0, -5.5)), 1.0);
    expect(probe.boxWeightAt(Vector3(13.5, 0.0, -2.0)), 0.0);
  });

  test('a probe with no box answers null and reaches its radius', () {
    final probe = ReflectionProbeNode(radius: 3.0);
    expect(probe.box, isNull);
    expect(probe.boxWeightAt(Vector3.zero()), isNull);
  });
}
