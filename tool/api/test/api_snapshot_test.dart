import 'dart:io';

import 'package:api_snapshot/api_snapshot.dart';
import 'package:test/test.dart';

import '../../structure/api.dart';

/// A throwaway repository: a workspace pubspec and the packages given, each a
/// map of path under the package to source.
Directory _repository(Map<String, Map<String, String>> packages) {
  final root = Directory.systemTemp.createTempSync('api_snapshot');
  addTearDown(() => root.deleteSync(recursive: true));
  File(
    '${root.path}/pubspec.yaml',
  ).writeAsStringSync('name: flutter3d_workspace\n');
  for (final package in packages.entries) {
    final dir = '${root.path}/packages/${package.key}';
    Directory(dir).createSync(recursive: true);
    File('$dir/pubspec.yaml').writeAsStringSync('name: ${package.key}\n');
    for (final file in package.value.entries) {
      File('$dir/${file.key}')
        ..createSync(recursive: true)
        ..writeAsStringSync(file.value);
    }
  }
  return root;
}

String _snapshot(Map<String, Map<String, String>> packages, String of) {
  final root = _repository(packages);
  return ApiSnapshotter(repositoryPackages(root)).snapshot(of);
}

void main() {
  test('every published package commits the snapshot its source makes', () {
    // Mutation: add a member to any public type, or rename a parameter, and
    // this fails naming the package — the same check the structure rule
    // runs, here so `dart test` in tool/api says it too.
    final root = repositoryRootFrom(Directory.current);
    final packages = repositoryPackages(root);
    final snapshotter = ApiSnapshotter(packages);
    final stale = <String>[
      for (final name in packages.keys)
        if (isPublished(packages[name]!))
          if (File(
                '${packages[name]!.path}/${snapshotPathOf(name)}',
              ).existsSync()
              ? File(
                      '${packages[name]!.path}/${snapshotPathOf(name)}',
                    ).readAsStringSync() !=
                    snapshotter.snapshot(name)
              : true)
            name,
    ];
    expect(stale, isEmpty, reason: 'run `dart run api_snapshot --update`');
  });

  test('a reformat or a reworded doc comment does not move the snapshot', () {
    // Mutation: drop the whitespace normalisation, or keep comments, and a
    // doc-only edit would demand a version decision nobody needs to make.
    String of(String body) => _snapshot(<String, Map<String, String>>{
      'p': <String, String>{
        'lib/p.dart': "export 'src/a.dart';\n",
        'lib/src/a.dart': body,
      },
    }, 'p');

    final before = of(
      '/// One.\nabstract interface class A {\n  void f(int x, {int y = 1});\n}\n',
    );
    expect(
      of(
        '/// Two, reworded.\nabstract interface class A {\n'
        '  // a note\n  void f(\n    int x, {\n    int y = 1,\n  });\n}\n',
      ),
      before,
    );
    expect(
      of('abstract interface class A {\n  void f(int x, {int y = 2});\n}\n'),
      isNot(before),
    );
  });

  test('modifiers, annotations and bodiless members are written down', () {
    // Mutation: drop the metadata, or the `abstract ` marker, and the
    // classifier can no longer tell a deprecation, a @protected member or a
    // new obligation on a subclass from nothing at all.
    final text = _snapshot(<String, Map<String, String>>{
      'p': <String, String>{
        'lib/p.dart':
            "import 'package:meta/meta.dart';\n"
            'abstract base class Base {\n'
            '  void hook();\n'
            '  @protected\n'
            '  void helper() {}\n'
            "  @Deprecated('Use hook. Deprecated in 1.0.0, removed in 2.0.0.')\n"
            '  void old() {}\n'
            '  @override\n'
            '  String toString() => "";\n'
            '}\n'
            'sealed class Shape {}\n'
            'final class _Hidden {}\n',
      },
    }, 'p');
    expect(text, contains('abstract base class Base\n'));
    expect(text, contains('  abstract void hook()\n'));
    expect(text, contains('  @protected void helper()\n'));
    expect(
      text,
      contains(
        "  @Deprecated('Use hook. Deprecated in 1.0.0, removed in 2.0.0.') "
        'void old()\n',
      ),
    );
    expect(text, contains('  String toString()\n'));
    expect(text, contains('sealed class Shape\n'));
    expect(text, isNot(contains('_Hidden')));
  });

  test('a constructor that sets a private field names its type', () {
    // Mutation: print `this._channel` as the source writes it, and a change
    // of the field's type (or a third-party type behind it) moves nothing.
    final text = _snapshot(<String, Map<String, String>>{
      'p': <String, String>{
        'lib/p.dart':
            'final class Transport {\n'
            '  Transport(this._channel, {this.name = ""});\n'
            '  Transport.typed(Sink<String> this._channel) : name = "";\n'
            '  final Sink<String> _channel;\n'
            '  final String name;\n'
            '}\n',
      },
    }, 'p');
    expect(text, contains('  Transport(Sink<String> this._channel, {'));
    expect(text, contains('this.name = ""'));
    expect(text, contains('  Transport.typed(Sink<String> this._channel)\n'));
  });

  test('a class that declares no constructor lists the one it has', () {
    // Mutation: list only the constructors the source declares, and giving
    // `Hit` a named constructor (which takes `Hit()` away) reads as an
    // addition.
    final text = _snapshot(<String, Map<String, String>>{
      'p': <String, String>{
        'lib/p.dart':
            'final class Hit {\n  int count = 0;\n}\n'
            'class Box<T> {}\n'
            'abstract base class Hook {\n  void run() {}\n}\n'
            'abstract interface class Port {\n  void open();\n}\n'
            'sealed class Shape {}\n'
            'abstract final class Names {\n  static const a = 1;\n}\n'
            'final class Kind {\n  const Kind._();\n}\n',
      },
    }, 'p');
    expect(text, contains('final class Hit\n  Hit()\n'));
    expect(text, contains('class Box<T>\n  Box()\n'));
    // An outside subclass calls it through `super()`.
    expect(text, contains('abstract base class Hook\n  Hook()\n'));
    expect(text, isNot(contains('Port()')));
    expect(text, isNot(contains('Shape()')));
    expect(text, isNot(contains('Names()')));
    expect(text, isNot(contains('Kind()')));

    String hit(String body) => _snapshot(<String, Map<String, String>>{
      'p': <String, String>{'lib/p.dart': 'final class Hit {\n$body}\n'},
    }, 'p');
    final changes = classifyApi(
      hit('  int count = 0;\n'),
      hit('  Hit.empty();\n  int count = 0;\n'),
    );
    expect(
      changes.where((ApiChange c) => c.what == 'Hit.Hit is gone'),
      hasLength(1),
    );
    expect(changes.map((ApiChange c) => c.bump), contains(Bump.major));
  });

  test('a whole-package re-export names its origin and every name', () {
    // Mutation: list only the package's own declarations, and `flutter3d`
    // dropping the core's re-export — every name a caller had — would leave
    // its snapshot unchanged.
    final text = _snapshot(<String, Map<String, String>>{
      'outer': <String, String>{
        'lib/outer.dart':
            "export 'package:inner/inner.dart';\n"
            "export 'package:vector_math/vector_math_64.dart' show Vector3;\n"
            'final class Own {}\n',
      },
      'inner': <String, String>{
        'lib/inner.dart':
            "export 'package:deepest/deepest.dart' show Deep;\n"
            'final class Inner {}\n',
      },
      'deepest': <String, String>{
        'lib/deepest.dart': 'final class Deep {}\nfinal class Hidden {}\n',
      },
    }, 'outer');
    expect(text, contains('final class Own\n'));
    expect(
      text,
      contains(
        'export package:inner/inner.dart (whole library)\n'
        '  Deep from deepest\n'
        '  Inner\n',
      ),
    );
    expect(text, isNot(contains('Hidden')));
    expect(
      text,
      contains(
        'export package:vector_math/vector_math_64.dart show Vector3 '
        '(outside this repository)\n',
      ),
    );
  });

  test('a library and its classifier agree on what moved', () {
    // Mutation: key a member by its whole line instead of its name, and a
    // renamed parameter reads as one member gone and one new, which happens
    // to be the right bump for the wrong reason; this pins the reason.
    String of(String body) => _snapshot(<String, Map<String, String>>{
      'p': <String, String>{'lib/p.dart': body},
    }, 'p');
    final changes = classifyApi(
      of('final class A {\n  void f(int x) {}\n}\n'),
      of('final class A {\n  void f(int y) {}\n}\n'),
    );
    expect(changes.single.bump, Bump.major);
    expect(changes.single.what, startsWith('A.f changed'));
  });

  test('a long constant is listed so that a change to it moves its line', () {
    // Mutation: write every long value as a bare `= …` again, and a name
    // added to an open set's `values` or a row added to a table leaves the
    // snapshot byte for byte the same, so neither the diff nor the
    // classifier sees it.
    String of(String body) => _snapshot(<String, Map<String, String>>{
      'p': <String, String>{'lib/p.dart': body},
    }, 'p');
    String names(List<String> values) =>
        'final class Capability {\n'
        '  const Capability._(this.name);\n'
        '  final String name;\n'
        "${[for (final v in values) "  static const Capability $v = Capability._('$v');\n"].join()}"
        '  static const List<Capability> values = <Capability>[\n'
        "${[for (final v in values) '    $v,\n'].join()}"
        '  ];\n'
        '}\n';
    const long = <String>[
      'anchors',
      'handTracking',
      'planeDetection',
      'meshDetection',
      'depthSensing',
      'lightEstimation',
      'domOverlay',
      'layers',
    ];
    final before = of(names(long));
    // A list of names is written whole, however long.
    expect(
      before,
      contains(
        '  static const List<Capability> values = <Capability>'
        '[anchors, handTracking, planeDetection, meshDetection, depthSensing, '
        'lightEstimation, domOverlay, layers]\n',
      ),
    );
    final grown = classifyApi(before, of(names(<String>[...long, 'hitTest'])));
    expect(
      grown.where((ApiChange c) => c.what.startsWith('Capability.values')),
      isNotEmpty,
    );
    expect(grown.map((ApiChange c) => c.bump), contains(Bump.major));

    String table(String last) =>
        'const Map<String, String> table = <String, String>{\n'
        "${[for (var i = 0; i < 12; i++) "  'key$i': 'a value long enough to elide $i',\n"].join()}"
        "  'last': '$last',\n"
        '};\n';
    final first = of(table('one'));
    // Anything else long is its element count and a digest, still one line.
    expect(
      first,
      matches(
        RegExp(
          r'const Map<String, String> table = … \(13 elements, [0-9a-f]{8}\)\n',
        ),
      ),
    );
    // A reformat moves nothing; a changed token moves the line.
    expect(of(table('one').replaceAll('\n  ', '\n      ')), first);
    final moved = of(table('two'));
    expect(moved, isNot(first));
    final changes = classifyApi(first, moved);
    expect(changes.single.bump, Bump.major);
    expect(changes.single.what, startsWith('table changed'));
    // A snapshot from before the digest said nothing about the value, and
    // nothing is claimed against it.
    expect(
      classifyApi(first.replaceAll(RegExp(r' = … \([^)]*\)'), ' = …'), moved),
      isEmpty,
    );
  });

  test('an elided value is its count and a stable digest of its text', () {
    // Mutation: hash with a seed that changes per run, or drop the count,
    // and two runs over the same source disagree or a table that grew by a
    // row and changed another reads as merely changed.
    expect(elidedValue('abc'), '… (1a47e90b)');
    expect(elidedValue('abc', elements: 3), '… (3 elements, 1a47e90b)');
    expect(elidedValue('abc', elements: 1), '… (1 element, 1a47e90b)');
    expect(elidedValue('abd'), isNot(elidedValue('abc')));
  });
}
