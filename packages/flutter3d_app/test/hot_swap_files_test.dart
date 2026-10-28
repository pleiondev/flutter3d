/// Hot reload beyond the code: a swap that runs when a file changes, and
/// the files it swaps besides shaders, models and images: a material's
/// source compiled while the game runs, a pipeline document, a level with
/// the run's state kept across it. Each refusal is named in the report.
///
///     flutter test test/hot_swap_files_test.dart
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d/flutter3d.dart' as engine show RenderMaterial;
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show encodeMaterialSection;
import 'package:flutter_test/flutter_test.dart';

/// A bundle an application loaded from bytes, refreshed from what it reads.
final class _Library with ShaderLibrary, LoadedShaderLibrary {
  final List<ByteData> refreshes = <ByteData>[];

  @override
  String get name => 'game';

  @override
  ShaderHandle? operator [](String name) => null;

  @override
  void refresh(ByteData bytes) => refreshes.add(bytes);
}

ByteData _bytes(List<int> values) =>
    ByteData.sublistView(Uint8List.fromList(values));

Uint8List _json(Map<String, Object?> document) =>
    Uint8List.fromList(utf8.encode(jsonEncode(document)));

Uint8List _pipeline(List<Map<String, Object?>> anchors) => _json(
  <String, Object?>{'format': 'f3d.pipeline', 'version': 2, 'anchors': anchors},
);

CpuDevice _device({int size = 16}) => CpuDevice(
  width: size,
  height: size,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
  materialCompiler: materialLanguageCompiler,
);

