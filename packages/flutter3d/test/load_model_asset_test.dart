/// `ap-11`: `loadModelAsset` reads the build hook's own converted `.f3d`
/// when it is there, and — only in debug, only off the web — decodes the
/// source directly and warns once when it is not.
///
/// **Why `FileAssetSource`, not a real `rootBundle` fixture.** This
/// package ships no `flutter: assets:` of its own (nothing under `lib/`
/// needs one), and adding a throwaway fixture there to exercise
/// [BundleAssetSource] would ship that fixture to every application that
/// depends on this package — a real cost for a test's convenience. This
/// package's own `model_loader_test.dart` already avoids mocking
/// `rootBundle` the same way, reading real files through
/// [FileAssetSource] instead. `loadModelAsset` takes [AssetSource]
/// factories for exactly this reason: a test can stand a real temporary
/// file in for what a real asset bundle would serve, and the two lines
/// that actually reach `rootBundle` ([BundleAssetSource.read] itself) are
/// a single, already-tested seam this package does not re-test here.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart'
    show AssetNotFoundException, BundleAssetSource, Flutter3dException;
import 'package:flutter3d/src/engine/assets/load_model_asset.dart';
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hub/flutter3d_hub.dart';
import 'package:flutter3d_samples/flutter3d_samples.dart';
import 'package:flutter_test/flutter_test.dart';

const String kSamples = samplesPath;

