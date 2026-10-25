/// A cube sky that turns with the environment, a float cube read as the
/// light it holds, and the scene's own environment shown behind it.
///
///     flutter test test/sky_environment_test.dart
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const int _size = 32;

({CpuDevice device, Renderer renderer}) _engine() {
  final it = cpuTestDevice(width: _size, height: _size);
  return (
    device: it.device,
    renderer: Renderer.create(
      device: it.device,
      fallbackAlbedo: it.albedo,
      fallbackNormal: it.normal,
    ),
  );
}

/// An eight-bit cube whose faces are +X red, -X green, +Y blue, -Y yellow,
/// +Z magenta and -Z cyan.
TextureHandle _colouredCube(CpuDevice device) {
  const colours = <List<int>>[
    <int>[255, 0, 0],
    <int>[0, 255, 0],
    <int>[0, 0, 255],
    <int>[255, 255, 0],
    <int>[255, 0, 255],
    <int>[0, 255, 255],
  ];
  return device.createCubeTextureFromPixels(
    size: 4,
    format: TextureFormat.r8g8b8a8UNormInt,
    faces: <ByteData>[
      for (final c in colours)
        ByteData.sublistView(
          Uint8List.fromList(<int>[
            for (var i = 0; i < 16; i++) ...<int>[c[0], c[1], c[2], 255],
          ]),
        ),
    ],
  );
}

/// A float cube holding [value] of linear light on every face.
TextureHandle _floatCube(CpuDevice device, double value) =>
    device.createCubeTextureFromPixels(
      size: 4,
      format: TextureFormat.r32g32b32a32Float,
      faces: <ByteData>[
        for (var f = 0; f < 6; f++)
          ByteData.sublistView(
            Float32List.fromList(<double>[
              for (var i = 0; i < 16; i++) ...<double>[value, value, value, 1],
            ]),
          ),
      ],
    );

/// The centre pixel of an empty [scene] drawn with [sky], looking along
/// [towards].
Future<List<int>> _look(
  ({CpuDevice device, Renderer renderer}) it,
  Scene scene,
  SkySettings sky,
  Vector3 towards,
) async {
  final camera = CameraNode(
    projection: const PerspectiveProjection(
      fieldOfView: 0.35,
      near: 0.3,
      far: 100.0,
    ),
  )..lookAt(towards);
  scene.add(camera);
  final result = it.renderer.render(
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
      sky: sky,
      bloom: const BloomSettings(enabled: false),
      tonemap: false,
      exposure: 1.0,
    ),
  );
  final rgba = (await it.device.readback(result.frame)).buffer.asUint8List();
  scene.remove(camera);
  final i = ((_size ~/ 2) * _size + _size ~/ 2) * 4;
  return <int>[rgba[i], rgba[i + 1], rgba[i + 2]];
}

void main() {
  test('a cube sky turns with the environment', () async {
    final it = _engine();
    final cube = _colouredCube(it.device);
    final sky = SkySettings(enabled: true, cubemap: cube);
    final scene = Scene();

    // Unturned, +X shows the red face.
    final still = await _look(it, scene, sky, Vector3(1.0, 0.0, 0.0));
    expect(still[0], greaterThan(200));
    expect(still[2], lessThan(60));

    // A quarter turn carries what stood at +Z (magenta) round to +X, as it
    // carries the light read from the same cube.
    scene.environmentRotation = math.pi / 2;
    final turned = await _look(it, scene, sky, Vector3(1.0, 0.0, 0.0));
    expect(turned[0], greaterThan(200));
    expect(turned[1], lessThan(60));
    expect(turned[2], greaterThan(200));
  });

  test('a float cube is read as linear light, not decoded twice', () async {
    final it = _engine();
    // Half of linear white encodes to about 188 of 255; decoded again as if
    // it were sRGB it would come back at about 128.
    final sky = SkySettings(enabled: true, cubemap: _floatCube(it.device, 0.5));
    final rgb = await _look(it, Scene(), sky, Vector3(0.0, 0.0, -1.0));
    for (final channel in rgb) {
      expect(channel, inInclusiveRange(180, 196));
    }
  });

  test('showsEnvironment puts the scene environment behind it', () async {
    final it = _engine();
    final scene = Scene()
      ..environment = _floatCube(it.device, 0.5)
      ..environmentLevels = 1;
    const plain = SkySettings(enabled: true);
    const shown = SkySettings(enabled: true, showsEnvironment: true);
    expect(shown, isNot(plain));
    expect(plain.copyWith(showsEnvironment: true), shown);

    final environment = await _look(it, scene, shown, Vector3(0.0, 0.0, -1.0));
    for (final channel in environment) {
      expect(channel, inInclusiveRange(180, 196));
    }
    // Off, the default, the procedural sky draws instead of the cube.
    final procedural = await _look(it, scene, plain, Vector3(0.0, 0.0, -1.0));
    expect(procedural, isNot(environment));
  });
}
