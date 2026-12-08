// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The iris of the depth of field: an out-of-focus highlight takes the shape
/// of the blades that made it.
///
///     dart test test/depth_of_field_iris_test.dart
///
/// The geometry is held against the polygon first, and then a frame says it
/// reaches the picture: a point of light far behind a near focus spreads into
/// a disc with a round aperture and into a diamond with four blades, whose
/// corners lie on the axes and whose sides cross the diagonals at seven
/// tenths of the corners' reach.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
// ignore: implementation_imports
import 'package:flutter3d_cpu/src/cpu_shaders_reflections.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

const int _size = 96;

double _reach(
  double angle, {
  double blades = 4.0,
  double rotation = 0.0,
  double curvature = 0.0,
}) => DepthOfFieldShader.apertureReach(
  angle,
  blades: blades,
  rotation: rotation,
  curvature: curvature,
);

/// A small bright ball eighteen metres off in front of a black wall, through
/// a lens focused twenty centimetres away, so the ball is a highlight
/// sixteen texels across the circle.
Float32List _frame(DepthOfFieldSettings lens) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode();
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(device, SphereShape(radius: 0.4).build()),
        RenderMaterial(
          baseColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
          emissive: LinearColor(60.0, 60.0, 60.0),
        ),
      )..setPosition(0.0, 0.0, -18.0),
    )
    ..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(60.0, 60.0, 1.0)).build(),
        ),
        RenderMaterial(baseColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0)),
      )..setPosition(0.0, 0.0, -21.0),
    )
    ..add(camera);
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[
      CameraView(
        camera: camera,
        clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
      ),
    ],
    settings: RenderSettings(
      bloom: const BloomSettings(enabled: false),
      look: const LookSettings(dither: 0.0),
      depthOfField: lens,
    ),
  );
  return device.readHdrPixels(result.frame);
}

/// How far from the centre of the frame the highlight still shows along the
/// direction ([dx], [dy]), in texels: the last step along it whose red is
/// above half the centre's.
double _extent(Float32List frame, int dx, int dy) {
  const centre = _size ~/ 2;
  final peak = frame[(centre * _size + centre) * 4];
  var last = 0;
  for (var step = 1; step < centre; step++) {
    final x = centre + dx * step;
    final y = centre + dy * step;
    if (frame[(y * _size + x) * 4] > peak * 0.5) last = step;
  }
  return last * math.sqrt((dx * dx + dy * dy).toDouble());
}

/// The highlight's reach across the diagonals over its reach along the axes,
/// each the mean of its four directions.
double _diagonalOverAxis(Float32List frame) {
  final axis =
      (_extent(frame, 1, 0) +
          _extent(frame, -1, 0) +
          _extent(frame, 0, 1) +
          _extent(frame, 0, -1)) /
      4.0;
  final diagonal =
      (_extent(frame, 1, 1) +
          _extent(frame, -1, 1) +
          _extent(frame, 1, -1) +
          _extent(frame, -1, -1)) /
      4.0;
  return diagonal / axis;
}

const DepthOfFieldSettings _wideOpen = DepthOfFieldSettings(
  enabled: true,
  focusDistance: 0.2,
  aperture: 1.0,
  samples: 64,
  maxRadius: 20.0,
);

void main() {
  group('the polygon', () {
    test('a round aperture reaches the whole circle in every direction', () {
      for (var a = -7.0; a < 7.0; a += 0.37) {
        expect(_reach(a, blades: 0.0), 1.0);
      }
    });

    test('four blades reach the circle at the corners and less between', () {
      expect(_reach(0.0), closeTo(1.0, 1e-6));
      expect(_reach(math.pi / 2.0), closeTo(1.0, 1e-6));
      expect(_reach(math.pi / 4.0), closeTo(math.sqrt1_2, 1e-6));
      // Negative angles land in the same sector, as GLSL's `mod` puts them.
      expect(_reach(-math.pi / 4.0), closeTo(math.sqrt1_2, 1e-6));
    });

    test('the sides are straight: the polygon is its own chord', () {
      // A point of a straight side between the corners at 0 and pi/2 lies on
      // x + y = 1; a circle would bulge past it.
      for (var a = 0.05; a < math.pi / 2.0; a += 0.1) {
        final r = _reach(a);
        expect(r * math.cos(a) + r * math.sin(a), closeTo(1.0, 1e-6));
      }
    });

    test('turning the iris turns the corners', () {
      expect(
        _reach(math.pi / 4.0, rotation: math.pi / 4.0),
        closeTo(1.0, 1e-6),
      );
      expect(_reach(0.0, rotation: math.pi / 4.0), closeTo(math.sqrt1_2, 1e-6));
    });

    test('round blades bend the sides out to the circle', () {
      expect(_reach(math.pi / 4.0, curvature: 1.0), 1.0);
      final half = _reach(math.pi / 4.0, curvature: 0.5);
      expect(half, closeTo((1.0 + math.sqrt1_2) / 2.0, 1e-6));
    });
  });

  group('the picture', () {
    test('without blades the highlight is round', () {
      final ratio = _diagonalOverAxis(_frame(_wideOpen));
      // ignore: avoid_print
      print('round: diagonal over axis $ratio');
      expect(ratio, greaterThan(0.88));
    });

    test('four blades draw a diamond with its corners on the axes', () {
      final ratio = _diagonalOverAxis(_frame(_wideOpen.copyWith(blades: 4)));
      // ignore: avoid_print
      print('four blades: diagonal over axis $ratio');
      expect(ratio, lessThan(0.85));
    });

    test(
      'turned by an eighth of a turn, the corners move to the diagonals',
      () {
        final ratio = _diagonalOverAxis(
          _frame(_wideOpen.copyWith(blades: 4, bladeRotation: math.pi / 4.0)),
        );
        // ignore: avoid_print
        print('four blades turned: diagonal over axis $ratio');
        expect(ratio, greaterThan(1.1));
      },
    );

    test('blades left at nought draw the frame they drew before', () {
      // The round aperture's arithmetic is unchanged to the bit, which is
      // what keeps every recorded frame of a depth of field.
      final before = _frame(_wideOpen);
      final after = _frame(
        _wideOpen.copyWith(blades: 2, bladeRotation: 1.0, bladeCurvature: 0.3),
      );
      expect(after, before);
    });
  });

  group('the tiers', () {
    test('a tier sets the taps and the bound and nothing else', () {
      final high = _wideOpen.withQuality(DepthOfFieldQuality.high);
      expect(high.samples, 48);
      expect(high.maxRadius, 24.0);
      expect(high.copyWith(samples: 64, maxRadius: 20.0), _wideOpen);
      expect(
        const DepthOfFieldSettings().withQuality(DepthOfFieldQuality.medium),
        const DepthOfFieldSettings(),
      );
    });
  });
}
