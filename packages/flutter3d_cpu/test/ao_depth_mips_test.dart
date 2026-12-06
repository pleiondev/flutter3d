/// The horizon method's depth chain — `AmbientOcclusionSettings.depthMips`,
/// 1.0.0-rc.3: far taps read the nearest depth of the patch they stand for.
///
///     dart test test/ao_depth_mips_test.dart
///
/// The floor and wall of `gtao_test.dart`. What each level of the chain
/// holds is the conformance suite's to check, on every device
/// (`checkAoDepthMipKeepsNearest`); here, which taps read it.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 96;
const int _height = 64;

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

/// The occlusion buffer of a floor and a wall, the horizon method reaching
/// [radius] metres.
Float32List _occlusion({required bool mips, double radius = 1.2}) {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final cube = DeviceMesh.upload(device, CuboidShape().build());
  MeshNode slab(Vector3 at, Vector3 scale) => MeshNode(cube, RenderMaterial())
    ..setPosition(at.x, at.y, at.z)
    ..setScale(scale.x, scale.y, scale.z);
  final camera = CameraNode()
    ..setPosition(0.0, 2.5, 3.0)
    ..lookAt(Vector3(0.0, 0.0, -0.5));
  final scene = Scene()
    ..add(slab(Vector3(0.0, -0.05, 0.0), Vector3(8.0, 0.1, 8.0)))
    ..add(slab(Vector3(0.0, 1.0, -1.0), Vector3(8.0, 2.0, 0.2)))
    ..add(camera);
  final probe = _AoProbe(device);
  (Renderer.create(device: device)..renderSteps.addNode(probe)).render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: RenderSettings(
      ambientOcclusion: AmbientOcclusionSettings(
        enabled: true,
        radius: radius,
        method: AmbientOcclusionMethod.gtao,
        depthMips: mips,
      ),
    ),
  );
  return probe.last!;
}

/// How far apart two occlusion buffers are, summed over every texel.
double _apart(Float32List a, Float32List b) {
  var sum = 0.0;
  for (var i = 0; i < a.length; i += 4) {
    sum += (a[i] - b[i]).abs();
  }
  return sum;
}

void main() {
  test('off by default, and read by the horizon method only', () {
    expect(const AmbientOcclusionSettings().depthMips, isFalse);
  });

  test('taps within four pixels read the full buffer, chain or none', () {
    // A radius this small keeps every tap of the horizon search near.
    expect(
      _occlusion(mips: true, radius: 0.05),
      _occlusion(mips: false, radius: 0.05),
    );
  });

  test('far taps read the chain, and the picture stays the same picture', () {
    // Mutation: leave `forward.w` at nought, and the two buffers are one.
    // Measured 0.14 apart over the buffer when written: a smooth floor and
    // wall have nearly the same nearest depth in a patch as at its middle.
    final full = _occlusion(mips: false);
    final chained = _occlusion(mips: true);
    expect(_apart(full, chained), greaterThan(0.05));
    double darkest(Float32List ao) {
      var least = 1.0;
      for (var i = 0; i < ao.length; i += 4) {
        if (ao[i] < least) least = ao[i];
      }
      return least;
    }

    expect(darkest(chained), closeTo(darkest(full), 0.1));
  });
}
