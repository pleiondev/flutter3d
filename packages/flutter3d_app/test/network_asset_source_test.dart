/// A model read over HTTP: registered under a scheme the application chose,
/// with progress, its sibling files read beside it, byte ranges, a cancel
/// that aborts, a 404 that says missing, and an `ETag` that saves the read.
///
/// Against a real server on the loopback: no widget test here, so no
/// binding answers every request with 400.
///
///     flutter test test/network_asset_source_test.dart
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter_test/flutter_test.dart';

/// A triangle in a `.gltf` whose buffer is a sibling file, `tri.bin`.
final String _gltf = jsonEncode(<String, Object?>{
  'asset': <String, Object?>{'version': '2.0'},
  'buffers': <Object?>[
    <String, Object?>{'uri': 'tri.bin', 'byteLength': 36},
  ],
  'bufferViews': <Object?>[
    <String, Object?>{'buffer': 0, 'byteLength': 36},
  ],
  'accessors': <Object?>[
    <String, Object?>{
      'bufferView': 0,
      'componentType': 5126,
      'count': 3,
      'type': 'VEC3',
      'min': <double>[0, 0, 0],
      'max': <double>[1, 1, 0],
    },
  ],
  'meshes': <Object?>[
    <String, Object?>{
      'primitives': <Object?>[
        <String, Object?>{
          'attributes': <String, Object?>{'POSITION': 0},
        },
      ],
    },
  ],
  'nodes': <Object?>[
    <String, Object?>{'mesh': 0},
  ],
  'scenes': <Object?>[
    <String, Object?>{
      'nodes': <int>[0],
    },
  ],
  'scene': 0,
});

final Uint8List _bin = Float32List.fromList(<double>[
  0, 0, 0, //
  1, 0, 0, //
  0, 1, 0, //
]).buffer.asUint8List();

/// A loopback server holding files, counting what it was asked, honouring
/// ranges and `If-None-Match` unless told not to.
final class _Server {
  _Server._(this._server) {
    _server.listen(_answer);
  }

  static Future<_Server> start() async =>
      _Server._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final Map<String, Uint8List> files = <String, Uint8List>{};
  final Map<String, String> etags = <String, String>{};
  final List<HttpHeaders> asked = <HttpHeaders>[];
  final List<String> paths = <String>[];
  bool ranges = true;

  /// Held before a body is sent, until completed: a slow network.
  Completer<void>? hold;

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}/');

  Future<void> _answer(HttpRequest request) async {
    asked.add(request.headers);
    paths.add(request.uri.path);
    final response = request.response;
    final file = files[request.uri.path];
    if (file == null) {
      response.statusCode = 404;
      await response.close();
      return;
    }
    if (request.uri.path == '/broken') {
      response.statusCode = 500;
      await response.close();
      return;
    }
    final etag = etags[request.uri.path];
    if (etag != null) {
      response.headers.set(HttpHeaders.etagHeader, etag);
      if (request.headers.value(HttpHeaders.ifNoneMatchHeader) == etag) {
        response.statusCode = 304;
        await response.close();
        return;
      }
    }
    final range = request.headers.value(HttpHeaders.rangeHeader);
    var body = file;
    if (ranges && range != null) {
      final match = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)!;
      final start = int.parse(match.group(1)!);
      final end = match.group(2)!.isEmpty
          ? file.length
          : int.parse(match.group(2)!) + 1;
      body = Uint8List.sublistView(file, start, end);
      response.statusCode = 206;
    }
    response.contentLength = body.length;
    if (hold case final waiting?) await waiting.future;
    // In four pieces, so a listener hears it arrive.
    final piece = (body.length / 4).ceil().clamp(1, body.length);
    for (var at = 0; at < body.length; at += piece) {
      response.add(body.sublist(at, (at + piece).clamp(0, body.length)));
      await response.flush();
    }
    await response.close();
  }

  Future<void> close() => _server.close(force: true);
}

