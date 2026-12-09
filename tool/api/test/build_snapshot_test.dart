import 'dart:io';

import 'package:api_snapshot/api_snapshot.dart';
import 'package:api_snapshot/build_snapshot.dart';
import 'package:test/test.dart';

import '../../structure/api.dart';
import '../../structure/build_contract.dart';

/// A throwaway repository: a workspace pubspec and the packages given, each a
/// map of path under the package to source.
Directory _repository(Map<String, Map<String, String>> packages) {
  final root = Directory.systemTemp.createTempSync('build_snapshot');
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

String? _snapshot(Map<String, Map<String, String>> packages, String of) =>
    BuildSnapshotter(repositoryPackages(_repository(packages))).snapshot(of);

void main() {
  test('every published package commits the build snapshot its source '
      'makes', () {
    // Mutation: rename `fullShaders` where build_assets.dart reads it, and
    // this fails naming flutter3d_build: the check the structure rule runs.
    final root = repositoryRootFrom(Directory.current);
    final packages = repositoryPackages(root);
    final snapshotter = BuildSnapshotter(packages);
    final stale = <String>[
      for (final name in packages.keys)
        if (isPublished(packages[name]!))
          if (File('${packages[name]!.path}/${buildSnapshotPathOf(name)}')
              case final file
              when (file.existsSync() ? file.readAsStringSync() : null) !=
                  snapshotter.snapshot(name))
            name,
    ];
    expect(
      stale,
      isEmpty,
      reason: 'run `dart run api_snapshot:build_snapshot --update`',
    );
  });

  test('a define is typed by its comparison or by the function it is '
      'handed to, with the values of a closed set', () {
    final text = _snapshot(<String, Map<String, String>>{
      'tool': <String, String>{
        'lib/src/hook.dart': '''
final class Family {
  const Family._(this.name);
  final String name;
  static const Family bc = Family._('bc');
  static const Family etc2 = Family._('etc2');
  static const List<Family> values = <Family>[bc, etc2];
}
Family? familyDefine(Object? value) => null;
void body(dynamic input) {
  final full = input.userDefines['full'] == true;
  final family = familyDefine(input.userDefines['family']);
}
''',
      },
    }, 'tool')!;
    expect(
      text,
      contains(
        'defines under <project>\n'
        'define family Family\n  choice bc\n  choice etc2\n'
        'define full bool\n',
      ),
    );
  });

  test('a hook of its own reads under its package, and a read nobody can '
      'type is refused', () {
    final own = _snapshot(<String, Map<String, String>>{
      'native': <String, String>{
        'hook/build.dart':
            "void main(dynamic input) { input.userDefines['multiview'] == true; }\n",
      },
    }, 'native')!;
    expect(own, contains('defines under native\ndefine multiview bool\n'));
    // Mutation: list an untyped read as `define x ?`, and a key whose
    // values nobody wrote down is a contract nobody can keep.
    expect(
      () => _snapshot(<String, Map<String, String>>{
        'native': <String, String>{
          'hook/build.dart':
              "void main(dynamic input) { print(input.userDefines['x']); }\n",
        },
      }, 'native'),
      throwsA(isA<BuildSnapshotException>()),
    );
  });

  test('an asset path inlines a constant, not a parameter named like one, '
      'and leaves patterns and messages out', () {
    final text = _snapshot(<String, Map<String, String>>{
      'reader': <String, String>{
        'lib/reader.dart': r"""
final class Stamp {
  static const String section = 'reader.stamp';
  static const String directory = 'flutter3d_generated/shaders/';
  static const String bundle = '${directory}engine.f3dshaders';
  static String sectionAsset(String section) =>
      '${directory}engine.$section.f3dshaders';
}
final pattern = RegExp(r'^\s*-\s*flutter3d_generated/shaders/\s*$');
const message = 'flutter3d_generated/shaders/ is the engine\'s';
String model(String path) => '${path}/assets_src';
""",
      },
    }, 'reader')!;
    expect(
      text.split('\n').where((String l) => l.startsWith('asset ')).toList(),
      <String>[
        'asset assets_src',
        'asset flutter3d_generated/shaders',
        'asset flutter3d_generated/shaders/engine.<section>.f3dshaders',
        'asset flutter3d_generated/shaders/engine.f3dshaders',
      ],
    );
  });

  test('an entry point outside the contract is not listed', () {
    final text = _snapshot(<String, Map<String, String>>{
      'flutter3d_net': <String, String>{
        'bin/relay.dart': 'void main() {}\n',
        'bin/serve.dart': 'void main() {}\n',
      },
    }, 'flutter3d_net')!;
    expect(text, contains('run serve\n'));
    expect(text, isNot(contains('run relay')));
  });

  test('a package with none of it has no snapshot', () {
    expect(
      _snapshot(<String, Map<String, String>>{
        'plain': <String, String>{'lib/plain.dart': 'int one() => 1;\n'},
      }, 'plain'),
      isNull,
    );
  });

  test('the committed base of v1.0.0-rc.3 classifies against today as '
      'nothing, and a renamed key as a break naming it', () {
    final root = repositoryRootFrom(Directory.current);
    final base = File(
      '${root.path}/tool/api/build_base/v1.0.0-rc.3/flutter3d_build.build',
    ).readAsStringSync();
    final now = File(
      '${root.path}/packages/flutter3d_build/api/flutter3d_build.build',
    ).readAsStringSync();
    expect(classifyBuild(base, now), isEmpty);
    final renamed = classifyBuild(
      base,
      now.replaceFirst('define fullShaders', 'define fullShader'),
    );
    expect(requiredBump(renamed), Bump.major);
    expect(unnamedBreaks(renamed, ''), contains('fullShaders'));
    expect(
      unnamedBreaks(
        renamed,
        '- **Breaking:** `fullShaders` is `fullShader` now.\n',
      ),
      isEmpty,
    );
  });
}
