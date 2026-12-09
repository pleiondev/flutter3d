/// The renderer's caches that a long session would grow without end, and the
/// ceilings that hold them — rc.4.
///
///     flutter test test/bounded_caches_test.dart
///
/// **A ceiling is only real if something counts what went over it.** Each
/// test here runs the long session in miniature — a series of captures, a
/// sweep through samplers — and reads the answer the way an application would,
/// from `Renderer.memoryReport` and `FrameCapture`, rather than from the
/// private maps behind them.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart' show MipChain;
import 'package:flutter_test/flutter_test.dart';

const int _size = 32;

({CpuDevice device, Renderer renderer, Scene scene}) _built({
  int cubes = 1,
  RenderMaterial Function(CpuDevice device, int index)? material,
}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final scene = Scene();
  for (var i = 0; i < cubes; i++) {
    scene.add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape(size: Vector3.all(1.4)).build()),
        material?.call(device, i) ??
            RenderMaterial(
              name: 'cube',
              baseColor: LinearColor.fromSrgb(0.9, 0.5, 0.2, 1.0),
            ),
        name: 'cube $i',
      ),
    );
  }
  scene
    ..add(
      LightNode(intensity: 6.0 * LightNode.legacyUnit)
        ..setPosition(2.0, 3.0, 4.0)
        ..lookAt(Vector3.zero()),
    )
    ..add(
      CameraNode()
        ..setPosition(0.0, 0.0, 4.0)
        ..lookAt(Vector3.zero()),
    );
  return (
    device: device,
    renderer: Renderer.create(device: device),
    scene: scene,
  );
}

void _draw(
  ({CpuDevice device, Renderer renderer, Scene scene}) it, {
  RenderSettings settings = const RenderSettings(),
}) {
  it.renderer.render(
    width: _size,
    height: _size,
    scene: it.scene,
    views: <CameraView>[
      CameraView(
        camera: it.scene.cameras.single,
        clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
      ),
    ],
    settings: settings,
  );
}

/// The report's counter called [name].
int _reported(Renderer renderer, String name) =>
    renderer.memoryReport().counters[name]!;

/// How many sampler variants the report's caches line says are held.
int _variants(Renderer renderer) => renderer
    .memoryReport()
    .entries
    .singleWhere(
      (MemoryEntry e) =>
          e.category == MemoryCategory.caches &&
          e.label == 'anisotropic sampler variants',
    )
    .count;

