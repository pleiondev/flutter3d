/// Picking that names an instance: a click on one copy of a batch answers
/// the batch and which copy, through the software rasteriser.
///
///     dart test test/pick_instance_test.dart
///
/// `object_id.frag`'s transcription writes the ids, numbered a copy each as
/// revision 2 of `f3d.object_ids` says, and a real readback reads them back,
/// so the instance is the one the rasteriser put under the point.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 96;
const int _height = 64;

/// Three boxes of one batch across the middle at x = −3, 0 and 3, a plain
/// box above them and a second batch of two below.
///
/// At z = −6 with a vertical field of view of one radian and a 3:2 frame,
/// half the height is 3.28 metres and half the width 4.92, so the copies'
/// centres are 0.195, 0.5 and 0.805 of the way across and the gaps between
/// them 0.348 and 0.652; y = ±2.5 is 0.12 and 0.88 of the way down.
final class _Stage {
  _Stage() {
    device = CpuDevice(
      width: _width,
      height: _height,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    InstancedMeshNode batch(String name, List<Vector3> at, double size) {
      final node = InstancedMeshNode(
        DeviceMesh.upload(device, CuboidShape(size: Vector3.all(size)).build()),
        RenderMaterial(name: name, lighting: LightingModel.unlit),
        capacity: at.length,
        name: name,
      );
      for (final p in at) {
        node.addInstance(Matrix4.translation(p), data: Vector4(7, 8, 9, 10));
      }
      return node;
    }

    lead = MeshNode(
      DeviceMesh.upload(device, CuboidShape(size: Vector3.all(1.0)).build()),
      RenderMaterial(name: 'lead', lighting: LightingModel.unlit),
      name: 'lead',
    )..setPosition(0.0, 2.5, -6.0);
    row = batch('row', <Vector3>[
      Vector3(-3.0, 0.0, -6.0),
      Vector3(0.0, 0.0, -6.0),
      Vector3(3.0, 0.0, -6.0),
    ], 2.0);
    pair = batch('pair', <Vector3>[
      Vector3(-3.0, -2.5, -6.0),
      Vector3(3.0, -2.5, -6.0),
    ], 1.0);
    camera = CameraNode(
      projection: const PerspectiveProjection(
        fieldOfView: 1.0,
        near: 0.1,
        far: 100.0,
      ),
    )..lookAt(Vector3(0.0, 0.0, -1.0));
    scene = Scene()
      ..add(lead)
      ..add(row)
      ..add(pair)
      ..add(camera);
    renderer = Renderer.create(device: device);
  }

  late final CpuDevice device;
  late final MeshNode lead;
  late final InstancedMeshNode row;
  late final InstancedMeshNode pair;
  late final CameraNode camera;
  late final Scene scene;
  late final Renderer renderer;

  void render() => renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
  );
}

void main() {
  test('a pick names the batch and the copy under the point', () async {
    // Mutation: bind the batch's own records in the id pass — every copy
    // reads its game data (7) as its index and answers past the run, as
    // nothing; drop the stage's addition — every copy answers as copy 0;
    // number the runs one a draw, as revision 1 did — the second batch's
    // copies answer as the first batch's.
    final it = _Stage();
    final left = it.renderer.pick(const PickRequest(0.195, 0.5));
    final middle = it.renderer.pick(const PickRequest(0.5, 0.5));
    final right = it.renderer.pick(const PickRequest(0.805, 0.5));
    final gap = it.renderer.pick(const PickRequest(0.348, 0.5));
    final above = it.renderer.pick(const PickRequest(0.5, 0.12));
    final below = it.renderer.pick(const PickRequest(0.805, 0.88));
    it.render();

    for (final (question, instance) in <(Future<PickResult?>, int)>[
      (left, 0),
      (middle, 1),
      (right, 2),
    ]) {
      final result = await question;
      expect(identical(result?.node, it.row), isTrue);
      expect(result?.instanceIndex, instance);
    }
    expect(await gap, isNull);

    final lead = await above;
    expect(identical(lead?.node, it.lead), isTrue);
    expect(lead?.instanceIndex, isNull, reason: 'a plain mesh has no instance');

    final pair = await below;
    expect(identical(pair?.node, it.pair), isTrue);
    expect(pair?.instanceIndex, 1);
  });

  test('the frame of ids says the same copy at every pixel', () async {
    // Mutation: leave `instances` out of the frame — every `instanceAt`
    // answers null.
    final it = _Stage();
    final frame = it.renderer.captureObjectIds();
    it.render();
    final ids = await frame;

    final y = _height ~/ 2;
    int x(double u) => (u * _width).floor();
    expect(identical(ids.nodeAt(x(0.195), y), it.row), isTrue);
    expect(ids.instanceAt(x(0.195), y), 0);
    expect(ids.instanceAt(x(0.5), y), 1);
    expect(ids.instanceAt(x(0.805), y), 2);
    expect(ids.instanceAt(x(0.348), y), isNull, reason: 'nothing there');
    final top = (0.12 * _height).floor();
    expect(identical(ids.nodeAt(x(0.5), top), it.lead), isTrue);
    expect(ids.instanceAt(x(0.5), top), isNull, reason: 'not a batch');
    final bottom = (0.88 * _height).floor();
    expect(identical(ids.nodeAt(x(0.805), bottom), it.pair), isTrue);
    expect(ids.instanceAt(x(0.805), bottom), 1);

    // One id a drawn mesh, as rc.2 counted them: the copies share theirs.
    expect(ids.nodes, hasLength(3));
  });

  test('numbering the copies leaves the game\'s own numbers alone', () async {
    // Mutation: write the index into the batch's records instead of a
    // copy of them — the game's `instance` reads 0, 1, 2 after a pick.
    final it = _Stage();
    final picked = it.renderer.pick(const PickRequest(0.5, 0.5));
    it.render();
    await picked;
    for (var i = 0; i < it.row.count; i++) {
      final data = Vector4.zero();
      it.row.readInstanceData(i, data);
      expect(data.x, 7.0, reason: 'copy $i');
    }
  });
}
