/// The engine's own bundle is built for the SDK it runs on (amendment 4):
/// the project's copy first, the shipped one as a fallback held to the same
/// SDK, and either refused by name when it was compiled on another.
///
///     flutter test test/engine_bundle_test.dart
///
/// Mutation: return the section without `impellerSectionOf` in
/// `engineSectionOf`, and a bundle from another SDK loads; drop the engine
/// comparison, and a bundle from another engine on the same Dart loads.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/flutter3d_impeller.dart'
    show GpuRenderBackend, stampedEngineBundle;
import 'package:flutter3d_impeller/src/gpu_loaded_shaders.dart';
import 'package:flutter3d_shaders/flutter3d_shaders.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stand-in `impellerc` output: bytes that are not the container's magic.
final List<int> _compiled = utf8.encode('IPLR-not-a-real-flatbuffer');

const String _manifest =
    '{"MeshVertex": {"type": "vertex", "file": "shaders/mesh.vert"},'
    ' "Pbr": {"type": "fragment", "file": "shaders/lighting/pbr.frag"}}';

const String _engine = '5f77625673248ee5846fbcaf5d3e1a3878386fd7';

ByteData _stamped(String dart, {String engine = _engine}) =>
    stampedEngineBundle(
      _compiled,
      manifest: _manifest,
      dart: dart,
      engine: engine,
    );

List<int> _bytesOf(ByteData section) =>
    section.buffer.asUint8List(section.offsetInBytes, section.lengthInBytes);

/// The engine revision a bundle was stamped with and the one running it.
final class _Engines {
  const _Engines(this.stamped, this.running);

  final String stamped;
  final String? running;
}

