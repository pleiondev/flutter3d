/// Screen-space reflections a product page can tune: faded with depth, glossy
/// on a satin floor, and three views that say why a reflection is there.
///
///     dart test test/reflections_controls_test.dart
///
/// A red cube stands on a floor seen from three and a half metres. Each test
/// reads the colour the reflections pass wrote, before the composite.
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

/// The frame of a floor of [roughness] under a red cube, with [reflections].
Float32List _render(ReflectionSettings reflections, {double roughness = 0.02}) {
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
    RenderMaterial(
      baseColor: LinearColor(0.05, 0.05, 0.06),
      roughness: roughness,
    ),
  )..setPosition(0.0, -0.2, 0.0);
  // Two unlit cubes side by side, red and green, so a blur shows as the two
  // colours mixed where they meet.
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
        reflections: reflections,
      ),
    );
  return probe.last!;
}

const ReflectionSettings _on = ReflectionSettings(
  enabled: true,
  steps: 48,
  thickness: 0.15,
  intensity: 1.0,
);

/// The red of every pixel.
List<double> _red(Float32List frame) => <double>[
  for (var i = 0; i < frame.length; i += 4) frame[i],
];

/// How many pixels have red and green together above [floor].
int _lit(Float32List frame, {double floor = 0.01}) => <int>[
  for (var i = 0; i < frame.length; i += 4)
    if (frame[i] + frame[i + 1] > floor) i,
].length;

/// The share of the reflection's pixels where the red cube and the green one
/// are mixed: neither colour less than a fifth of the other.
double _mixed(Float32List frame) {
  var lit = 0;
  var mixed = 0;
  for (var i = 0; i < frame.length; i += 4) {
    final r = frame[i];
    final g = frame[i + 1];
    if (r + g <= 0.01) continue;
    lit++;
    final low = r < g ? r : g;
    final high = r < g ? g : r;
    if (low > high * 0.2) mixed++;
  }
  return mixed / lit;
}

