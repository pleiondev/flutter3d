// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Linear fog and the sky under it — `FogSettings.linear` and
/// `FogSettings.skyBlend`, 1.0.0-rc.3.
///
///     dart test test/linear_fog_test.dart
///
/// Unlit cards at known distances under a ramp, read back in linear light;
/// then a sky with nothing in front of it, with and without the blend.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 32;

/// The centre pixel's linear red, green and blue: a white unlit card [at]
/// metres straight ahead, filling the frame, under [fog].
Future<List<double>> _card(double at, FogSettings fog) async {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode();
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(400, 400, 0.1)).build(),
        ),
        RenderMaterial(
          lighting: LightingModel.unlit,
          baseColor: const LinearColor(1.0, 1.0, 1.0),
        ),
      )..setPosition(0.0, 0.0, -at),
    )
    ..add(camera);
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: RenderSettings(
      tonemap: false,
      bloom: const BloomSettings(enabled: false),
      fog: fog,
    ),
  );
  final hdr = device.readHdrPixels(result.frame);
  final at4 = (_size ~/ 2 * _size + _size ~/ 2) * 4;
  return <double>[hdr[at4], hdr[at4 + 1], hdr[at4 + 2]];
}

/// A gradient sky with nothing in front of it, seen level, under [fog]:
/// the frame in linear light, and its pass names.
Future<({Float32List hdr, List<String> passes})> _sky(FogSettings fog) async {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode();
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: Scene()..add(camera),
    views: <CameraView>[CameraView(camera: camera)],
    settings: RenderSettings(
      tonemap: false,
      bloom: const BloomSettings(enabled: false),
      fog: fog,
      sky: const SkySettings(
        enabled: true,
        zenith: LinearColor(0.0, 0.0, 1.0),
        horizon: LinearColor(0.0, 0.0, 1.0),
        nadir: LinearColor(0.0, 0.0, 1.0),
        glowStrength: 0.0,
      ),
    ),
  );
  return (
    hdr: device.readHdrPixels(result.frame),
    passes: <String>[for (final pass in result.passes) pass.name],
  );
}