void main() {
  group('on a file change', () {
    test('a burst of changes runs one swap once it settles', () async {
      // Mutation: swap on every event, and an editor's save of three files
      // runs three swaps, two of them on files half written.
      final library = _Library();
      var current = _bytes(<int>[1]);
      final swap = HotSwap(enabled: true)
        ..registerLibrary(
          library,
          read: () async => current,
          loadedFrom: current,
        );
      final changes = StreamController<Object?>();
      final reports = <HotSwapReport>[];
      final watching = swap.watch(
        changes.stream,
        settle: const Duration(milliseconds: 20),
        onSwapped: reports.add,
      );

      current = _bytes(<int>[2]);
      changes
        ..add('a')
        ..add('b')
        ..add('c');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(reports, hasLength(1));
      expect(reports.single.refreshed, <String>['game']);
      expect(swap.swaps.value, 1);

      watching.cancel();
      current = _bytes(<int>[3]);
      changes.add('d');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(reports, hasLength(1), reason: 'no longer watched');
      await changes.close();
    });

    test('nothing is watched outside a debug build', () async {
      final swap = HotSwap(enabled: false);
      final changes = StreamController<Object?>.broadcast();
      final reports = <HotSwapReport>[];
      swap.watch(changes.stream, onSwapped: reports.add);
      expect(changes.hasListener, isFalse);
      await changes.close();
    });

    test('the last report is kept for a tool that asks after the '
        'swap', () async {
      // Mutation: forget the report once returned, and an editor asking
      // after a hot reload hears of no refusal, since the second swap finds
      // the refused bytes already seen.
      final swap = HotSwap(enabled: true)
        ..registerLevel(
          'assets_src/levels/yard.level.json',
          read: () async => Uint8List.fromList(<int>[2]),
          rebuild: (LevelRebuildRequest request) async =>
              throw StateError('no floor'),
          loadedFrom: Uint8List.fromList(<int>[1]),
        );
      expect(swap.lastReport, isNull);
      final report = await swap.swap();
      expect(swap.lastReport, same(report));
      expect(swap.lastReport!.refused.single, contains('no floor'));
      expect((await swap.swap()).refused, isEmpty);
    });
  });

  group('a material from its source', () {
    test('an edited source is compiled while the game runs where the '
        'backend compiles', () async {
      // Mutation: leave out the source watch, and an edit waits for the
      // build hook and a hot reload to be seen.
      ByteData bundle(String source) => ShaderBundle(
        name: 'paint',
        sdk: '',
        stages: const <ShaderBundleStage>[
          ShaderBundleStage('Paint', fragment: true),
        ],
        sections: <String, ByteData>{
          ShaderBundle.materialSection: encodeMaterialSection(<String, String>{
            'Paint': source,
          }),
        },
      ).encode();
      const red =
          'material Paint { fragment { return vec4(1.0, 0.0, 0.0, 1.0); } }';
      const blue =
          'material Paint { fragment { return vec4(0.0, 0.0, 1.0, 1.0); } }';
      var source = red;
      const size = 16;
      final device = _device(size: size);
      final swap = HotSwap(enabled: true);
      final loaded = await swap.loadMaterial(
        'assets_src/fx/paint.f3dmat',
        device: device,
        read: () async => bundle(red),
        readSource: () async => source,
      );
      final renderer = Renderer.create(
        device: device,
        materials: loaded.library,
      );
      swap.registerRenderer(renderer);
      final camera = CameraNode()..setPosition(0.0, 0.0, 3.0);
      final scene = Scene()
        ..add(camera)
        ..add(
          MeshNode(
            DeviceMesh.upload(device, CuboidShape().build()),
            engine.RenderMaterial(lighting: loaded.materials['Paint']),
          ),
        );
      Future<List<int>> center() async {
        final frame = renderer.render(
          width: size,
          height: size,
          scene: scene,
          views: <CameraView>[CameraView(camera: camera)],
          settings: const RenderSettings(
            bloom: BloomSettings(enabled: false),
            tonemap: false,
          ),
        );
        final pixels = await device.readback(frame.frame);
        final at = ((size ~/ 2) * size + size ~/ 2) * 4;
        return <int>[pixels.getUint8(at), pixels.getUint8(at + 2)];
      }

      expect(await center(), <int>[255, 0]);
      expect((await swap.swap()).compiled, isEmpty);

      source = blue;
      final report = await swap.swap();
      expect(report.compiled, <String>['assets_src/fx/paint.f3dmat']);
      expect(report.refused, isEmpty);
      expect(await center(), <int>[0, 255]);

      // A source with a mistake keeps the last program that compiled, and
      // the report names the file and the line.
      source = 'material Paint { fragment { return vec4(; } }';
      final broken = await swap.swap();
      expect(broken.compiled, isEmpty);
      expect(broken.refused.single, startsWith('assets_src/fx/paint.f3dmat'));
      expect(await center(), <int>[0, 255]);
    });

    test('a backend that compiles ahead of time refuses, saying the hook '
        'rebuilds the bundle', () async {
      final swap = HotSwap(enabled: true);
      var source = 'material Paint { fragment { return vec4(1.0); } }';
      final library = _Library();
      final materials = swap.registerMaterialSource(
        'assets_src/fx/paint.f3dmat',
        library,
        backend: BackendId.impeller,
        readSource: () async => source,
        loadedFrom: source,
      );
      expect(materials, isNotNull);
      source = 'material Paint { fragment { return vec4(0.5); } }';
      final report = await swap.swap();
      expect(report.compiled, isEmpty);
      expect(library.refreshes, isEmpty);
      expect(report.refused.single, contains('assets_src/fx/paint.f3dmat'));
      expect(report.refused.single, contains('build hook'));
    });

    test('a compiler of the game\'s own is told the source, the file and '
        'the backend', () async {
      // Mutation: hand the hook the text alone, and a compiler that serves
      // two backends cannot tell which this swap is for.
      final swap = HotSwap(enabled: true);
      var source = 'material Paint { fragment { return vec4(1.0); } }';
      final library = _Library();
      final asked = <MaterialSourceCompileRequest>[];
      swap.registerMaterialSource(
        'assets_src/fx/paint.f3dmat',
        library,
        backend: BackendId.cpu,
        readSource: () async => source,
        compile: (MaterialSourceCompileRequest request) {
          asked.add(request);
          return const ShaderBundle(
            name: 'paint',
            sdk: '',
            stages: <ShaderBundleStage>[],
          );
        },
        loadedFrom: source,
      );
      source = 'material Paint { fragment { return vec4(0.5); } }';
      final report = await swap.swap();
      expect(report.compiled, <String>['assets_src/fx/paint.f3dmat']);
      expect(asked.single.source, source);
      expect(asked.single.from, 'assets_src/fx/paint.f3dmat');
      expect(asked.single.backend, BackendId.cpu);
      expect(library.refreshes, hasLength(1));
    });
  });

  group('a pipeline document', () {
    test('a changed document takes the old one\'s place in the frame, and '
        'one that will not apply keeps the old', () async {
      // Mutation: apply the new document without taking the old one back,
      // and both anchors stand in the frame.
      final renderer = Renderer.create(device: _device());
      final steps = renderer.renderSteps;
      var current = _pipeline(<Map<String, Object?>>[
        <String, Object?>{'name': 'game.glow', 'after': 'f3d.after_bloom'},
      ]);
      final swap = HotSwap(enabled: true);
      final pipeline = await swap.loadPipeline(
        'assets_src/game.pipeline.json',
        renderer: renderer,
        read: () async => current,
      );
      expect(steps.anchorNamed('game.glow'), isNotNull);
      expect(pipeline.document.anchors.single.name, 'game.glow');

      current = _pipeline(<Map<String, Object?>>[
        <String, Object?>{'name': 'game.haze', 'after': 'f3d.after_bloom'},
      ]);
      final report = await swap.swap();
      expect(report.pipelines, <String>['assets_src/game.pipeline.json']);
      expect(steps.anchorNamed('game.glow'), isNull);
      expect(steps.anchorNamed('game.haze'), isNotNull);
      expect(pipeline.document.anchors.single.name, 'game.haze');

      current = _pipeline(<Map<String, Object?>>[
        <String, Object?>{'name': 'game.fog', 'after': 'game.nowhere'},
      ]);
      final refused = await swap.swap();
      expect(refused.pipelines, isEmpty);
      expect(
        refused.refused.single,
        startsWith('assets_src/game.pipeline.json: '),
      );
      expect(steps.anchorNamed('game.fog'), isNull);
      expect(steps.anchorNamed('game.haze'), isNotNull, reason: 'kept');
      expect(pipeline.document.anchors.single.name, 'game.haze');

      current = utf8.encode('not json');
      expect((await swap.swap()).refused.single, contains('not JSON'));
      expect(steps.anchorNamed('game.haze'), isNotNull);

      swap.forgetPipeline(pipeline);
      expect(steps.anchorNamed('game.haze'), isNotNull, reason: 'still drawn');
      pipeline.cancel();
      expect(steps.anchorNamed('game.haze'), isNull);
    });
  });

  group('a level', () {
    test('a changed level is built again and the run goes on where it '
        'was', () async {
      // Mutation: rebuild without the snapshot, and an edit to a wall puts
      // every entity back where the level starts them.
      final loop = EngineLoop(input: InputState());
      final spawned = <Entity>[for (var i = 0; i < 3; i++) loop.world.spawn()];
      loop.runSteps(4);
      final before = loop.digest();
      final built = <int>[];
      final asked = <LevelRebuildRequest>[];
      var current = Uint8List.fromList(<int>[1]);
      final swap = HotSwap(enabled: true);
      swap.registerLevel(
        'assets_src/levels/crypt.level.json',
        read: () async => current,
        rebuild: (LevelRebuildRequest request) async {
          asked.add(request);
          built.add(request.bytes.first);
          // A new level starts with nothing in it.
          spawned.forEach(loop.world.despawn);
        },
        loop: loop,
        loadedFrom: current,
      );
      expect((await swap.swap()).levels, isEmpty);

      current = Uint8List.fromList(<int>[2]);
      final report = await swap.swap();
      expect(report.levels, <String>['assets_src/levels/crypt.level.json']);
      expect(built, <int>[2]);
      // The rebuild is told which file and which run, not the bytes alone.
      expect(asked.single.path, 'assets_src/levels/crypt.level.json');
      expect(asked.single.loop, same(loop));
      expect(loop.world.length, 3);
      expect(loop.digest(), before);
    });

    test('a level that will not build keeps the one that did, and says '
        'why', () async {
      final loop = EngineLoop(input: InputState());
      loop.world.spawn();
      var current = Uint8List.fromList(<int>[1]);
      final swap = HotSwap(enabled: true);
      swap.registerLevel(
        'assets_src/levels/crypt.level.json',
        read: () async => current,
        rebuild: (LevelRebuildRequest request) async =>
            throw const FormatException('a brush with no faces'),
        loop: loop,
        loadedFrom: current,
      );
      current = Uint8List.fromList(<int>[2]);
      final report = await swap.swap();
      expect(report.levels, isEmpty);
      expect(
        report.refused.single,
        'assets_src/levels/crypt.level.json: '
        'FormatException: a brush with no faces',
      );
      expect(loop.world.length, 1);
    });
  });
}
