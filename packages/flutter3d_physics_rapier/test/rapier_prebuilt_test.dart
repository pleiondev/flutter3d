/// The hook's prebuilt Rapier: the release's table names the Apple targets a
/// Mac builds, a matching file is fetched once and checked, and every way
/// of not having one says why and that cargo builds Rapier instead.
@TestOn('vm')
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import '../tool/hook/rapier_build.dart';

/// Every triple `rapierTriple` answers: the targets a build can ask for.
const Set<String> _triples = <String>{
  'aarch64-apple-darwin',
  'x86_64-apple-darwin',
  'aarch64-apple-ios',
  'aarch64-apple-ios-sim',
  'x86_64-apple-ios',
  'aarch64-linux-android',
  'armv7-linux-androideabi',
  'x86_64-linux-android',
  'i686-linux-android',
  'aarch64-unknown-linux-gnu',
  'x86_64-unknown-linux-gnu',
  'aarch64-pc-windows-msvc',
  'x86_64-pc-windows-msvc',
};

void main() {
  test('the table names the Mac\'s targets, each with a sha256', () {
    // Mutation: drop the Android lines, and an Android app builds Rapier
    // with cargo or goes without it.
    expect(
      rapierPrebuilt.keys,
      containsAll(<String>[
        'aarch64-apple-darwin',
        'x86_64-apple-darwin',
        'aarch64-apple-ios',
        'aarch64-apple-ios-sim',
        'aarch64-linux-android',
        'armv7-linux-androideabi',
        'x86_64-linux-android',
      ]),
    );
    for (final MapEntry(:key, :value) in rapierPrebuilt.entries) {
      // A key `rapierTriple` never answers is a file no build asks for.
      expect(_triples, contains(key));
      expect(value, matches(RegExp(r'^[0-9a-f]{64}$')), reason: key);
    }
  });

  test('the workflow builds every target the table does not name, and no '
      'other', () {
    // Mutation: put Android's arm64 back in the workflow's matrix, and the
    // release gets a second file under the name the table's sum checks.
    final workflow = File(
      '../../.github/workflows/rapier_prebuilt.yml',
    ).readAsStringSync();
    final built = <String>[
      for (final match in RegExp(
        r'^\s+triples:\s*(>-\n(?:\s{14}.*\n)+|.*)$',
        multiLine: true,
      ).allMatches(workflow))
        if (match.group(1) case final list?)
          ...list.replaceFirst('>-', '').trim().split(RegExp(r'\s+')),
    ];
    expect(built, isNotEmpty);
    expect(built.toSet().intersection(rapierPrebuilt.keys.toSet()), isEmpty);
    expect(built.toSet().length, built.length, reason: 'built twice');
    expect(<String>{...built, ...rapierPrebuilt.keys}, _triples);
  });

  group('rapierPrebuiltLibrary', () {
    late Directory shared;
    late HttpServer server;
    final served = <String, List<int>>{};
    var requests = 0;
    final bytes = List<int>.generate(4096, (int i) => i * 31 % 251);
    final sum = sha256.convert(bytes).toString();
    const triple = 'aarch64-apple-darwin';
    const name = 'libf3d_rapier.dylib';

    setUp(() async {
      shared = Directory.systemTemp.createTempSync('rapier_prebuilt');
      served
        ..clear()
        ..['/$triple-$name'] = bytes;
      requests = 0;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest request) async {
        requests++;
        final body = served[request.uri.path];
        request.response.statusCode = body == null ? 404 : 200;
        if (body != null) request.response.add(body);
        await request.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      shared.deleteSync(recursive: true);
    });

    Uri base() => Uri.parse('http://127.0.0.1:${server.port}/');

    test('fetches a matching file once and keeps it', () async {
      final said = <String>[];
      Future<Uri?> fetch() => rapierPrebuiltLibrary(
        triple,
        name,
        shared.uri,
        say: said.add,
        table: <String, String>{triple: sum},
        releaseBase: base(),
      );
      final first = await fetch();
      expect(first, isNotNull);
      expect(File.fromUri(first!).readAsBytesSync(), bytes);
      // The second build reads the shared copy, without the network.
      expect(await fetch(), first);
      expect(requests, 1);
      expect(said, isEmpty);
    });

    test('a target the table leaves out says so and goes to cargo', () async {
      // Mutation: return null without a word, as the hook did, and a build
      // that spends a minute in cargo looks like the normal path.
      final said = <String>[];
      final found = await rapierPrebuiltLibrary(
        'x86_64-unknown-linux-gnu',
        'libf3d_rapier.so',
        shared.uri,
        say: said.add,
        table: <String, String>{triple: sum},
        releaseBase: base(),
      );
      expect(found, isNull);
      expect(requests, 0);
      expect(said.single, contains('x86_64-unknown-linux-gnu'));
      expect(said.single, contains(rapierRelease));
      expect(said.single, endsWith('building it with cargo'));
    });

    test('a checksum that differs is refused and said', () async {
      served['/$triple-$name'] = <int>[...bytes, 0];
      final said = <String>[];
      final found = await rapierPrebuiltLibrary(
        triple,
        name,
        shared.uri,
        say: said.add,
        table: <String, String>{triple: sum},
        releaseBase: base(),
      );
      expect(found, isNull);
      expect(said.single, contains('not $sum'));
      expect(said.single, endsWith('building it with cargo'));
      // Nothing unchecked is left for the next build to find.
      expect(
        File('${shared.path}/rapier/$rapierRelease/$triple/$name').existsSync(),
        isFalse,
      );
    });

    test('a release without the file is said, with its status', () async {
      served.clear();
      final said = <String>[];
      final found = await rapierPrebuiltLibrary(
        triple,
        name,
        shared.uri,
        say: said.add,
        table: <String, String>{triple: sum},
        releaseBase: base(),
      );
      expect(found, isNull);
      expect(said.single, contains('HTTP 404'));
      expect(said.single, endsWith('building it with cargo'));
    });
  });
}
