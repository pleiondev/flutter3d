/// Frame pacing on wgpu, the device a windowed program draws on —
/// `A1.4`, `A1.6`, `A1.7`.
///
///     dart test test/frame_pacing_wgpu_test.dart
///
/// The wgpu drawing device waits for its queue when a frame is submitted,
/// so the renderer never finds the GPU behind there; a frame held by a
/// policy hands back the picture already drawn, untouched; a first draw
/// names the material, the node and the kind of geometry that paid for
/// its pipeline, linked by wgpu itself; and a warm-up in slices lets the
/// event loop run between them, and leaves nothing for the first frame to
/// build. A machine with no adapter skips each test with the reason.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/engine_wgsl.dart' show webGpuEngineShaders;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 24;

/// Holds the next [count] frames it is asked about, and has no say after.
///
/// Counted rather than by frame index: a held frame does not move
/// `Renderer.frameIndex`, so the frame after one is asked at the same index.
final class _HoldNext extends PacingPolicy {
  _HoldNext(this.count);

  int count;

  @override
  bool? hold(PacingContext context) => count-- > 0 ? true : null;
}

final class _Stage {
  _Stage(this.device, this.renderer, this.scene, this.box);

  final GraphicsDevice device;
  final Renderer renderer;
  final Scene scene;
  final MeshNode box;

  CameraView get view => CameraView(camera: scene.cameras.single);

  FrameResult draw() => renderer.render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[view],
  );

  Future<Uint8List> pixels(FrameResult frame) async =>
      Uint8List.sublistView(await device.readback(frame.frame));
}

/// A lit box named "Crate" in an oak material, a batch of grass beside it,
/// and as many more boxes as [models] names, one per lighting model.
///
/// Null, with the test marked skipped, where wgpu finds no adapter.
Future<_Stage?> _stage({
  List<LightingModel> models = const <LightingModel>[],
}) async {
  final GraphicsDevice device;
  try {
    device = await WgpuDrawing.open(
      request: const DeviceRequest(width: _size, height: _size),
      stages: webGpuEngineShaders,
    );
  } on DeviceUnavailableException catch (refused) {
    markTestSkipped('no wgpu adapter here: ${refused.message}');
    return null;
  }
  addTearDown(device.dispose);
  final cube = DeviceMesh.upload(device, CuboidShape().build());
  final box = MeshNode(
    cube,
    RenderMaterial(
      name: 'Oak',
      baseColor: LinearColor.fromSrgb(0.7, 0.5, 0.3, 1.0),
    ),
    name: 'Crate',
  )..setPosition(-0.6, 0.0, -4.0);
  final grass = InstancedMeshNode(
    cube,
    RenderMaterial(name: 'Blades', lighting: LightingModel.lambert),
    capacity: 4,
    name: 'Grass',
  )..setPosition(0.8, -0.5, -5.0);
  for (var i = 0; i < 4; i++) {
    grass.addInstance(Matrix4.translationValues(i * 0.3, 0.0, 0.0));
  }
  final scene = Scene()
    ..add(box)
    ..add(grass)
    ..add(
      LightNode(intensity: 2.0 * LightNode.legacyUnit)
        ..setPosition(1.0, 2.0, 2.0),
    )
    ..add(CameraNode());
  for (final (i, model) in models.indexed) {
    scene.add(
      MeshNode(cube, RenderMaterial(lighting: model), name: model.shaderName)
        ..setPosition(-2.0 + i * 0.8, 1.2, -6.0),
    );
  }
  final renderer = Renderer.create(device: device);
  addTearDown(renderer.dispose);
  return _Stage(device, renderer, scene, box);
}

