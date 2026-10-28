/// `tool/tape_parity_column.sh`: a runner's tape digests, in; its column of
/// `doc/parity/c-core.md`, held to the table's reference column, out.
///
///     dart test test/tape_parity_column_test.dart
library;

import 'dart:io';

import 'package:test/test.dart';

/// The reference column as a run prints it, read back out of the table, so
/// the test follows the table when the Mac's digests are next written.
List<String> _reference() => <String>[
  for (final line in File('doc/parity/c-core.md').readAsLinesSync())
    if (RegExp(
          r'^\| (racing|shooter), ([^|]+?) \| `([0-9a-f]+)` \|',
        ).firstMatch(line)
        case final row?)
      'parity ${row[1]} ${row[2]!.replaceAll(' ', '')} ${row[3]}',
];

Future<ProcessResult> _column(
  List<String> lines, {
  String eol = '\n',
  String? table,
}) async {
  final dir = Directory.systemTemp.createTempSync('tape_parity_column');
  addTearDown(() => dir.deleteSync(recursive: true));
  final digests = File('${dir.path}/vm.txt')
    ..writeAsStringSync(lines.map((line) => '$line$eol').join());
  return Process.run('bash', <String>[
    'tool/tape_parity_column.sh',
    digests.path,
    'clang/x64 Linux',
    if (table != null)
      (File('${dir.path}/table.md')..writeAsStringSync(table)).path,
  ]);
}

void main() {
  test('the table has its 22 reference digests to compare with', () {
    final reference = _reference();
    expect(reference, hasLength(22));
    expect(reference.first, startsWith('parity racing start '));
    expect(reference, contains(startsWith('parity shooter 1000 ')));
  });

  test('a run equal to the reference is "=" on every row, and green', () async {
    // Windows line endings too: a checkout there may write them.
    final run = await _column(_reference(), eol: '\r\n');
    expect(run.exitCode, 0, reason: '${run.stderr}');
    final rows = (run.stdout as String).trim().split('\n');
    expect(rows.first, '| Tape, step | macOS clang/ARM64 | clang/x64 Linux |');
    expect(rows.skip(2), hasLength(22));
    expect(rows.skip(2), everyElement(endsWith('| = |')));
    expect(rows, contains(startsWith('| shooter, 1 000 | `')));
  });

  test(
    'a digest that differs is written in its cell, and the run is red',
    () async {
      // Mutation: compare the step and not the digest, and this is green.
      final lines = _reference();
      lines[1] = '${lines[1].substring(0, lines[1].lastIndexOf(' '))} deadbeef';
      final run = await _column(lines);
      expect(run.exitCode, 1);
      expect(run.stdout, contains('| racing, 100 | `'));
      expect(run.stdout, contains('| `deadbeef` |'));
      expect(run.stderr, contains('1 of 22 rows differ'));
    },
  );

  test('a step the run never reached is missing, and red', () async {
    final run = await _column(_reference().sublist(0, 21));
    expect(run.exitCode, 1);
    expect(run.stdout, contains('| shooter, 1 000 | `'));
    expect(run.stdout, contains('| missing |'));
  });

  test('a step the table does not have is red too', () async {
    final run = await _column([..._reference(), 'parity racing 1100 00000000']);
    expect(run.exitCode, 1);
    expect(run.stderr, contains('racing 1100 and the table does not'));
  });

  test('a table named after the column is the reference instead, whatever '
      'tapes its rows name', () async {
    // Mutation: read c-core.md whatever is named, or only the racing and
    // shooter rows, and the versioned tapes have nothing to be held to.
    const table =
        '| Tape, step | macOS clang/ARM64 | MSVC/x64 |\n'
        '|---|---|---|\n'
        '| hold_the_ridge, start | `0badf00d` | to measure |\n'
        '| hold_the_ridge, 4 750 | `1234abcd` | to measure |\n';
    final green = await _column(<String>[
      'parity hold_the_ridge start 0badf00d',
      'parity hold_the_ridge 4750 1234abcd',
    ], table: table);
    expect(green.exitCode, 0, reason: '${green.stderr}');
    expect(
      green.stdout,
      contains('| hold_the_ridge, 4 750 | `1234abcd` | = |'),
    );
    expect(green.stderr, contains('all 2 digests equal'));

    final red = await _column(<String>[
      'parity hold_the_ridge start 0badf00d',
      'parity hold_the_ridge 4750 deadbeef',
    ], table: table);
    expect(red.exitCode, 1);
    expect(red.stdout, contains('| `deadbeef` |'));
  });
}
