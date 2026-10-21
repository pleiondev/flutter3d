// Which analyzer errors the migration answered with a TODO: the rule the
// corpus counts by (`tool/migrate_corpus.sh`) and the fixture is held to.
import 'dart:io';

import 'package:test/test.dart';

import '../tool/corpus_errors.dart';

const String _source = '''
void main() async {
  // TODO(flutter3d-1.0): `read` answers a `DemoRead?`.
  final read = await file.read();

  expect(read, isNotNull);
  expect(read!.steps, 30);
  expect(read.level, 'crypt');
  final other = await file.read();
  expect(other!.steps, 30);
  far();
  /// A doc comment.
  @override
  // TODO(flutter3d-1.0): `Tape` is gone.
  /// Its doc comment.
  @Deprecated('x')
  @pragma('vm:prefer-inline')
  Tape tape() => Tape();
}

void meshes() {
  // TODO(flutter3d-1.0): `importMeshData` answers an `ImportedMesh`.
  final (mesh, _, _) = importMeshData(data);
  final choice = ask();
  final weld = choice.weld;
  if (fix) mesh.makeConsistent();
  triangulate(mesh, all);
}

void elsewhere() {
  read.steps;
}
''';

void main() {
  final lines = _source.split('\n');
  int lineOf(String text) => lines.indexWhere((l) => l.contains(text)) + 1;
  int columnOf(String text, String at) =>
      lines[lineOf(text) - 1].indexOf(at) + 1;

  test('a use under a TODO, past doc comments and annotations, is '
      'answered', () {
    // Mutation: count the doc comment and the annotation as lines, and the
    // declaration below them is three lines down and unanswered.
    expect(answeredByTodo(lines, lineOf('Tape tape()'), 3), isTrue);
  });

  test('a member read on a local the TODO declared is answered, four lines '
      'on and more', () {
    // Mutation: keep the fixed three lines, and `read!.steps` and
    // `read.level` count as errors the migration never answered.
    expect(
      answeredByTodo(
        lines,
        lineOf('read!.steps'),
        columnOf('read!.steps', 'steps'),
      ),
      isTrue,
    );
    expect(
      answeredByTodo(
        lines,
        lineOf('read.level'),
        columnOf('read.level', 'level'),
      ),
      isTrue,
    );
  });

  test('a read of another local, and a use far from any TODO, are not', () {
    // Mutation: answer any member read below a TODO in the same function,
    // and a break nobody marked passes.
    expect(
      answeredByTodo(
        lines,
        lineOf('other!.steps'),
        columnOf('other!.steps', 'steps'),
      ),
      isFalse,
    );
    expect(answeredByTodo(lines, lineOf('far();'), 3), isFalse);
  });

  test('a local bound by a pattern the TODO stands over is answered, read '
      'or passed on', () {
    // Mutation: read only `final x =` as a declaration, and `mesh` from
    // `final (mesh, _, _) =` is unanswered wherever it is used.
    expect(
      answeredByTodo(
        lines,
        lineOf('mesh.makeConsistent'),
        columnOf('mesh.makeConsistent', 'makeConsistent'),
      ),
      isTrue,
    );
    expect(
      answeredByTodo(
        lines,
        lineOf('triangulate(mesh'),
        columnOf('triangulate(mesh', 'mesh'),
      ),
      isTrue,
    );
  });

  test('a local of the same name in another declaration is not', () {
    // Mutation: search the whole file for the declaration, and `read` in
    // `elsewhere` borrows the TODO of `main`'s.
    expect(
      answeredByTodo(
        lines,
        lineOf('read.steps;'),
        columnOf('read.steps;', 'steps'),
      ),
      isFalse,
    );
  });

  test('the report keeps only the unanswered errors', () {
    final project = Directory.systemTemp.createTempSync('corpus_errors_');
    addTearDown(() => project.deleteSync(recursive: true));
    File('${project.path}/lib/main.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync(_source);
    String error(String text) =>
        "  error • The getter isn't defined • lib/main.dart:"
        '${lineOf(text)}:${columnOf(text, 'steps')} • undefined_getter';
    final report = <String>[
      error('read!.steps'),
      error('other!.steps'),
      '  info • Unused • lib/main.dart:1:1 • unused',
    ].join('\n');
    expect(unansweredErrors(report, project), <String>[error('other!.steps')]);
  });
}
