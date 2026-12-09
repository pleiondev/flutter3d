/// The analyzer errors of one corpus project that the migration did not
/// answer with a TODO.
///
/// ```
/// dart tool/corpus_errors.dart <analyze report> <project dir> \
///     [<repo> <outside report>]
/// ```
///
/// Prints each `error` line of the report whose use carries no
/// `// TODO(flutter3d-1.0)` the migration wrote ([answeredByTodo]).
/// `migrate_corpus.sh` counts by it, and `test/migrate_fixture_test.dart`
/// holds the fixture to the same rule.
///
/// Given the repo, it writes the errors that are outside the 1.0 promise
/// ([outsidePromise]) to the outside report instead: code that reached
/// past the published API, into a package of this repo that was never
/// published or into a package's `src/`, broke where that code changed.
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
  final declaration = _declarationOfLocalAt(lines, line, column);
  return declaration != null && _todoAbove(lines, declaration);
}

/// The line (from 1) declaring the local the use at [line]:[column] reads
/// a member of or passes on, or null when the use is no such local's.
int? _declarationOfLocalAt(List<String> lines, int line, int column) {
  if (line < 1 || line > lines.length) return null;
  final text = lines[line - 1];
  final at = (column - 1).clamp(0, text.length);
  final local =
      RegExp(r'(\w+)[!?]*\.\s*$').firstMatch(text.substring(0, at))?[1] ??
      RegExp(r'^[a-z_]\w*').firstMatch(text.substring(at))?[0];
  if (local == null) return null;
  final name = RegExp.escape(local);
  final declares = RegExp(
    r'^\s*(?:final|var|late final|late|const|[A-Z][\w<>,? ]*[\w>?])\s+'
    '$name'
    r'\s*=',
  );
  // A destructuring pattern, of a declaration or of a `for` loop's
  // variable, whose `in` may be on the next line.
  final binds = RegExp(
    r'^\s*(?:for\s*\(\s*)?(?:final|var)\s*\(([^=]*)\)\s*(?:=|in\b|$)',
  );
  for (var i = line - 1; i >= 1; i--) {
    final candidate = lines[i - 1];
    if (declares.hasMatch(candidate) ||
        (binds.firstMatch(candidate)?[1]?.contains(RegExp('\\b$name\\b')) ??
            false)) {
      return i;
    }
    // No further than the top-level declaration the use is in.
    if (RegExp(r'^[^\s/}]').hasMatch(candidate)) break;
  }
  return null;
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
List<String> unansweredErrors(String report, Directory project) =>
    classifyErrors(report, project).promised;

/// The `error` lines of the analyzer's [report] for the project at
/// [project] that no TODO answers, split by the 1.0 promise: the ones it
/// covers, which the corpus counts, and the ones [outsidePromise] puts
/// outside it, which the corpus lists beside them. Without [repo] every
/// error is the promise's.
({List<String> promised, List<String> outside}) classifyErrors(
  String report,
  Directory project, {
  RepoPackages? repo,
}) {
  final errors = <({String entry, String file, int line, int column})>[
    for (final entry in report.split('\n'))
      if (_errorAt.firstMatch(entry) case final m?)
        (
          entry: entry,
          file: m[2]!,
          line: int.parse(m[3]!),
          column: int.parse(m[4]!),
        ),
  ];
  final sources = <String, List<String>>{};
  List<String> linesOf(String file) =>
      sources[file] ??= _linesOf(File('${project.path}/$file'));
  final unanswered = [
    for (final error in errors)
      if (!answeredByTodo(linesOf(error.file), error.line, error.column)) error,
  ];
  if (repo == null) {
    return (promised: [for (final e in unanswered) e.entry], outside: []);
  }
  final outside = <String>{
    for (final file in {for (final e in unanswered) e.file})
      ...outsidePromise(
        [
          for (final e in errors)
            if (e.file == file)
              (entry: e.entry, line: e.line, column: e.column),
        ],
        linesOf(file),
        outsideNamesOf(File('${project.path}/$file'), project, repo),
      ),
  };
  return (
    promised: [
      for (final e in unanswered)
        if (!outside.contains(e.entry)) e.entry,
    ],
    outside: [
      for (final e in unanswered)
        if (outside.contains(e.entry)) e.entry,
    ],
  );
}

final RegExp _errorAt = RegExp(
  r'^\s*error • (.*) • (\S+):(\d+):(\d+) • \S+\s*$',
);

/// The `error` lines among [errors] of one file, its source [lines], that
/// are outside the 1.0 promise, given the [outsideNames] the file reaches.
///
/// **The rule.** The promise is the published API. A library outside it is
/// one of a package of this repo whose pubspec says `publish_to: none`
/// (`flutter3d_demo_content`, never on pub.dev), a `package:<repo
/// package>/src/…` library no public library of its package exports, or a
/// file a relative import reaches outside the project (a package's `hook/`
/// or `tool/`, which no pubspec publishes as a library). The names such a
/// library declares at its top level, less any a public library of a
/// published package declares too, are [outsideNames] for each file that
/// imports it, or imports a library of its own project that exports it.
/// An error of that file is outside the promise when
///
/// - its message names one of them in quotes (`The matched value of type
///   'WoodStrike' …`, `A value of type 'SoundTable' …`); or it derives
///   from such an error:
/// - it stands in the block a statement opens on the line of a naming
///   error (a `for` loop whose pattern no longer matches what the loop
///   walks: every use of its variables in the body is wrong with it); or
/// - its use is of a local whose declaration carries a naming error, or
///   names one of [outsideNames] (`final built = buildParityScene(…)`,
///   then `built.scene`).
///
/// Anything else stays the promise's, however near it stands: an error
/// that names a published API's type is counted even in a file full of
/// unpublished ones.
Set<String> outsidePromise(
  List<({String entry, int line, int column})> errors,
  List<String> lines,
  Set<String> outsideNames,
) {
  if (outsideNames.isEmpty) return const <String>{};
  bool names(String text) =>
      RegExp(r"'([^']*)'")
          .allMatches(text)
          .any((q) => _wordsOf(q[1]!).any(outsideNames.contains));
  final naming = {
    for (final e in errors)
      if (_errorAt.firstMatch(e.entry) case final m? when names(m[1]!)) e.line,
  };
  bool derived(int line, int column) {
    if (naming.any(
      (start) => start < line && line <= _blockEnd(lines, start),
    )) {
      return true;
    }
    final declaration = _declarationOfLocalAt(lines, line, column);
    if (declaration == null) return false;
    final statement = _statementLines(lines, declaration);
    return statement.any(naming.contains) ||
        statement.any(
          (i) => _wordsOf(_code(lines[i - 1])).any(outsideNames.contains),
        );
  }

  return {
    for (final e in errors)
      if (_errorAt.firstMatch(e.entry) case final m?
          when names(m[1]!) || derived(e.line, e.column))
        e.entry,
  };
}

Iterable<String> _wordsOf(String text) =>
    RegExp(r'[A-Za-z_$][\w$]*').allMatches(text).map((m) => m[0]!);

/// A line of code without its string literals and its `//` comment, so
/// that a brace or a name in either is not read as code.
String _code(String line) => line
    .replaceAll(
      RegExp(
        r"'(?:[^'\\]|\\.)*'"
        r'|"(?:[^"\\]|\\.)*"',
      ),
      "''",
    )
    .replaceFirst(RegExp('//.*'), '');

/// The last line (from 1) of the block the statement on [start] opens: the
/// line whose closing brace ends it, or [start] when it opens none.
int _blockEnd(List<String> lines, int start) {
  var depth = 0;
  var opened = false;
  for (var i = start; i >= 1 && i <= lines.length; i++) {
    for (final c in _code(lines[i - 1]).split('')) {
      if (c == '{') {
        depth++;
        opened = true;
      } else if (c == '}') {
        depth--;
      }
    }
    if (!opened || depth <= 0) return i;
  }
  return lines.length;
}

/// The lines (from 1) of the declaration statement on [start]: up to the
/// one that ends it with a `;` or opens a block, at most a dozen.
List<int> _statementLines(List<String> lines, int start) => [
  for (var i = start; i <= lines.length && i < start + 12; i++)
    if (i == start || !RegExp(r'[;{]').hasMatch(_code(lines[i - 2]))) i,
];

/// The names outside the 1.0 promise that [file] of [project] can see: the
/// top-level names of each library outside it the file imports, directly
/// or through an export of a library of its own project, less the names a
/// public library of a published package of [repo] declares.
Set<String> outsideNamesOf(File file, Directory project, RepoPackages repo) {
  final self = _pubspecName(project);
  final root = project.absolute.path;
  final reached = <String>{};
  final seen = <String>{};
  void visit(File library, {required bool imports}) {
    if (!seen.add('${library.absolute.path}:$imports')) return;
    if (!library.existsSync()) return;
    for (final (:kind, :uri) in _directivesOf(library)) {
      if (!imports && kind != 'export') continue;
      if (uri.startsWith('dart:')) continue;
      if (RegExp(r'^package:([^/]+)/(.*)$').firstMatch(uri) case final m?) {
        final package = m[1]!;
        final path = m[2]!;
        if (package == self) {
          visit(File('$root/lib/$path'), imports: false);
        } else if (repo.directories[package] case final dir?) {
          final target = File('${dir.path}/lib/$path');
          if (repo.unpublished.contains(package) ||
              (path.startsWith('src/') && !repo.isPublic(package, target))) {
            reached.addAll(repo.exportClosure(target));
          }
        }
        continue;
      }
      final target = File.fromUri(library.absolute.uri.resolve(uri));
      if (target.absolute.path.startsWith('$root/')) {
        visit(target, imports: false);
      } else {
        reached.add(_canonical(target));
      }
    }
  }

  visit(file, imports: true);
  return {
    for (final library in reached)
      for (final name in _declaredNames(File(library)))
        if (!repo.publicNames.contains(name)) name,
  };
}

/// The packages of a checkout of this repo, read from its
/// `packages/*/pubspec.yaml`.
final class RepoPackages {
  RepoPackages(this.root);

  /// The checkout.
  final Directory root;

  /// Each package's directory, by the name its pubspec gives it.
  late final Map<String, Directory> directories = {
    for (final dir in Directory(
      '${root.path}/packages',
    ).listSync()..sort((a, b) => a.path.compareTo(b.path)))
      if (dir is Directory) ?_pubspecName(dir): dir,
  };

  /// The packages whose pubspec says `publish_to: none`.
  late final Set<String> unpublished = {
    for (final MapEntry(:key, :value) in directories.entries)
      if (RegExp(
        r'''^publish_to:\s*['"]?none''',
        multiLine: true,
      ).hasMatch(_text(File('${value.path}/pubspec.yaml'))))
        key,
  };

  /// Every top-level name a public library of a published package declares.
  late final Set<String> publicNames = {
    for (final MapEntry(:key, :value) in directories.entries)
      if (!unpublished.contains(key))
        for (final library in _publicLibraries(key, value))
          ..._declaredNames(File(library)),
  };

  /// Whether [library] of [package] is public: outside its `lib/src/`, or
  /// exported (or a part of a library that is) by one that is.
  bool isPublic(String package, File library) => _publicLibraries(
    package,
    directories[package]!,
  ).contains(_canonical(library));

  final Map<String, Set<String>> _public = {};

  Set<String> _publicLibraries(String package, Directory dir) =>
      _public[package] ??= () {
        final lib = Directory('${dir.path}/lib');
        if (!lib.existsSync()) return <String>{};
        return _closure([
          for (final entity in lib.listSync(recursive: true))
            if (entity is File &&
                entity.path.endsWith('.dart') &&
                !entity.path.startsWith('${lib.path}/src/'))
              entity,
        ], package);
      }();

  /// [library] and every library it exports or includes as a part, within
  /// its own package.
  Set<String> exportClosure(File library) => _closure([library], null);

  Set<String> _closure(List<File> start, String? package) {
    final found = <String>{};
    final pending = [...start];
    while (pending.isNotEmpty) {
      final library = pending.removeLast();
      if (!library.existsSync() || !found.add(_canonical(library))) continue;
      for (final (:kind, :uri) in _directivesOf(library)) {
        if (kind == 'import' || uri.startsWith('dart:')) continue;
        if (RegExp(r'^package:([^/]+)/(.*)$').firstMatch(uri) case final m?) {
          if (directories[m[1]!] case final dir?
              when package == null || m[1] == package) {
            pending.add(File('${dir.path}/lib/${m[2]}'));
          }
          continue;
        }
        pending.add(File.fromUri(library.absolute.uri.resolve(uri)));
      }
    }
    return found;
  }
}

String _canonical(File file) => file.absolute.uri.normalizePath().toFilePath();

String? _pubspecName(Directory dir) {
  final pubspec = File('${dir.path}/pubspec.yaml');
  if (!pubspec.existsSync()) return null;
  return RegExp(
    r'^name:\s*(\S+)',
    multiLine: true,
  ).firstMatch(_text(pubspec))?[1];
}

/// The `import`, `export` and `part` directives of [library], each with
/// the URI it names.
List<({String kind, String uri})> _directivesOf(File library) => [
  for (final m in RegExp(
    r'''^\s*(import|export|part)\s+['"]([^'"]+)['"]''',
    multiLine: true,
  ).allMatches(_text(library)))
    (kind: m[1]!, uri: m[2]!),
];

/// The names [library] declares at its top level: its classes, mixins,
/// enums, extensions and typedefs, its functions and its variables.
Set<String> _declaredNames(File library) {
  if (!library.existsSync()) return const <String>{};
  final type = RegExp(
    r'^(?:(?:abstract|base|final|sealed|interface|mixin)\s+)*'
    r'(?:class|mixin|enum|typedef|extension\s+type|extension)\s+(\w+)',
  );
  final variable = RegExp(
    r'^(?:(?:external|late|const|final|var)\s+)+(?:[\w<>?, ]+\s+)?(\w+)\s*[=;]',
  );
  final function = RegExp(
    r'^(?!(?:import|export|part|library)\b)[A-Za-z_(][^=;]*?\b(\w+)\s*(?:<[^>]*>)?\s*\(',
  );
  return {
    for (final line in const LineSplitter().convert(_text(library)))
      if (type.firstMatch(line) ??
              variable.firstMatch(line) ??
              function.firstMatch(line)
          case final m?)
        m[1]!,
  };
}

List<String> _linesOf(File file) => file.existsSync()
    ? const LineSplitter().convert(_text(file))
    : const <String>[];

/// A file's text, a byte that is not UTF-8 read as a replacement character
/// rather than ending the count.
String _text(File file) =>
    utf8.decode(file.readAsBytesSync(), allowMalformed: true);

void main(List<String> args) {
  if (args.length != 2 && args.length != 4) {
    stderr.writeln(
      'usage: dart tool/corpus_errors.dart <analyze report> <project dir> '
      '[<repo> <outside report>]',
    );
    exitCode = 2;
    return;
  }
  final (:promised, :outside) = classifyErrors(
    _text(File(args[0])),
    Directory(args[1]),
    repo: args.length == 4 ? RepoPackages(Directory(args[2])) : null,
  );
  for (final line in promised) {
    stdout.writeln(line);
  }
  if (args.length == 4) {
    File(args[3]).writeAsStringSync(outside.map((line) => '$line\n').join());
  }
}
