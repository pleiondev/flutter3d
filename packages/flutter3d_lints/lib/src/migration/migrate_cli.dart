/// The command line of `dart run flutter3d_lints:migrate`: its usage, its
/// options, its exit codes and the shape of its `--json` document.
///
/// **Held to the 1.0 promise, though the package's Dart API is not.**
/// `flutter3d migrate` runs this command in the user's project and reads
/// what it prints, so its options, its exits and its JSON are a contract
/// between two releases that need not match: `api/flutter3d_lints.cli` is
/// the whole surface as [migrateSurface] prints it, and the structure check
/// fails when the two differ.
library;

/// The version of the `--json` document's shape, written as the envelope's
/// `version`: a key added is a minor bump, and nothing is removed or
/// retyped within a major. `flutter3d migrate` refuses a newer one with a
/// sentence rather than reading it halfway.
const int migrateJsonVersion = 1;

/// The options the command takes by themselves; `--rules=<file>` takes a
/// value.
const Set<String> migrateFlags = <String>{'--dry-run', '--json', '--automatic'};

/// The usage, printed to stdout for `-h` and `--help`, and to stderr with
/// exit 2 for a command line the command does not take.
const String migrateUsage = '''
Usage: dart run flutter3d_lints:migrate [--dry-run] [--json] [--automatic] <project dir>

Applies the flutter3d migrations from an earlier release that need the
resolved code, across a project.

  --dry-run       say what would change, and write nothing
  --json          print one JSON document (format f3d.cli) instead of text
  --rules=<file>  check against the rules in this JSON file (a list of
                  what flutter3d_build's lintsRules writes) instead of
                  the shipped table: how a test runs a table of its own
  --automatic     carry out only what a rule writes by itself, and leave
                  no TODO: the pass `migrate` runs before `dart fix`
''';

/// What each exit code means.
const Map<int, String> migrateExits = <int, String>{
  0: 'ok',
  1: 'failed',
  2: 'usage error',
};

/// The keys of the `--json` document after `command`, in the notation of
/// `flutter3d_build`'s surface: `[...]` a list of the object that follows.
const String migrateJsonBody =
    '{files: [{file, applied, manual: [{id, line, message, link}], hidden}]}';

/// [files] as the `--json` document: the format envelope every flutter3d
/// JSON document starts with, then `command`, then `files`, one report a
/// file as [migrateJsonBody] lists its keys.
Map<String, Object?> migrateJson(List<Map<String, Object?>> files) =>
    <String, Object?>{
      'format': 'f3d.cli',
      'version': migrateJsonVersion,
      'requires': const <String>[],
      'generator': 'flutter3d_lints',
      'command': 'migrate',
      'files': files,
    };

/// The whole surface, as `api/flutter3d_lints.cli` commits it.
String migrateSurface() {
  final out = StringBuffer()
    ..writeln('== flutter3d_lints:migrate ==')
    ..write(migrateUsage)
    ..writeln()
    ..writeln('Exit codes:');
  for (final MapEntry(:key, :value) in migrateExits.entries) {
    out.writeln('  $key  $value');
  }
  out
    ..writeln()
    ..writeln(
      '-h and --help print the usage to stdout and exit 0; an option the '
      'command',
    )
    ..writeln(
      'does not take exits 2, with the usage on stderr; a project directory',
    )
    ..writeln('that is not there exits 1.')
    ..writeln()
    ..writeln('== --json ==')
    ..writeln(
      '"format": "f3d.cli", "version": $migrateJsonVersion, "command": '
      '"migrate", then:',
    )
    ..writeln('migrate $migrateJsonBody');
  return out.toString();
}
