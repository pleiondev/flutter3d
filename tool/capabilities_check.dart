// Holds doc/capabilities.json to its evidence.
//
//   dart run tool/capabilities_check.dart
//
// Every row names a capability of flutter3d, the file that carries it, a symbol
// that file really contains and, where there is one, the test that holds it.
// A row whose file is gone, whose symbol is gone from it or whose test is gone
// fails, so the list cannot say more than the tree does; a `partial` row says
// what is missing. Prints the counts by category and exits 1 on any failure.
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final root = _repositoryRoot();
  final file = File('${root.path}/doc/capabilities.json');
  if (!file.existsSync()) {
    stderr.writeln('doc/capabilities.json is missing');
    exit(1);
  }
  final decoded = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  final rows = (decoded['capabilities']! as List<Object?>)
      .cast<Map<String, Object?>>();
  final problems = <String>[];
  final byCategory = <String, int>{};
  final names = <String>{};
  for (final row in rows) {
    final name = row['name'] as String? ?? '';
    final category = row['category'] as String? ?? '';
    final status = row['status'] as String? ?? '';
    final path = row['file'] as String? ?? '';
    final symbol = row['symbol'] as String? ?? '';
    final test = row['test'] as String? ?? '';
    final note = row['note'] as String? ?? '';
    byCategory[category] = (byCategory[category] ?? 0) + 1;
    if (name.isEmpty || !names.add('$category/$name')) {
      problems.add('$category/$name: the name is empty or taken twice');
    }
    if (status != 'done' && status != 'partial') {
      problems.add('$name: status is "$status", not done or partial');
    }
    if (status == 'partial' && note.isEmpty) {
      problems.add('$name: a partial row says what is missing');
    }
    final source = File('${root.path}/$path');
    if (path.isEmpty || !source.existsSync()) {
      problems.add('$name: $path does not exist');
    } else if (symbol.isEmpty ||
        !source.readAsStringSync().contains(symbol)) {
      problems.add('$name: $path does not contain `$symbol`');
    }
    if (test.isNotEmpty && !File('${root.path}/$test').existsSync()) {
      problems.add('$name: the test $test does not exist');
    }
  }
  for (final entry in byCategory.entries) {
    stdout.writeln('${entry.value.toString().padLeft(4)}  ${entry.key}');
  }
  stdout.writeln('${rows.length.toString().padLeft(4)}  capabilities');
  if (problems.isNotEmpty) {
    stderr.writeln('\n${problems.length} rows without their evidence:');
    for (final problem in problems) {
      stderr.writeln('  $problem');
    }
    exit(1);
  }
}

Directory _repositoryRoot() {
  var directory = Directory.current;
  while (!File('${directory.path}/tool/structure.dart').existsSync()) {
    final parent = directory.parent;
    if (parent.path == directory.path) {
      stderr.writeln('run it from inside the repository');
      exit(1);
    }
    directory = parent;
  }
  return directory;
}
