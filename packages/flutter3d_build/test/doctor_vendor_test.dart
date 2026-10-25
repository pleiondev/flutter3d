import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_build/cli.dart';
import 'package:flutter3d_hub/flutter3d_hub.dart';
import 'package:test/test.dart';

const _uuid = '0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90';

/// The model's bytes, `abc`, and their SHA-256 (FIPS 180-4's first vector).
final Uint8List _abc = Uint8List.fromList(<int>[0x61, 0x62, 0x63]);
const _abcHash =
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

final Uri _hub = Uri.parse('https://models.test/');

Uint8List _json(Object? value) =>
    Uint8List.fromList(utf8.encode(jsonEncode(value)));

/// A client of a hub serving `$_uuid@3` as [served] (the right bytes by
/// default), caching in memory.
HubClient _client({Uint8List? served}) {
  final transport = MemoryHubTransport(
    files: <Uri, Uint8List>{
      _hub.resolve('hello.json'): _json(<String, Object?>{
        'protocol': '1.0',
        'server': 'test',
      }),
      _hub.resolve('models/$_uuid/3.json'): _json(<String, Object?>{
        'protocol': '1.0',
        'uuid': _uuid,
        'version': 3,
        'sha256': _abcHash,
        'bytes': 3,
        'format': 'glb',
        'url': 'chair.glb',
        'license': 'CC-BY-4.0',
        'author': 'A. Maker',
        'name': 'Chair',
      }),
      _hub.resolve('models/$_uuid/chair.glb'): served ?? _abc,
    },
  );
  return HubClient(
    server: HttpHubServer(_hub, transport: transport),
    mirrors: const <HubServer>[],
    transport: transport,
    cache: MemoryHubCache(),
  );
}

/// A project that names the chair three ways: a source in code, a path for
/// `Model3D`, and an entity's asset in a level.
Directory _project() {
  final project = Directory.systemTemp.createTempSync('vendor_');
  addTearDown(() => project.deleteSync(recursive: true));
  File('${project.path}/pubspec.yaml').writeAsStringSync(
    'name: shop\nflutter:\n  assets:\n    - flutter3d_generated/\n',
  );
  File('${project.path}/hook/build.dart')
    ..createSync(recursive: true)
    ..writeAsStringSync('void main(List<String> a) => buildAssets(a);\n');
  File('${project.path}/lib/chair.dart')
    ..createSync(recursive: true)
    ..writeAsStringSync('''
final chair = HubAssetSource(
  HubReference.parse('$_uuid@3#sha256=$_abcHash'),
  cache: HubCachePolicy.offline,
);
final other = HubAssetSource(HubReference.parse('$_uuid@4'));
Widget build() => Model3D(source: 'hub:$_uuid@3');
''');
  File('${project.path}/assets/levels/shop.json')
    ..createSync(recursive: true)
    ..writeAsStringSync('{"entities": [{"asset": "hub:$_uuid@3"}]}\n');
  return project;
}

