/// `LightingModel.shadowCatcher` on the software rasteriser: a floor that
/// shows the shadow on it and nothing else.
///
///     dart test test/shadow_catcher_test.dart
///
/// **A box held over a catcher under the sun, against a grey page.** With no
/// box the catcher must vanish: every pixel is the clear colour. With the
/// box, the pixels in its shadow darken and the rest stay the page, which a
/// lit floor of any colour could not do.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 64;
const int _height = 48;

const LinearColor _page = LinearColor(0.5, 0.5, 0.5, 1.0);

/// The frame of a catcher with the box over it when [box] says, the shadow
/// [opacity] strong.
Future<Uint8List> _frame({required bool box, double opacity = 1.0}) async {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final sun = LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
    ..lookAt(Vector3(-0.3, -1.0, -0.2));
  final catcher = MeshNode(
    DeviceMesh.upload(device, const PlaneShape(width: 8, depth: 8).build()),
    RenderMaterial(
      lighting: LightingModel.shadowCatcher,
      baseColor: LinearColor(0.0, 0.0, 0.0, opacity),
    )..alphaMode = MaterialAlphaMode.blend,
    name: 'catcher',
  )..shadowCasting = ShadowCastingMode.off;
  final camera = CameraNode()
    ..setPosition(0.0, 7.0, -0.01)
    ..lookAt(Vector3.zero());
  final scene = Scene()
    ..add(catcher)
    ..add(sun)
    ..add(camera);
  if (box) {
    // Unlit and as grey as the page, so where it covers the floor from
    // above it reads as the page too; only its shadow is to the side.
    scene.add(
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(1.2, 0.2, 1.2)).build(),
        ),
        RenderMaterial(lighting: LightingModel.unlit, baseColor: _page),
        name: 'box',
      )..setPosition(0.0, 1.5, 0.0),
    );
  }
  final frame = Renderer.create(device: device).render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera, clearColor: _page)],
    settings: const RenderSettings(
      bloom: BloomSettings(enabled: false),
      look: LookSettings(dither: 0.0),
    ),
  );
  return (await device.readback(frame.frame)).buffer.asUint8List();
}

/// The pixels whose green is more than [by] below the page's in [frame].
int _darker(Uint8List frame, int page, {int by = 12}) => <int>[
  for (var p = 0; p < _width * _height; p++)
    if (page - frame[p * 4 + 1] > by) p,
].length;

void main() {
  test('with nothing casting on it, the catcher is not there', () async {
    // Mutation: write `s.albedo` at the material's own alpha in
    // `ShadowCatcherShader`, ignoring the shadow. The black floor then
    // covers the page.
    final frame = await _frame(box: false);
    final page = frame[1];
    for (var p = 0; p < _width * _height; p++) {
      expect(frame[p * 4 + 1], closeTo(page, 2), reason: 'pixel $p');
    }
  });

  test('a shadow on it darkens the page there and nowhere else', () async {
    final empty = await _frame(box: false);
    final page = empty[1];
    final shadowed = await _frame(box: true);
    final dark = _darker(shadowed, page);
    // The box's shadow: a patch of the frame, not the whole floor.
    expect(dark, greaterThan(20));
    expect(dark, lessThan(_width * _height ~/ 3));
    // Deep where every light is blocked: the sun is the only light.
    var deepest = 255;
    for (var p = 0; p < _width * _height; p++) {
      if (shadowed[p * 4 + 1] < deepest) deepest = shadowed[p * 4 + 1];
    }
    expect(deepest, lessThan(page ~/ 4));
  });

  test('opacity is how dark a full shadow is', () async {
    final page = (await _frame(box: false))[1];
    final full = await _frame(box: true);
    final half = await _frame(box: true, opacity: 0.5);
    int deepest(Uint8List f) {
      var d = 255;
      for (var p = 0; p < _width * _height; p++) {
        if (f[p * 4 + 1] < d) d = f[p * 4 + 1];
      }
      return d;
    }

    expect(deepest(half), greaterThan(deepest(full) + 20));
    expect(deepest(half), lessThan(page - 20));
  });
}
