// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A field of probes, and what it refuses to let through — `gfx-81n`.
///
///     dart test test/engine/irradiance_field_test.dart
///
/// Three things decide whether a probe scheme is usable, and none of them is
/// the irradiance itself: the octahedral mapping has to be continuous, the
/// gutter has to carry the wrapped-around value, and the visibility test has to
/// stop light crossing a wall. Get the first wrong and directions alias; the
/// second, and every probe shows as a bright dot; the third, and a dark room
/// glows along its edges. All three read as lighting artefacts rather than as
/// bugs, which is why each has its own test here.
library;

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor, WorldPosition;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

IrradianceField _field({int tile = 8, int depthTile = 16}) => IrradianceField(
  origin: Vector3.zero(),
  spacing: Vector3(1.0, 1.0, 1.0),
  countX: 2,
  countY: 2,
  countZ: 2,
  tile: tile,
  depthTile: depthTile,
);

void main() {
  group('the octahedral mapping', () {
    test('a direction survives a round trip', () {
      // Sixty-four directions off a spiral rather than the six axes: the axes
      // land on the corners and the middle of the square, which are exactly the
      // points a broken mapping still gets right.
      for (var i = 0; i < 64; i++) {
        final z = 1.0 - 2.0 * (i + 0.5) / 64;
        final radius = math.sqrt(math.max(1.0 - z * z, 0.0));
        final theta = i * 2.399963229728653;
        final direction = Vector3(
          radius * math.cos(theta),
          radius * math.sin(theta),
          z,
        );
        final uv = encodeOctahedral(direction);
        final back = decodeOctahedral(uv.x, uv.y);
        expect(
          back.dot(direction),
          closeTo(1.0, 1e-5),
          reason: 'direction $i came back as $back',
        );
      }
    });

    test('the whole square is used', () {
      // Every corner of the unit square is a real direction, which is what
      // makes the mapping worth its arithmetic: a hemispherical one would waste
      // half of every tile.
      for (final corner in <Vector2>[
        Vector2(0.0, 0.0),
        Vector2(1.0, 0.0),
        Vector2(0.0, 1.0),
        Vector2(1.0, 1.0),
      ]) {
        final direction = decodeOctahedral(corner.x, corner.y);
        expect(direction.length, closeTo(1.0, 1e-6));
        expect(direction.z, lessThan(0.0), reason: 'a corner is the far pole');
      }
    });
  });

  group('the gutter', () {
    test('the border carries the interior it wraps around to', () {
      // Without this a bilinear read near a tile edge reaches a texel belonging
      // to the next probe, and the field shows a grid of bright dots.
      final field = _field(tile: 4);
      // Paint the whole tile of probe zero, then check a border texel took the
      // value of the interior texel it mirrors.
      for (var i = 0; i < 4 * 4; i++) {
        final x = i % 4;
        final y = i ~/ 4;
        final at = ((0 * 6 + y + 1) * 6 + x + 1) * 3;
        field.irradiance[at] = (i + 1).toDouble();
      }
      field.fillGutters();

      // Top border, column 0, mirrors interior column 3 of row 0.
      const stride = 6;
      final border = ((0 * stride + 0) * stride + 1) * 3;
      final source = ((0 * stride + 1) * stride + 4) * 3;
      expect(field.irradiance[border], field.irradiance[source]);
      expect(field.irradiance[border], isNot(0.0));
    });

    test('every probe gets its own border, not its neighbour’s', () {
      final field = _field(tile: 4);
      const stride = 6;
      // Probe one only.
      for (var i = 0; i < 4 * 4; i++) {
        final at = ((1 * stride + i ~/ 4 + 1) * stride + i % 4 + 1) * 3;
        field.irradiance[at] = 5.0;
      }
      field.fillGutters();

      final zeroBorder = ((0 * stride + 0) * stride + 1) * 3;
      final oneBorder = ((1 * stride + 0) * stride + 1) * 3;
      expect(field.irradiance[oneBorder], 5.0);
      expect(field.irradiance[zeroBorder], 0.0);
    });
  });

  group('the visibility test', () {
    test('nearer than what the probe sees is fully visible', () {
      final field = _field();
      final direction = Vector3(0.0, 0.0, 1.0);
      field.writeDepth(0, direction, 5.0);
      expect(field.visibility(0, direction, 2.0), 1.0);
    });

    test('past it the weight falls off rather than snapping', () {
      // Chebyshev rather than a yes or no: a binary test makes a hard edge
      // exactly where the probes happen to sit.
      final field = _field();
      final direction = Vector3(0.0, 0.0, 1.0);
      // A probe looking into a corner: some near, some far, so the variance is
      // real and the falloff is soft.
      final at = _depthTexel(field, 0, direction);
      field.depth[at] = 4.0;
      field.depth[at + 1] = 20.0;

      final near = field.visibility(0, direction, 4.5);
      final far = field.visibility(0, direction, 9.0);
      expect(near, lessThan(1.0));
      expect(far, lessThan(near));
      expect(far, greaterThan(0.0));
    });

    test('a flat wall cuts sharply', () {
      // Every ray in that direction came back the same length, so the variance
      // is nothing and anything past the wall is not visible. This is the case
      // that stops light leaking into the next room.
      final field = _field();
      final direction = Vector3(0.0, 0.0, 1.0);
      field.writeDepth(0, direction, 3.0);
      expect(field.visibility(0, direction, 6.0), lessThan(0.001));
    });
  });

  test('irradiance goes in and comes out as a linear color', () {
    // One color type in the engine: the field takes and gives `LinearColor`,
    // and keeps no alpha.
    final field = _field();
    final up = Vector3(0.0, 1.0, 0.0);
    field.writeIrradiance(3, up, const LinearColor(0.25, 0.5, 2.0, 0.5));
    expect(field.readIrradiance(3, up), const LinearColor(0.25, 0.5, 2.0));
    field.writeIrradianceTexel(4, 1, 2, const LinearColor(1.5, 0.0, 0.75));
    expect(
      field.readIrradiance(4, field.texelDirection(1, 2, field.tile)),
      const LinearColor(1.5, 0.0, 0.75),
    );
  });

  group('sampling', () {
    test('a point in a uniformly lit field reads that color', () {
      final field = _field();
      const color = LinearColor(0.2, 0.4, 0.6);
      for (var p = 0; p < field.probeCount; p++) {
        for (var i = 0; i < 64; i++) {
          final z = 1.0 - 2.0 * (i + 0.5) / 64;
          final radius = math.sqrt(math.max(1.0 - z * z, 0.0));
          final theta = i * 2.399963229728653;
          final d = Vector3(
            radius * math.cos(theta),
            radius * math.sin(theta),
            z,
          );
          field
            ..writeIrradiance(p, d, color)
            ..writeDepth(p, d, 100.0);
        }
      }
      field.fillGutters();

      final got = field.sample(Vector3(0.5, 0.5, 0.5), Vector3(0.0, 1.0, 0.0));
      expect(got.r, closeTo(color.r, 1e-5));
      expect(got.g, closeTo(color.g, 1e-5));
      expect(got.b, closeTo(color.b, 1e-5));
    });

    test('a probe that cannot see the point does not light it', () {
      // The leak test, as arithmetic. One probe is bright and blind — it sees a
      // wall a tenth of a unit away — and the rest are dark. A field without a
      // visibility test would average the bright one in.
      final field = _field();
      for (var p = 0; p < field.probeCount; p++) {
        for (var i = 0; i < 64; i++) {
          final z = 1.0 - 2.0 * (i + 0.5) / 64;
          final radius = math.sqrt(math.max(1.0 - z * z, 0.0));
          final theta = i * 2.399963229728653;
          final d = Vector3(
            radius * math.cos(theta),
            radius * math.sin(theta),
            z,
          );
          field
            ..writeIrradiance(
              p,
              d,
              p == 0 ? const LinearColor(1.0, 0.0, 0.0) : LinearColor.black,
            )
            ..writeDepth(p, d, p == 0 ? 0.1 : 100.0);
        }
      }
      field.fillGutters();

      final got = field.sample(Vector3(0.5, 0.5, 0.5), Vector3(0.0, 1.0, 0.0));
      expect(
        got.r,
        lessThan(0.05),
        reason: 'the blind probe leaked its red through a wall: $got',
      );
    });

    test('a point every probe is walled off from reads them, not black', () {
      // Every probe sees a wall a tenth of a unit away, so none can see the
      // point: occluded weights are floored, never nought, and what comes
      // back is still the field's color. Mutation: drop the 0.05 floor on
      // the visibility. The weights fall under 1e-18 and the point reads
      // black.
      final field = _field();
      const color = LinearColor(0.2, 0.4, 0.6);
      for (var p = 0; p < field.probeCount; p++) {
        for (var i = 0; i < 64; i++) {
          final z = 1.0 - 2.0 * (i + 0.5) / 64;
          final radius = math.sqrt(math.max(1.0 - z * z, 0.0));
          final theta = i * 2.399963229728653;
          final d = Vector3(
            radius * math.cos(theta),
            radius * math.sin(theta),
            z,
          );
          field
            ..writeIrradiance(p, d, color)
            ..writeDepth(p, d, 0.1);
        }
      }
      field.fillGutters();

      final got = field.sample(Vector3(0.5, 0.5, 0.5), Vector3(0.0, 1.0, 0.0));
      expect(got.r, closeTo(color.r, 1e-5));
      expect(got.g, closeTo(color.g, 1e-5));
      expect(got.b, closeTo(color.b, 1e-5));
    });
  });

  group('a scene that shifts its origin', () {
    test('keeps the light in the same places of the world', () {
      // A field that is not the same everywhere, so a probe grid left behind
      // reads a different number: every texel its own.
      final field = _field();
      for (var i = 0; i < field.irradiance.length; i++) {
        field.irradiance[i] = (i % 17) / 17.0;
      }
      for (var i = 0; i < field.depth.length; i++) {
        field.depth[i] = 1.0 + (i % 5);
      }
      field.markChanged();
      final scene = Scene()..irradianceField = field;
      final before = field.sample(
        Vector3(0.375, 0.3, 0.7),
        Vector3(0.0, 1.0, 0.0),
      );

      // A hundred kilometres along X: the scene's space moves with the
      // origin, so the point that was at 0.375 is now 0.375 − 1e5 away from
      // it. A `Vector3` is single precision, which steps by 2⁻⁷ out there:
      // 0.375 lands on a step and 0.4 does not, so 0.4 would sample a point
      // 0.0016 off and read the field's slope, not the shift.
      scene.shiftOrigin(const WorldPosition(1.0e5, 0.0, 0.0));
      final after = field.sample(
        Vector3(0.375 - 1.0e5, 0.3, 0.7),
        Vector3(0.0, 1.0, 0.0),
      );

      expect(field.origin.x, closeTo(-1.0e5, 1e-6));
      expect(after.r, closeTo(before.r, 1e-6));
      expect(after.g, closeTo(before.g, 1e-6));
      expect(after.b, closeTo(before.b, 1e-6));
    });
  });
}

int _depthTexel(IrradianceField field, int probe, Vector3 direction) {
  final uv = encodeOctahedral(direction);
  final stride = field.depthTile + 2;
  final x = (uv.x * field.depthTile).floor().clamp(0, field.depthTile - 1) + 1;
  final y = (uv.y * field.depthTile).floor().clamp(0, field.depthTile - 1) + 1;
  return ((probe * stride + y) * stride + x) * 2;
}
