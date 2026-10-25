/// `MeshNode.drawRange`: a node draws a window of its mesh's indices, so a
/// slicer shows layers 1 to N of one buffer without uploading anything again.
///
///     dart test test/draw_range_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart' show IndexWindow;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 48;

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

/// Three quads side by side in one buffer, left to right, six indices each:
/// the "layers" a slicer would show.
MeshData _threeQuads() {
  final stride = VertexLayout.standard.floatsPerVertex;
  final vertices = Float32List(12 * stride);
  final indices = Uint32List(18);
  for (var q = 0; q < 3; q++) {
    final x0 = -2.4 + q * 1.7;
    final corners = <List<double>>[
      <double>[x0, -1],
      <double>[x0 + 1.4, -1],
      <double>[x0 + 1.4, 1],
      <double>[x0, 1],
    ];
    for (var c = 0; c < 4; c++) {
      final at = (q * 4 + c) * stride;
      vertices
        ..[at] = corners[c][0]
        ..[at + 1] = corners[c][1]
        ..[at + 5] =
            1 // normal +z
        ..[at + 8] =
            1 // tangent +x
        ..[at + 11] = 1
        ..[at + 12] =
            1 // white
        ..[at + 13] = 1
        ..[at + 14] = 1
        ..[at + 15] = 1;
    }
    final v = q * 4;
    indices.setAll(q * 6, <int>[v, v + 1, v + 2, v, v + 2, v + 3]);
  }
  return MeshData(
    layout: VertexLayout.standard,
    vertices: vertices,
    indices: indices,
  );
}

final class _Stage {
  _Stage() {
    device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    node = MeshNode(
      DeviceMesh.upload(device, _threeQuads()),
      RenderMaterial(
        lighting: LightingModel.unlit,
        baseColor: const LinearColor(1, 0, 0),
        doubleSided: true,
      ),
    );
    camera = CameraNode()
      ..setPosition(0.0, 0.0, 5.0)
      ..lookAt(Vector3.zero());
    scene = Scene()
      ..add(camera)
      ..add(node);
    probe = _SceneProbe(device);
    renderer = Renderer.create(device: device)..renderSteps.addNode(probe);
  }

  late final CpuDevice device;
  late final MeshNode node;
  late final CameraNode camera;
  late final Scene scene;
  late final _SceneProbe probe;
  late final Renderer renderer;

  /// Which of the three quads are drawn, by the pixel at each one's middle.
  List<bool> drawn() {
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
    final frame = probe.last!;
    // One column inside each quad, well clear of the gaps between them,
    // whatever the camera's exact field of view.
    return <bool>[
      for (final column in <int>[9, 24, 39])
        frame[((_size ~/ 2) * _size + column) * 4] > 0.5,
    ];
  }
}

