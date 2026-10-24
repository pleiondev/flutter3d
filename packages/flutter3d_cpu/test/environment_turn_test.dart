/// `Scene.environmentRotation` and `Scene.environmentIntensity`: the
/// environment turned about +Y and dimmed, read as the lit stage reads it.
///
///     dart test test/environment_turn_test.dart
///
/// **A mirror facing the camera.** The centre pixel of a polished metal
/// slab facing +Z reflects straight back along +Z, at the cube's mirror
/// level, so it shows exactly the face the environment holds there. The
/// environment is black but for one red face, so which face the mirror
/// shows is one number: red, or none.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 32;
const int _height = 32;

/// Copies the lit scene out as floats before the composite.
final class _Probe extends RenderNode {
  _Probe(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'probe hdr';

  @override
  RenderAnchor get defaultAnchor => RenderAnchor.beforePresent;

  @override
  List<ResourceId> get reads => const <ResourceId>[
    FrameResourceIds.frame,
    FrameResourceIds.hdrColor,
  ];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.frame];

  @override
  void execute(RenderFrame frame) {
    last = _device.readHdrPixels(
      frame.resources.texture(FrameResourceIds.hdrColor),
    );
    frame.resources.provide(
      FrameResourceIds.frame,
      frame.resources.texture(FrameResourceIds.frame),
    );
  }
}

/// The centre pixel, red, green, blue, of a mirror facing +Z under an
/// environment black but for [redFace] (+X, −X, +Y, −Y, +Z, −Z), or under
/// none when [redFace] is null.
List<double> _centre({
  int? redFace,
  double rotation = 0.0,
  double intensity = 1.0,
  double roughness = 0.0,
  double metallic = 1.0,
}) {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final slab = MeshNode(
    DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(4.0, 4.0, 0.1)).build(),
    ),
    RenderMaterial(
      baseColor: LinearColor.white,
      metallic: metallic,
      roughness: roughness,
    ),
  );
  final camera = CameraNode()
    ..setPosition(0.0, 0.0, 3.0)
    ..lookAt(Vector3.zero());
  final scene = Scene()
    ..add(slab)
    ..add(camera)
    ..defaultLightWhenUnlit = false
    ..ambientIntensity = LightNode.legacyUnit
    ..environmentRotation = rotation
    ..environmentIntensity = intensity;
  if (redFace != null) {
    const size = 8;
    const levels = 3;
    final faces = <ByteData>[
      for (var face = 0; face < 6; face++)
        ByteData.sublistView(
          Uint8List.fromList(<int>[
            for (var i = 0; i < size * size; i++)
              ...(face == redFace
                  ? <int>[255, 0, 0, 255]
                  : <int>[0, 0, 0, 255]),
          ]),
        ),
    ];
    scene
      ..environment = device.createCubeTextureFromPixels(
        size: size,
        format: TextureFormat.r8g8b8a8UNormInt,
        faces: faces,
        mipLevels: EnvironmentMap.prefilter(faces, size: size, levels: levels),
      )
      ..environmentLevels = levels;
  }
  final probe = _Probe(device);
  Renderer.create(device: device)
    ..renderSteps.addNode(probe)
    ..render(
      width: _width,
      height: _height,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: RenderSettings(
        tonemap: false,
        bloom: const BloomSettings(enabled: false),
        shadows: const ShadowSettings(enabled: false),
      ),
    );
  final pixels = probe.last!;
  final at = ((_height ~/ 2) * _width + _width ~/ 2) * 4;
  return <double>[pixels[at], pixels[at + 1], pixels[at + 2]];
}

void main() {
  group('environmentRotation', () {
    test('unturned, the mirror shows the face it faces', () {
      expect(_centre(redFace: 4)[0], greaterThan(0.1));
      expect(_centre(redFace: 1)[0], lessThan(1e-3));
    });

    test('a quarter turn brings what was at −X round to +Z', () {
      // Mutation: drop the turn from `sampleTurned` (or from the
      // renderer's `frame_params.w`). The mirror then shows +Z's black.
      final turned = _centre(redFace: 1, rotation: math.pi / 2);
      final unturned = _centre(redFace: 4);
      expect(turned[0], closeTo(unturned[0], unturned[0] * 0.02));
      // The other way round brings +X, which is black.
      expect(_centre(redFace: 1, rotation: -math.pi / 2)[0], lessThan(1e-3));
    });

    test('a half turn shows what was behind, and a whole one changes '
        'nothing', () {
      final front = _centre(redFace: 4)[0];
      expect(_centre(redFace: 5, rotation: math.pi)[0], closeTo(front, 0.01));
      expect(
        _centre(redFace: 1, rotation: 2 * math.pi + math.pi / 2)[0],
        closeTo(front, front * 0.02),
      );
      expect(_centre(redFace: 4, rotation: 2 * math.pi)[0], front);
    });

    test('the diffuse light turns with the reflections', () {
      // A rough dielectric reads the roughest level along its normal.
      final turned = _centre(
        redFace: 1,
        rotation: math.pi / 2,
        roughness: 1.0,
        metallic: 0.0,
      )[0];
      final away = _centre(
        redFace: 1,
        rotation: -math.pi / 2,
        roughness: 1.0,
        metallic: 0.0,
      )[0];
      expect(turned, greaterThan(away * 3.0));
    });
  });

  group('environmentIntensity', () {
    test('scales what the environment gives', () {
      // Mutation: leave `environmentIntensity` out of the ambient strength
      // in `_encodeNode`. Both frames are then the same.
      final once = _centre(redFace: 4)[0];
      final twice = _centre(redFace: 4, intensity: 2.0)[0];
      expect(twice, closeTo(once * 2.0, once * 0.01));
    });

    test('leaves the flat ambient alone when there is no environment', () {
      final flat = _centre(metallic: 0.0, roughness: 1.0);
      final dialled = _centre(metallic: 0.0, roughness: 1.0, intensity: 4.0);
      expect(flat[0], greaterThan(0.0));
      expect(dialled, flat);
    });
  });
}
