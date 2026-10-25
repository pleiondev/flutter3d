/// `ProbeBox.blendDistance` — `F1`'s blend volumes: a mesh where two boxes'
/// bands overlap reads both probes, mixed by weight, through the
/// `ProbeBlend` stage.
///
///     dart test test/probe_blend_test.dart
///
/// **Two probes that saw different rooms.** Both stand at the centre of one
/// room, but the second has the blue +Z wall excluded, so where the first
/// saw blue it saw the black beyond. A mirror at the centre faces the blue
/// wall square on. The first probe's box puts the mirror halfway into its
/// band (weight a half), the second's a quarter in (a quarter): the second
/// takes a third of the mix, which rounds to three eighths, so the mirror
/// shows five eighths of the blue it shows with the first probe alone.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 24;

/// Copies the lit scene out as floats before the composite.
final class _Hdr extends RenderNode {
  _Hdr(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'probe blend hdr';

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

/// The blue of the mirror's centre pixel with the first probe's box and,
/// where [second] is given, the second probe's box beside it; and the
/// renderer's memory report, to count the blended cubes.
(double, MemoryReport) _blue({ProbeBox? second, int frames = 3}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  MeshNode wall(Vector3 size, Vector3 at, LinearColor colour) => MeshNode(
    DeviceMesh.upload(device, CuboidShape(size: size).build()),
    RenderMaterial(lighting: LightingModel.unlit, baseColor: colour),
  )..setPosition(at.x, at.y, at.z);

  final blueWall = wall(
    Vector3(8.0, 8.0, 0.1),
    Vector3(0, 0, 4.05),
    const LinearColor(0, 0, 1),
  );
  final mirror = MeshNode(
    DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(0.6, 0.6, 0.02)).build(),
    ),
    RenderMaterial(baseColor: LinearColor.white, metallic: 1.0, roughness: 0.0),
  );
  final first = ReflectionProbeNode(
    faceSize: 8,
    levels: 2,
    name: 'first',
    box: ProbeBox(size: Vector3.all(8.0), blendDistance: 8.0),
  )..excluded.add(mirror);
  final scene = Scene()
    ..add(blueWall)
    ..add(mirror)
    ..add(first)
    ..defaultLightWhenUnlit = false;
  if (second != null) {
    scene.add(
      ReflectionProbeNode(faceSize: 8, levels: 2, name: 'second', box: second)
        ..excluded.addAll(<MeshNode>[mirror, blueWall]),
    );
  }
  final camera = CameraNode()
    ..setPosition(0.0, 0.0, 1.5)
    ..lookAt(Vector3.zero());
  scene.add(camera);
  final hdr = _Hdr(device);
  final renderer = Renderer.create(device: device)..renderSteps.addNode(hdr);
  for (var frame = 0; frame < frames; frame++) {
    renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: RenderSettings(
        tonemap: false,
        bloom: const BloomSettings(enabled: false),
        shadows: const ShadowSettings(enabled: false),
      ),
    );
  }
  final pixels = hdr.last!;
  final at = ((_size ~/ 2) * _size + _size ~/ 2) * 4;
  return (pixels[at + 2], renderer.memoryReport());
}

int _blends(MemoryReport report) =>
    report.entries.where((e) => e.label.contains(' blend ')).length;

void main() {
  test('alone, the first probe shows the blue wall', () {
    final (blue, report) = _blue();
    expect(blue, greaterThan(0.2));
    expect(_blends(report), 0);
  });

  test('in two bands, the mirror shows the two probes mixed', () {
    final (alone, _) = _blue();
    final (mixed, report) = _blue(
      second: ProbeBox(size: Vector3.all(8.0), blendDistance: 16.0),
    );
    // Mutation: skip `_blendProbes` (or bind the first probe where a blend
    // was made): the mirror shows the first probe's blue whole.
    expect(mixed, closeTo(alone * 5.0 / 8.0, alone * 0.05));
    expect(_blends(report), 1);
  });

  test('a box that holds the mirror fully takes it alone', () {
    final (alone, _) = _blue();
    // The second box with no band holds the mirror at weight one and is
    // the larger weight: it leads, and there is no mix.
    final (taken, report) = _blue(second: ProbeBox(size: Vector3.all(8.0)));
    expect(taken, lessThan(alone * 0.05));
    expect(_blends(report), 0);
  });
}