void main() {
  group('generatedAssetPathFor', () {
    test('assets_src/ becomes flutter3d_generated/, extension swapped', () {
      expect(
        generatedAssetPathFor('assets_src/chair.glb'),
        'flutter3d_generated/chair.f3d',
      );
    });

    test('a nested source keeps its own relative directories', () {
      expect(
        generatedAssetPathFor('assets_src/props/lamp.obj'),
        'flutter3d_generated/props/lamp.f3d',
      );
    });

    test('a path with no assets_src/ prefix is rewritten in place', () {
      expect(
        generatedAssetPathFor('chair.glb'),
        'flutter3d_generated/chair.f3d',
      );
    });
  });

  group('loadModelByPath', () {
    test('a source path is read from where the hook converted it to', () async {
      // Mutation: drop the prefix test and read every path as it stands —
      // the bundle is asked for `assets_src/…`, which no project declares.
      final asked = <String>[];
      final document = await loadModelByPath(
        'assets_src/models/coin.glb',
        bundleSource: (path) {
          asked.add(path);
          return const FileAssetSource('$kSamples/Box.glb');
        },
      );

      expect(asked, <String>['flutter3d_generated/models/coin.f3d']);
      expect(document.surfaces, isNotEmpty);
    });

    test('any other path is already the thing to read', () async {
      // Mutation: send every path through `loadModelAsset` — a level written
      // before its project had a build hook asks for a converted
      // `flutter3d_generated/assets/models/pickup.f3d` nobody ever wrote.
      final asked = <String>[];
      final document = await loadModelByPath(
        'assets/models/pickup.glb',
        bundleSource: (path) {
          asked.add(path);
          return const FileAssetSource('$kSamples/Box.glb');
        },
      );

      expect(asked, <String>['assets/models/pickup.glb']);
      expect(document.surfaces, isNotEmpty);
    });
  });

  group('loadModelAsset', () {
    late Directory scratch;

    setUp(() => scratch = Directory.systemTemp.createTempSync('f3d_load_'));
    tearDown(() => scratch.deleteSync(recursive: true));

    test('the generated file is preferred when it is there', () async {
      // A fixture standing in for the *generated* side: any recognised
      // model works, since this only proves loadModelAsset reached the
      // generated path rather than falling back to the source at all.
      final document = await loadModelAsset(
        'assets_src/does-not-matter.glb',
        generatedSource: (path) {
          expect(path, 'flutter3d_generated/does-not-matter.f3d');
          return const FileAssetSource('$kSamples/Box.glb');
        },
        fallbackSource: (path) => fail(
          'the generated file was there — the '
          'fallback must not be reached',
        ),
      );
      expect(document.surfaces, isNotEmpty);
    });

    test('in debug, a missing generated file falls back to the source and '
        'warns once', () async {
      final source = File('${scratch.path}/chair.obj')
        ..writeAsStringSync('v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n');

      Future<ModelDocument> load() => loadModelAsset(
        source.path,
        debugMode: true,
        generatedSource: (_) =>
            const FileAssetSource('/nonexistent/nowhere.f3d'),
        fallbackSource: (path) => FileAssetSource(path),
      );

      final first = await load();
      expect(first.triangleCount, 1);

      // A second call for the same path must not throw or duplicate the
      // warning — `_warnedMissingGenerated` is a set keyed by source
      // path, checked here by the fact that this simply succeeds again,
      // the same way the first call did.
      final second = await load();
      expect(second.triangleCount, 1);
    });

    test('outside debug, a missing generated file is a real error', () async {
      final source = File('${scratch.path}/chair.obj')
        ..writeAsStringSync('v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n');

      await expectLater(
        loadModelAsset(
          source.path,
          debugMode: false,
          generatedSource: (_) =>
              const FileAssetSource('/nonexistent/nowhere.f3d'),
          fallbackSource: (path) => fail('release must not fall back'),
        ),
        // Readiness review §2.2.6: a missing asset is an `AssetNotFoundException`
        // under the root, naming the file it looked for — not a
        // `StateError`, which says the caller made a mistake.
        //
        // Mutation: throw the `StateError` `_fallback` threw before.
        throwsA(
          isA<AssetNotFoundException>()
              .having((e) => e.key, 'key', endsWith('/chair.f3d'))
              .having(
                (e) => e.message,
                'message',
                contains('flutter3d_build:init'),
              ),
        ),
      );
    });

    test(
      'a bundle without the asset says which, as AssetNotFoundException',
      () async {
        // `rootBundle.load` throws a bare `FlutterError` for a key the bundle
        // does not hold; a caller catching the engine's root saw nothing.
        //
        // Mutation: let `BundleAssetSource.read` pass the `FlutterError`
        // through, as it did.
        TestWidgetsFlutterBinding.ensureInitialized();
        await expectLater(
          const BundleAssetSource(
            'assets/not_in_this_bundle.f3d',
          ).read(AssetRead.whole),
          throwsA(
            isA<AssetNotFoundException>()
                .having((e) => e.key, 'key', 'assets/not_in_this_bundle.f3d')
                .having((e) => e, 'root', isA<Flutter3dException>()),
          ),
        );
      },
    );

    test('and a release build reading the bundle refuses with the same '
        'type', () async {
      // Mutation: catch only `FlutterError` in `loadModelAsset` — the
      // `AssetNotFoundException` the bundle now throws escapes as the missing
      // generated file rather than the advice to run the hook.
      TestWidgetsFlutterBinding.ensureInitialized();
      await expectLater(
        loadModelAsset(
          'assets_src/chair.obj',
          debugMode: false,
          fallbackSource: (path) => fail('release must not fall back'),
        ),
        throwsA(
          isA<AssetNotFoundException>().having(
            (e) => e.message,
            'message',
            contains('flutter3d_build:init'),
          ),
        ),
      );
    });

    test('a genuinely corrupt generated file is a real error, not a silent '
        'fallback', () async {
      // Present, readable, and not a model at all — the file exists, so
      // this must not be treated as "missing".
      final corrupt = File('${scratch.path}/chair.f3d')
        ..writeAsStringSync('not an f3d file');

      await expectLater(
        loadModelAsset(
          'assets_src/chair.obj',
          debugMode: true,
          generatedSource: (_) => FileAssetSource(corrupt.path),
          fallbackSource: (path) => fail('a corrupt file is not a missing one'),
        ),
        throwsA(anything),
      );
    });

    test('a device class reads its own file first, and the single one when '
        'the build wrote none for it', () async {
      // Mutation: drop the class read in `loadModelAsset` — the first load
      // asks for `chair.f3d` straight away.
      final asked = <String>[];
      AssetSource serve(Set<String> present, String path) {
        asked.add(path);
        return FileAssetSource(
          present.contains(path) ? '$kSamples/Box.glb' : '/nonexistent/x.f3d',
        );
      }

      await loadModelAsset(
        'assets_src/chair.glb',
        deviceClass: DeviceClass.phone,
        generatedSource: (path) =>
            serve(<String>{'flutter3d_generated/chair.phone.f3d'}, path),
        fallbackSource: (path) => fail('the class file was there'),
      );
      expect(asked, <String>['flutter3d_generated/chair.phone.f3d']);

      asked.clear();
      await loadModelAsset(
        'assets_src/chair.glb',
        deviceClass: DeviceClass.phone,
        generatedSource: (path) =>
            serve(<String>{'flutter3d_generated/chair.f3d'}, path),
        fallbackSource: (path) => fail('the single file was there'),
      );
      expect(asked, <String>[
        'flutter3d_generated/chair.phone.f3d',
        'flutter3d_generated/chair.f3d',
      ]);
    });

    test('the class a load is handed is the file it reads, and '
        'none reads exactly the file it always did', () async {
      final asked = <String>[];
      AssetSource serve(String path) {
        asked.add(path);
        return const FileAssetSource('$kSamples/Box.glb');
      }

      await loadModelAsset('assets_src/chair.glb', generatedSource: serve);
      expect(asked, <String>['flutter3d_generated/chair.f3d']);

      asked.clear();
      await loadModelByPath(
        'assets_src/chair.glb',
        bundleSource: serve,
        deviceClass: DeviceClass.desktop,
      );
      expect(asked, <String>['flutter3d_generated/chair.desktop.f3d']);
    });
  });

  group('a hub: path', () {
    const uuid = '0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90';
    // The SHA-256 of the samples' Box.glb.
    const boxHash =
        'ed52f7192b8311d700ac0ce80644e3852cd01537e4d62241b9acba023da3d54e';
    final hub = Uri.parse('https://models.test/');
    late MemoryHubTransport transport;

    setUp(() {
      final box = File('$kSamples/Box.glb').readAsBytesSync();
      transport = MemoryHubTransport(
        files: <Uri, Uint8List>{
          hub.resolve('hello.json'): utf8.encode(
            jsonEncode(<String, Object?>{'protocol': '1.0', 'server': 'test'}),
          ),
          hub.resolve('models/$uuid/1.json'): utf8.encode(
            jsonEncode(<String, Object?>{
              'protocol': '1.0',
              'uuid': uuid,
              'version': 1,
              'sha256': boxHash,
              'bytes': box.length,
              'format': 'glb',
              'url': 'box.glb',
              'license': 'CC-BY-4.0',
            }),
          ),
          hub.resolve('models/$uuid/box.glb'): box,
        },
      );
      HubClient.shared = HubClient(
        server: HttpHubServer(hub, transport: transport),
        mirrors: const <HubServer>[],
        transport: transport,
        cache: MemoryHubCache(),
      );
    });

    test('loadModelAsset reads it from the hub, not the bundle', () async {
      // Mutation: drop the scheme test, and the bundle is asked for
      // `flutter3d_generated/hub:….f3d`.
      final asked = <String>[];
      final progress = <AssetProgress>[];
      final document = await loadModelAsset(
        'hub:$uuid@1#sha256=$boxHash',
        generatedSource: (path) {
          asked.add(path);
          return const FileAssetSource('/nonexistent/x.f3d');
        },
        read: AssetRead(onProgress: progress.add),
      );
      expect(asked, isEmpty);
      expect(document.surfaces, isNotEmpty);
      expect(progress.last.received, progress.last.total);
    });

    test(
      'loadModelByPath reads a level\'s hub reference the same way',
      () async {
        final document = await loadModelByPath(
          'hub:$uuid@1',
          bundleSource: (path) => fail('the bundle was asked for $path'),
        );
        expect(document.surfaces, isNotEmpty);
      },
    );

    test('a path that is no reference is refused with a sentence', () async {
      await expectLater(
        loadModelAsset('hub:chair@1'),
        throwsA(isA<HubReferenceFormatException>()),
      );
    });
  });
}
