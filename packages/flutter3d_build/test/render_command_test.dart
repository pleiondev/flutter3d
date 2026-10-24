/// `flutter3d render`: a GLB's thumbnail and turntable written in CI with
/// no GPU, the way a product catalogue builds its pictures.
///
///     dart test test/render_command_test.dart
///
/// What the pictures look like is `flutter3d_cpu/test/render_model_test
/// .dart`'s; this holds the command to what it writes and reports.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_build/cli.dart';
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';

/// A red one-metre box as a GLB, the file a catalogue holds.
Uint8List crateGlb() => GltfWriter(
  PlainModelDocument(
    surfaces: <ModelSurface>[
      ModelSurface(
        mesh: CuboidShape().build(layout: VertexLayout.standard),
        materialIndex: 0,
        name: 'crate',
      ),
    ],
    materials: <SurfaceMaterial>[
      SurfaceMaterial(
        name: 'red',
        baseColor: LinearColor.fromSrgb(0.9, 0.1, 0.1, 1),
      ),
    ],
    nodes: <ModelNode>[
      ModelNode(name: 'crate', surfaces: <int>[0]),
    ],
  ),
).writeGlb();

void main() {
  late Directory scratch;
  setUp(() => scratch = Directory.systemTemp.createTempSync('render_cmd'));
  tearDown(() => scratch.deleteSync(recursive: true));

  Future<({int code, String out, String err})> run(List<String> args) async {
    final out = _Caught();
    final err = _Caught();
    final code = await IOOverrides.runZoned(
      () => runFlutter3d(args),
      stdout: () => out,
      stderr: () => err,
    );
    return (code: code, out: out.text, err: err.text);
  }

  test('a GLB becomes a still and a looping turntable, with no GPU', () async {
    // Mutation: drop the turntable branch, and the animated file is not
    // there; write the frames as stills, and it carries no acTL.
    final glb = File('${scratch.path}/crate.glb')..writeAsBytesSync(crateGlb());
    final run0 = await run(<String>[
      'render',
      glb.path,
      '--size',
      '24x16',
      '--turntable=6',
      '--frames',
      '-o',
      '${scratch.path}/out',
    ]);
    expect(run0.code, CliExit.ok, reason: run0.err);

    final still = await decodeImagePure(
      File('${scratch.path}/out/crate.png').readAsBytesSync(),
    );
    expect((still.width, still.height), (24, 16));
    final turn = File(
      '${scratch.path}/out/crate.turntable.png',
    ).readAsBytesSync();
    expect(latin1.decode(turn, allowInvalid: true), contains('acTL'));
    for (var i = 0; i < 6; i++) {
      expect(
        File('${scratch.path}/out/crate_00$i.png').existsSync(),
        isTrue,
        reason: 'frame $i',
      );
    }
    expect(run0.out, contains('crate.turntable.png'));
  });

  test(
    'a directory is every model under it, and --json reports each',
    () async {
      Directory('${scratch.path}/shop/chairs').createSync(recursive: true);
      File('${scratch.path}/shop/chairs/a.glb').writeAsBytesSync(crateGlb());
      File(
        '${scratch.path}/shop/b.obj',
      ).writeAsStringSync('v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n');
      File('${scratch.path}/shop/notes.txt').writeAsStringSync('not a model');
      final ran = await run(<String>[
        'render',
        '${scratch.path}/shop',
        '--size',
        '8',
        '-o',
        '${scratch.path}/out',
        '--json',
      ]);
      expect(ran.code, CliExit.ok, reason: ran.err);
      final report = jsonDecode(ran.out) as Map<String, Object?>;
      final models = (report['models']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(models.map((m) => m['outcome']), <String>['drawn', 'drawn']);
      expect(File('${scratch.path}/out/a.png').existsSync(), isTrue);
      expect(File('${scratch.path}/out/b.png').existsSync(), isTrue);
    },
  );

  test('a file that is not a model fails that model and exits 1', () async {
    // Mutation: let one unreadable model throw out of the loop, and the
    // rest of the catalogue is never drawn.
    File('${scratch.path}/broken.glb').writeAsStringSync('nope');
    File('${scratch.path}/crate.glb').writeAsBytesSync(crateGlb());
    final ran = await run(<String>[
      'render',
      '${scratch.path}/broken.glb',
      '${scratch.path}/crate.glb',
      '--size',
      '8',
      '-o',
      '${scratch.path}/out',
    ]);
    expect(ran.code, CliExit.failure);
    expect(ran.err, contains('broken.glb'));
    expect(File('${scratch.path}/out/crate.png').existsSync(), isTrue);
  });

  test('the command line is checked before anything is drawn', () async {
    for (final (args, says) in <(List<String>, String)>[
      (<String>['render'], 'No model named'),
      (<String>['render', 'a.glb', '--size', '0'], '--size'),
      (<String>['render', 'a.glb', '--size', '5000'], '4096'),
      (<String>['render', 'a.glb', '--frames'], '--turntable'),
      (<String>['render', 'a.glb', '--background', 'teal'], '#rrggbb'),
      (<String>['render', 'a.glb', '--turntable=0'], 'above 0'),
    ]) {
      final ran = await run(args);
      expect(ran.code, CliExit.usage, reason: '$args');
      expect(ran.err, contains(says), reason: '$args');
    }
  });

  test('an opaque background fills the corners', () async {
    // Mutation: ignore --background, and the corner is transparent.
    File('${scratch.path}/crate.glb').writeAsBytesSync(crateGlb());
    final ran = await run(<String>[
      'render',
      '${scratch.path}/crate.glb',
      '--size',
      '16',
      '--background',
      '#336699',
      '-o',
      scratch.path,
    ]);
    expect(ran.code, CliExit.ok, reason: ran.err);
    final still = await decodeImagePure(
      File('${scratch.path}/crate.png').readAsBytesSync(),
    );
    expect(still.pixels[3], 255);
  });
}

final class _Caught implements Stdout {
  final StringBuffer _buffer = StringBuffer();
  String get text => _buffer.toString();

  @override
  void write(Object? object) => _buffer.write(object);

  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