void main() {
  test('wgpu finishes each frame before the next begins, and the renderer '
      'never holds one on it', () async {
    // Mutation: count a frame as in flight after asking the device to say
    // when it is done (`_unfinished.add` below `onFrameComplete` in
    // `_recycleLdrFrame`), and a device that answers in the calling turn
    // leaves every frame unfinished: the third frame is held for ever.
    final it = await _stage();
    if (it == null) return;
    for (final framesInFlight in <int>[1, 2, 3]) {
      it.renderer.pacing = FramePacing(framesInFlight: framesInFlight);
      for (var i = 0; i < 6; i++) {
        expect(it.draw().held, isFalse);
        expect(it.renderer.unfinishedFrames, 0);
      }
    }
    expect(it.renderer.heldFrames, 0);
  });

  test('a held frame is the picture drawn before it, untouched', () async {
    // Mutation: let a held frame fall through to drawing (no `return held`
    // in `_renderFrame`), and it comes back drawn, with the box moved and
    // the frame count with it.
    final it = await _stage();
    if (it == null) return;
    final first = it.draw();
    final drawn = await it.pixels(first);
    final index = it.renderer.frameIndex;
    it.renderer.pacing = FramePacing(policy: _HoldNext(1));
    it.box.setPosition(0.6, 0.0, -4.0);
    final held = it.draw();
    expect(held.held, isTrue);
    expect(held.frame, same(first.frame));
    expect(it.renderer.frameIndex, index, reason: 'nothing was drawn');
    expect(it.renderer.heldFrames, 1);
    expect(await it.pixels(held), drawn);
    // The policy says nothing of the next frame: it is drawn, with the box
    // where it was moved to.
    final next = it.draw();
    expect(next.held, isFalse);
    expect(it.renderer.frameIndex, index + 1);
    expect(await it.pixels(next), isNot(drawn));
  });

  test('a first draw names the material, the node and the geometry that '
      'paid for its pipeline', () async {
    // Mutation: report an instanced build as `PipelineGeometry.plain` in
    // `_pipelineFor`, and the batch of grass is not told apart from the
    // crate.
    final it = await _stage();
    if (it == null) return;
    final heard = <PipelineStall>[];
    it.renderer
      ..pacing = const FramePacing(stallThreshold: Duration.zero)
      ..listen(RenderListener(onStalled: heard.add));
    final frame = it.draw();
    PipelineStall? of(String node) =>
        frame.pipelineStalls.where((s) => s.node == node).firstOrNull;
    final crate = of('Crate');
    final grass = of('Grass');
    expect(crate, isNotNull);
    expect(crate!.materialName, 'Oak');
    expect(crate.material, LightingModel.pbr.shaderName);
    expect(crate.geometry, PipelineGeometry.plain);
    expect(grass, isNotNull);
    expect(grass!.materialName, 'Blades');
    expect(grass.material, LightingModel.lambert.shaderName);
    expect(grass.geometry, PipelineGeometry.instanced);
    expect(crate.frame, frame.pipelineStalls.first.frame);
    expect(heard, frame.pipelineStalls);
    expect(it.renderer.pipelineStalls, frame.pipelineStalls);
    // Built once: the frame after has nothing to say.
    expect(it.draw().pipelineStalls, isEmpty);
  });

  test('a build under the threshold is not a stall', () async {
    final it = await _stage();
    if (it == null) return;
    it.renderer.pacing = const FramePacing(stallThreshold: Duration(days: 1));
    expect(it.draw().pipelineStalls, isEmpty);
    expect(it.renderer.pipelineStalls, isEmpty);
  });

  test('a warm-up in slices lets the event loop run between them', () async {
    // Mutation: leave out the `Future.delayed` between slices, and the
    // whole warm-up runs in one turn: the timer never fires until it ends.
    final it = await _stage(
      models: <LightingModel>[
        LightingModel.lambert,
        LightingModel.blinnPhong,
        LightingModel.toon,
        LightingModel.unlit,
      ],
    );
    if (it == null) return;
    var turns = 0;
    final timer = Timer.periodic(Duration.zero, (_) => turns++);
    final progress = <double>[];
    try {
      await it.renderer.warmUpInSlices(
        width: _size,
        height: _size,
        scene: it.scene,
        views: <CameraView>[it.view],
        slice: Duration.zero,
        onProgress: progress.add,
      );
    } finally {
      timer.cancel();
    }
    expect(turns, greaterThan(1));
    expect(progress.last, 1.0);
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
    }
  });

  test('a whole warm-up does not let the event loop in, and its builds are '
      'not stalls', () async {
    // Mutation: drop `!_warmingUp` from `_timedBuild`, and every pipeline the
    // warm-up links is logged as a hitch of play.
    final it = await _stage();
    if (it == null) return;
    it.renderer.pacing = const FramePacing(stallThreshold: Duration.zero);
    var turns = 0;
    final timer = Timer.periodic(Duration.zero, (_) => turns++);
    it.renderer.warmUp(
      width: _size,
      height: _size,
      scene: it.scene,
      views: <CameraView>[it.view],
    );
    timer.cancel();
    expect(turns, 0);
    expect(it.renderer.pipelineStalls, isEmpty);
    expect(it.draw().pipelineStalls, isEmpty);
  });

  test('after a warm-up in slices the first frame builds nothing, not even '
      'for a node no warm-up frame saw', () async {
    // Mutation: link the scene's meshes only through the warm-up's frames
    // (no `_linkSceneVariant` over `scene.meshes`, neither the
    // asynchronous links nor the step), and the node behind the camera is
    // linked on the frame it first comes into view.
    final it = await _stage();
    if (it == null) return;
    final hidden = it.scene.add(
      MeshNode(
        it.box.mesh,
        RenderMaterial(name: 'Paint', lighting: LightingModel.toon),
        name: 'Behind',
      )..setPosition(0.0, 0.0, 5.0),
    );
    it.renderer.pacing = const FramePacing(stallThreshold: Duration.zero);
    await it.renderer.warmUpInSlices(
      width: _size,
      height: _size,
      scene: it.scene,
      views: <CameraView>[it.view],
      slice: Duration.zero,
    );
    expect(it.renderer.pipelineStalls, isEmpty);
    hidden.setPosition(0.0, 1.0, -4.0);
    expect(it.draw().pipelineStalls, isEmpty);
  });
}