void main() {
  const red = LinearColor(1.0, 0.0, 0.0);

  test('the ramp leaves the near card, takes the far, and is straight '
      'between', () async {
    const fog = FogSettings.linear(color: red, start: 2.0, end: 10.0);
    expect(fog.enabled, isTrue);
    expect(fog.isLinear, isTrue);
    // The frame comes back as the composite encoded it, so each card is
    // held against the same card under a fog whose share is known.
    final clear = await _card(1.5, const FogSettings());
    final buried = await _card(
      12.0,
      const FogSettings(color: red, density: 100.0, heightFalloff: 0.0),
    );

    expect(await _card(1.5, fog), clear);
    expect(await _card(12.0, fog), buried);

    // The card's face is 5.95 metres off on the axis the centre pixel looks
    // along: 3.95 of the ramp's eight, so 0.49375 of the fog. The
    // exponential fog leaving the same share draws the same pixel.
    const share = 3.95 / 8.0;
    final middle = await _card(6.0, fog);
    final same = await _card(
      6.0,
      FogSettings(
        color: red,
        density: -math.log(1.0 - share) / 5.95,
        heightFalloff: 0.0,
      ),
    );
    expect(middle[1], closeTo(same[1], 2e-3));
    expect(middle[1], lessThan(clear[1] - 0.1));
    expect(middle[1], greaterThan(buried[1] + 0.1));
  });

  test(
    'a range that is no ramp leaves the exponential fog as it was',
    () async {
      const fog = FogSettings(color: red, density: 0.1, heightFalloff: 0.0);
      final asWas = await _card(6.0, fog);
      expect(fog.copyWith(linearStart: 4.0).isLinear, isFalse);
      expect(await _card(6.0, fog.copyWith(linearStart: 4.0)), asWas);
      expect(await _card(6.0, fog.copyWith(skyBlend: 1.0)), asWas);
    },
  );

  test('the sky takes the fog at the horizon, by the blend', () async {
    const plain = FogSettings.linear(color: red, start: 2.0, end: 10.0);
    final unblended = await _sky(plain);
    final blended = await _sky(plain.copyWith(skyBlend: 1.0));
    final half = await _sky(plain.copyWith(skyBlend: 0.5));
    final buried = await _card(
      12.0,
      const FogSettings(color: red, density: 100.0, heightFalloff: 0.0),
    );
    expect(unblended.passes, isNot(contains('fog sky')));
    expect(blended.passes, contains('fog sky'));

    // The row through the middle looks along the horizon: the whole blend,
    // so the fog's own colour, as a card buried in it shows. The top row
    // looks up by half the field of view, where the blend thins.
    final middle = (_size ~/ 2 * _size + _size ~/ 2) * 4;
    expect(blended.hdr[middle], closeTo(buried[0], 1e-3));
    expect(blended.hdr[middle + 2], closeTo(buried[2], 1e-3));
    expect(unblended.hdr[middle + 2], greaterThan(0.5));
    expect(half.hdr[middle], greaterThan(unblended.hdr[middle] + 0.1));
    expect(half.hdr[middle], lessThan(blended.hdr[middle] - 0.1));

    final top = (_size ~/ 2) * 4;
    expect(blended.hdr[top], greaterThan(unblended.hdr[top] + 0.1));
    expect(blended.hdr[top], lessThan(blended.hdr[middle] - 0.2));
  });

  test('the sky\'s own colour replaces the fog\'s by the influence', () async {
    const plain = FogSettings.linear(color: red, start: 2.0, end: 10.0);
    final sky = await _sky(plain);
    final fogged = await _sky(plain.copyWith(skyBlend: 1.0));
    final taken = await _sky(
      plain.copyWith(skyBlend: 1.0, skyColorInfluence: 1.0),
    );
    final middle = (_size ~/ 2 * _size + _size ~/ 2) * 4;
    // All the sky's colour in place of the fog's: the picture the sky was.
    expect(taken.hdr[middle], closeTo(sky.hdr[middle], 1e-3));
    expect(taken.hdr[middle + 2], closeTo(sky.hdr[middle + 2], 1e-3));
    expect(fogged.hdr[middle], greaterThan(taken.hdr[middle] + 0.1));
  });

  test('the sun\'s glow only brightens the fog over the sky', () async {
    const plain = FogSettings.linear(
      color: red,
      start: 2.0,
      end: 10.0,
      skyBlend: 1.0,
    );
    final flat = await _sky(plain);
    final glowing = await _sky(plain.copyWith(sunInScatter: 1.0));
    for (var i = 0; i < flat.hdr.length; i += 4) {
      expect(glowing.hdr[i], greaterThanOrEqualTo(flat.hdr[i] - 1e-4));
    }
  });

  test('a visibility is the density that leaves two percent there', () {
    final density = FogSettings.visibilityDensity(100.0);
    expect(density, closeTo(0.03912, 1e-4));
    expect(math.exp(-density * 100.0), closeTo(0.02, 1e-6));
    expect(FogSettings.visibilityDensity(0.0), 0.0);
    expect(FogSettings.visibilityDensity(-5.0), 0.0);
    expect(
      FogSettings.visibilityDensity(50.0, fraction: 0.5),
      closeTo(math.ln2 / 50.0, 1e-9),
    );
  });

  test('a frame with no fog lays nothing on the sky', () async {
    final none = await _sky(const FogSettings(skyBlend: 1.0));
    expect(none.passes, isNot(contains('fog sky')));
  });

  test('the block carries the ramp, and the exponential fog no range', () {
    final fog = Float32List(4);
    final eye = Float32List(4);
    final projection = Float32List(4)..[0] = 1.0;
    const FogSettings.linear(
      start: 3.0,
      end: 9.0,
    ).writeFogInfo(fog: fog, eye: eye, projection: projection, eyeY: 2.0);
    expect(fog[3], 1.0);
    expect(projection, <double>[1.0, 3.0, 9.0, 0.0]);
    const FogSettings(density: 0.2)
        .writeFogInfo(fog: fog, eye: eye, projection: projection, eyeY: 0.0);
    expect(fog[3], closeTo(0.2, 1e-6));
    expect(projection, <double>[1.0, 0.0, 0.0, 0.0]);
  });
}
