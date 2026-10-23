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

  group('outside the 1.0 promise', () {
    late Directory root;
    late Directory project;

    void write(String path, String text) => File('${root.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    setUp(() {
      root = Directory.systemTemp.createTempSync('corpus_outside_');
      // A package never published, and a published one with a library in
      // `src/` its public library does not export.
      write(
        'repo/packages/demo/pubspec.yaml',
        "name: demo\npublish_to: 'none'\n",
      );
      write('repo/packages/demo/lib/demo.dart', '''
final class WoodStrike {}
final class Wading {}
final class Shared {}
SoundTable soundTableIn(String path) => SoundTable();
final class SoundTable {}
''');
      write('repo/packages/core/pubspec.yaml', 'name: core\nversion: 1.0.0\n');
      write('repo/packages/core/lib/core.dart', "export 'src/shared.dart';\n");
      write(
        'repo/packages/core/lib/src/shared.dart',
        'final class Shared {}\n',
      );
      write('repo/packages/core/lib/src/parity.dart', '''
ParityFixture buildParity(
  Device device,
) => ParityFixture();
''');
      write('app/pubspec.yaml', 'name: app\n');
      write('app/lib/walk.dart', '''
import 'package:core/core.dart';
// ignore: implementation_imports
import 'package:core/src/parity.dart';
import 'package:demo/demo.dart';

void walk(Crypt crypt) {
  for (final (point, normal) in crypt.takeStruck()) {
    burst(point, direction: normal);
  }
  final built = buildParity(device);
  print(built.scene);
  final (:depth, :flow) = crypt.wadingOf(at);
  share(depth, flow: flow);
  final Shared shared = make();
  missing(other);
}
''');
      // The unpublished library reached through an export of the app's own.
      write('app/lib/local.dart', "export 'package:demo/demo.dart';\n");
      write('app/lib/sounds.dart', '''
import 'local.dart';

Object table() => soundTableIn('x');
''');
      write('app/lib/plain.dart', 'void plain() => strike;\n');
      project = Directory('${root.path}/app');
    });
    tearDown(() => root.deleteSync(recursive: true));

    String error(String file, String text, String at, String message) {
      final lines = File('${project.path}/$file').readAsLinesSync();
      final line = lines.indexWhere((l) => l.contains(text));
      final column = lines[line].indexOf(at) + 1;
      return '  error • $message • $file:${line + 1}:$column • code';
    }

    String inWalk(String text, String at, String message) =>
        error('lib/walk.dart', text, at, message);

    test('an error naming what only an unpublished or `src/` library '
        'declares, and the errors that follow from it, are outside', () {
      final named = [
        inWalk(
          'for (final',
          'crypt.take',
          "The matched value of type 'WoodStrike' isn't assignable",
        ),
        inWalk(
          'final (:depth',
          'crypt.wading',
          "The matched value of type 'Wading' isn't assignable",
        ),
        error(
          'lib/sounds.dart',
          'soundTableIn',
          'soundTableIn',
          "A value of type 'SoundTable' can't be returned",
        ),
      ];
      final followed = [
        // The body of the loop whose pattern no longer matches.
        inWalk('burst(point', 'point', "The argument type 'Object?'"),
        inWalk('burst(point', 'normal', "The argument type 'Object?'"),
        // A local whose declaration calls the `src/` function.
        inWalk('built.scene', 'scene', "The getter 'scene' isn't defined"),
        // A local the naming error's pattern declares.
        inWalk('share(depth', 'depth', "The argument type 'Object?'"),
      ];
      final kept = [
        // `Shared` is a published library's name too.
        inWalk('final Shared', 'make', "A value of type 'Shared' can't be"),
        inWalk('missing(other)', 'missing', "The function 'missing'"),
        // No import of the unpublished package, whatever the message says.
        error('lib/plain.dart', 'strike', 'strike', "Undefined 'WoodStrike'"),
      ];
      final (:promised, :outside) = classifyErrors(
        [...named, ...followed, ...kept].join('\n'),
        project,
        repo: RepoPackages(Directory('${root.path}/repo')),
      );
      // Mutation: drop the derivations and the four errors that follow
      // stay counted; drop the public-name check and `Shared` leaves the
      // count; ignore the imports and `plain.dart` does.
      expect(outside, [...named, ...followed]);
      expect(promised, kept);
    });

    test('without the repo, every unanswered error is counted', () {
      final report = inWalk(
        'for (final',
        'crypt.take',
        "The matched value of type 'WoodStrike' isn't assignable",
      );
      expect(classifyErrors(report, project).promised, [report]);
    });
  });
}
