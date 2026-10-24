/// `flutter3d convert` warns about two surfaces that lie in one plane and
/// would fight in depth — `A5`, the build's half of the depth-conflict
/// diagnostics.
///
/// Mutation: drop the call in `convertModelInput` and the warning is not
/// written; hold the planes to an absolute distance rather than a share of
/// the model and the lifted sticker of the small model is reported too.
library;

import 'dart:io';

import 'package:test/test.dart';

import 'convert_support.dart';

/// An OBJ of a one-unit body quad and a half-unit label quad in the plane
/// z = [labelZ], each its own object, scaled by [scale].
String _obj({required double labelZ, double scale = 1.0}) {
  String v(double x, double y, double z) =>
      'v ${x * scale} ${y * scale} ${z * scale}';
  return <String>[
    'o Body',
    v(-0.5, -0.5, 0),
    v(0.5, -0.5, 0),
    v(0.5, 0.5, 0),
    v(-0.5, 0.5, 0),
    'f 1 2 3',
    'f 1 3 4',
    'o Label',
    v(0.0, -0.25, labelZ),
    v(0.5, -0.25, labelZ),
    v(0.5, 0.25, labelZ),
    v(0.0, 0.25, labelZ),
    'f 5 6 7',
    'f 5 7 8',
    '',
  ].join('\n');
}

void main() {
  late Directory scratch;
  setUp(() => scratch = Directory.systemTemp.createTempSync('f3d_coplanar_'));
  tearDown(() => scratch.deleteSync(recursive: true));

  Future<List<String>> warningsFor(String obj) async {
    final source = File('${scratch.path}/in/bottle.obj')
      ..createSync(recursive: true)
      ..writeAsStringSync(obj);
    final run = await convert(<String>[
      source.path,
    ], output: Directory('${scratch.path}/out'));
    expect(run.code, 0, reason: run.text);
    return <String>[
      for (final line in run.report('bottle.obj')['warnings']! as List<Object?>)
        line! as String,
    ];
  }

  test('a label flush with its body is named', () async {
    final warnings = await warningsFor(_obj(labelZ: 0.0));
    final coplanar = warnings.where((w) => w.startsWith('coplanar:'));
    expect(coplanar, hasLength(1), reason: '$warnings');
    expect(coplanar.single, contains('"Body" and "Label"'));
    expect(coplanar.single, contains('0.250 square units'));
    expect(coplanar.single, contains('depth layer'));
  });

  test('a label lifted off its body is not', () async {
    // A tenth of a millimetre on a thirty-centimetre model.
    final warnings = await warningsFor(_obj(labelZ: 0.0001 / 0.3, scale: 0.3));
    expect(warnings.where((w) => w.startsWith('coplanar:')), isEmpty);
  });
}
