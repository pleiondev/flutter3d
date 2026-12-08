// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Frame pacing — `A1.4`–`A1.7` — and the physical camera — `B6.22`.
///
/// A renderer whose GPU is behind by every frame in flight presents the
/// previous picture rather than queue another; a sliced warm-up yields between slices and
/// links what the whole one links; a pipeline build over the threshold is
/// reported with its material and geometry. And the default camera exposes
/// exactly as the multiplier did.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter_test/flutter_test.dart';

({Renderer renderer, FakeBackend device, Scene scene, CameraNode camera})
_stage() {
  final device = FakeBackend();
  final texel = device.createTextureFromPixels(
    width: 1,
    height: 1,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: ByteData(4),
  );
  final renderer = Renderer.create(
    device: device,
    fallbackAlbedo: texel,
    fallbackNormal: texel,
  );
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape().build()),
        RenderMaterial(lighting: LightingModel.lambert),
      )..setPosition(0.0, 0.0, -4.0),
    )
    ..add(LightNode(intensity: 2.0 * LightNode.legacyUnit));
  final camera = scene.add(CameraNode());
  return (renderer: renderer, device: device, scene: scene, camera: camera);
}

FrameResult _draw(
  ({Renderer renderer, FakeBackend device, Scene scene, CameraNode camera}) it,
) => it.renderer.render(
  width: 16,
  height: 16,
  scene: it.scene,
  views: <CameraView>[CameraView(camera: it.camera)],
);

