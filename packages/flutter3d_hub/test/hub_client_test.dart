import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_hub/flutter3d_hub.dart';
import 'package:flutter3d_hub/src/sha256.dart';
import 'package:test/test.dart';

const _uuid = '0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90';

final Uri _hub = Uri.parse('https://models.test/');
final Uri _mirror = Uri.parse('https://mirror.test/files/');

final Uint8List _chair = Uint8List.fromList(utf8.encode('glTF a chair'));
final String _chairHash = sha256Hex(_chair);
final HubReference _loose = HubReference.parse('$_uuid@3');
final HubReference _pinned = HubReference.parse('$_uuid@3#sha256=$_chairHash');

Uint8List _json(Object? value) =>
    Uint8List.fromList(utf8.encode(jsonEncode(value)));

/// A hub's files at [base], as the client's HTTP layout puts them: the
/// hello, the answer for the chair (its file named relative to it), and the
/// file.
Map<Uri, Uint8List> _files(
  Uri base, {
  Uint8List? served,
  String protocol = '1.0',
  List<String> mirrors = const <String>[],
}) => <Uri, Uint8List>{
  base.resolve('hello.json'): _json(<String, Object?>{
    'protocol': protocol,
    'server': base.host,
    'mirrors': mirrors,
  }),
  base.resolve('models/$_uuid/3.json'): _json(<String, Object?>{
    'protocol': protocol,
    'uuid': _uuid,
    'version': 3,
    'sha256': _chairHash,
    'bytes': _chair.length,
    'format': 'glb',
    'url': '../../blobs/$_chairHash.glb',
    'license': 'CC-BY-4.0',
    'author': 'A. Maker',
  }),
  base.resolve('blobs/$_chairHash.glb'): served ?? _chair,
};

/// A client of the hub at [_hub] with [_mirror] behind it, both served by
/// [transport], caching in [cache].
HubClient _client(MemoryHubTransport transport, HubCache cache) => HubClient(
  server: HttpHubServer(_hub, transport: transport),
  mirrors: <HubServer>[HttpHubServer(_mirror, transport: transport)],
  transport: transport,
  cache: cache,
);

Matcher _refused(HubRefusal reason) => throwsA(
  isA<HubRefusedException>().having((e) => e.reason, 'reason', reason),
);

