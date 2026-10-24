import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hub/flutter3d_hub.dart';
import 'package:test/test.dart';

const _uuid = '0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90';
const _hash =
    'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

/// A model's bytes, `abc`, and their SHA-256 (FIPS 180-4's first vector).
final Uint8List _abc = Uint8List.fromList(<int>[0x61, 0x62, 0x63]);
const _abcHash =
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

/// Puts the model `$_uuid@3`, whose bytes are [_abc], on the hub at [hub],
/// in the layout `HttpHubServer` reads.
void _serveAbc(MemoryHubTransport transport, Uri hub) {
  Uint8List json(Map<String, Object?> value) =>
      Uint8List.fromList(utf8.encode(jsonEncode(value)));
  transport
    ..serve(
      hub.resolve('hello.json'),
      json(<String, Object?>{'protocol': '1.0', 'server': 'test'}),
    )
    ..serve(
      hub.resolve('models/$_uuid/3.json'),
      json(<String, Object?>{
        'protocol': '1.0',
        'uuid': _uuid,
        'version': 3,
        'sha256': _abcHash,
        'bytes': 3,
        'format': 'glb',
        'url': 'abc.glb',
        'license': 'CC0-1.0',
      }),
    )
    ..serve(hub.resolve('models/$_uuid/abc.glb'), _abc);
}

/// A source written outside the engine, against 1.0: it owes [key], [read]
/// and [resolveUri] and nothing else.
final class _PlainSource extends AssetSource {
  const _PlainSource();

  @override
  String get key => 'plain:model.glb';

  @override
  Future<Uint8List> read(AssetRead request) async => Uint8List(0);

  @override
  AssetUriResolver get resolveUri =>
      (AssetRequest request) async => Uint8List(0);
}

/// A versioned source: its version is part of its key.
final class _VersionedSource extends AssetSource {
  const _VersionedSource(this.version);

  @override
  final int version;

  @override
  String get contentHash => _hash;

  @override
  String get key => 'store:chair@$version';

  @override
  Future<Uint8List> read(AssetRead request) async => Uint8List(0);

  @override
  AssetUriResolver get resolveUri =>
      (AssetRequest request) async => Uint8List(0);
}

void main() {
  group('AssetSource identity', () {
    test('a source that says nothing has no hash and no version', () {
      const source = _PlainSource();
      expect(source.contentHash, isNull);
      expect(source.version, isNull);
      expect(const FileAssetSource('a/b.glb').version, isNull);
      expect(const FileAssetSource('a/b.glb').contentHash, isNull);
    });

    test('a source may carry both, and two versions are two keys', () {
      const one = _VersionedSource(1);
      const two = _VersionedSource(2);
      expect(one.contentHash, _hash);
      expect(one.version, 1);
      expect(one.key == two.key, isFalse);
    });
  });

  group('HubAssetSource', () {
    final reference = HubReference.parse('$_uuid@3#sha256=$_hash');

    test('is an asset source with the reference as its identity', () {
      final source = HubAssetSource(reference);
      expect(source, isA<AssetSource>());
      expect(source.version, 3);
      expect(source.contentHash, _hash);
      expect(source.cache, HubCachePolicy.standard);
    });

    test('its key names the model and the version, not the checksum', () {
      final pinned = HubAssetSource(reference);
      final loose = HubAssetSource(reference.withoutChecksum);
      final next = HubAssetSource(HubReference.parse('$_uuid@4'));
      expect(pinned.key, 'hub:$_uuid@3');
      expect(loose.key, pinned.key);
      expect(next.key == pinned.key, isFalse);
    });

    test('a reference without a checksum has no content hash', () {
      expect(HubAssetSource(reference.withoutChecksum).contentHash, isNull);
    });

    group('reading, through HubClient.shared', () {
      final hub = Uri.parse('https://models.test/');
      late MemoryHubTransport transport;

      setUp(() {
        transport = MemoryHubTransport();
        HubClient.shared = HubClient(
          server: HttpHubServer(hub, transport: transport),
          mirrors: const <HubServer>[],
          transport: transport,
          cache: MemoryHubCache(),
        );
      });

      test('reads the model the hub serves, telling its progress', () async {
        _serveAbc(transport, hub);
        final seen = <AssetProgress>[];
        final bytes = await HubAssetSource(
          HubReference.parse('$_uuid@3#sha256=$_abcHash'),
        ).read(AssetRead(onProgress: seen.add));
        expect(bytes, _abc);
        expect(seen.last.received, _abc.length);
      });

      test('refuses with offline when nothing answers and nothing is '
          'cached', () async {
        transport.offline = true;
        await expectLater(
          HubAssetSource(reference).read(AssetRead.whole),
          throwsA(
            isA<HubRefusedException>()
                .having((e) => e.reason, 'reason', HubRefusal.offline)
                .having((e) => e.reference, 'reference', reference),
          ),
        );
      });

      test(
        'a reference whose checksum the hub contradicts is refused',
        () async {
          _serveAbc(transport, hub);
          await expectLater(
            HubAssetSource(reference).read(AssetRead.whole),
            throwsA(
              isA<HubRefusedException>().having(
                (e) => e.reason,
                'reason',
                HubRefusal.hashMismatch,
              ),
            ),
          );
        },
      );

      test('the source\'s cache policy reaches the client', () async {
        _serveAbc(transport, hub);
        await expectLater(
          HubAssetSource(
            HubReference.parse('$_uuid@3'),
            cache: HubCachePolicy.offline,
          ).read(AssetRead.whole),
          throwsA(
            isA<HubRefusedException>().having(
              (e) => e.reason,
              'reason',
              HubRefusal.offline,
            ),
          ),
        );
        expect(transport.requests, isEmpty);
      });
    });

    test(
      'a hub model is one file: a sibling is refused, a data URI is not',
      () async {
        final resolve = HubAssetSource(reference).resolveUri;
        expect(
          await resolve(
            const AssetRequest('data:application/octet-stream;base64,AQI='),
          ),
          <int>[1, 2],
        );
        await expectLater(
          resolve(const AssetRequest('chair.bin')),
          throwsA(
            isA<HubRefusedException>().having(
              (e) => e.message,
              'message',
              contains('chair.bin'),
            ),
          ),
        );
      },
    );

    test(
      'is sendable, as a source must be to reach the decoding isolate',
      () async {
        final source = HubAssetSource(reference, cache: HubCachePolicy.offline);
        final back = await Isolate.run(() => source);
        expect(back.key, source.key);
        expect(back.reference, reference);
        expect(back.cache, HubCachePolicy.offline);
      },
    );
  });
}
