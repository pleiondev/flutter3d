/// The engine's own frame drawn through wgpu-native and shown by copy: the
/// path a Linux build takes on its GPU.
///
///     flutter test test/wgpu_drawing_test.dart
///
/// Run here on whatever wgpu finds (Metal on a Mac); a Linux runner sets
/// nothing and draws on Vulkan, Mesa's lavapipe where there is no GPU. A
/// machine with no adapter skips each test with the reason.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/src/backend_native.dart' show nativeApiOf;
import 'package:flutter3d_app/src/wgpu_engine_stages.dart';
import 'package:flutter3d_app/src/wgpu_frame_presenter.dart';
import 'package:flutter3d_core/data_plugins.dart' show runtimeMaterialBundle;
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter3d_testing/flutter3d_testing.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart'
    show webGpuMaterialHostOf;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:flutter_test/flutter_test.dart';

Future<GraphicsDevice> _wgpu(DeviceRequest request) =>
    WgpuDrawing.open(request: request, stages: wgpuEngineStages);

FrameSubject _box(FrameRequest request) {
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(
          request.device,
          CuboidShape(size: Vector3(1.5, 1.5, 1.5)).build(),
        ),
        RenderMaterial(baseColor: LinearColor.fromSrgb(0.9, 0.2, 0.1, 1.0)),
        name: 'box',
      )..setRotation(Quaternion.euler(0.5, 0.7, 0)),
    );
  final camera = CameraNode()..setPosition(0.0, 0.0, 4.0);
  return FrameSubject(scene: scene, camera: camera);
}

void main() {
  test(
    'the engine draws a lit box through wgpu, as the software device does',
    () async {
      // Mutation: drop any stage the renderer links from the WGSL table, or
      // build a pipeline the engine's passes cannot use, and the frame comes
      // back as the clear colour with a pipeline refused.
      final RenderedFrame frame;
      try {
        frame = await renderFrame(
          width: 64,
          height: 64,
          build: _box,
          settings: const RenderSettings(
            shadows: ShadowSettings(enabled: false),
            bloom: BloomSettings(enabled: false),
          ),
          device: _wgpu,
        );
      } on DeviceUnavailableException catch (refused) {
        markTestSkipped('no wgpu adapter here: ${refused.message}');
        return;
      }
      final software = await renderFrame(
        width: 64,
        height: 64,
        build: _box,
        settings: const RenderSettings(
          shadows: ShadowSettings(enabled: false),
          bloom: BloomSettings(enabled: false),
        ),
      );
      int at(RenderedFrame f, int x, int y, int c) =>
          f.pixels[(y * f.width + x) * 4 + c];
      // The centre is the box, red-dominant on both; a corner is the clear.
      expect(at(frame, 32, 32, 0), greaterThan(at(frame, 32, 32, 2) + 40));
      expect(at(frame, 1, 1, 0), lessThan(16));
      expect(
        (at(frame, 32, 32, 0) - at(software, 32, 32, 0)).abs(),
        lessThan(48),
        reason: 'the two devices light the same box alike',
      );
    },
  );

  testWidgets('a frame it drew is shown by copy', (WidgetTester tester) async {
    // Mutation: present the texture without reading it back, and the
    // widget shows nothing: the two renderers share no memory.
    final GraphicsDevice device;
    try {
      device = (await tester.runAsync(
        () => _wgpu(const DeviceRequest(width: 4, height: 4)),
      ))!;
    } on DeviceUnavailableException catch (refused) {
      markTestSkipped('no wgpu adapter here: ${refused.message}');
      return;
    }
    final target = device.createTexture(
      const RenderTargetDescriptor(
        width: 4,
        height: 4,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    device
        .beginRenderPass(
          RenderPassDescriptor(
            colors: <ColorTarget>[
              ColorTarget(
                texture: target,
                clearValue: const ClearColor(0, 0, 1, 1),
              ),
            ],
          ),
        )
        .submit();
    await tester.pumpWidget(
      WgpuFrame(
        device: device,
        frame: target,
        fit: BoxFit.fill,
        quality: FilterQuality.none,
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    final raw = tester.widget<RawImage>(find.byType(RawImage));
    final bytes = (await tester.runAsync(() => raw.image!.toByteData()))!;
    expect(Uint8List.sublistView(bytes).sublist(0, 4), <int>[0, 0, 255, 255]);
    await tester.pumpWidget(const SizedBox.shrink());
    device.dispose();
  });

  test('a plugin\'s material built at run time loads on it, spliced into '
      'the engine\'s WGSL', () async {
    // Mutation: refuse `wgpu` in `runtimeMaterialBundle` as a backend it
    // cannot build for, and a plugin's material is off on the default GPU
    // of Linux and Windows.
    final bundle = runtimeMaterialBundle(
      '''
material Glow {
  param vec3 tint = vec3(1.0, 0.6, 0.2);
  fragment {
    return vec4(albedo * tint, alpha);
  }
}
''',
      backend: 'wgpu',
      from: 'glow.f3dmat',
      webGpuHost: webGpuMaterialHostOf(wgpuEngineStages),
    );
    final GraphicsDevice device;
    try {
      device = await _wgpu(const DeviceRequest(width: 4, height: 4));
    } on DeviceUnavailableException catch (refused) {
      markTestSkipped('no wgpu adapter here: ${refused.message}');
      return;
    }
    addTearDown(device.dispose);
    final library = await device.loadShaders(bundle.encode());
    expect(library['Glow'], isNotNull);
  });

  test('it tells a plugin manifest the API its adapter runs on', () async {
    // Mutation: answer null for every device, and a plugin whose
    // `nativeApis` excludes this one runs on it all the same.
    final GraphicsDevice device;
    try {
      device = await _wgpu(const DeviceRequest(width: 4, height: 4));
    } on DeviceUnavailableException catch (refused) {
      markTestSkipped('no wgpu adapter here: ${refused.message}');
      return;
    }
    addTearDown(device.dispose);
    final backend = WgpuDrawing.adapterInfo(device)!.backend;
    expect(
      nativeApiOf(device),
      backend == WgpuBackend.gl ? 'gles' : backend.name,
    );
    expect(nativeApiOf(FakeBackend()), isNull);
  });
}
