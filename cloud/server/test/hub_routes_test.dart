/// The model hub's server and its static mirror, against the real client:
/// `HubClient` from `flutter3d_hub` over the platform's HTTP transport,
/// talking to `hubTree` served on a port of this machine and to the tree
/// `exportHubMirror` writes, served the way a bucket serves files.
///
///     dart test test/hub_routes_test.dart
///
/// Mutation: name the answer's file by the server's own address and the
/// mirror's answer sends the client back to the server that is down; let the
/// pages' middleware set its cookie on the tree and the CDN keeps nothing;
/// serve a withdrawn version's file and a DMCA'd model keeps loading;
/// renumber a version on a second publish and a reference in somebody's code
/// names other bytes.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter3d_hub/flutter3d_hub.dart';
import 'package:flutter3d_models/src/config.dart';
import 'package:flutter3d_models/src/hub/hub_mirror.dart';
import 'package:flutter3d_models/src/hub/hub_routes.dart';
import 'package:flutter3d_models/src/hub/hub_service.dart';
import 'package:flutter3d_models/src/hub/hub_store.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:test/test.dart';

/// A GLB as far as the hub looks: the magic, then [tag] so two differ.
Uint8List _glb(String tag) => Uint8List.fromList(<int>[
  ...ascii.encode('glTF'),
  2, 0, 0, 0, //
  ...utf8.encode(tag),
]);

const HubCaller _operator = HubCaller('pleion', moderator: true);
const HubCaller _ann = HubCaller('user:1');
const HubCaller _bob = HubCaller('user:2');

/// Serves [root]'s files as a public bucket does: a query ignored, a
/// missing file 404, every file 200 whatever is in it.
Future<HttpServer> _bucket(Directory root) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final file = File('${root.path}${request.uri.path}');
    if (request.uri.path.contains('..') || !file.existsSync()) {
      request.response.statusCode = HttpStatus.notFound;
    } else {
      request.response.add(file.readAsBytesSync());
    }
    await request.response.close();
  });
  return server;
}

Uri _base(HttpServer server) => Uri.parse('http://127.0.0.1:${server.port}/');

HubClient _client(Uri hub, {List<Uri> mirrors = const <Uri>[]}) {
  final transport = HubTransport.platform();
  return HubClient(
    server: HttpHubServer(hub, transport: transport),
    mirrors: <HubServer>[
      for (final mirror in mirrors) HttpHubServer(mirror, transport: transport),
    ],
    transport: transport,
    cache: MemoryHubCache(),
  );
}

Matcher _refused(HubRefusal reason, {String? naming}) => throwsA(
  isA<HubRefusedException>()
      .having((e) => e.reason, 'reason', reason)
      .having((e) => e.message, 'message', contains(naming ?? '')),
);

