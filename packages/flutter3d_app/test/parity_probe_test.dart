/// The parity probe: one frame drawn by the game's renderer and again on
/// the software reference, with where they part.
///
///     flutter test test/parity_probe_test.dart
///
/// Headless, so the "GPU" here is a second software device: two copies of
/// the reference must agree to the pixel, which is what makes any
/// disagreement on a real backend the backend's. The hardware run (Impeller
/// on a phone, WebGL2, WebGPU) is the same call through
/// `ext.flutter3d.render.parity`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_core/formats.dart' show decodeImagePure;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/trace.dart';
import 'package:flutter_test/flutter_test.dart';

const int _side = 24;

CpuDevice _device() => CpuDevice(
  width: _side,
  height: _side,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// A lit box painted by a green texture that lives on [gpu], a second
/// untextured box beside it, and a camera on both.
({Scene scene, ParityFrame frame, MeshNode painted, MeshNode plain}) _stage(
  GraphicsDevice gpu, {
  bool keepPlainSource = true,
}) {
  final texture = gpu.createTextureFromPixels(
    width: 2,
    height: 2,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: ByteData.sublistView(
      Uint8List.fromList(<int>[
        for (var i = 0; i < 4; i++) ...<int>[20, 220, 40, 255],
      ]),
    ),
  );
  final scene = Scene()
    ..add(
      LightNode(type: LightType.directional, name: 'sun')
        ..intensity = 3 * LightNode.legacyUnit
        ..setLocalForward(Vector3(-0.4, -1, -0.5)),
    );
  final painted = MeshNode(
    DeviceMesh.upload(gpu, CuboidShape().build(layout: VertexLayout.standard)),
    RenderMaterial(albedo: texture, name: 'painted'),
    name: 'painted',
  )..setPosition(-0.6, 0, 0);
  final plain = MeshNode(
    DeviceMesh.upload(
      gpu,
      CuboidShape(size: Vector3.all(0.6)).build(layout: VertexLayout.standard),
      keepSourceData: keepPlainSource,
    ),
    RenderMaterial(baseColor: LinearColor.fromSrgb(0.9, 0.2, 0.1, 1)),
    name: 'plain',
  )..setPosition(0.7, 0, 0);
  scene
    ..add(painted)
    ..add(plain);
  final camera = CameraNode(name: 'eye')
    ..setPosition(0, 1.5, 4)
    ..lookAt(Vector3.zero());
  scene.add(camera);
  return (
    scene: scene,
    frame: ParityFrame(
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      width: _side,
      height: _side,
      settings: const RenderSettings(shadows: ShadowSettings(enabled: false)),
    ),
    painted: painted,
    plain: plain,
  );
}

void main() {
  test(
    'the reference agrees with itself to the pixel, textures and all',
    () async {
      // Mutation: leave the material's texture pointing at the "GPU" device's
      // handle during the software render, and the software frame is refused
      // or draws without green; skip the mesh copy, and nothing is drawn.
      final gpu = _device();
      final renderer = Renderer.create(device: gpu);
      final stage = _stage(gpu);
      final report = await probeParity(renderer, stage.frame);

      expect(report.cpuRefused, isNull);
      expect(report.notMirrored, isEmpty);
      // The backend by its id, as every other surface types it, and by the
      // name a person reads. Mutation: hand `backendName` to `backend`.
      expect(report.backend, BackendId.cpu);
      expect(report.backendName, gpu.backendName);
      expect(report.summary()['backend'], 'cpu');
      expect(report.differing, 0, reason: '$report');
      expect(report.gpu, report.cpu);
      final green = <int>[
        for (var i = 0; i < report.cpu.length; i += 4)
          if (report.cpu[i + 1] > report.cpu[i] + 60) i,
      ];
      expect(green, isNotEmpty, reason: 'the software frame has the texture');
      renderer.dispose();
    },
  );

  test(
    'the software frame binds only what lives on the software device',
    () async {
      // Mutation: leave a material's texture or a node's mesh pointing at the
      // game's device during the software render. A software stand-in for the
      // GPU samples another software device's texture without complaint, so
      // the pixels alone cannot tell; the trace can: every texture bound and
      // every buffer drawn was made by the reference device.
      final gpu = _device();
      final renderer = Renderer.create(device: gpu);
      final reference = RecordingDevice(_device());
      final asked = <ParityReferenceRequest>[];
      final report = await probeParity(
        renderer,
        _stage(gpu).frame,
        reference: (ParityReferenceRequest request) {
          asked.add(request);
          return reference;
        },
      );
      expect(report.differing, 0);
      // The size the frame is drawn at, handed in one request.
      expect(asked.single.width, report.width);
      expect(asked.single.height, report.height);

      final textures = <int>{};
      final buffers = <int>{};
      final bound = <int>{};
      final drawn = <int>{};
      for (final event in reference.events) {
        switch (event) {
          case TraceCreateTexture(:final id) ||
              TraceCreateTextureFromPixels(:final id) ||
              TraceCreateCubeTextureFromPixels(:final id) ||
              TraceCreateCubeRenderTarget(:final id):
            textures.add(id);
          case TraceUploadGeometry(:final id):
            buffers.add(id);
          case TraceBindTexture(:final texture):
            bound.add(texture);
          case TraceBindVertexBuffer(buffer: final range):
            drawn.add(range.buffer);
          default:
        }
      }
      expect(bound, isNotEmpty);
      expect(bound.difference(textures), isEmpty, reason: 'a foreign texture');
      expect(drawn.difference(buffers), isEmpty, reason: 'a foreign mesh');
      renderer.dispose();
    },
  );

  test('and the game\'s scene is exactly as it was afterwards', () async {
    // Mutation: drop the restore, and the game's next frame draws handles
    // from a device that has been disposed.
    final gpu = _device();
    final renderer = Renderer.create(device: gpu);
    final stage = _stage(gpu, keepPlainSource: false);
    final mesh = stage.painted.mesh;
    final albedo = stage.painted.material.albedo;
    await probeParity(renderer, stage.frame);

    expect(identical(stage.painted.mesh, mesh), isTrue);
    expect(identical(stage.painted.material.albedo, albedo), isTrue);
    expect(stage.plain.isVisible, isTrue, reason: 'the hidden node is back');
    renderer.dispose();
  });

  test('a mesh with no vertices on the CPU is named and left out', () async {
    // Mutation: draw the GPU handle on the software device instead of
    // hiding it, and the probe fails outright rather than reporting.
    final gpu = _device();
    final renderer = Renderer.create(device: gpu);
    final report = await probeParity(
      renderer,
      _stage(gpu, keepPlainSource: false).frame,
    );

    expect(report.cpuRefused, isNull);
    expect(report.notMirrored.single, contains('"plain"'));
    expect(report.notMirrored.single, contains('keepSourceData: false'));
    expect(
      report.differing,
      greaterThan(0),
      reason: 'the red box is in the GPU frame and not the software one',
    );
    final red = <int>[
      for (var i = 0; i < report.difference.length; i += 4)
        if (report.difference[i] >= 128 && report.difference[i + 1] == 0) i,
    ];
    expect(red.length, report.differing, reason: 'the picture marks them');
    renderer.dispose();
  });

  test(
    'the bundle carries both frames, the difference and the capture',
    () async {
      // Mutation: leave the capture out when it was asked for, or write a
      // frame that is not a PNG of the frame's size.
      final gpu = _device();
      final renderer = Renderer.create(device: gpu);
      final report = await probeParity(
        renderer,
        _stage(gpu).frame,
        capture: true,
      );
      final bundle =
          jsonDecode(jsonEncode(report.toJson(notes: 'on a phone')))
              as Map<String, Object?>;

      expect(bundle['format'], ParityReport.fileFormat);
      expect(bundle['notes'], 'on a phone');
      expect(bundle['differing'], 0);
      for (final key in <String>['gpu', 'cpu', 'difference']) {
        final image = await decodeImagePure(
          base64Decode(bundle[key]! as String),
        );
        expect((image.width, image.height), (_side, _side), reason: key);
      }
      final capture = FrameCapture.fromJson(
        bundle['capture']! as Map<String, Object?>,
      );
      expect(capture.passes, isNotEmpty);
      renderer.dispose();
    },
  );

  test(
    'parity refuses without a renderer or a frame, and says what to pass',
    () async {
      expect(
        (await renderParity(null, null, const <String, String>{}))['refused'],
        contains('no renderer'),
      );
      final gpu = _device();
      final renderer = Renderer.create(device: gpu);
      expect(
        (await renderParity(
          renderer,
          null,
          const <String, String>{},
        ))['refused'],
        contains('parityFrame'),
      );
      expect(
        (await renderParity(renderer, _stage(gpu).frame, const <String, String>{
          'channel': '300',
        }))['refused'],
        contains('0 to 255'),
      );
      final answer = await renderParity(
        renderer,
        _stage(gpu).frame,
        const <String, String>{},
      );
      expect(
        (answer['bundle']! as Map<String, Object?>)['format'],
        ParityReport.fileFormat,
      );
      renderer.dispose();
    },
  );
}