void main() {
  test('copies the model under assets_src/ and rewrites what named it', () async {
    // Mutation: skip the rewrite, or write the file somewhere the build
    // hook does not convert.
    final project = _project();
    final result = await vendorHubModel(
      HubReference.parse('$_uuid@3'),
      project: project,
      client: _client(),
    );
    expect(result.file, 'assets_src/hub/$_uuid-3.glb');
    expect(
      File('${project.path}/assets_src/hub/$_uuid-3.glb').readAsBytesSync(),
      _abc,
    );
    expect(result.pinned.toString(), '$_uuid@3#sha256=$_abcHash');
    expect(result.license, 'CC-BY-4.0');

    final code = File('${project.path}/lib/chair.dart').readAsStringSync();
    expect(
      code,
      contains(
        "final chair = BundleAssetSource('flutter3d_generated/hub/$_uuid-3.f3d');",
      ),
    );
    expect(code, contains("Model3D(source: 'assets_src/hub/$_uuid-3.glb')"));
    // Another version of the same model is another model: left alone.
    expect(code, contains("HubReference.parse('$_uuid@4')"));
    expect(
      File('${project.path}/assets/levels/shop.json').readAsStringSync(),
      contains('"asset": "assets_src/hub/$_uuid-3.glb"'),
    );
    expect(result.rewritten, <String, int>{
      'assets/levels/shop.json': 1,
      'lib/chair.dart': 2,
    });

    // The licence travels with the file.
    final attribution = File(
      '${project.path}/assets_src/hub/ATTRIBUTION.md',
    ).readAsStringSync();
    expect(attribution, contains('Chair'));
    expect(attribution, contains('A. Maker'));
    expect(attribution, contains('CC-BY-4.0'));
    expect(attribution, contains('$_uuid@3#sha256=$_abcHash'));

    // The asset line the converted file needs is named, not written.
    expect(result.notes.join('\n'), contains('flutter3d_generated/hub/'));
  });

  test('vendoring twice lists the model once', () async {
    final project = _project();
    final reference = HubReference.parse('$_uuid@3');
    await vendorHubModel(reference, project: project, client: _client());
    final again = await vendorHubModel(
      reference,
      project: project,
      client: _client(),
    );
    expect(again.rewritten, isEmpty);
    final attribution = File(
      '${project.path}/assets_src/hub/ATTRIBUTION.md',
    ).readAsStringSync();
    expect(RegExp('Chair').allMatches(attribution), hasLength(1));
  });

  test('a dry run writes nothing and says what it would rewrite', () async {
    final project = _project();
    final before = File('${project.path}/lib/chair.dart').readAsStringSync();
    final result = await vendorHubModel(
      HubReference.parse('$_uuid@3'),
      project: project,
      client: _client(),
      dryRun: true,
    );
    expect(result.rewritten['lib/chair.dart'], 2);
    expect(File('${project.path}/lib/chair.dart').readAsStringSync(), before);
    expect(Directory('${project.path}/assets_src').existsSync(), isFalse);
  });

  test('a tampered file is refused and nothing is written', () async {
    final project = _project();
    await expectLater(
      vendorHubModel(
        HubReference.parse('$_uuid@3'),
        project: project,
        client: _client(served: Uint8List.fromList(utf8.encode('abd'))),
      ),
      throwsA(
        isA<HubRefusedException>().having(
          (e) => e.reason,
          'reason',
          HubRefusal.hashMismatch,
        ),
      ),
    );
    expect(Directory('${project.path}/assets_src').existsSync(), isFalse);
  });

  test('a project without the build hook is told to run init', () async {
    final project = _project();
    File('${project.path}/hook/build.dart').deleteSync();
    final result = await vendorHubModel(
      HubReference.parse('$_uuid@3'),
      project: project,
      client: _client(),
    );
    expect(result.notes.join('\n'), contains('flutter3d init'));
  });

  group('the command', () {
    test(
      'takes hub:<reference> or the bare reference, and prints JSON',
      () async {
        final project = _project();
        final out = _Sink();
        final code = await runDoctorVendor(
          <String>['hub:$_uuid@3', '--json'],
          project: project,
          client: _client(),
          out: out,
        );
        expect(code, CliExit.ok);
        final json = jsonDecode(out.text) as Map<String, Object?>;
        expect(json['command'], 'doctor vendor');
        expect(json['file'], 'assets_src/hub/$_uuid-3.glb');
        expect(json['pinned'], '$_uuid@3#sha256=$_abcHash');
        // Every key after the envelope is one `cliJsonBodies` commits, and
        // every key it commits without `?` is printed.
        final keys = json.keys.toSet()
          ..removeAll(<String>{
            'format',
            'version',
            'requires',
            'generator',
            'command',
          });
        final body = cliJsonBodies['doctor vendor']!;
        final declared = <String, bool>{
          for (final m in RegExp(r'[{,]\s*(\w+)(\??)').allMatches(
            body.substring(0, body.indexOf('rewritten') + 'rewritten'.length),
          ))
            m[1]!: m[2] == '?',
          'notes': false,
        };
        expect(keys.difference(declared.keys.toSet()), isEmpty);
        expect(
          <String>{
            for (final MapEntry(:key, :value) in declared.entries)
              if (!value) key,
          }.difference(keys),
          isEmpty,
        );
      },
    );

    test('refuses a text that is no reference, with the format', () async {
      final code = await runDoctorVendor(
        <String>['chair@3'],
        project: _project(),
        client: _client(),
        out: _Sink(),
      );
      expect(code, CliExit.usage);
    });

    test(
      'a refusal from the hub fails the command with its sentence',
      () async {
        final out = _Sink();
        final code = await runDoctorVendor(
          <String>['$_uuid@9'],
          project: _project(),
          client: _client(),
          out: out,
        );
        expect(code, CliExit.failure);
      },
    );

    test('flutter3d doctor vendor reaches it', () async {
      // Mutation: drop the dispatch, and plain `doctor` refuses `vendor` as
      // an argument it does not take.
      HubClient.shared = _client();
      final code = await runFlutter3d(<String>[
        'doctor',
        'vendor',
        '$_uuid@3',
        '--dry-run',
      ]);
      expect(code, CliExit.ok);
    });
  });
}

/// An [IOSink] that keeps what was written.
final class _Sink implements IOSink {
  final StringBuffer _buffer = StringBuffer();

  String get text => _buffer.toString();

  @override
  Encoding encoding = utf8;

  @override
  void write(Object? object) => _buffer.write(object);

  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _buffer.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _buffer.writeCharCode(charCode);

  @override
  void add(List<int> data) => _buffer.write(utf8.decode(data));

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> get done async {}

  @override
  Future<void> flush() async {}
}
