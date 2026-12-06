/// The occlusion pass's bent normal and the specular occlusion it gives —
/// `AmbientOcclusionSettings.specularOcclusion`, 1.0.0-rc.3.
///
///     dart test test/specular_occlusion_test.dart
///
/// A floor with a wall across the back, seen from in front and above, so a
/// glossy floor's reflection near the wall looks straight into it. The
/// occlusion buffer is read where the floor meets the wall's foot.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 64;
const int _height = 48;

final class _AoProbe extends RenderNode {
  _AoProbe(this._device);

  final CpuDevice _device;
  Float32List? last;
  int width = 0;

  @override
  String get name => 'ao probe';

  @override
  RenderAnchor get defaultAnchor => RenderAnchor.beforePresent;

  @override
  List<ResourceId> get reads => const <ResourceId>[
    FrameResourceIds.frame,
    FrameResourceIds.ao,
  ];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.frame];

  @override
  void execute(RenderFrame frame) {
    final ao = frame.resources.texture(FrameResourceIds.ao);
    last = _device.readHdrPixels(ao);
    width = ao.width;
    frame.resources.provide(
      FrameResourceIds.frame,
      frame.resources.texture(FrameResourceIds.frame),
    );
  }
}

/// The occlusion buffer's rows, bottom first, each averaged, for a floor of
/// [roughness] and [colour] with a grey wall across the back.
List<double> _column(
  AmbientOcclusionMethod method, {
  required bool specular,
  required double roughness,
  required LinearColor colour,
}) {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final cube = DeviceMesh.upload(device, CuboidShape().build());
  final floor =
      MeshNode(cube, RenderMaterial(roughness: roughness, baseColor: colour))
        ..setPosition(0.0, -0.05, 0.0)
        ..setScale(8.0, 0.1, 8.0);
  final wall = MeshNode(cube, RenderMaterial())
    ..setPosition(0.0, 1.0, -1.0)
    ..setScale(8.0, 2.0, 0.2);
  final camera = CameraNode()
    ..setPosition(0.0, 2.5, 3.0)
    ..lookAt(Vector3(0.0, 0.0, -0.5));
  final probe = _AoProbe(device);
  (Renderer.create(device: device)..renderSteps.addNode(probe)).render(
    width: _width,
    height: _height,
    scene: Scene()
      ..add(floor)
      ..add(wall)
      ..add(camera),
    views: <CameraView>[CameraView(camera: camera)],
    settings: RenderSettings(
      ambientOcclusion: AmbientOcclusionSettings(
        enabled: true,
        radius: 0.6,
        method: method,
        specularOcclusion: specular,
      ),
    ),
  );
  final ao = probe.last!;
  final rows = ao.length ~/ 4 ~/ probe.width;
  // Averaged across the middle half of each row: the kernel's rotation by
  // the pixel's parity is a pattern the composite's blur takes out, and a
  // single column would read the pattern.
  double row(int y) {
    var sum = 0.0;
    final from = probe.width ~/ 4;
    final to = probe.width - from;
    for (var x = from; x < to; x++) {
      sum += ao[(y * probe.width + x) * 4];
    }
    return sum / (to - from);
  }

  return <double>[for (var y = rows - 1; y >= 0; y--) row(y)];
}

/// The rows of the floor up to the wall's foot: the darkest row of the
/// horizon method's plain occlusion, where the floor meets the wall, and
/// the two nearer the camera. The same rows for both methods, since the
/// kernel's own darkest row wanders with its sampling pattern.
final List<int> _nearWall = () {
  final plain = _column(
    AmbientOcclusionMethod.gtao,
    specular: false,
    roughness: 0.5,
    colour: const LinearColor(0.5, 0.5, 0.5),
  );
  var darkest = 0;
  for (var i = 0; i < plain.length; i++) {
    if (plain[i] < plain[darkest]) darkest = i;
  }
  return <int>[for (var i = darkest - 2; i <= darkest; i++) i];
}();

void main() {
  const dark = LinearColor(0.04, 0.04, 0.04);
  const white = LinearColor(0.9, 0.9, 0.9);

  test('off by default', () {
    expect(const AmbientOcclusionSettings().specularOcclusion, isFalse);
  });

  for (final method in <AmbientOcclusionMethod>[
    AmbientOcclusionMethod.ssao,
    AmbientOcclusionMethod.gtao,
  ]) {
    test('${method.name}: a glossy floor loses the reflection that looks '
        'into the wall', () {
      // Mutation: return `visible` from `OcclusionWithSpecular`, and the
      // two columns are one.
      final plain = _column(
        method,
        specular: false,
        roughness: 0.1,
        colour: dark,
      );
      final specular = _column(
        method,
        specular: true,
        roughness: 0.1,
        colour: dark,
      );
      var darker = 0.0;
      for (final row in _nearWall) {
        darker += plain[row] - specular[row];
      }
      expect(darker / 3, greaterThan(0.1));
      // The open floor in front, whose reflection looks over the wall's top
      // into the sky, keeps it.
      expect(specular[1], closeTo(plain[1], 0.05));
    });

    test('${method.name}: a pale rough floor is mostly diffuse and keeps '
        'the hemisphere\'s occlusion', () {
      final plain = _column(
        method,
        specular: false,
        roughness: 1.0,
        colour: white,
      );
      final specular = _column(
        method,
        specular: true,
        roughness: 1.0,
        colour: white,
      );
      for (final row in _nearWall) {
        expect(specular[row], closeTo(plain[row], 0.04));
      }
    });
  }
}
