/// `RenderSettings.edges`: a mesh's creases and rims inked over the shaded
/// scene, off by default, from the geometry rather than from the picture.
///
///     dart test test/feature_edges_test.dart
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show DeviceFeature, GraphicsDevice;
import 'package:flutter3d_hardware/testing.dart' show MaskedDevice;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 64;

final class _SceneProbe extends RenderNode {
  _SceneProbe(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'scene probe';

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    final scene = frame.resources.texture(FrameResourceIds.hdrColor);
    last = _device.readHdrPixels(scene);
    frame.resources.provide(FrameResourceIds.hdrColor, scene);
  }
}

/// A unit cube turned 45 degrees about y, unlit white, so the crease between
/// its two visible faces runs down the middle of the frame.
///
/// [withoutDepthBias] draws through a device that has no depth bias to set,
/// as Impeller has none; [from] puts the camera elsewhere.
final class _Stage {
  _Stage({bool withoutDepthBias = false, Vector3? from}) {
    device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final GraphicsDevice drawing = withoutDepthBias
        ? MaskedDevice(
            device,
            disabledFeatures: const <DeviceFeature>{DeviceFeature.depthBias},
          )
        : device;
    camera = CameraNode()
      ..setPosition(from?.x ?? 0.0, from?.y ?? 0.0, from?.z ?? 4.0)
      ..lookAt(Vector3.zero());
    cube = MeshNode(
      DeviceMesh.upload(drawing, CuboidShape().build()),
      RenderMaterial(lighting: LightingModel.unlit),
    )..setRotation(Quaternion.axisAngle(Vector3(0, 1, 0), math.pi / 4));
    scene = Scene()
      ..add(camera)
      ..add(cube);
    probe = _SceneProbe(device);
    renderer = Renderer.create(device: drawing)..renderSteps.addNode(probe);
  }

  late final CpuDevice device;
  late final CameraNode camera;
  late final MeshNode cube;
  late final Scene scene;
  late final _SceneProbe probe;
  late final Renderer renderer;

  Float32List draw([
    EdgeSettings edges = const EdgeSettings(),
    bool reversedDepth = true,
  ]) {
    renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: RenderSettings(
        bloom: const BloomSettings(enabled: false),
        tonemap: false,
        edges: edges,
        reversedDepth: reversedDepth,
      ),
    );
    return Float32List.fromList(probe.last!);
  }
}

/// The brightness at [x], [y]: the sum of red, green and blue.
double _at(Float32List frame, int x, int y) {
  final i = (y * _size + x) * 4;
  return frame[i] + frame[i + 1] + frame[i + 2];
}

/// How many pixels of row [y] are bright.
int _bright(Float32List frame, int y) => <int>[
  for (var x = 0; x < _size; x++)
    if (_at(frame, x, y) > 1.5) x,
].length;

const EdgeSettings _on = EdgeSettings(enabled: true, width: 3);

void main() {
  test('off by default: the frame is the frame without them', () {
    final stage = _Stage();
    expect(const RenderSettings().edges.enabled, isFalse);
    final plain = stage.draw();
    expect(stage.draw(const EdgeSettings(width: 5)), plain);
  });

  test('the crease between two faces is inked, the faces either side are '
      'not', () {
    final stage = _Stage();
    const middle = _size ~/ 2;
    final plain = stage.draw();
    expect(_at(plain, middle, middle), greaterThan(2.5));
    // Mutation: hand the scene pass no edges — the crease stays white.
    final inked = stage.draw(_on);
    expect(_at(inked, middle, middle), lessThan(0.5));
    // A face a few pixels from the crease is still the face.
    expect(_at(inked, middle - 6, middle), greaterThan(2.5));
    expect(_at(inked, middle + 6, middle), greaterThan(2.5));
  });

  test('the width is in pixels and the colour is the settings\' own', () {
    final stage = _Stage();
    const middle = _size ~/ 2;
    final plain = _bright(stage.draw(), middle);
    final thin = plain - _bright(stage.draw(_on), middle);
    final wide = plain - _bright(stage.draw(_on.copyWith(width: 7)), middle);
    expect(thin, greaterThan(0));
    // Mutation: build the line sets at the first width and never write the
    // settings' later one — the wide band is the thin one.
    expect(wide, greaterThan(thin + 3));

    final red = stage.draw(_on.copyWith(color: const LinearColor(1, 0, 0)));
    final i = (middle * _size + middle) * 4;
    expect(red[i], greaterThan(0.9));
    expect(red[i + 1], lessThan(0.1));
  });

  test('the edges follow their mesh when it moves', () {
    final stage = _Stage();
    const middle = _size ~/ 2;
    stage.draw(_on);
    stage.cube.setPosition(0.6, 0.0, 0.0);
    final moved = stage.draw(_on);
    // Mutation: place the edges once and never again — the ink stays in
    // the middle of the frame, now over the cube's left face.
    expect(_at(moved, middle, middle), greaterThan(2.5));
  });

  test('a mesh off the layer mask, or blended, keeps its faces clean', () {
    final stage = _Stage();
    const middle = _size ~/ 2;
    final off = stage.draw(_on.copyWith(layerMask: 2));
    expect(_at(off, middle, middle), greaterThan(2.5));

    stage.cube.tint = const LinearColor(1, 1, 1, 0.99);
    final blended = stage.draw(_on);
    expect(_at(blended, middle, middle), greaterThan(2.0));
  });

  test('the edges ink as much whichever way the depth runs', () {
    // From above and in front, so the cube's nearest corner sits on the near
    // plane a reversed pass fits to the scene.
    // Mutation: bind the edges' depth bias unturned in a reversed pass — the
    // bands are pushed behind the faces they bound. Or let the stage pull a
    // band across the near plane — the bands at the nearest corner are cut
    // away. Either way the reversed frame inks less.
    final from = Vector3(0.0, 2.2, 3.4);
    int inkOf({required bool reversed}) {
      final stage = _Stage(from: from);
      final plain = stage.draw(const EdgeSettings(), reversed);
      final inked = stage.draw(_on, reversed);
      var count = 0;
      for (var y = 0; y < _size; y++) {
        for (var x = 0; x < _size; x++) {
          if ((_at(plain, x, y) - _at(inked, x, y)).abs() > 0.03) count++;
        }
      }
      return count;
    }

    final ordinary = inkOf(reversed: false);
    expect(ordinary, greaterThan(200));
    expect(inkOf(reversed: true), closeTo(ordinary, ordinary * 0.02));
  });

  test('a device with no depth bias draws the edges as one with it does', () {
    // From above, so the top face meets the two side faces at a grazing
    // depth along the silhouette, where a bias decides the band's shape.
    // Mutation: lay the edges over their faces with the device's depth bias
    // again (a depth layer) — the device without one draws them through the
    // order of the draws instead, and the silhouettes come out apart.
    for (final reversed in <bool>[true, false]) {
      final from = Vector3(0.0, 2.2, 3.4);
      final biased = _Stage(from: from).draw(_on, reversed);
      final unbiased = _Stage(
        withoutDepthBias: true,
        from: from,
      ).draw(_on, reversed);
      expect(unbiased, biased, reason: '$reversed');
    }
  });
}
