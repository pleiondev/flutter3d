/// `dart run flutter3d_lints:migrate` answers as every flutter3d command
/// does, and its `--json` is one versioned document: the command line
/// `flutter3d migrate` runs in a project and reads, held to the 1.0
/// promise although the package's Dart API is not.
///
///     dart test test/migrate_cli_test.dart
///
/// Each test names the mutation that would defeat it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_lints/src/migration/migrate_cli.dart';
import 'package:test/test.dart';

Future<ProcessResult> _migrate(List<String> args) =>
    Process.run('dart', <String>['run', 'bin/migrate.dart', ...args]);

void main() {
  test('--help is an answer: the usage on stdout, exit 0', () async {
    // Mutation: write the usage to stderr with exit 2 again, as a mistake.
    final run = await _migrate(<String>['--help']);
    expect(run.exitCode, 0);
    expect(
      '${run.stdout}',
      contains('Usage: dart run flutter3d_lints:migrate'),
    );
  });

  test(
    'an option it does not take exits 2, with the usage on stderr',
    () async {
      // Mutation: drop every `--x` from the paths and go on, as it did: a
      // misspelt `--automatic` ran the whole migration, TODOs and all.
      final run = await _migrate(<String>['--automatc', '.']);
      expect(run.exitCode, 2);
      expect(
        '${run.stderr}',
        allOf(contains('--automatc'), contains('Usage:')),
      );
    },
  );

  test('a project that is not there exits 1, naming it', () async {
    final run = await _migrate(<String>['--json', 'no/such/project']);
    expect(run.exitCode, 1);
    expect('${run.stderr}', contains('no/such/project'));
  });

  test('--json prints one document in the envelope', () async {
    // Mutation: print a line per file again. A reader in another release
    // has nothing to check the shape by, and a renamed key is a cast error.
    final project = Directory.systemTemp.createTempSync('f3d_migrate_cli_');
    addTearDown(() => project.deleteSync(recursive: true));
    File('${project.path}/pubspec.yaml').writeAsStringSync('name: empty\n');
    final run = await _migrate(<String>['--json', project.path]);
    expect(run.exitCode, 0, reason: '${run.stderr}');
    final document = jsonDecode('${run.stdout}') as Map<String, Object?>;
    expect(document['format'], 'f3d.cli');
    expect(document['version'], migrateJsonVersion);
    expect(document['command'], 'migrate');
    expect(document['files'], isA<List<Object?>>());
  });

  test('the committed surface is what the command prints', () {
    // Mutation: add an option to the usage without writing it down.
    expect(
      File('api/flutter3d_lints.cli').readAsStringSync(),
      migrateSurface(),
    );
  });
}
