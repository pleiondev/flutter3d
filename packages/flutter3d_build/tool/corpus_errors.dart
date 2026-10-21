/// The analyzer errors of one corpus project that the migration did not
/// answer with a TODO.
///
/// ```
/// dart tool/corpus_errors.dart <analyze report> <project dir>
/// ```
///
/// Prints each `error` line of the report whose use carries no
/// `// TODO(flutter3d-1.0)` the migration wrote ([answeredByTodo]).
/// `migrate_corpus.sh` counts by it, and `test/migrate_fixture_test.dart`
/// holds the fixture to the same rule.
library;

import 'dart:convert';
import 'dart:io';

/// Whether the use at [line]:[column] (both from 1) of the source [lines]
/// carries a TODO the migration wrote.
///
/// **Where `migrate` puts its TODO**: on the line above the use, or above
/// the statement or declaration the use opens, and so above that
/// declaration's doc comment and annotations. So a use is answered when the
/// TODO stands at most three lines above it, not counting doc comments and
/// annotations between them.
///
/// **And a value the TODO was about, read later.** A call whose answer
/// changed shape (`file.read()` answering a `DemoRead?` where it answered
/// the demo) gets its TODO at the call, and the errors are where the
/// answer is read, `read!.steps` four lines on. A use of a local — a
/// member read on it, or the local passed on as it is — whose declaration
/// carries a TODO is answered by it: the reader fixes the declaration and
/// its uses together. A local bound by a destructuring pattern
/// (`final (mesh, _, _) = …`) counts as declared there.
bool answeredByTodo(List<String> lines, int line, int column) {
  if (_todoAbove(lines, line)) return true;
  if (line < 1 || line > lines.length) return false;
  final text = lines[line - 1];
  final at = (column - 1).clamp(0, text.length);
  final local =
      RegExp(r'(\w+)[!?]*\.\s*$').firstMatch(text.substring(0, at))?[1] ??
      RegExp(r'^[a-z_]\w*').firstMatch(text.substring(at))?[0];
  if (local == null) return false;
  final name = RegExp.escape(local);
  final declares = RegExp(
    r'^\s*(?:final|var|late final|late|const|[A-Z][\w<>,? ]*[\w>?])\s+'
    '$name'
    r'\s*=',
  );
  final binds = RegExp(r'^\s*(?:final|var)\s*\(([^=]*)\)\s*=');
  for (var i = line - 1; i >= 1; i--) {
    final candidate = lines[i - 1];
    if (declares.hasMatch(candidate) ||
        (binds.firstMatch(candidate)?[1]?.contains(RegExp('\\b$name\\b')) ??
            false)) {
      return _todoAbove(lines, i);
    }
    // No further than the top-level declaration the use is in.
    if (RegExp(r'^[^\s/}]').hasMatch(candidate)) break;
  }
  return false;
}

bool _todoAbove(List<String> lines, int line) {
  var seen = 0;
  for (var i = line - 2; i >= 0 && i < lines.length && seen < 3; i--) {
    final text = lines[i].trim();
    if (text.contains('TODO(flutter3d-1.0)')) return true;
    if (!text.startsWith('///') && !text.startsWith('@')) seen++;
  }
  return false;
}

/// The `error` lines of the analyzer's [report] for the project at
/// [project] that no TODO answers.
List<String> unansweredErrors(String report, Directory project) {
  final at = RegExp(r'^\s*error • .* • (\S+):(\d+):(\d+) • \S+\s*$');
  final sources = <String, List<String>>{};
  return <String>[
    for (final entry in report.split('\n'))
      if (at.firstMatch(entry) case final m?
          when !answeredByTodo(
            sources[m[1]!] ??= _linesOf(File('${project.path}/${m[1]}')),
            int.parse(m[2]!),
            int.parse(m[3]!),
          ))
        entry,
  ];
}

List<String> _linesOf(File file) => file.existsSync()
    ? const LineSplitter().convert(_text(file))
    : const <String>[];

/// A file's text, a byte that is not UTF-8 read as a replacement character
/// rather than ending the count.
String _text(File file) =>
    utf8.decode(file.readAsBytesSync(), allowMalformed: true);

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln(
      'usage: dart tool/corpus_errors.dart <analyze report> <project dir>',
    );
    exitCode = 2;
    return;
  }
  for (final line in unansweredErrors(
    _text(File(args[0])),
    Directory(args[1]),
  )) {
    stdout.writeln(line);
  }
}
