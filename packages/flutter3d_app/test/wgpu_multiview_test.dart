/// A stereo pair drawn in one multiview pass on wgpu, against the same pair
/// drawn a viewport at a time, and every engine vertex stage wrapped to
/// place a multiview pass's views.
///
///     flutter test test/wgpu_multiview_test.dart
///
/// **Two builds, two answers.** Over the released wgpu-native the device
/// has no multiview: the frame says so and draws a viewport at a time. An
/// application built with the `multiview` user define of `flutter3d_wgpu`
/// links wgpu-native that can be told the views, and on Metal, Vulkan or
/// Direct3D 12 that draws two the pair comes from one pass and must match
/// the pair drawn apart. A machine with no adapter skips with the reason.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show xrDevices;
import 'package:flutter3d_app/src/wgpu_engine_stages.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart' show compareFrames;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:flutter_test/flutter_test.dart';

const int _eye = 48;

Projection _projection({required bool left}) => OffAxisProjection(
  tanLeft: left ? -1.19 : -1.0,
  tanRight: left ? 1.0 : 1.19,
  tanDown: -1.19,
  tanUp: 1.19,
  near: 0.1,
  far: 100.0,
);

/// Unlit boxes near and far, and a floor, uploaded to [uploads]; two eyes
/// 64 mm apart.
({Scene scene, List<CameraView> views}) _world(GraphicsDevice uploads) {
  final scene = Scene();
  void box(Vector3 at, Vector3 size, LinearColor color) => scene.add(
    MeshNode(
      DeviceMesh.upload(uploads, CuboidShape(size: size).build()),
      RenderMaterial(baseColor: color, lighting: LightingModel.unlit),
    )..setPosition(at.x, at.y, at.z),
  );
  box(
    Vector3(-0.25, 0.0, -0.9),
    Vector3.all(0.3),
    LinearColor.fromSrgb(1.0, 0.2, 0.2),
  );
  box(
    Vector3(0.4, -0.1, -2.2),
    Vector3.all(0.6),
    LinearColor.fromSrgb(0.2, 1.0, 0.3),
  );
  box(
    Vector3(0.0, -1.2, -3.0),
    Vector3(8.0, 0.2, 8.0),
    LinearColor.fromSrgb(0.7, 0.7, 0.7),
  );
  final left = scene.add(CameraNode(projection: _projection(left: true)))
    ..setPosition(-0.032, 0.0, 0.0);
  final right = scene.add(CameraNode(projection: _projection(left: false)))
    ..setPosition(0.032, 0.0, 0.0);
  final black = LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0);
  return (
    scene: scene,
    views: <CameraView>[
      CameraView(
        camera: left,
        viewportFraction: const ViewportRect(0.0, 0.0, 0.5, 1.0),
        clearColor: black,
      ),
      CameraView(
        camera: right,
        viewportFraction: const ViewportRect(0.5, 0.0, 0.5, 1.0),
        clearColor: black,
      ),
    ],
  );
}

/// The pair on [device], with `RenderSettings.multiview` [asked] or not.
Future<({Uint8List pixels, FrameResult result})> _draw(
  GraphicsDevice device, {
  required bool asked,
}) async {
  final world = _world(device);
  final renderer = Renderer.create(device: device);
  final result = renderer.render(
    width: _eye * 2,
    height: _eye,
    scene: world.scene,
    views: world.views,
    settings: RenderSettings(tonemap: false, multiview: asked).forStereo(),
  );
  final bytes = await device.readback(result.frame);
  return (pixels: bytes.buffer.asUint8List(), result: result);
}

/// One half of a pair, as a frame of its own.
Uint8List _half(Uint8List pair, {required bool left}) {
  final out = Uint8List(_eye * _eye * 4);
  const row = _eye * 4;
  for (var y = 0; y < _eye; y++) {
    out.setRange(y * row, (y + 1) * row, pair, y * row * 2 + (left ? 0 : row));
  }
  return out;
}

/// How many pixels of [a] and [b], one eye each, differ by more than a
/// rounding where [b] is off an edge: the same as its four neighbours.
int _offEdge(Uint8List a, Uint8List b) {
  bool same(int i, int j) =>
      b[i] == b[j] && b[i + 1] == b[j + 1] && b[i + 2] == b[j + 2];
  var differing = 0;
  for (var y = 1; y < _eye - 1; y++) {
    for (var x = 1; x < _eye - 1; x++) {
      final i = (y * _eye + x) * 4;
      final edge =
          !same(i, i - 4) ||
          !same(i, i + 4) ||
          !same(i, i - _eye * 4) ||
          !same(i, i + _eye * 4);
      if (edge) continue;
      for (var c = 0; c < 3; c++) {
        if ((a[i + c] - b[i + c]).abs() > 8) {
          differing++;
          break;
        }
      }
    }
  }
  return differing;
}

