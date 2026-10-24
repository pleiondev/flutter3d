/// `render_parity`: the game's frame against the software reference, as an
/// agent reads it and as a bug report carries it.
///
///     dart test test/editor/render_parity_test.dart
///
/// A running game is not here, so the game's answer is written by hand in
/// the shape `ParityReport.toJson` gives (`flutter3d_app`'s
/// `parity_probe_test.dart` holds the probe to it).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_mcp/editor.dart';
import 'package:flutter3d_mcp/src/editor/capture_files.dart';
import 'package:test/test.dart';

/// A one-pixel PNG, its bytes beside the base64 a bundle holds.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIA'
  'X8jx0gAAAABJRU5ErkJggg==',
);

Map<String, Object?> _answer() => <String, Object?>{
  'bundle': <String, Object?>{
    'format': 'f3d.parityReport',
    'version': 1,
    'width': 1,
    'height': 1,
    'backend': 'impeller',
    'differing': 1,
    'pixels': 1,
    'percent': 100.0,
    'worstChannel': 200,
    'notMirrored': <String>[],
    'cpuRefused': null,
    'gpu': base64Encode(_png),
    'cpu': base64Encode(_png),
    'difference': base64Encode(_png),
    'capture': <String, Object?>{'format': 'f3d.frameCapture'},
  },
};

void main() {
  late Directory sandbox;
  setUp(() => sandbox = Directory.systemTemp.createTempSync('render_parity'));
  tearDown(() => sandbox.deleteSync(recursive: true));

  test('an agent reads the numbers and sees the difference', () {
    // Mutation: leave the base64 frames in the text, and one 1080p answer
    // is megabytes of an agent's context spent on characters.
    final told = parityAnswer(_answer())!;
    final summary = jsonDecode(told.says) as Map<String, Object?>;
    expect(summary['differing'], 1);
    expect(summary['backend'], 'impeller');
    expect(summary.keys, isNot(contains('gpu')));
    expect(summary.keys, isNot(contains('capture')));
    expect(told.png, _png);
  });

  test('with a path, the whole bundle is written for a bug report', () {
    // Mutation: write the summary rather than the bundle, and the report
    // arrives without the frames it is about.
    final path = '${sandbox.path}/reports/parity.json';
    final told = parityAnswer(_answer(), path: path)!;
    final written =
        jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
    expect(written['format'], 'f3d.parityReport');
    expect(written['gpu'], base64Encode(_png));
    expect(written['capture'], isA<Map<String, Object?>>());
    expect(
      (jsonDecode(told.says) as Map<String, Object?>)['written'],
      startsWith(path),
    );
  });

  test('an answer with no bundle is not a parity answer', () {
    expect(parityAnswer(<String, Object?>{'frame': 3}), isNull);
  });

  test('the bundle is written only inside the project, refused before the '
      'game is asked', () async {
    // Mutation: resolve after asking the game; the refusal would wait on a
    // VM service, and here none answers.
    final project = Directory('${sandbox.path}/game')..createSync();
    File('${project.path}/pubspec.yaml').writeAsStringSync('name: game\n');
    Directory('${project.path}/assets/levels').createSync(recursive: true);
    final level = '${project.path}/assets/levels/level.first.json';
    File(level).writeAsStringSync(
      File('test/editor/fixtures/shooter.first.json').readAsStringSync(),
    );
    final session = EditorSession.open(level);
    final answer = await Future<Answer>.value(
      editorTools
          .firstWhere((EditorTool it) => it.name == 'render_parity')
          .runOn(session, <String, Object?>{
            'vmService': 'ws://127.0.0.1:9/nobody',
            'path': '../../../escaped.json',
          }),
    );
    expect(answer.did, isFalse);
    expect(answer.says, contains('outside the project'));
  });
}
