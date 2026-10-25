/// The client over real HTTP, against servers on this machine: the
/// platform's transport, the layout a bucket serves, a mirror taking over
/// from a hub that is down, a server one minor ahead, and the cache on disk.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_hub/flutter3d_hub.dart';
import 'package:flutter3d_hub/io.dart';
import 'package:flutter3d_hub/src/sha256.dart';
import 'package:test/test.dart';

const _lamp = '5d3a9f10-2b7c-4e8a-9f61-0c4b2e7a9d35';

/// Serves [root]'s files on a port of this machine, as a static host would:
/// a query ignored, a missing file 404.
Future<HttpServer> _serve(Directory root) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final file = File('${root.path}${request.uri.path}');
    if (request.uri.path.contains('..') || !file.existsSync()) {
      request.response.statusCode = HttpStatus.notFound;
    } else {
      final bytes = file.readAsBytesSync();
      request.response
        ..contentLength = bytes.length
        ..add(bytes);
    }
    await request.response.close();
  });
  return server;
}

Uri _base(HttpServer server) => Uri.parse('http://127.0.0.1:${server.port}/');

void main() {
  final fixture = Directory('test/fixtures/hub_1_1');
  final lamp = File('${fixture.path}/blobs/lamp.glb').readAsBytesSync();
  late Directory scratch;

  setUp(() => scratch = Directory.systemTemp.createTempSync('hub_http_'));
  tearDown(() => scratch.deleteSync(recursive: true));

  test('a 1.0 client reads a server one minor ahead', () async {
    final hub = await _serve(fixture);
    addTearDown(hub.close);
    final transport = HubTransport.platform();
    final server = HttpHubServer(_base(hub), transport: transport);
    final hello = await HubProtocol.greet(server);
    expect(hello.protocol, const HubProtocolVersion(1, 1));

    final client = HubClient(
      server: server,
      mirrors: const <HubServer>[],
      transport: transport,
      cache: DirectoryHubCache(scratch.path),
    );
    final model = await client.resolve(HubReference.parse('$_lamp@1'));
    expect(model.protocol, const HubProtocolVersion(1, 1));
    expect(model.name, 'Desk lamp');
    // Fields 1.1 added are not this client's, and are ignored.
    expect(model.toJson().containsKey('tags'), isFalse);
    expect(await client.fetch(HubReference.parse('$_lamp@1')), lamp);
  });

  test('with the hub down, the mirror serves the same file', () async {
    final mirror = await _serve(fixture);
    addTearDown(mirror.close);
    // A port nothing listens on: bound, then closed.
    final gone = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final hubAddress = _base(gone);
    await gone.close();

    final transport = HubTransport.platform();
    final client = HubClient(
      server: HttpHubServer(hubAddress, transport: transport),
      mirrors: <HubServer>[HttpHubServer(_base(mirror), transport: transport)],
      transport: transport,
      cache: DirectoryHubCache(scratch.path),
    );
    final progress = <int>[];
    final bytes = await client.fetch(
      HubReference.parse('$_lamp@1#sha256=${sha256Hex(lamp)}'),
      onProgress: (received, total) => progress.add(received),
    );
    expect(bytes, lamp);
    expect(progress.last, lamp.length);
  });

  test('a file on a disk cache is read back with the network off', () async {
    final hub = await _serve(fixture);
    final address = _base(hub);
    final transport = HubTransport.platform();
    HubClient client() => HubClient(
      server: HttpHubServer(address, transport: transport),
      mirrors: const <HubServer>[],
      transport: transport,
      cache: DirectoryHubCache(scratch.path),
    );
    final reference = HubReference.parse('$_lamp@1');
    await client().fetch(reference);
    await hub.close(force: true);

    // Another client on the same directory: a program started again.
    expect(await client().fetch(reference), lamp);
    expect(
      File('${scratch.path}/files/${sha256Hex(lamp)}').existsSync(),
      isTrue,
    );
    expect(File('${scratch.path}/models/$_lamp@1.json').existsSync(), isTrue);
  });

  test(
    'a host that answers nothing is offline, not an exception of its own',
    () async {
      final gone = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final address = _base(gone);
      await gone.close();
      await expectLater(
        HubTransport.platform().load(HubTransportRequest(address)),
        throwsA(
          isA<HubRefusedException>().having(
            (e) => e.reason,
            'reason',
            HubRefusal.offline,
          ),
        ),
      );
    },
  );

  test('a body past maxBytes is dropped as it streams', () async {
    final big = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(big.close);
    big.listen((request) async {
      // No length announced: the limit is met while reading.
      request.response.bufferOutput = false;
      for (var i = 0; i < 64; i++) {
        request.response.add(Uint8List(1024));
        await request.response.flush();
      }
      await request.response.close().catchError((Object _) {});
    });
    await expectLater(
      HubTransport.platform().load(
        HubTransportRequest(_base(big), maxBytes: 4096),
      ),
      throwsA(
        isA<HubRefusedException>().having(
          (e) => e.reason,
          'reason',
          HubRefusal.tooLarge,
        ),
      ),
    );
  });

  test('a kept answer that no longer parses is asked again', () async {
    final cache = DirectoryHubCache(scratch.path);
    final reference = HubReference.parse('$_lamp@1');
    Directory('${scratch.path}/models').createSync(recursive: true);
    File(
      '${scratch.path}/models/$_lamp@1.json',
    ).writeAsStringSync(jsonEncode(<String, Object?>{'protocol': '1.0'}));
    expect(await cache.model(reference), isNull);
  });
}
