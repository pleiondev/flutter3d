// Where each load stands, said as it moves: a cache's and a model
// decoder's loads go through the same open set of states, and a failure
// is said once, through the issue sink, never as a fourth channel.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Issue, Severity;
import 'package:test/test.dart';

/// A load that finishes when the test says, one completer per key.
final class _Loads {
  final Map<String, Completer<int>> pending = <String, Completer<int>>{};

  Future<int> call(String key) => (pending[key] = Completer<int>()).future;
}

/// A source with no bytes in it: whatever reads it fails.
final class _Missing extends AssetSource {
  const _Missing();

  @override
  String get key => 'missing.glb';

  @override
  Future<Uint8List> read(AssetRead request) async =>
      throw StateError('no such file');

  @override
  AssetUriResolver get resolveUri =>
      (AssetRequest request) async => throw StateError('no siblings');
}

void main() {
  group('AssetLoadState', () {
    test('is an open set, read back by name', () {
      expect(AssetLoadState.values, <AssetLoadState>[
        AssetLoadState.queued,
        AssetLoadState.loading,
        AssetLoadState.decoded,
        AssetLoadState.uploaded,
        AssetLoadState.failed,
      ]);
      for (final state in AssetLoadState.values) {
        expect(AssetLoadState.byName(state.name), same(state));
      }
      expect(AssetLoadState.byName('streaming'), isNull);
      expect(AssetLoadState.uploaded.isSettled, isTrue);
      expect(AssetLoadState.failed.isSettled, isTrue);
      expect(AssetLoadState.loading.isSettled, isFalse);
    });
  });

  group('ResourceCache load states', () {
    test('a load goes queued, loading, uploaded, in that order', () async {
      final loads = _Loads();
      final cache = ResourceCache<String, int>(
        load: loads.call,
        maxConcurrentLoads: 1,
      );
      final seen = <String>[];
      cache.loadStates.listen(
        (AssetLoadTransition<String> t) =>
            seen.add('${t.key}: ${t.previous?.name ?? '-'} -> ${t.state.name}'),
      );

      unawaited(cache.acquire('a'));
      unawaited(cache.acquire('b'));
      await pumpEventQueue();
      // One slot: b waits behind a.
      expect(cache.loadStateOf('a'), AssetLoadState.loading);
      expect(cache.loadStateOf('b'), AssetLoadState.queued);

      loads.pending['a']!.complete(1);
      await pumpEventQueue();
      expect(cache.loadStateOf('a'), AssetLoadState.uploaded);
      expect(cache.loadStateOf('b'), AssetLoadState.loading);
      expect(cache.loadStateOf('c'), isNull);

      expect(seen, <String>[
        'a: - -> queued',
        'a: queued -> loading',
        'b: - -> queued',
        'a: loading -> uploaded',
        'b: queued -> loading',
      ]);
    });

    test('a loader says it decoded between loading and uploaded', () async {
      final loads = _Loads();
      late final ResourceCache<String, int> cache;
      cache = ResourceCache<String, int>(
        load: (String key) async {
          final value = await loads(key);
          cache.reportLoadState(key, AssetLoadState.decoded);
          return value;
        },
      );
      final states = <AssetLoadState>[];
      cache.loadStates.listen(
        (AssetLoadTransition<String> t) => states.add(t.state),
      );
      unawaited(cache.acquire('a'));
      await pumpEventQueue();
      loads.pending['a']!.complete(7);
      await pumpEventQueue();
      expect(states, <AssetLoadState>[
        AssetLoadState.queued,
        AssetLoadState.loading,
        AssetLoadState.decoded,
        AssetLoadState.uploaded,
      ]);
      // A state the cache owns is not a loader's to say.
      expect(
        () => cache.reportLoadState('a', AssetLoadState.failed),
        throwsArgumentError,
      );
      // Nothing is said for a key that is not loading any more.
      cache.reportLoadState('a', AssetLoadState.decoded);
      await pumpEventQueue();
      expect(states, hasLength(4));
    });

    test('a failure is said through the issue sink, and the state carries '
        'no error', () async {
      final issues = <Issue>[];
      final cache = ResourceCache<String, int>(
        load: (String key) async => throw StateError('no $key here'),
        onIssue: issues.add,
      );
      final transitions = <AssetLoadTransition<String>>[];
      cache.loadStates.listen(transitions.add);

      await expectLater(cache.acquire('a'), throwsStateError);
      await pumpEventQueue();
      expect(transitions.last.state, AssetLoadState.failed);
      expect(transitions.last.previous, AssetLoadState.loading);
      expect(issues, hasLength(1));
      expect(issues.single.severity, Severity.error);
      expect(issues.single.message, contains('no a here'));
      expect(issues.single.message, contains('a'));
      // Forgotten, so the next request tries again.
      expect(cache.loadStateOf('a'), isNull);
    });

    test('a load called off before it starts is forgotten without a '
        'failure', () async {
      final issues = <Issue>[];
      final loads = _Loads();
      final cache = ResourceCache<String, int>(
        load: loads.call,
        maxConcurrentLoads: 1,
        onIssue: issues.add,
      );
      unawaited(cache.acquire('a'));
      final b = cache.request('b');
      b.handle.ignore();
      b.cancel();
      await pumpEventQueue();
      expect(cache.loadStateOf('b'), isNull);
      expect(issues, isEmpty);
    });
  });

  group('decodeModelInIsolate', () {
    test('says loading, then failed, and the failure through the '
        'sink', () async {
      final told = <AssetLoadTransition<String>>[];
      final issues = <Issue>[];
      await expectLater(
        decodeModelInIsolate(
          const ModelLoadRequest(source: _Missing()),
          onLoadState: told.add,
          onIssue: issues.add,
        ),
        throwsStateError,
      );
      expect(told.map((t) => t.state), <AssetLoadState>[
        AssetLoadState.loading,
        AssetLoadState.failed,
      ]);
      // Keyed by the source, each with the state before, as the cache's
      // transitions are.
      expect(told.map((t) => t.key), everyElement(contains('missing.glb')));
      expect(told.map((t) => t.previous), <AssetLoadState?>[
        null,
        AssetLoadState.loading,
      ]);
      expect(issues.single.message, contains('missing.glb'));
    });
  });
}
