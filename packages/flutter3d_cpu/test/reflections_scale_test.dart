/// Screen-space reflections marched at a share of the picture's size —
/// `ReflectionSettings.resolutionScale`.
///
///     dart test test/reflections_scale_test.dart
///
/// A red cube and a green one stand on a polished floor. Each test reads the
/// colour the reflections pass wrote, before the composite: at half size the
/// reflection is still there and about as strong, and what it does not
/// touch is the picture to the bit.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 96;
const int _height = 72;

/// Copies the scene colour out as floats just before the frame is presented.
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

/// The scene colour after the reflections pass, and the frame's report.
({Float32List pixels, FrameResult result}) _render(
  ReflectionSettings reflections,
) {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final floor = MeshNode(
    DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(12.0, 0.4, 12.0)).build(),
    ),
    RenderMaterial(baseColor: LinearColor(0.05, 0.05, 0.06), roughness: 0.02),
  )..setPosition(0.0, -0.2, 0.0);
  MeshNode cube(double x, LinearColor colour) => MeshNode(
    DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(0.6, 1.0, 0.6)).build(),
    ),
    RenderMaterial(lighting: LightingModel.unlit, baseColor: colour),
  )..setPosition(x, 0.5, 0.0);
  final camera = CameraNode()
    ..setPosition(0.0, 1.1, -3.6)
    ..lookAt(Vector3(0.0, 0.35, 0.0));
  final scene = Scene()
    ..add(floor)
    ..add(cube(-0.3, LinearColor.fromSrgb(1.0, 0.0, 0.0, 1.0)))
    ..add(cube(0.3, LinearColor.fromSrgb(0.0, 1.0, 0.0, 1.0)))
    ..add(camera)
    ..ambientIntensity = 1.0 * LightNode.legacyUnit;
  final probe = _Probe(device);
  final renderer = Renderer.create(device: device)..renderSteps.addNode(probe);
  final result = renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: RenderSettings(
      tonemap: false,
      bloom: const BloomSettings(enabled: false),
      shadows: const ShadowSettings(enabled: false),
      reflections: reflections,
    ),
  );
  return (pixels: probe.last!, result: result);
}

const ReflectionSettings _on = ReflectionSettings(
  enabled: true,
  steps: 48,
  thickness: 0.15,
  intensity: 1.0,
);

/// The red and green the reflection added over [off], summed.
double _added(Float32List frame, Float32List off) {
  var sum = 0.0;
  for (var i = 0; i < frame.length; i += 4) {
    sum += (frame[i] - off[i]) + (frame[i + 1] - off[i + 1]);
  }
  return sum;
}

void main() {
  final off = _render(const ReflectionSettings()).pixels;
  final full = _render(_on);
  final half = _render(_on.copyWith(resolutionScale: 0.5));

  test('one is the default, and the single draw it always was', () {
    expect(const ReflectionSettings().resolutionScale, 1.0);
    expect(_render(_on.copyWith(resolutionScale: 1.0)).pixels, full.pixels);
  });

  test('at half size the pass is two draws', () {
    int drawsOf(FrameResult result) =>
        result.passes.firstWhere((p) => p.name == 'reflections').drawCalls;
    expect(drawsOf(full.result), 1);
    expect(drawsOf(half.result), 2);
  });

  test('at half size the reflection is there, about as strong', () {
    final fullAdded = _added(full.pixels, off);
    final halfAdded = _added(half.pixels, off);
    expect(fullAdded, greaterThan(1.0), reason: 'the scene reflects');
    expect(halfAdded, closeTo(fullAdded, fullAdded * 0.3));
  });

  test('what the reflection does not touch stays the picture', () {
    // The top rows look over the floor's far edge at nothing: no surface,
    // no change, and the picture there is the picture to the bit, which a
    // pass that drew the whole picture small would blur.
    for (var i = 0; i < _width * 8 * 4; i++) {
      expect(half.pixels[i], off[i], reason: 'texel ${i ~/ 4}');
    }
    // And the cubes themselves, which a smaller whole picture would soften.
    var same = 0;
    var differ = 0;
    for (var i = 0; i < off.length; i += 4) {
      if (full.pixels[i] == off[i] && full.pixels[i + 1] == off[i + 1]) {
        if (half.pixels[i] == off[i] && half.pixels[i + 1] == off[i + 1]) {
          same++;
        } else {
          differ++;
        }
      }
    }
    expect(same, greaterThan(differ * 4), reason: '$same same, $differ not');
  });

  test('the scale is held between a quarter and one', () {
    expect(
      const ReflectionSettings(resolutionScale: 0.1).resolvedResolutionScale,
      ReflectionSettings.minResolutionScale,
    );
    expect(
      const ReflectionSettings(resolutionScale: 3.0).resolvedResolutionScale,
      1.0,
    );
    expect(
      const ReflectionSettings(
        resolutionScale: double.nan,
      ).resolvedResolutionScale,
      1.0,
    );
  });
}
