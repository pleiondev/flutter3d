/// A bright speck glows the same wherever it lands, and its glow can be
/// held down — `A1`, `BloomSettings.fireflySuppression` and `highlight`.
///
///     dart test test/bloom_firefly_test.dart
///
/// A two-pixel square of light stepped a pixel at a time across the corner
/// of one of the bloom's first quads. The first step averages each quad of
/// four pixels before it thresholds, weighted by Karis's `1 / (1 + luma)`;
/// a speck that fills one quad passes whole, the same speck straddling four
/// is weighted away in each, and the glow flashes on and off as it moves.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';

const int _size = 32;

/// The frame's light summed over every pixel and channel, with a 2 × 2
/// pixel speck of [radiance] whose corner is [x], [y] pixels from the
/// middle.
double _light({
  required int x,
  required int y,
  required BloomSettings bloom,
  double radiance = 50.0,
}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  // One world unit a pixel, so the speck sits on whole pixels.
  final camera = CameraNode()
    ..projection = const OrthographicProjection.pixelPerfect(
      pixelsPerUnit: 1.0,
      far: 10.0,
    )
    ..setPosition(0.0, 0.0, 5.0);
  final speck =
      MeshNode(
          DeviceMesh.upload(
            device,
            const PlaneShape(width: 2.0, depth: 2.0).build(),
          ),
          RenderMaterial(
            baseColor: LinearColor(0.0, 0.0, 0.0, 1.0),
            emissive: LinearColor(radiance, radiance, radiance),
          ),
        )
        ..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0)
        ..setPosition(x + 1.0, y + 1.0, 0.0);
  final scene = Scene()
    ..add(speck)
    ..add(camera);
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: RenderSettings(tonemap: false, bloom: bloom),
  );
  final Float32List hdr = device.readHdrPixels(result.frame);
  var sum = 0.0;
  for (var i = 0; i < hdr.length; i += 4) {
    sum += hdr[i] + hdr[i + 1] + hdr[i + 2];
  }
  return sum;
}

/// The glow alone — the frame with bloom less the frame without — at each
/// of the four places the speck can sit against a quad.
List<double> _glows(BloomSettings bloom, {double radiance = 50.0}) => <double>[
  for (final (x, y) in const [(0, 0), (1, 0), (0, 1), (1, 1)])
    _light(x: x, y: y, bloom: bloom, radiance: radiance) -
        _light(
          x: x,
          y: y,
          bloom: const BloomSettings(enabled: false),
          radiance: radiance,
        ),
];

void main() {
  const glow = BloomSettings(intensity: 1.0, levels: 3);

  test('both are off by default and compare in equality', () {
    const plain = BloomSettings();
    expect(plain.fireflySuppression, isFalse);
    expect(plain.highlight, 0.0);
    expect(plain.copyWith(fireflySuppression: true), isNot(plain));
    expect(plain.copyWith(highlight: 4.0), isNot(plain));
    expect(plain.copyWith(highlight: 4.0).highlight, 4.0);
  });

  test('off, the glow flashes as the speck crosses a quad', () {
    final glows = _glows(glow);
    final most = glows.reduce(math.max);
    final least = glows.reduce(math.min);
    expect(most, greaterThan(least * 4.0 + 1.0), reason: '$glows');
  });

  test('on, the speck glows the same wherever it lands', () {
    final glows = _glows(glow.copyWith(fireflySuppression: true));
    final most = glows.reduce(math.max);
    final least = glows.reduce(math.min);
    // Mutation: keep the quad's weighted average under the switch. The
    // spread comes back as wide as with it off.
    expect(least, greaterThan(0.0), reason: '$glows');
    expect(most / least, lessThan(1.05), reason: '$glows');
  });

  test('highlight holds a speck down however bright it is', () {
    final held = glow.copyWith(fireflySuppression: true, highlight: 2.0);
    final bright = _glows(held, radiance: 50.0).first;
    final blinding = _glows(held, radiance: 5000.0).first;
    final unheld = _glows(
      glow.copyWith(fireflySuppression: true),
      radiance: 50.0,
    ).first;
    // Mutation: drop the compression. A speck a hundred times brighter
    // glows a hundred times more.
    expect(bright, lessThan(unheld * 0.25));
    expect(blinding, lessThan(bright * 1.5));
  });

  test(
    'a speck as bright as a half float holds glows finite, in every mode',
    () {
      // 65504, the largest half float: the brightest a sixteen-bit HDR target
      // can carry. The Karis weights, the per-pixel threshold and the
      // highlight's compression each divide by a luma that large; none may
      // turn it into a NaN or an infinity the chain then spreads.
      for (final bloom in <BloomSettings>[
        glow,
        glow.copyWith(fireflySuppression: true),
        glow.copyWith(fireflySuppression: true, highlight: 2.0),
      ]) {
        final light = _light(x: 1, y: 1, bloom: bloom, radiance: 65504.0);
        expect(light.isFinite, isTrue, reason: '$bloom');
      }
    },
  );
}
