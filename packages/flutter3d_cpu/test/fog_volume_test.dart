/// A box or a sphere of fog of its own, marched with the air: thicker and
/// tinted inside it, untouched outside, and nothing at all until one is
/// placed — `F15`.
///
///     dart test test/fog_volume_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 48;

/// A green unlit wall twenty metres off, seen head on, with [volumes] in
/// front of it, through [fog]: the frame as it comes out, rgba a pixel.
Float32List _frame(
  List<FogVolumeNode> volumes, {
  VolumetricFogSettings fog = const VolumetricFogSettings(
    enabled: true,
    density: 0.0,
    steps: 48,
    distance: 12.0,
    ambient: LinearColor(3.0, 3.0, 3.0),
  ),
  void Function(FrameResult)? onResult,
}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode();
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(80, 80, 0.1)).build(),
        ),
        RenderMaterial(
          lighting: LightingModel.unlit,
          baseColor: LinearColor.fromSrgb(0.0, 0.8, 0.0, 1.0),
        ),
      )..setPosition(0.0, 0.0, -20.0),
    )
    ..add(camera);
  volumes.forEach(scene.add);
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: RenderSettings(
      tonemap: false,
      bloom: const BloomSettings(enabled: false),
      volumetricFog: fog,
    ),
  );
  onResult?.call(result);
  return device.readHdrPixels(result.frame);
}

/// The pixel at ([x], [y]) of [frame].
Vector3 _at(Float32List frame, int x, int y) {
  final i = (y * _size + x) * 4;
  return Vector3(frame[i], frame[i + 1], frame[i + 2]);
}

/// A box filling the left of the view from five to seven metres out, red,
/// thick enough to hide most of the wall behind it.
FogVolumeNode _leftBox({
  double density = 1.5,
  LinearColor color = const LinearColor(1.0, 0.1, 0.1),
}) => FogVolumeNode(density: density, color: color, edge: 0.0)
  ..setPosition(-5.0, 0.0, -6.0)
  ..setScale(10.0, 20.0, 2.0);

void main() {
  final bare = _frame(const <FogVolumeNode>[]);
  final unfogged = _frame(
    const <FogVolumeNode>[],
    fog: const VolumetricFogSettings(),
  );

  test('with no volume placed and no density of its own, the air draws '
      'nothing', () {
    // Mutation: run the march whenever the fog is enabled, and a scene that
    // asked for no fog at all is drawn through a march of empty air.
    expect(bare, unfogged);
  });

  test('a box thickens and tints the air inside it, and leaves the rest '
      'alone', () {
    // Mutation: drop the volumes from the march (`volumes` left at nought),
    // and the wall shows through the box as though it were not there.
    final frame = _frame(<FogVolumeNode>[_leftBox()]);
    final inside = _at(frame, _size ~/ 4, _size ~/ 2);
    final outside = _at(frame, 3 * _size ~/ 4, _size ~/ 2);
    final wall = _at(bare, _size ~/ 4, _size ~/ 2);
    expect(inside.y, lessThan(wall.y * 0.6), reason: 'the wall is dimmed');
    expect(inside.x, greaterThan(inside.z + 0.1), reason: 'and seen red');
    expect(outside.x, closeTo(_at(bare, 3 * _size ~/ 4, _size ~/ 2).x, 1e-6));
    expect(outside.y, closeTo(_at(bare, 3 * _size ~/ 4, _size ~/ 2).y, 1e-6));
  });

  test('its colour is its own, not the air\'s', () {
    // Mutation: tint a volume's light by the air's albedo, and a blue cloud
    // in white air comes out white.
    final blue = _at(
      _frame(<FogVolumeNode>[
        _leftBox(color: const LinearColor(0.1, 0.1, 1.0)),
      ]),
      _size ~/ 4,
      _size ~/ 2,
    );
    expect(blue.z, greaterThan(blue.x + 0.1));
  });

  test('a sphere fogs its middle and not the corners of its box', () {
    // Mutation: read every volume as a box, and the sphere's corners fog.
    final sphere =
        FogVolumeNode(shape: FogVolumeShape.sphere, density: 3.0, edge: 0.0)
          ..setPosition(0.0, 0.0, -6.0)
          ..setScale(4.0, 4.0, 4.0);
    final box = FogVolumeNode(density: 3.0, edge: 0.0)
      ..setPosition(0.0, 0.0, -6.0)
      ..setScale(4.0, 4.0, 4.0);
    final round = _frame(<FogVolumeNode>[sphere]);
    final square = _frame(<FogVolumeNode>[box]);
    // White fog over a wall with no red in it: red is the fog's alone.
    const middle = _size ~/ 2;
    expect(_at(bare, middle, middle).x, closeTo(0.0, 0.01));
    expect(_at(round, middle, middle).x, greaterThan(0.2));
    // A corner of the square the box covers on screen, outside the circle.
    const corner = 2;
    expect(
      _at(square, corner, corner).x,
      greaterThan(0.2),
      reason: 'the box covers its corner',
    );
    expect(
      _at(round, corner, corner).y,
      closeTo(_at(bare, corner, corner).y, 1e-6),
      reason: 'the sphere does not',
    );
    expect(_at(round, corner, corner).x, closeTo(0.0, 0.01));
  });

  test('a hidden volume, or one with no density, is not drawn', () {
    final hidden = _leftBox()..isVisible = false;
    expect(_frame(<FogVolumeNode>[hidden]), bare);
    expect(_frame(<FogVolumeNode>[_leftBox(density: 0.0)]), bare);
  });

  test('volumes past the eight a frame marches are reported, not hidden', () {
    // Mutation: stop counting at the eighth, as the writer used to, and the
    // frame says nothing about the two left out.
    FrameResult? heard;
    final eight = <FogVolumeNode>[
      for (var i = 0; i < FogVolumeNode.maxDrawn; i++) _leftBox(),
    ];
    _frame(eight, onResult: (r) => heard = r);
    expect(heard!.overflows, isEmpty);
    // A hidden one past them does not draw, so it overflows nothing.
    _frame(<FogVolumeNode>[
      ...eight,
      _leftBox(),
      _leftBox(),
      _leftBox()..isVisible = false,
    ], onResult: (r) => heard = r);
    expect(
      heard!.overflowOf(ResourceOverflow.fogVolumes),
      const ResourceOverflow(
        resource: ResourceOverflow.fogVolumes,
        capacity: FogVolumeNode.maxDrawn,
        dropped: 2,
      ),
    );
  });

  test('the scene keeps its volumes as they are attached and removed', () {
    final scene = Scene();
    final volume = FogVolumeNode();
    scene.add(volume);
    expect(scene.fogVolumes, <FogVolumeNode>[volume]);
    scene.remove(volume);
    expect(scene.fogVolumes, isEmpty);
    expect(FogVolumeShape.byName('sphere'), FogVolumeShape.sphere);
    expect(FogVolumeShape.byName('cone'), isNull);
  });
}