void main() {
  test('every engine vertex stage can place a multiview pass\'s views', () {
    // Mutation: a rewrite that cannot find a stage's position member, or
    // its entry point, throws here for that stage.
    final stages = wgpuEngineStages.vertex;
    expect(stages, isNotEmpty);
    for (final MapEntry(key: name, value: stage) in stages.entries) {
      final wrapped = withWgslViewTransforms(stage.wgsl, 2);
      expect(wrapped, contains('@builtin(view_index)'), reason: name);
      expect(
        RegExp(r'fn f3d_stage_main\([^)]*@').hasMatch(wrapped),
        isFalse,
        reason: '$name: the renamed stage keeps no parameter attribute',
      );
    }
  });

  test('a pair on wgpu is one multiview pass where the build has it, and '
      'the pair drawn apart', () async {
    final GraphicsDevice device;
    try {
      device = await WgpuDrawing.open(
        request: const DeviceRequest(width: _eye * 2, height: _eye),
        stages: wgpuEngineStages,
      );
    } on DeviceUnavailableException catch (refused) {
      markTestSkipped('no wgpu adapter here: ${refused.message}');
      return;
    }
    try {
      final one = await _draw(device, asked: true);
      if (!device.features.has(DeviceFeature.multiview)) {
        // The released wgpu-native: the frame says why, and draws apart.
        expect(device.limits.maxMultiviewViews, 0);
        expect(one.result.multiviewViews, 0);
        expect(one.result.multiviewDeclined, contains('no multiview'));
        markTestSkipped(
          'this build links the released wgpu-native, without multiview '
          '(the `multiview` user define of flutter3d_wgpu builds it)',
        );
        return;
      }
      final apart = await _draw(device, asked: false);
      // Mutation: drop the view mask from the pass or the pipeline, or the
      // transforms from the wrapped stage, and the right eye is the left
      // eye's picture or nothing at all.
      expect(one.result.multiviewDeclined, isNull);
      expect(one.result.multiviewViews, 2);
      expect(device.limits.maxMultiviewViews, greaterThanOrEqualTo(2));
      // Where the adapter has no multisampled array textures (wgpu on
      // Metal), the one pass draws a sample a pixel and says so, while the
      // pair drawn apart is multisampled: their edges differ by design, so
      // only the pixels off an edge of the pair drawn apart are compared.
      final multisampled = device.features.has(
        DeviceFeature.multiviewMultisample,
      );
      if (!multisampled) {
        expect(
          one.result.antiAliasing.msaaDeclined,
          contains('cannot multisample'),
        );
      }
      for (final left in <bool>[true, false]) {
        final a = _half(one.pixels, left: left);
        final b = _half(apart.pixels, left: left);
        final difference = compareFrames(a, b);
        // The second eye goes through a product of matrices instead of
        // its own: a pixel on an edge may round the other way.
        expect(
          multisampled ? difference.differing : _offEdge(a, b),
          lessThan(_eye * _eye ~/ 100),
          reason: 'left: $left, multisampled: $multisampled, $difference',
        );
      }
      final eyes = compareFrames(
        _half(one.pixels, left: true),
        _half(one.pixels, left: false),
      );
      expect(eyes.differing, greaterThan(_eye * _eye ~/ 50));
      expect(apart.result.drawCalls - one.result.drawCalls, 3);
    } finally {
      device.dispose();
    }
  });

  test(
    'a headset\'s registry tries wgpu first, and only for multiview',
    () async {
      // Mutation: register wgpu without requiring multiview, and a build over
      // the released wgpu-native draws a headset's eyes on wgpu a pass each
      // instead of on the platform's own device.
      final issues = <String>[];
      final GraphicsDevice device;
      try {
        device = await xrDevices().open(
          width: 8,
          height: 8,
          onIssue: (Issue issue) => issues.add(issue.message),
        );
      } on DeviceUnavailableException catch (refused) {
        markTestSkipped('no backend starts here: ${refused.message}');
        return;
      }
      try {
        if (device.backendId == BackendId.wgpu) {
          expect(device.features.has(DeviceFeature.multiview), isTrue);
        } else {
          expect(
            issues.first,
            anyOf(contains('no multiview'), contains('no wgpu')),
            reason: 'wgpu is the first backend tried: $issues',
          );
        }
      } finally {
        device.dispose();
      }
    },
  );
}