void main() {
  test('a GPU behind by every frame in flight holds the frame', () {
    final it = _stage();
    it.device.completesImmediately = false;
    final heard = <FrameResult>[];
    it.renderer.listen(RenderListener(onHeld: heard.add));
    final first = _draw(it);
    final second = _draw(it);
    final third = _draw(it);
    expect(<bool>[first.held, second.held, third.held], everyElement(isFalse));
    expect(it.renderer.unfinishedFrames, 3);
    // Frames one and two unfinished before the third: a fourth would share
    // the first's slot of every ring.
    final fourth = _draw(it);
    expect(fourth.held, isTrue);
    expect(identical(fourth.frame, third.frame), isTrue);
    expect(it.renderer.heldFrames, 1);
    expect(heard, hasLength(1));
    // Mutation: hold on the count of every unfinished frame, the latest
    // included. Finishing the oldest is then not enough to draw again.
    it.device.finishOldestFrame();
    expect(_draw(it).held, isFalse);
  });

  test('a held frame uploads nothing to the device', () {
    final it = _stage();
    it.device.completesImmediately = false;
    // Something to upload on every frame that draws: a node moved between
    // frames writes its transform, the light buffer is refilled.
    final mesh = it.scene.meshes.first;
    var x = 0.0;
    FrameResult step() {
      mesh.setPosition(x += 0.25, 0.0, -4.0);
      return _draw(it);
    }

    for (var i = 0; i < 3; i++) {
      expect(step().held, isFalse);
    }
    // Every way a frame reaches the device: calls, passes (a draw's
    // uniforms are uploaded inside one), compute, texture and geometry
    // writes, the frame's own begin.
    List<int> traffic() => <int>[
      it.device.calls.length,
      it.device.passes.length,
      it.device.computePasses.length,
      it.device.uploadedTextures.length,
      it.device.uploadedPixels.length,
      it.device.overwrittenTextures.length,
      it.device.uploads.length,
      it.device.overwrites.length,
      it.device.createdTextures.length,
      it.device.frames,
    ];
    final before = traffic();
    final held = step();
    expect(held.held, isTrue);
    // Mutation: refill a ring or write the moved node's uniforms before the
    // hold is decided, and one of these moves.
    expect(traffic(), before, reason: 'a held frame reached the device');
    // And once the GPU catches up the next frame draws, and uploads, again:
    // which is what makes the equality above mean something.
    it.device.finishOldestFrame();
    expect(step().held, isFalse);
    expect(it.device.passes.length, greaterThan(before[1]));
    expect(it.device.frames, greaterThan(before.last));
  });

  test('a backend that finishes as it goes never holds', () {
    final it = _stage();
    for (var i = 0; i < 10; i++) {
      expect(_draw(it).held, isFalse);
    }
    expect(it.renderer.heldFrames, 0);
  });

  test('holding off draws however far behind the GPU is', () {
    final it = _stage();
    it.device.completesImmediately = false;
    it.renderer.pacing = const FramePacing(holdWhenBehind: false);
    for (var i = 0; i < 6; i++) {
      expect(_draw(it).held, isFalse);
    }
  });

  test('a pipeline build over the threshold names its material', () {
    final it = _stage();
    it.renderer.pacing = const FramePacing(stallThreshold: Duration.zero);
    final stalls = <PipelineStall>[];
    it.renderer.listen(RenderListener(onStalled: stalls.add));
    final frame = _draw(it);
    expect(frame.pipelineStalls, isNotEmpty);
    expect(
      frame.pipelineStalls.map((s) => s.material),
      contains(LightingModel.lambert.shaderName),
    );
    expect(frame.pipelineStalls.first.geometry, PipelineGeometry.plain);
    expect(stalls, frame.pipelineStalls);
    // Built once: the next frame has nothing to report.
    expect(_draw(it).pipelineStalls, isEmpty);
  });

  test('builds inside a warm-up are not stalls', () {
    final it = _stage();
    it.renderer
      ..pacing = const FramePacing(stallThreshold: Duration.zero)
      ..warmUp(
        width: 16,
        height: 16,
        scene: it.scene,
        views: <CameraView>[CameraView(camera: it.camera)],
      );
    expect(it.renderer.pipelineStalls, isEmpty);
  });

  test('a sliced warm-up links what the whole one does', () async {
    final whole = _stage();
    whole.renderer.warmUp(
      width: 16,
      height: 16,
      scene: whole.scene,
      views: <CameraView>[CameraView(camera: whole.camera)],
    );
    final sliced = _stage();
    final progress = <double>[];
    await sliced.renderer.warmUpInSlices(
      width: 16,
      height: 16,
      scene: sliced.scene,
      views: <CameraView>[CameraView(camera: sliced.camera)],
      slice: Duration.zero,
      onProgress: progress.add,
    );
    expect(
      sliced.device.linkedPipelines.length,
      whole.device.linkedPipelines.length,
    );
    expect(sliced.renderer.frameIndex, whole.renderer.frameIndex);
    expect(progress.last, 1.0);
  });

  test('the default camera exposes exactly as the multiplier did', () {
    const settings = RenderSettings();
    expect(settings.physicalCamera, isTrue);
    expect(settings.cameraExposure, RenderSettings.defaultExposure);
    expect(const RenderSettings(exposure: 2.5).cameraExposure, 2.5);
    expect(const PhysicalCamera().exposureScale, 1.0);
    // One stop slower is twice the light; off, the camera is not read.
    const slow = PhysicalCamera(shutter: 1.0 / 30.0);
    expect(
      const RenderSettings(camera: slow).cameraExposure,
      closeTo(2.0 * RenderSettings.defaultExposure, 1e-9),
    );
    expect(
      const RenderSettings(camera: slow, physicalCamera: false).cameraExposure,
      RenderSettings.defaultExposure,
    );
    // Mutation: multiply the camera into the exposure again, and a camera
    // given beside an exposure counts twice.
    expect(
      const RenderSettings(exposure: 2.5, camera: slow).cameraExposure,
      closeTo(2.0 * RenderSettings.defaultExposure, 1e-9),
    );
    expect(
      const RenderSettings(
        exposure: 2.5,
        camera: slow,
      ).copyWith(clearCamera: true).cameraExposure,
      2.5,
    );
  });

  test('the camera states its exposure in EV100', () {
    expect(const PhysicalCamera().ev100, closeTo(9.907, 1e-3));
    // Sunny sixteen: f/16 at 1/100 s, ISO 100.
    expect(
      const PhysicalCamera(aperture: 16.0, shutter: 0.01).ev100,
      closeTo(14.644, 1e-3),
    );
    // The reference camera draws white at 1.6 × 1.2 × 2^EV100 nits, the
    // number `RenderMaterial.defaultEmissiveStrength` names.
    expect(
      PhysicalCamera.referenceExposure *
          1.2 *
          math.pow(2.0, PhysicalCamera.referenceEv100),
      closeTo(RenderMaterial.defaultEmissiveStrength, 1e-6),
    );
    expect(
      PhysicalCamera.ev100ForExposure(RenderSettings.defaultExposure),
      closeTo(PhysicalCamera.referenceEv100, 1e-12),
    );
    final metered = PhysicalCamera.atEv100(12.0, aperture: 8.0);
    expect(metered.ev100, closeTo(12.0, 1e-9));
  });

  test('the physical sky at noon meters near a sunny day', () {
    const sky = PhysicalSky();
    final noon = sky.illuminanceLux(Vector3(0.0, 1.0, 0.0));
    expect(noon, inInclusiveRange(5.0e4, 1.5e5));
    final dusk = sky.illuminanceLux(Vector3(1.0, 0.02, 0.0));
    expect(dusk, lessThan(noon / 10.0));
    final camera = PhysicalCamera.forSky(sky, Vector3(0.0, 1.0, 0.0));
    expect(camera.ev100, inInclusiveRange(14.0, 16.0));
  });

  test('clustered lights are on by default', () {
    expect(const RenderSettings().clusteredLights, isTrue);
  });
}