void main() {
  group('the debug views', () {
    test('the confidence view shows the trusted hits in grey', () {
      final picture = _render(
        _on.copyWith(debugView: ReflectionDebugView.reflection),
      );
      final confidence = _render(
        _on.copyWith(debugView: ReflectionDebugView.confidence),
      );
      expect(
        _lit(picture),
        greaterThan(100),
        reason: 'the march found nothing',
      );
      // Grey: red, green and blue the same, and nought to one.
      for (var i = 0; i < confidence.length; i += 4) {
        expect(confidence[i + 1], confidence[i]);
        expect(confidence[i + 2], confidence[i]);
        expect(confidence[i], inInclusiveRange(0.0, 1.0));
      }
      // Wherever the reflection put red, some of the hit was trusted, and
      // the bright ones are near one: a polished floor, a short ray.
      var agree = 0;
      for (var i = 0; i < picture.length; i += 4) {
        if (picture[i] + picture[i + 1] > 0.01 && confidence[i] > 0.0) agree++;
      }
      expect(agree, _lit(picture));
      expect(confidence.reduce((a, b) => a > b ? a : b), greaterThan(0.5));
    });

    test('the distance view is the share of the reach the ray went', () {
      final confidence = _render(
        _on.copyWith(debugView: ReflectionDebugView.confidence),
      );
      final distance = _render(
        _on.copyWith(debugView: ReflectionDebugView.distance),
      );
      var hits = 0;
      for (var i = 0; i < distance.length; i += 4) {
        expect(distance[i], inInclusiveRange(0.0, 1.0));
        if (confidence[i] > 0.0) {
          hits++;
          expect(distance[i], greaterThan(0.0));
        }
      }
      expect(hits, greaterThan(100));
    });

    test(
      'the hit-point view is red and green in the picture, where it hit',
      () {
        final points = _render(
          _on.copyWith(debugView: ReflectionDebugView.hitPoint),
        );
        final picture = _render(
          _on.copyWith(debugView: ReflectionDebugView.reflection),
        );
        var found = 0;
        for (var i = 0; i < points.length; i += 4) {
          expect(points[i + 2], 0.0);
          expect(points[i], inInclusiveRange(0.0, 1.0));
          expect(points[i + 1], inInclusiveRange(0.0, 1.0));
          if (points[i] + points[i + 1] > 0.0) found++;
        }
        // Every pixel that reflected something read the picture somewhere.
        expect(found, greaterThanOrEqualTo(_lit(picture)));
        expect(found, greaterThan(100));
      },
    );

    test('the steps view is grey and a ray that hits early takes few', () {
      final taken = _render(_on.copyWith(debugView: ReflectionDebugView.steps));
      var most = 0.0;
      for (var i = 0; i < taken.length; i += 4) {
        expect(taken[i + 1], taken[i]);
        expect(taken[i + 2], taken[i]);
        expect(taken[i], inInclusiveRange(0.0, 1.0));
        if (taken[i] > most) most = taken[i];
      }
      // A ray that ran out of steps reads one; the floor under the cubes has
      // both kinds in the frame.
      expect(most, closeTo(1.0, 1e-6));
      expect(taken.where((v) => v > 0.0 && v < 0.5).length, greaterThan(0));
    });

    test('the polish view is the window the roughness leaves open', () {
      final mirror = _render(
        _on.copyWith(debugView: ReflectionDebugView.polish),
      );
      final stone = _render(
        _on.copyWith(debugView: ReflectionDebugView.polish),
        roughness: 0.6,
      );
      double top(Float32List f) =>
          <double>[for (var i = 0; i < f.length; i += 4) f[i]]
              .reduce((a, b) => a > b ? a : b);
      expect(top(mirror), closeTo(1.0, 1e-6));
      expect(top(stone), 0.0);
    });

    test('six views name what the pass did, and the picture is none', () {
      expect(ReflectionDebugView.values.map((v) => v.name), <String>[
        'none',
        'reflection',
        'confidence',
        'distance',
        'hitPoint',
        'steps',
        'polish',
      ]);
      for (final view in ReflectionDebugView.values) {
        expect(ReflectionDebugView.byName(view.name), same(view));
      }
    });

    test('a march of two hundred steps reaches what sixty-four cannot', () {
      const short = ReflectionSettings(
        enabled: true,
        steps: 64,
        stride: 0.03,
        thickness: 0.15,
        intensity: 1.0,
        debugView: ReflectionDebugView.reflection,
      );
      final near = _lit(_render(short));
      final far = _lit(_render(short.copyWith(steps: 200)));
      expect(far, greaterThan(near));
    });

    test('debugOnly is the reflection view', () {
      expect(
        _render(_on.copyWith(debugOnly: true)),
        _render(_on.copyWith(debugView: ReflectionDebugView.reflection)),
      );
    });
  });

  group('the fade with depth', () {
    test('a fade ending nearer than the floor takes every reflection out', () {
      // The floor under the cube is three to five metres off.
      final faded = _render(
        _on.copyWith(
          debugView: ReflectionDebugView.reflection,
          fadeStart: 0.5,
          fadeEnd: 1.0,
        ),
      );
      expect(_lit(faded), 0);
    });

    test('a fade across the floor thins the far reflection first', () {
      final whole = _render(
        _on.copyWith(debugView: ReflectionDebugView.confidence),
      );
      final faded = _render(
        _on.copyWith(
          debugView: ReflectionDebugView.confidence,
          fadeStart: 2.0,
          fadeEnd: 4.5,
        ),
      );
      final sumWhole = _red(whole).fold(0.0, (a, b) => a + b);
      final sumFaded = _red(faded).fold(0.0, (a, b) => a + b);
      expect(sumFaded, lessThan(sumWhole * 0.9));
      expect(sumFaded, greaterThan(0.0));
      // Never more trusted than without the fade.
      for (var i = 0; i < whole.length; i += 4) {
        expect(faded[i], lessThanOrEqualTo(whole[i] + 1e-6));
      }
    });

    test('a fade that ends before it starts is no fade', () {
      expect(_render(_on.copyWith(fadeStart: 4.0, fadeEnd: 2.0)), _render(_on));
    });
  });

  group('glossy reflections', () {
    test('a satin floor reflects only when the reflection is glossy', () {
      const satin = 0.4;
      final sharp = _render(
        _on.copyWith(debugView: ReflectionDebugView.reflection),
        roughness: satin,
      );
      final glossy = _render(
        _on.copyWith(
          debugView: ReflectionDebugView.reflection,
          glossyRoughness: 0.6,
        ),
        roughness: satin,
      );
      expect(_lit(sharp), 0, reason: 'the sharp window ends at 0.25');
      expect(_lit(glossy), greaterThan(50));
    });

    test('the glossy reflection is softer than a mirror', () {
      // A mirror floor against a satin one read through the lobe: in the
      // mirror the two cubes meet along a line a texel wide, and the lobe
      // mixes them over a band.
      final mirror = _render(
        _on.copyWith(debugView: ReflectionDebugView.reflection),
      );
      final satin = _render(
        _on.copyWith(
          debugView: ReflectionDebugView.reflection,
          glossyRoughness: 0.7,
        ),
        roughness: 0.45,
      );
      // ignore: avoid_print
      print('mixed: mirror ${_mixed(mirror)}, satin ${_mixed(satin)}');
      expect(_mixed(mirror), lessThan(0.05));
      expect(_mixed(satin), greaterThan(0.1));
    });
  });
}