void main() {
  late Directory scratch;
  late DirectoryHubStore store;

  HubService service({
    List<Uri> mirrors = const <Uri>[],
    int quotaBytes = 1 << 20,
  }) => HubService(
    store: store,
    settings: HubSettings(
      server: 'models.test',
      mirrors: mirrors,
      quotaBytes: quotaBytes,
      token: 'a-hub-operator-token-long-enough',
    ),
    clock: () => DateTime.utc(2026, 10, 28),
  );

  Future<HubVersionRecord> publish(
    HubService hub,
    Uint8List bytes, {
    HubCaller caller = _operator,
    String? uuid,
  }) async {
    final answer = await hub.publish(
      HubPublish(
        caller: caller,
        bytes: bytes,
        license: 'CC0-1.0',
        uuid: uuid,
        name: 'Chair',
        author: 'flutter3d',
      ),
    );
    expect(answer.status, 201, reason: '${answer.body}');
    final reference = HubReference.parse(answer.body!['reference']! as String);
    return (await store.version(reference.uuid, reference.version))!;
  }

  Future<HttpServer> serve(Handler handler) async {
    final server = await shelf_io.serve(
      handler,
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() => server.close(force: true));
    return server;
  }

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('hub_routes_');
    store = DirectoryHubStore('${scratch.path}/store');
  });
  tearDown(() => scratch.deleteSync(recursive: true));

  group('the server', () {
    test('the client fetches a published model, pinned or not', () async {
      final hub = service();
      final chair = _glb('chair');
      final record = await publish(hub, chair);
      final server = await serve(hubTree(hub));
      final client = _client(_base(server));

      final loose = HubReference(uuid: record.uuid, version: 1);
      final model = await client.resolve(loose);
      expect(model.sha256, sha256.convert(chair).toString());
      expect(model.license, 'CC0-1.0');
      expect(model.name, 'Chair');
      expect(model.format, 'glb');
      expect(
        model.url,
        _base(server).resolve('blobs/${record.sha256}.glb'),
        reason: 'the answer names its file relative to itself',
      );
      expect(await client.fetch(loose), chair);
      expect(await client.fetch(model.pinned), chair);
    });

    test('answers carry CORS and their cache life, and no cookie', () async {
      final hub = service();
      final record = await publish(hub, _glb('chair'));
      final server = await serve(
        withHubTree(
          (Request request) => Response.ok(
            'a page',
            headers: <String, String>{'set-cookie': 'csrf=1'},
          ),
          hubTree(hub),
        ),
      );
      final http = HttpClient();
      addTearDown(http.close);
      Future<HttpClientResponse> get(String path, {String method = 'GET'}) =>
          http
              .openUrl(method, _base(server).resolve(path))
              .then((r) => r.close());

      final hello = await get('hello.json?protocol=1.0');
      final answer = await get('models/${record.uuid}/1.json?protocol=1.0');
      final file = await get('blobs/${record.sha256}.glb');
      for (final response in <HttpClientResponse>[hello, answer, file]) {
        expect(response.statusCode, 200);
        expect(response.headers.value('access-control-allow-origin'), '*');
        expect(response.headers.value('set-cookie'), isNull);
        await response.drain<void>();
      }
      expect(file.headers.value('cache-control'), contains('immutable'));
      expect(file.headers.contentType?.mimeType, 'model/gltf-binary');
      expect(answer.headers.value('cache-control'), hubAnswerCache);

      final preflight = await get('hello.json', method: 'OPTIONS');
      expect(preflight.statusCode, 204);
      expect(
        preflight.headers.value('access-control-allow-methods'),
        contains('GET'),
      );
      await preflight.drain<void>();

      final page = await get('explore');
      expect(page.headers.value('set-cookie'), isNotNull);
      await page.drain<void>();
    });

    test('a version not there is notFound; another major is refused', () async {
      final hub = service();
      final server = await serve(hubTree(hub));
      final client = _client(_base(server));
      await expectLater(
        client.fetch(
          HubReference.parse('0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90@1'),
        ),
        _refused(HubRefusal.notFound, naming: '127.0.0.1'),
      );

      final http = HttpClient();
      addTearDown(http.close);
      final response = await http
          .getUrl(_base(server).resolve('hello.json?protocol=2.0'))
          .then((r) => r.close());
      expect(response.statusCode, 400);
      final body =
          jsonDecode(await utf8.decodeStream(response)) as Map<String, Object?>;
      expect(hubRefusalFromJson(body).reason, HubRefusal.protocol);
      expect(body['message'], contains('2.0'));
    });

    test(
      'a withdrawn version is refused by name and its file not served',
      () async {
        final hub = service();
        final record = await publish(hub, _glb('chair'));
        final server = await serve(hubTree(hub));
        final withdrawn = await hub.changeState(
          _operator,
          record.uuid,
          1,
          'withdrawn',
          note: 'a DMCA notice',
        );
        expect(withdrawn.status, 200);

        await expectLater(
          _client(
            _base(server),
          ).fetch(HubReference(uuid: record.uuid, version: 1)),
          _refused(HubRefusal.withdrawn, naming: '127.0.0.1'),
        );
        final http = HttpClient();
        addTearDown(http.close);
        final file = await http
            .getUrl(_base(server).resolve('blobs/${record.sha256}.glb'))
            .then((r) => r.close());
        expect(file.statusCode, 404);
        await file.drain<void>();
        expect(
          (await hub.changeState(_operator, record.uuid, 1, 'public')).status,
          409,
          reason: 'withdrawn stays withdrawn',
        );
      },
    );

    test(
      'a file tampered with in the store is refused as hashMismatch',
      () async {
        final hub = service();
        final record = await publish(hub, _glb('chair'));
        File(
          '${store.root.path}/blobs/${record.sha256}',
        ).writeAsBytesSync(_glb('not the chair'));
        final server = await serve(hubTree(hub));
        await expectLater(
          _client(
            _base(server),
          ).fetch(HubReference(uuid: record.uuid, version: 1)),
          _refused(HubRefusal.hashMismatch, naming: '127.0.0.1'),
        );
      },
    );

    test(
      'past the rate limit the server answers 429 and the mirror serves',
      () async {
        final mirrorDir = Directory('${scratch.path}/mirror');
        final hub = service();
        final record = await publish(hub, _glb('chair'));
        await exportHubMirror(store, mirrorDir, server: 'mirror.test');
        final bucket = await _bucket(mirrorDir);
        addTearDown(bucket.close);
        final server = await serve(hubTree(hub, limit: HubRateLimit(1)));

        final http = HttpClient();
        addTearDown(http.close);
        await http
            .getUrl(_base(server).resolve('hello.json'))
            .then((r) => r.close())
            .then((r) => r.drain<void>());
        final busy = await http
            .getUrl(_base(server).resolve('hello.json'))
            .then((r) => r.close());
        expect(busy.statusCode, 429);
        expect(busy.headers.value('retry-after'), isNotNull);
        await busy.drain<void>();

        final client = _client(_base(server), mirrors: <Uri>[_base(bucket)]);
        expect(
          await client.fetch(HubReference(uuid: record.uuid, version: 1)),
          _glb('chair'),
        );
      },
    );

    test('the rate limit counts per address and starts again each window', () {
      final limit = HubRateLimit(2);
      final t0 = DateTime.utc(2026);
      expect(limit.allow('a', t0), isTrue);
      expect(limit.allow('a', t0), isTrue);
      expect(limit.allow('a', t0), isFalse);
      expect(limit.allow('b', t0), isTrue);
      expect(limit.retryAfter(t0.add(const Duration(seconds: 15))), 45);
      expect(limit.allow('a', t0.add(const Duration(minutes: 1))), isTrue);
    });
  });

  group('publishing', () {
    test('versions are numbered, immutable and the publisher\'s own', () async {
      final hub = service();
      final first = await publish(hub, _glb('one'), caller: _ann);
      final second = await publish(
        hub,
        _glb('two'),
        caller: _ann,
        uuid: first.uuid,
      );
      expect(first.version, 1);
      expect(second.version, 2);
      expect((await store.version(first.uuid, 1))!.sha256, first.sha256);

      final other = await hub.publish(
        HubPublish(
          caller: _bob,
          bytes: _glb('three'),
          license: 'MIT',
          uuid: first.uuid,
        ),
      );
      expect(other.status, 403);
      expect((await store.versionsOf(first.uuid)).length, 2);
    });

    test('a licence, a .glb or an .f3d, and the quota are required', () async {
      final hub = service(quotaBytes: 40);
      Future<int> status(Uint8List bytes, {String? license = 'MIT'}) async =>
          (await hub.publish(
            HubPublish(caller: _ann, bytes: bytes, license: license),
          )).status;
      expect(await status(_glb('x'), license: null), 422);
      expect(await status(_glb('x'), license: '  '), 422);
      expect(
        await status(Uint8List.fromList(utf8.encode('{"asset":{}}'))),
        422,
        reason: 'a .gltf names files beside it',
      );
      expect(await status(_glb('within the quota')), 201);
      expect(await status(_glb('and this one is past it')), 413);
      expect(await store.all(), hasLength(1));
    });

    test(
      'the publisher hides a version; withdrawing is a moderator\'s',
      () async {
        final hub = service();
        final record = await publish(hub, _glb('chair'), caller: _ann);
        expect(
          (await hub.changeState(_ann, record.uuid, 1, 'withdrawn')).status,
          403,
        );
        expect(
          (await hub.changeState(_bob, record.uuid, 1, 'hidden')).status,
          403,
        );
        expect(
          (await hub.changeState(_ann, record.uuid, 1, 'hidden')).status,
          200,
        );
        // Hidden is out of the catalogue, not out of reach.
        expect((await hub.resolve(record.uuid, '1', '1.0')).status, 200);
      },
    );

    test(
      'the routes take the file as the body and the caller they are given',
      () async {
        final hub = service();
        final router = hubPublishing(
          hub,
          (Request request) async =>
              hub.operatorOf(request.headers['authorization']),
        );
        final refused = await router.call(
          Request(
            'POST',
            Uri.parse('http://models.test/models?license=MIT'),
            body: _glb('chair'),
          ),
        );
        expect(refused.statusCode, 401);

        final published = await router.call(
          Request(
            'POST',
            Uri.parse('http://models.test/models?license=MIT&name=Chair'),
            body: _glb('chair'),
            headers: <String, String>{
              'authorization': 'Bearer a-hub-operator-token-long-enough',
            },
          ),
        );
        expect(published.statusCode, 201);
        final body =
            jsonDecode(await published.readAsString()) as Map<String, Object?>;
        final reference = HubReference.parse(body['reference']! as String);
        expect(reference.version, 1);
        expect(reference.sha256, sha256.convert(_glb('chair')).toString());

        final hidden = await router.call(
          Request(
            'POST',
            Uri.parse('http://models.test/models/${reference.uuid}/1/state'),
            body: jsonEncode(<String, Object?>{'state': 'hidden'}),
            headers: <String, String>{
              'authorization': 'Bearer a-hub-operator-token-long-enough',
            },
          ),
        );
        expect(hidden.statusCode, 200);
      },
    );
  });

  group('reports', () {
    test('anybody files one, it changes nothing, a moderator reads it', () async {
      final hub = service();
      final record = await publish(hub, _glb('chair'), caller: _ann);

      final filed = await hub.report(
        record.uuid,
        1,
        reason: 'copyright',
        details: 'This is my work, at https://example.com/mine.',
        contact: 'me@example.com',
      );
      expect(filed.status, 201, reason: '${filed.body}');
      expect(filed.body!['reference'], '${record.uuid}@1');
      expect(
        (await store.version(record.uuid, 1))!.state,
        HubVersionState.public,
        reason: 'a report cannot take a model down',
      );

      expect((await hub.reports(_ann)).status, 403);
      final listed = await hub.reports(_operator);
      expect(listed.status, 200);
      final reports = listed.body!['reports']! as List<Object?>;
      expect(reports, hasLength(1));
      final report = reports.single! as Map<String, Object?>;
      expect(report['reason'], 'copyright');
      expect(report['details'], contains('my work'));
      expect(report['contact'], 'me@example.com');
    });

    test('a reason, a size and a model that is there are required', () async {
      final hub = service();
      final record = await publish(hub, _glb('chair'));
      expect((await hub.report(record.uuid, 1, reason: 'dislike')).status, 422);
      expect((await hub.report(record.uuid, 1, reason: null)).status, 422);
      expect(
        (await hub.report(
          record.uuid,
          1,
          reason: 'other',
          details: 'x' * 4001,
        )).status,
        422,
      );
      expect(
        (await hub.report(
          '00000000-0000-4000-8000-000000000000',
          1,
          reason: 'abuse',
        )).status,
        404,
      );
      expect((await hub.reports(_operator)).body!['reports'], isEmpty);
    });

    test('over HTTP a report needs no account and a listing needs one', () async {
      final hub = service();
      final record = await publish(hub, _glb('chair'));
      final server = await serve(
        hubPublishing(hub, (Request request) async {
          final header = request.headers['authorization'];
          return hub.operatorOf(header);
        }).call,
      );
      final http = HttpClient();
      addTearDown(http.close);
      Future<(int, String)> send(
        String method,
        String path, {
        String? body,
        String? token,
      }) async {
        final request = await http.openUrl(
          method,
          _base(server).resolve(path),
        );
        if (token != null) {
          request.headers.set('authorization', 'Bearer $token');
        }
        if (body != null) request.write(body);
        final response = await request.close();
        return (response.statusCode, await utf8.decodeStream(response));
      }

      final path = 'models/${record.uuid}/1/report';
      final (status, said) = await send(
        'POST',
        path,
        body: jsonEncode(<String, Object?>{'reason': 'abuse'}),
      );
      expect(status, 201, reason: said);
      expect((await send('POST', path, body: 'not json')).$1, 400);
      expect((await send('GET', 'reports')).$1, 401);
      final (listed, text) = await send(
        'GET',
        'reports',
        token: 'a-hub-operator-token-long-enough',
      );
      expect(listed, 200);
      expect(text, contains('abuse'));
    });
  });

  group('the mirror', () {
    test('the client reads the mirror tree with the server down', () async {
      final mirrorDir = Directory('${scratch.path}/mirror');
      final bucket = await _bucket(mirrorDir);
      addTearDown(bucket.close);
      final hub = service(mirrors: <Uri>[_base(bucket)]);
      final chair = await publish(hub, _glb('chair'));
      final lamp = await publish(hub, _glb('lamp'));
      final gone = await publish(hub, _glb('gone'));
      await hub.changeState(_operator, gone.uuid, 1, 'withdrawn', note: 'DMCA');

      final report = await exportHubMirror(
        store,
        mirrorDir,
        server: 'mirror.test',
      );
      expect(report.answers, 2);
      expect(report.withdrawn, 1);
      expect(report.blobsWritten, 2);

      // The server's answer and the mirror's are the same bytes' worth.
      final server = await serve(hubTree(hub));
      final address = _base(server);
      final client = _client(address);
      await client.resolve(HubReference(uuid: chair.uuid, version: 1));
      await server.close(force: true);

      // Learned from the server's hello: the mirror, asked when it is down.
      expect(
        await client.fetch(HubReference(uuid: lamp.uuid, version: 1)),
        _glb('lamp'),
      );
      // And with no server ever reached: the mirror's own tree.
      final alone = _client(address, mirrors: <Uri>[_base(bucket)]);
      expect(
        await alone.fetch(
          HubReference(uuid: chair.uuid, version: 1, sha256: chair.sha256),
        ),
        _glb('chair'),
      );
      await expectLater(
        alone.fetch(HubReference(uuid: gone.uuid, version: 1)),
        _refused(HubRefusal.withdrawn, naming: '127.0.0.1:${bucket.port}'),
      );
      expect(
        File('${mirrorDir.path}/blobs/${gone.sha256}.glb').existsSync(),
        isFalse,
      );
      final hello =
          jsonDecode(File('${mirrorDir.path}/hello.json').readAsStringSync())
              as Map<String, Object?>;
      expect(HubHello.fromJson(hello).mirrors, isEmpty);
    });

    test(
      'run again, it copies what is new and drops what was withdrawn',
      () async {
        final mirrorDir = Directory('${scratch.path}/mirror');
        final hub = service();
        final chair = await publish(hub, _glb('chair'));
        await exportHubMirror(store, mirrorDir, server: 'mirror.test');
        await publish(hub, _glb('lamp'));
        await hub.changeState(_operator, chair.uuid, 1, 'withdrawn');

        final report = await exportHubMirror(
          store,
          mirrorDir,
          server: 'mirror.test',
        );
        expect(report.blobsWritten, 1);
        expect(report.removed, 1);
        expect(
          File('${mirrorDir.path}/blobs/${chair.sha256}.glb').existsSync(),
          isFalse,
        );
      },
    );
  });

  group('the settings', () {
    const minimum = <String, String>{
      'MODELS_BASE_URL': 'https://models.pleion.dev',
      'MODELS_DATABASE_URL': 'postgres://x',
      'MODELS_BLOB_DIR': '/tmp/b',
      'MODELS_SECRET': 's',
    };

    test('the hub is off without a directory, and names its mirror', () {
      final config = Config.fromEnvironment(minimum);
      expect(config.hubDirectory, isNull);
      expect(config.hubMirrors, <Uri>[
        Uri.parse('https://mirror.models.pleion.dev/'),
      ]);
      final none = Config.fromEnvironment(<String, String>{
        ...minimum,
        'MODELS_HUB_DIR': '/srv/hub',
        'MODELS_HUB_MIRRORS': 'none',
      });
      expect(none.hubDirectory, '/srv/hub');
      expect(none.hubMirrors, isEmpty);
    });

    test('a hub setting that is set and wrong stops the start', () {
      expect(
        () => Config.fromEnvironment(<String, String>{
          ...minimum,
          'MODELS_HUB_TOKEN': 'short',
          'MODELS_HUB_RATE': '0',
          'MODELS_HUB_MIRRORS': 'ftp://x',
        }),
        throwsA(
          isA<ConfigError>().having(
            (e) => e.missing.join(' '),
            'missing',
            allOf(
              contains('MODELS_HUB_TOKEN'),
              contains('MODELS_HUB_RATE'),
              contains('MODELS_HUB_MIRRORS'),
            ),
          ),
        ),
      );
    });
  });
}