void main() {
  group('a frame capture keeps no more pixels than its budget', () {
    test('a series of captures each stays under the budget', () async {
      // Mutation: keep every image whatever the budget says, and the first
      // capture's `imageBytes` is the whole frame's — twice the budget.
      final it = _built();
      final whole = it.renderer.captureNextFrame();
      _draw(it);
      final unbounded = await whole;
      expect(unbounded.imagesOverBudget, 0);
      expect(_reported(it.renderer, 'captureImagesOverBudget'), 0);

      final budget = unbounded.imageBytes ~/ 2;
      var over = 0;
      for (var frame = 0; frame < 10; frame++) {
        final next = it.renderer.captureNextFrame(imageBudgetBytes: budget);
        _draw(it);
        final capture = await next;
        expect(capture.imageBytes, lessThanOrEqualTo(budget));
        expect(capture.imagesOverBudget, greaterThan(0));
        over += capture.imagesOverBudget;
      }
      // The overflow counter in the report is every capture's, summed.
      // Mutation: leave the renderer's count alone, and this reads nought.
      expect(_reported(it.renderer, 'captureImagesOverBudget'), over);
      // And in the JSON a tool reads. Mutation: leave `counters` out of
      // `MemoryReport.toJson`, and the extension answers without them.
      expect(
        it.renderer.memoryReport().toJson()['counters'],
        containsPair('captureImagesOverBudget', over),
      );
    });

    test('an image over the budget keeps its thumbnail and says why', () async {
      // Mutation: drop the pixels without a thumbnail, and no image is left
      // for the list below to hold.
      final it = _built();
      final next = it.renderer.captureNextFrame(imageBudgetBytes: 0);
      _draw(it);
      final capture = await next;

      final images = <CapturedImage>[
        for (final pass in capture.passes)
          for (final image in pass.images)
            if (image.width > 0 && image.thumbnail != null) image,
      ];
      expect(images, isNotEmpty);
      for (final image in images) {
        expect(image.pixels, isNull);
        expect(image.refused, contains('budget'));
      }
      expect(capture.imageBytes, 0);
    });

    test('the count goes into the file and comes back', () async {
      // Mutation: leave `imagesOverBudget` out of `_known`, and the read-back
      // keeps it twice — once counted, once in `unknown`.
      final it = _built();
      final next = it.renderer.captureNextFrame(imageBudgetBytes: 0);
      _draw(it);
      final capture = await next;
      expect(capture.imagesOverBudget, greaterThan(0));

      final json = capture.toJson();
      expect(json['imagesOverBudget'], capture.imagesOverBudget);
      final reread = FrameCapture.parse(jsonEncode(json));
      expect(reread.imagesOverBudget, capture.imagesOverBudget);
      expect(reread.unknown, isEmpty);
    });
  });

  group('the anisotropic sampler variants are bounded', () {
    /// A material sampling a small mipped texture through a trilinear
    /// sampler of its own: [index] sets the level clamp, so every material
    /// is a distinct key in the renderer's cache.
    RenderMaterial distinct(CpuDevice device, int index) {
      const size = 4;
      final base = ByteData.sublistView(
        Uint8List.fromList(List<int>.filled(size * size * 4, 200)),
      );
      return RenderMaterial(name: 'sampled $index')
        ..albedo = device.createTextureFromPixels(
          width: size,
          height: size,
          format: TextureFormat.r8g8b8a8UNormInt,
          pixels: base,
          mipLevels: MipChain.build(base, size, size),
        )
        ..albedoSampler = SamplerDescriptor(
          minFilter: MinMagFilter.linear,
          magFilter: MinMagFilter.linear,
          mipFilter: MipFilter.linear,
          widthAddressMode: SamplerAddressMode.repeat,
          heightAddressMode: SamplerAddressMode.repeat,
          lodMaxClamp: 1.0 + index,
        );
    }

    test('past the limit the oldest go, and the report counts them', () {
      // Mutation: drop the loop that evicts, and the report holds all ten.
      final it = _built(cubes: 10, material: distinct);
      it.renderer.anisotropicSamplerLimit = 4;
      _draw(it, settings: const RenderSettings(anisotropy: 4));

      expect(_variants(it.renderer), 4);
      expect(_reported(it.renderer, 'anisotropicSamplersReleased'), 6);
    });

    test('a new level replaces a variant and gives the old one back', () {
      // Mutation: replace without releasing, and nothing is counted.
      final it = _built(cubes: 2, material: distinct);
      _draw(it, settings: const RenderSettings(anisotropy: 4));
      expect(_variants(it.renderer), 2);
      expect(_reported(it.renderer, 'anisotropicSamplersReleased'), 0);

      _draw(it, settings: const RenderSettings(anisotropy: 8));
      expect(_variants(it.renderer), 2);
      expect(_reported(it.renderer, 'anisotropicSamplersReleased'), 2);
    });

    test('the limit is at least one', () {
      final it = _built();
      expect(
        () => it.renderer.anisotropicSamplerLimit = 0,
        throwsArgumentError,
      );
    });
  });

  group('the caches are a category of their own', () {
    test('a drawn frame\'s pipelines are counted as caches', () {
      // Mutation: leave the pipelines line under `shaders`, and the caches
      // of a renderer that drew hold no pipeline.
      final it = _built();
      _draw(it);
      final report = it.renderer.memoryReport();
      final pipelines = report.entries.singleWhere(
        (MemoryEntry e) => e.label == 'pipelines',
      );
      expect(pipelines.category, MemoryCategory.caches);
      expect(pipelines.count, greaterThan(0));
      expect(report.countOf(MemoryCategory.caches), greaterThan(0));
    });
  });
}