void main() {
  test('the build writes the engine container with its stamp', () {
    final bundle = ShaderBundle.decode(_stamped('3.12.0'));
    expect(bundle.name, 'flutter3d');
    expect(bundle.sdk, '3.12.0');
    expect(bundle.names, <String>['MeshVertex', 'Pbr']);
    expect(bundle.stages.first.fragment, isFalse);
    final stamp = EngineBundleStamp.decode(
      bundle.section(EngineBundleStamp.section),
    )!;
    expect(stamp.engine, startsWith('5f7762'));
    expect(stamp.dart, '3.12.0');
    expect(stamp.stages, 2);
    expect(stamp.full, isTrue);
  });

  test('a bundle built on this SDK hands back its compiled section', () {
    final section = engineSectionOf(
      _stamped('3.12.0'),
      asset: EngineBundleStamp.projectAsset,
      running: '3.12.0',
      fromProject: true,
    );
    expect(_bytesOf(section), _compiled);
  });

  test('impellerc output from a checkout passes through unchecked', () {
    final raw = Uint8List.fromList(_compiled).buffer.asByteData();
    expect(
      engineSectionOf(
        raw,
        asset: GpuRenderBackend.defaultBundleAsset,
        running: '3.12.0',
        fromProject: false,
      ),
      same(raw),
    );
  });

  test('the project\'s bundle from another SDK is refused as stale', () {
    expect(
      () => engineSectionOf(
        _stamped('3.11.0'),
        asset: EngineBundleStamp.projectAsset,
        running: '3.12.0',
        fromProject: true,
      ),
      throwsA(
        isA<ShaderBundleException>()
            .having((e) => e.stale, 'stale', isTrue)
            .having((e) => e.asset, 'asset', EngineBundleStamp.projectAsset)
            .having((e) => e.message, 'message', contains('engine 5f7762'))
            .having((e) => e.advice, 'advice', contains('again')),
      ),
    );
  });

  test('the shipped bundle from another SDK asks for the hook', () {
    expect(
      () => engineSectionOf(
        _stamped('3.11.0'),
        asset: GpuRenderBackend.defaultBundleAsset,
        running: '3.12.0',
        fromProject: false,
      ),
      throwsA(
        isA<ShaderBundleException>()
            .having((e) => e.stale, 'stale', isTrue)
            .having((e) => e.advice, 'advice', contains('hook/build.dart'))
            .having(
              (e) => e.advice,
              'advice',
              contains('dart run flutter3d_build:init'),
            ),
      ),
    );
  });

  test('a bundle from another engine on the same Dart is refused', () async {
    await expectLater(
      loadEngineShaderLibrary(
        GpuRenderBackend.defaultBundleAsset,
        running: '3.12.0',
        engine: 'c0ffee0000000000000000000000000000000000',
        load: (key) async =>
            key == EngineBundleStamp.projectAsset ? _stamped('3.12.0') : null,
      ),
      throwsA(
        isA<ShaderBundleException>()
            .having((e) => e.stale, 'stale', isTrue)
            .having((e) => e.asset, 'asset', EngineBundleStamp.projectAsset)
            .having((e) => e.message, 'message', contains('engine c0ffee'))
            .having((e) => e.advice, 'advice', contains('again')),
      ),
    );
  });

  test('an engine named by its short revision is the same engine', () {
    // FlutterVersion.engineRevision is the ten-character form; the build
    // stamps the whole hash from bin/cache/engine.stamp.
    for (final _Engines(:stamped, :running) in <_Engines>[
      _Engines(_engine, _engine.substring(0, 10)),
      _Engines(_engine.substring(0, 10), _engine),
    ]) {
      expect(
        _bytesOf(
          engineSectionOf(
            _stamped('3.12.0', engine: stamped),
            asset: EngineBundleStamp.projectAsset,
            running: '3.12.0',
            engine: running,
            fromProject: true,
          ),
        ),
        _compiled,
        reason: 'stamped "$stamped", running "$running"',
      );
    }
    expect(
      () => engineSectionOf(
        _stamped('3.12.0'),
        asset: EngineBundleStamp.projectAsset,
        running: '3.12.0',
        engine: 'c0ffee0000',
        fromProject: true,
      ),
      throwsA(isA<ShaderBundleException>()),
    );
  });

  test('an engine either side does not know is not checked', () {
    for (final _Engines(:stamped, :running) in <_Engines>[
      const _Engines('', _engine),
      const _Engines(_engine, ''),
      const _Engines(_engine, null),
    ]) {
      expect(
        _bytesOf(
          engineSectionOf(
            _stamped('3.12.0', engine: stamped),
            asset: EngineBundleStamp.projectAsset,
            running: '3.12.0',
            engine: running,
            fromProject: true,
          ),
        ),
        _compiled,
        reason: 'stamped "$stamped", running "$running"',
      );
    }
  });

  test('a project\'s own script stamps its bundle on public API', () {
    // What a script writes to flutter3d_generated/shaders/ without the hook.
    final written = stampedEngineBundle(
      _compiled,
      manifest: _manifest,
      dart: '3.12.0',
      engine: _engine,
    );
    expect(
      _bytesOf(
        engineSectionOf(
          written,
          asset: EngineBundleStamp.projectAsset,
          running: '3.12.0',
          engine: _engine,
          fromProject: true,
        ),
      ),
      _compiled,
    );
    expect(
      () => engineSectionOf(
        written,
        asset: EngineBundleStamp.projectAsset,
        running: '3.13.0',
        engine: _engine,
        fromProject: true,
      ),
      throwsA(
        isA<ShaderBundleException>().having((e) => e.stale, 'stale', isTrue),
      ),
    );
  });

  test('the project\'s bundle is read before the shipped one', () async {
    final asked = <String>[];
    await expectLater(
      loadEngineShaderLibrary(
        GpuRenderBackend.defaultBundleAsset,
        running: '3.12.0',
        load: (key) async {
          asked.add(key);
          return key == EngineBundleStamp.projectAsset
              ? _stamped('3.11.0')
              : _stamped('3.12.0');
        },
      ),
      throwsA(
        isA<ShaderBundleException>().having(
          (e) => e.asset,
          'asset',
          EngineBundleStamp.projectAsset,
        ),
      ),
    );
    expect(asked, <String>[EngineBundleStamp.projectAsset]);
  });

  test('no bundle at all names both places', () async {
    await expectLater(
      loadEngineShaderLibrary(
        GpuRenderBackend.defaultBundleAsset,
        running: '3.12.0',
        load: (_) async => null,
      ),
      throwsA(
        isA<ShaderBundleException>().having(
          (e) => e.message,
          'message',
          contains(EngineBundleStamp.projectAsset),
        ),
      ),
    );
  });
}