void main() {
  late _Server server;

  setUp(() async {
    server = await _Server.start();
    server.files['/models/tri.gltf'] = Uint8List.fromList(utf8.encode(_gltf));
    server.files['/models/tri.bin'] = _bin;
  });

  tearDown(() => server.close());

  test('registered under a scheme, a glTF reads with its sibling file and '
      'reports its bytes as they arrive', () async {
    // Mutation: drop the scheme's factory, and the path goes to the bundle.
    final decoders = ModelDecoders()
      ..addSource('http', NetworkAssetSource.sourceFactory(scheme: 'http'));
    final heard = <AssetProgress>[];
    final document = await loadModelByPath(
      server.base.resolve('models/tri.gltf').toString(),
      decoders: decoders,
      read: AssetRead(onProgress: heard.add),
    );
    expect(document.surfaces, hasLength(1));
    expect(server.paths, containsAll(<String>['/models/tri.bin']));
    expect(heard.length, greaterThan(1), reason: 'told per chunk');
    expect(heard.last.received, heard.last.total);
    final received = heard.map((AssetProgress p) => p.received).toList();
    expect(received, orderedEquals(List<int>.of(received)..sort()));
  });

  test('a scheme of the application\'s own resolves against a base', () async {
    final decoders = ModelDecoders()
      ..addSource(
        'cdn',
        NetworkAssetSource.sourceFactory(base: server.base.resolve('models/')),
      );
    final document = await loadModelByPath('cdn:tri.gltf', decoders: decoders);
    expect(document.surfaces, hasLength(1));
  });

  test('headers go with the file and with the files beside it', () async {
    final source = NetworkAssetSource(
      server.base.resolve('models/tri.gltf'),
      headers: const <String, String>{'Authorization': 'Bearer t'},
    );
    await source.read(AssetRead.whole);
    await source.resolveUri(const AssetRequest('tri.bin'));
    expect(
      server.asked.map((HttpHeaders h) => h.value('authorization')),
      everyElement('Bearer t'),
    );
  });

  test('a reference that leaves the origin is refused, not fetched', () {
    final source = NetworkAssetSource(server.base.resolve('models/tri.gltf'));
    expect(
      () => source.sibling('http://elsewhere.example/steal.bin'),
      throwsArgumentError,
    );
    expect(
      source.sibling('../shared/a.bin').uri.path,
      '/shared/a.bin',
      reason: 'up a directory on the same server is a relative reference',
    );
  });

  test('a byte range is asked for, and cut from the whole file where the '
      'server sends all of it', () async {
    final source = NetworkAssetSource(server.base.resolve('models/tri.bin'));
    const range = AssetByteRange(12, end: 24);
    final asked = await source.read(const AssetRead(range: range));
    expect(asked, _bin.sublist(12, 24));
    expect(server.asked.last.value(HttpHeaders.rangeHeader), 'bytes=12-23');

    server.ranges = false;
    expect(
      await source.read(const AssetRead(range: range)),
      _bin.sublist(12, 24),
    );
  });

  test('a 404 is a missing asset, a 500 is the server\'s refusal', () async {
    final missing = NetworkAssetSource(server.base.resolve('models/nope.glb'));
    await expectLater(
      missing.read(AssetRead.whole),
      throwsA(isA<AssetNotFoundException>()),
    );
    server.files['/broken'] = _bin;
    final broken = NetworkAssetSource(server.base.resolve('broken'));
    await expectLater(
      broken.read(AssetRead.whole),
      throwsA(
        isA<NetworkAssetException>().having(
          (NetworkAssetException e) => e.statusCode,
          'statusCode',
          500,
        ),
      ),
    );
  });

  test('a cancel aborts the request in flight', () async {
    server.hold = Completer<void>();
    final cancel = AssetCancel();
    final source = NetworkAssetSource(server.base.resolve('models/tri.bin'));
    final read = source.read(AssetRead(cancel: cancel));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    cancel.cancel();
    await expectLater(read, throwsA(isA<ResourceLoadCanceledException>()));
    server.hold!.complete();
  });

  group('with a cache', () {
    test('a file sent with an ETag is revalidated, and a 304 hands back the '
        'kept bytes', () async {
      // Mutation: drop the If-None-Match header, and the server sends the
      // body again.
      server.etags['/models/tri.bin'] = '"v1"';
      final cache = NetworkAssetCache();
      final source = NetworkAssetSource(
        server.base.resolve('models/tri.bin'),
        cache: cache,
      );
      expect(await source.read(AssetRead.whole), _bin);
      expect(cache.contains(source.uri), isTrue);
      expect(cache.bytes, _bin.length);

      final again = await source.read(AssetRead.whole);
      expect(again, _bin);
      expect(server.asked.last.value(HttpHeaders.ifNoneMatchHeader), '"v1"');
    });

    test('a file with no validator is not kept', () async {
      final cache = NetworkAssetCache();
      final source = NetworkAssetSource(
        server.base.resolve('models/tri.bin'),
        cache: cache,
      );
      await source.read(AssetRead.whole);
      expect(cache.contains(source.uri), isFalse);
    });

    test('two reads of one file at once share one request, and one '
        'reader calling off leaves the other its file', () async {
      server.hold = Completer<void>();
      final cache = NetworkAssetCache();
      NetworkAssetSource source() => NetworkAssetSource(
        server.base.resolve('models/tri.bin'),
        cache: cache,
      );
      final leaving = AssetCancel();
      final first = source().read(AssetRead(cancel: leaving));
      final second = source().read(AssetRead.whole);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      leaving.cancel();
      await expectLater(first, throwsA(isA<ResourceLoadCanceledException>()));
      server.hold!.complete();
      expect(await second, _bin);
      expect(
        server.paths.where((String p) => p == '/models/tri.bin'),
        hasLength(1),
      );
    });

    test('past its size the file read longest ago goes first', () async {
      server.etags['/models/tri.bin'] = '"b"';
      server.etags['/models/tri.gltf'] = '"g"';
      final cache = NetworkAssetCache(maxBytes: _gltf.length + 1);
      final bin = NetworkAssetSource(
        server.base.resolve('models/tri.bin'),
        cache: cache,
      );
      final gltf = NetworkAssetSource(
        server.base.resolve('models/tri.gltf'),
        cache: cache,
      );
      await bin.read(AssetRead.whole);
      await gltf.read(AssetRead.whole);
      expect(cache.contains(bin.uri), isFalse);
      expect(cache.contains(gltf.uri), isTrue);
    });
  });

  test('the source refuses a scheme it does not read', () {
    expect(
      () => NetworkAssetSource(Uri.parse('ftp://example.com/a.glb')),
      throwsArgumentError,
    );
  });
}