void main() {
  test('with no range the whole buffer is drawn', () {
    expect(_Stage().drawn(), <bool>[true, true, true]);
  });

  test('a range draws the first layers and not the rest', () {
    // Mutation: draw the whole buffer whatever the range says — the third
    // quad is lit and the test fails.
    final stage = _Stage();
    stage.node.drawRange = const DrawRange(count: 12);
    expect(stage.drawn(), <bool>[true, true, false]);
    // The slider moves: one buffer, nothing uploaded again.
    stage.node.drawRange = const DrawRange(count: 6);
    expect(stage.drawn(), <bool>[true, false, false]);
  });

  test('a range from an index skips the layers before it', () {
    // Mutation: ignore `first` — the first quad is lit.
    final stage = _Stage();
    stage.node.drawRange = const DrawRange(first: 6, count: 6);
    expect(stage.drawn(), <bool>[false, true, false]);
  });

  test('a window past the end is drawn to the end, and an empty one not at '
      'all', () {
    final stage = _Stage();
    stage.node.drawRange = const DrawRange(first: 12, count: 600);
    expect(stage.drawn(), <bool>[false, false, true]);
    stage.node.drawRange = const DrawRange(count: 0);
    expect(stage.drawn(), <bool>[false, false, false]);
  });

  group('only the drawn window is there to hit', () {
    // NDC x of each quad's middle, for a ray straight down the camera's axis.
    double ndcOf(int quad, _Stage stage) {
      final at = Vector3(-1.7 + quad * 1.7, 0.0, 0.0);
      stage.camera.viewProjection(1.0).perspectiveTransform(at);
      return at.x;
    }

    HitResult? cast(_Stage stage, int quad) =>
        (Raycaster()
              ..setFromNdc(stage.camera, ndcOf(quad, stage), 0.0, aspect: 1.0))
            .intersectScene(stage.scene);

    Future<MeshNode?> picked(_Stage stage, int quad) {
      final u = (ndcOf(quad, stage) + 1.0) / 2.0;
      final at = stage.renderer.pickPixel(u, 0.5);
      stage.drawn();
      return at;
    }

    test('a ray passes through the layers the range hides', () {
      // Mutation: test every triangle of the buffer — the third quad is hit.
      final stage = _Stage();
      expect(cast(stage, 2)?.node, stage.node);
      stage.node.drawRange = const DrawRange(count: 12);
      expect(cast(stage, 0)?.node, stage.node);
      expect(cast(stage, 1)?.node, stage.node);
      expect(cast(stage, 2), isNull);
    });

    test('a ray skips the layers before the first index, and names the '
        'triangle it hit by its place in the buffer', () {
      // Mutation: start the loop at index 0 — the first quad is hit.
      final stage = _Stage();
      stage.node.drawRange = const DrawRange(first: 6, count: 6);
      expect(cast(stage, 0), isNull);
      expect(cast(stage, 2), isNull);
      final hit = cast(stage, 1);
      expect(hit?.node, stage.node);
      expect(hit!.triangleIndex, inInclusiveRange(2, 3));
    });

    test('an empty range is hit nowhere', () {
      final stage = _Stage();
      stage.node.drawRange = const DrawRange(count: 0);
      for (var q = 0; q < 3; q++) {
        expect(cast(stage, q), isNull);
      }
    });

    test('a ray meets only the copies the range draws', () {
      // Mutation: test every copy of the batch — the second copy is hit.
      final batch = InstancedMeshNode(
        DeviceMesh.upload(
          CpuDevice(
            width: 4,
            height: 4,
            shaders: CpuShaderLibrary(builtinCpuShaders()),
          ),
          CuboidShape(size: Vector3.all(1.0)).build(),
        ),
        RenderMaterial(),
        capacity: 2,
      );
      batch
        ..addInstance(Matrix4.translationValues(-2.0, 0.0, 0.0))
        ..addInstance(Matrix4.translationValues(2.0, 0.0, 0.0));
      final camera = CameraNode()
        ..setPosition(0.0, 0.0, 6.0)
        ..lookAt(Vector3.zero());
      final scene = Scene()
        ..add(camera)
        ..add(batch);
      HitResult? at(double x) =>
          (Raycaster()
                ..ray.setFrom(Vector3(x, 0.0, 6.0), Vector3(0.0, 0.0, -1.0)))
              .intersectScene(scene);
      expect(at(2.0)?.instanceIndex, 1);
      batch.drawRange = const DrawRange(instanceCount: 1);
      expect(at(-2.0)?.instanceIndex, 0);
      expect(at(2.0), isNull);
      batch.drawRange = const DrawRange(instanceCount: 0);
      expect(at(-2.0), isNull);
    });

    test('a click on a hidden layer picks nothing', () async {
      // Mutation: the pick pass draws the whole buffer — the third quad is
      // picked.
      final stage = _Stage();
      expect(await picked(stage, 2), stage.node);
      stage.node.drawRange = const DrawRange(count: 12);
      expect(await picked(stage, 1), stage.node);
      expect(await picked(stage, 2), isNull);
      stage.node.drawRange = const DrawRange(first: 6, count: 6);
      expect(await picked(stage, 0), isNull);
      expect(await picked(stage, 1), stage.node);
    });
  });

  test('the window is held inside the buffer', () {
    expect(
      const DrawRange(first: 6, count: 30).windowIn(18),
      const IndexWindow(first: 6, count: 12),
    );
    expect(
      const DrawRange(first: 40).windowIn(18),
      const IndexWindow(first: 18, count: 0),
    );
    expect(const DrawRange(instanceCount: 3).instancesOf(2), 2);
    expect(const DrawRange().instancesOf(5), 5);
    const both = DrawRange(count: 6, shadow: DrawRange());
    expect(both.forShadow, const DrawRange());
    expect(const DrawRange(count: 6).forShadow, const DrawRange(count: 6));
  });

  group('the shadow maps draw their own window', () {
    // A floor, a box over it and a sun: the box's shadow on the floor is
    // what the shadow window decides.
    Future<int> brightness(void Function(MeshNode box) setUp) async {
      final device = CpuDevice(
        width: _size,
        height: _size,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      );
      MeshNode block(Vector3 size, double y) => MeshNode(
        DeviceMesh.upload(device, CuboidShape(size: size).build()),
        RenderMaterial(),
      )..setPosition(0.0, y, 0.0);
      final box = block(Vector3(1.6, 0.2, 1.6), 0.6);
      setUp(box);
      final sun = LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
        ..lookAt(Vector3(-0.3, -1.0, -0.2));
      final camera = CameraNode()
        ..setPosition(0.0, 12.0, 0.01)
        ..lookAt(Vector3.zero());
      final scene = Scene()
        ..add(block(Vector3(14.0, 0.2, 14.0), -0.1))
        ..add(box)
        ..add(sun)
        ..add(camera);
      final frame = Renderer.create(device: device).render(
        width: _size,
        height: _size,
        scene: scene,
        views: <CameraView>[CameraView(camera: camera)],
        settings: const RenderSettings(),
      );
      final pixels = (await device.readback(frame.frame)).buffer.asUint8List();
      return pixels.fold<int>(0, (a, b) => a + b);
    }

    test('a box drawn nowhere still casts the whole of itself', () async {
      // Mutation: the shadow passes draw the colour window — nothing cast,
      // and the floor as bright as with no box at all.
      final gone = await brightness(
        (box) => box.drawRange = const DrawRange(count: 0),
      );
      final ghost = await brightness(
        (box) => box.drawRange = const DrawRange(count: 0, shadow: DrawRange()),
      );
      expect(ghost, lessThan(gone));
    });

    test('and a box drawn whole can cast nothing', () async {
      final unshadowed = await brightness((box) => box.castsShadow = false);
      final windowed = await brightness(
        (box) => box.drawRange = const DrawRange(shadow: DrawRange(count: 0)),
      );
      expect(windowed, unshadowed);
    });
  });
}
