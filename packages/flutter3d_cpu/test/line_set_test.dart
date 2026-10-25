/// `LineSetNode`: separate segments and points widened by `PolylineVertex`,
/// in pixels or metres, coloured per point, and written in place.
///
///     dart test test/line_set_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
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

final class _Stage {
  _Stage() {
    device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    camera = CameraNode()
      ..setPosition(0.0, 0.0, 5.0)
      ..lookAt(Vector3.zero());
    scene = Scene()..add(camera);
    probe = _SceneProbe(device);
    renderer = Renderer.create(device: device)..renderSteps.addNode(probe);
  }

  late final CpuDevice device;
  late final CameraNode camera;
  late final Scene scene;
  late final _SceneProbe probe;
  late final Renderer renderer;

  Float32List draw() {
    renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: const RenderSettings(
        bloom: BloomSettings(enabled: false),
        tonemap: false,
      ),
    );
    return probe.last!;
  }
}

Vector4 _at(Float32List frame, int x, int y) {
  final i = (y * _size + x) * 4;
  return Vector4(frame[i], frame[i + 1], frame[i + 2], frame[i + 3]);
}

bool _lit(Float32List frame, int x, int y) {
  final p = _at(frame, x, y);
  return p.x + p.y + p.z > 0.5;
}

/// How many rows of column [x] are lit.
int _rows(Float32List frame, int x) => <int>[
  for (var y = 0; y < _size; y++)
    if (_lit(frame, x, y)) y,
].length;

/// How many pixels are lit.
int _area(Float32List frame) => <int>[
  for (var y = 0; y < _size; y++)
    for (var x = 0; x < _size; x++)
      if (_lit(frame, x, y)) 1,
].length;

/// One horizontal segment across the middle of the view.
Float32List _across() => Float32List.fromList(<double>[-1.5, 0, 0, 1.5, 0, 0]);

void main() {
  test('a segment is as many pixels across as its width, and the width is '
      'one number', () {
    final stage = _Stage();
    final lines = LineSetNode(
      device: stage.device,
      positions: _across(),
      width: 6.0,
    );
    stage.scene.add(lines);
    expect(_rows(stage.draw(), _size ~/ 2), inInclusiveRange(5, 7));
    // Mutation: leave `params.viewport.w` out of the stage — the band stays
    // one pixel wide whatever the width says.
    lines.width = 12.0;
    expect(_rows(stage.draw(), _size ~/ 2), inInclusiveRange(11, 13));
  });

  test('in pixels the band keeps its width as the camera backs away; in '
      'metres it thins', () {
    final stage = _Stage();
    final pixels = LineSetNode(
      device: stage.device,
      positions: _across(),
      width: 8.0,
    );
    stage.scene.add(pixels);
    final near = _rows(stage.draw(), _size ~/ 2);
    stage.camera.setPosition(0.0, 0.0, 10.0);
    expect(_rows(stage.draw(), _size ~/ 2), near);

    pixels.sizing = PointSizing.scene;
    pixels.width = 0.6;
    stage.camera.setPosition(0.0, 0.0, 5.0);
    final metresNear = _rows(stage.draw(), _size ~/ 2);
    stage.camera.setPosition(0.0, 0.0, 10.0);
    final metresFar = _rows(stage.draw(), _size ~/ 2);
    // Mutation: ignore `params.viewport.z` — the band is 0.6 pixels at
    // both distances, and the near one is not twice the far one.
    expect(metresNear, greaterThan(4));
    expect(
      metresFar,
      inInclusiveRange(metresNear ~/ 2 - 1, metresNear ~/ 2 + 1),
    );
  });

  test('segments are separate: nothing is drawn between them', () {
    final stage = _Stage();
    stage.scene.add(
      LineSetNode(
        device: stage.device,
        positions: Float32List.fromList(<double>[
          -1.8, 0, 0, -0.6, 0, 0, //
          0.6, 0, 0, 1.8, 0, 0,
        ]),
        width: 6.0,
      ),
    );
    final frame = stage.draw();
    expect(_lit(frame, 12, _size ~/ 2), isTrue);
    expect(_lit(frame, _size ~/ 2, _size ~/ 2), isFalse);
    expect(_lit(frame, _size - 12, _size ~/ 2), isTrue);
  });

  test('indices pick the pairs, and the colour blends along each', () {
    final stage = _Stage();
    stage.scene.add(
      LineSetNode(
        device: stage.device,
        positions: Float32List.fromList(<double>[1.5, 0, 0, -1.5, 0, 0]),
        indices: Uint32List.fromList(<int>[1, 0]),
        colors: Float32List.fromList(<double>[0, 1, 0, 1, 1, 0, 0, 1]),
        width: 6.0,
      ),
    );
    final frame = stage.draw();
    final left = _at(frame, 10, _size ~/ 2);
    final right = _at(frame, _size - 10, _size ~/ 2);
    expect(left.x, greaterThan(left.y), reason: 'the left end is red: $left');
    expect(right.y, greaterThan(right.x), reason: 'the right is green: $right');
  });

  test('a point is a square its width across', () {
    final stage = _Stage();
    stage.scene.add(
      LineSetNode(
        device: stage.device,
        positions: Float32List.fromList(<double>[0, 0, 0]),
        points: true,
        width: 8.0,
      ),
    );
    // Mutation: drop the point branch of the stage — the four vertices
    // collapse to a sliver of no height and nothing is lit.
    final frame = stage.draw();
    expect(_area(frame), inInclusiveRange(49, 81));
    expect(_rows(frame, _size ~/ 2), inInclusiveRange(7, 9));
  });

  test('a live set draws what was written and no more', () {
    final stage = _Stage();
    final live = LineSetNode.live(
      device: stage.device,
      capacity: 4,
      width: 6.0,
      color: const LinearColor(1, 1, 1),
    );
    stage.scene.add(live);
    expect(_area(stage.draw()), 0);
    live.write(Float32List.fromList(<double>[-1.8, 0, 0, -0.6, 0, 0]));
    var frame = stage.draw();
    expect(_lit(frame, 12, _size ~/ 2), isTrue);
    expect(_lit(frame, _size - 12, _size ~/ 2), isFalse);
    live.write(Float32List.fromList(<double>[0.6, 0, 0, 1.8, 0, 0]), offset: 1);
    frame = stage.draw();
    expect(_lit(frame, _size - 12, _size ~/ 2), isTrue);
    // Mutation: draw the whole buffer whatever the count — the second
    // segment stays.
    live.count = 1;
    frame = stage.draw();
    expect(_lit(frame, _size - 12, _size ~/ 2), isFalse);
    expect(live.localBounds.max.x, closeTo(-0.6, 1e-6));
  });

  test('lists that do not line up are refused', () {
    final device = CpuDevice(
      width: 4,
      height: 4,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    expect(
      () => LineSetNode(
        device: device,
        positions: Float32List(6),
        colors: Float32List(4),
      ),
      throwsArgumentError,
    );
    expect(
      () => LineSetNode(
        device: device,
        positions: Float32List(6),
        indices: Uint32List.fromList(<int>[0, 2]),
      ),
      throwsArgumentError,
    );
    final live = LineSetNode.live(device: device, capacity: 1);
    expect(() => live.write(Float32List(12)), throwsRangeError);
  });
}