void main() {
  group('HubClient.fetch', () {
    late MemoryHubTransport transport;
    late MemoryHubCache cache;

    setUp(() {
      transport = MemoryHubTransport(
        files: <Uri, Uint8List>{..._files(_hub), ..._files(_mirror)},
      );
      cache = MemoryHubCache();
    });

    test('downloads the file, checks it, and keeps it by its hash', () async {
      final progress = <int>[];
      final bytes = await _client(
        transport,
        cache,
      ).fetch(_loose, onProgress: (received, total) => progress.add(received));
      expect(bytes, _chair);
      expect(progress.last, _chair.length);
      expect(cache.files, <String>[_chairHash]);
      expect(await cache.model(_loose), isNotNull);
      expect(transport.requests.map((uri) => uri.path), <String>[
        '/hello.json',
        '/models/$_uuid/3.json',
        '/blobs/$_chairHash.glb',
      ]);
      // Every request names the protocol the client speaks.
      expect(transport.requests.first.queryParameters['protocol'], '1.0');
    });

    test('reads a warm cache with the network off, pinned or not', () async {
      await _client(transport, cache).fetch(_loose);
      transport.offline = true;
      final again = _client(transport, cache);
      expect(await again.fetch(_loose), _chair);
      expect(await again.fetch(_pinned), _chair);
      expect(await again.fetch(_loose, policy: HubCachePolicy.offline), _chair);
    });

    test('a cold cache with the network off is refused as offline', () async {
      transport.offline = true;
      await expectLater(
        _client(transport, cache).fetch(_loose),
        _refused(HubRefusal.offline),
      );
      transport.offline = false;
      final asked = transport.requests.length;
      await expectLater(
        _client(transport, cache).fetch(_loose, policy: HubCachePolicy.offline),
        _refused(HubRefusal.offline),
      );
      // The policy forbids the network: nothing was asked.
      expect(transport.requests, hasLength(asked));
    });

    test('a tampered file is refused with hashMismatch and not kept', () async {
      transport.serve(
        _hub.resolve('blobs/$_chairHash.glb'),
        Uint8List.fromList(utf8.encode('glTF a chair, and a payload')),
      );
      await expectLater(
        _client(transport, cache).fetch(_loose),
        throwsA(
          isA<HubRefusedException>()
              .having((e) => e.reason, 'reason', HubRefusal.hashMismatch)
              .having((e) => e.reference, 'reference', _loose),
        ),
      );
      expect(cache.files, isEmpty);
      // Never handed to the mirror: a mismatch is an answer, not silence.
      expect(
        transport.requests.where((uri) => uri.host == 'mirror.test'),
        isEmpty,
      );
    });

    test('a reference whose checksum the hub contradicts is refused', () async {
      final other = HubReference.parse('$_uuid@3#sha256=${'0' * 64}');
      await expectLater(
        _client(transport, cache).fetch(other),
        _refused(HubRefusal.hashMismatch),
      );
    });

    test('a cached copy gone bad is dropped and fetched again', () async {
      await cache.write(_chairHash, Uint8List.fromList(<int>[1, 2, 3]));
      expect(await _client(transport, cache).fetch(_pinned), _chair);
      expect(await cache.read(_chairHash), _chair);
    });

    test(
      'a cached copy gone bad with the network forbidden is a mismatch',
      () async {
        await cache.write(_chairHash, Uint8List.fromList(<int>[1, 2, 3]));
        await expectLater(
          _client(
            transport,
            cache,
          ).fetch(_pinned, policy: HubCachePolicy.offline),
          _refused(HubRefusal.hashMismatch),
        );
        expect(cache.files, isEmpty);
      },
    );

    test('with the hub down, the mirror answers', () async {
      transport.down('models.test');
      expect(await _client(transport, cache).fetch(_loose), _chair);
      expect(transport.requests.last, _mirror.resolve('blobs/$_chairHash.glb'));
    });

    test('a hub answering 503 counts as down', () async {
      transport.answer(_hub.resolve('hello.json'), 503);
      expect(await _client(transport, cache).fetch(_loose), _chair);
    });

    test('a hub answering 429 counts as down, for the file too', () async {
      transport.answer(
        _hub
            .resolve('models/$_uuid/3.json')
            .replace(queryParameters: <String, String>{'protocol': '1.0'}),
        429,
      );
      expect(await _client(transport, cache).fetch(_loose), _chair);
      expect(transport.requests.last.host, 'mirror.test');

      final busy = MemoryHubTransport(
        files: <Uri, Uint8List>{..._files(_hub), ..._files(_mirror)},
      )..answer(_hub.resolve('blobs/$_chairHash.glb'), 429);
      expect(await _client(busy, MemoryHubCache()).fetch(_loose), _chair);
      expect(busy.requests.last, _mirror.resolve('blobs/$_chairHash.glb'));
    });

    test('every refusal names the host that gave it', () async {
      Matcher names(HubRefusal reason, String host) => throwsA(
        isA<HubRefusedException>()
            .having((e) => e.reason, 'reason', reason)
            .having((e) => e.message, 'message', contains(host)),
      );
      transport.serve(
        _hub.resolve('models/$_uuid/3.json'),
        _json(<String, Object?>{
          'protocol': '1.0',
          'reason': 'withdrawn',
          'message': 'taken down by its author',
        }),
      );
      await expectLater(
        _client(transport, cache).fetch(_loose),
        names(HubRefusal.withdrawn, 'models.test'),
      );

      // The hub down, the mirror contradicting the reference's checksum.
      final other = HubReference.parse('$_uuid@3#sha256=${'0' * 64}');
      final mirrored = MemoryHubTransport(
        files: <Uri, Uint8List>{..._files(_hub), ..._files(_mirror)},
      )..down('models.test');
      await expectLater(
        _client(mirrored, MemoryHubCache()).fetch(other),
        names(HubRefusal.hashMismatch, 'mirror.test'),
      );

      final newer = MemoryHubTransport(files: _files(_hub, protocol: '2.0'));
      await expectLater(
        _client(newer, MemoryHubCache()).fetch(_loose),
        names(HubRefusal.protocol, 'models.test'),
      );
    });

    test('with the hub and every mirror down, offline names them', () async {
      transport
        ..down('models.test')
        ..down('mirror.test');
      await expectLater(
        _client(transport, cache).fetch(_loose),
        throwsA(
          isA<HubRefusedException>()
              .having((e) => e.reason, 'reason', HubRefusal.offline)
              .having(
                (e) => e.message,
                'message',
                allOf(contains('models.test'), contains('mirror.test')),
              ),
        ),
      );
    });

    test(
      'notFound from the hub is the answer, not a reason to ask a mirror',
      () async {
        final missing = HubReference.parse('$_uuid@9');
        await expectLater(
          _client(transport, cache).fetch(missing),
          throwsA(
            isA<HubRefusedException>()
                .having((e) => e.reason, 'reason', HubRefusal.notFound)
                .having((e) => e.reference, 'reference', missing),
          ),
        );
        expect(
          transport.requests.where((uri) => uri.host == 'mirror.test'),
          isEmpty,
        );
      },
    );

    test('a refusal the hub sends is read as its reason', () async {
      transport.serve(
        _hub.resolve('models/$_uuid/3.json'),
        _json(<String, Object?>{
          'protocol': '1.0',
          'reason': 'withdrawn',
          'message': 'taken down by its author',
        }),
      );
      await expectLater(
        _client(transport, cache).fetch(_loose),
        throwsA(
          isA<HubRefusedException>()
              .having((e) => e.reason, 'reason', HubRefusal.withdrawn)
              .having(
                (e) => e.message,
                'message',
                contains('taken down by its author'),
              ),
        ),
      );
    });

    test('a file past maxBytes is refused before it is downloaded', () async {
      await expectLater(
        _client(
          transport,
          cache,
        ).fetch(_loose, policy: const HubCachePolicy(maxBytes: 4)),
        _refused(HubRefusal.tooLarge),
      );
      expect(
        transport.requests.map((uri) => uri.path),
        isNot(contains('/blobs/$_chairHash.glb')),
      );
    });

    test('noStore reads nothing from the cache and keeps nothing', () async {
      await _client(transport, cache).fetch(_loose);
      final before = transport.requests.length;
      final fresh = MemoryHubCache();
      await _client(
        transport,
        fresh,
      ).fetch(_loose, policy: HubCachePolicy.noStore);
      expect(transport.requests.length, greaterThan(before));
      expect(fresh.files, isEmpty);
    });

    test('a server of another major is refused, not misread', () async {
      transport = MemoryHubTransport(files: _files(_hub, protocol: '2.0'));
      await expectLater(
        _client(transport, cache).fetch(_loose),
        throwsA(
          isA<HubRefusedException>()
              .having((e) => e.reason, 'reason', HubRefusal.protocol)
              .having((e) => e.message, 'message', contains('2.0')),
        ),
      );
    });

    test(
      'the mirrors a hello announces are asked when the hub is not',
      () async {
        final announced = Uri.parse('https://bucket.test/hub/');
        transport = MemoryHubTransport(
          files: <Uri, Uint8List>{
            ..._files(_hub, mirrors: <String>['$announced']),
            ..._files(announced),
          },
        );
        final client = HubClient(
          server: HttpHubServer(_hub, transport: transport),
          mirrors: const <HubServer>[],
          transport: transport,
          cache: cache,
        );
        await client.resolve(_loose);
        transport.down('models.test');
        expect(await client.fetch(_loose), _chair);
        expect(transport.requests.last.host, 'bucket.test');
      },
    );
  });

  group('HubClient.resolve', () {
    test('answers from the cache, then from the hub, keeping it', () async {
      final transport = MemoryHubTransport(files: _files(_hub));
      final cache = MemoryHubCache();
      final model = await _client(transport, cache).resolve(_loose);
      expect(model.sha256, _chairHash);
      expect(model.license, 'CC-BY-4.0');
      expect(model.url, _hub.resolve('blobs/$_chairHash.glb'));
      expect(model.pinned, _pinned);
      transport.offline = true;
      expect(
        (await _client(transport, cache).resolve(_loose)).sha256,
        _chairHash,
      );
    });
  });

  group('HubClient.shared', () {
    test('is made once and can be replaced', () {
      final first = HubClient.shared;
      expect(HubClient.shared, same(first));
      expect((first.server as HttpHubServer).base, HubClient.defaultServer);
      expect(<Uri>[
        for (final m in first.mirrors) (m as HttpHubServer).base,
      ], HubClient.defaultMirrors);
      final fake = HubClient(
        transport: MemoryHubTransport(),
        cache: MemoryHubCache(),
      );
      HubClient.shared = fake;
      expect(HubClient.shared, same(fake));
    });
  });
}
