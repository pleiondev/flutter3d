/// `tool/bump_version.dart`: the day's move from one published number to the
/// next, proved on a small tree of its own rather than on this one.
///
///     dart test test/bump_version_test.dart
library;

import 'dart:io';

import 'package:test/test.dart';

import '../tool/bump_version.dart';

const _siblings = <String>{'flutter3d_core', 'flutter3d_hardware'};

/// A tree with two packages, an application and a fixture, committed to a git
/// repository of its own, as `planBump` reads the tracked pubspecs.
Directory _tree({String coreHeading = '## 1.0.0-rc.1', String? omitFollower}) {
  final root = Directory.systemTemp.createTempSync('bump_version_');
  addTearDown(() => root.deleteSync(recursive: true));
  void write(String path, String text) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  write(
    'packages/flutter3d_hardware/pubspec.yaml',
    'name: flutter3d_hardware\nversion: 1.0.0-rc.1\n',
  );
  write(
    'packages/flutter3d_hardware/CHANGELOG.md',
    '## 1.0.0-rc.1\n\n- Hardware.\n\n## 0.8.0\n',
  );
  write(
    'packages/flutter3d_core/pubspec.yaml',
    'name: flutter3d_core\nversion: 1.0.0-rc.1\n'
        'dependencies:\n'
        '  flutter3d_hardware: ^1.0.0-rc.1\n'
        '  meta: ^1.0.0-rc.1\n',
  );
  write(
    'packages/flutter3d_core/CHANGELOG.md',
    '$coreHeading\n\n- Core.\n\n## 0.8.0\n',
  );
  write(
    'apps/flutter3d_editor/pubspec.yaml',
    'name: flutter3d_editor\nversion: 1.0.0-rc.1\n'
        'dependencies:\n'
        "  flutter3d_core: '>=1.0.0-rc.1 <1.1.0'\n"
        "  flutter3d_hardware: '>=0.9.0 <1.1.0'\n",
  );
  write(
    'packages/flutter3d_core/test/fixtures/after/pubspec.yaml',
    "name: fixture\ndependencies:\n  flutter3d_core: '>=1.0.0-rc.1 <1.1.0'\n",
  );
  write(
    'packages/flutter3d_core/lib/src/versions.dart',
    _versions('1.0.0-rc.1'),
  );
  write(
    'tool/structure/repository.dart',
    'const String? nextPublication = null;\n',
  );
  write(
    'packages/flutter3d_build/lib/migrations/1.0.0-rc.1_to_rc.2.yaml',
    'format: 1\nfrom: 1.0.0-rc.1\nto: unchosen\n'
        'packages:\n  constraint: ^1.0.0-rc.1\n',
  );
  write(
    'packages/flutter3d_build/lib/migrations/0.8_to_1.0.yaml',
    'format: 1\nfrom: 0.8.5\nto: unchosen\n',
  );
  // A package whose lib/ holds followers, one of them with a version
  // constant beside its constraints.
  write(
    'packages/flutter3d_build/pubspec.yaml',
    'name: flutter3d_build\nversion: 1.0.0-rc.1\n',
  );
  _writeFollowers(write, '1.0.0-rc.1', omit: omitFollower);
  for (final args in <List<String>>[
    <String>['init', '-q'],
    <String>['add', '.'],
  ]) {
    Process.runSync('git', args, workingDirectory: root.path);
  }
  return root;
}

/// Every file of [constraintFollowers] but [omit], each asking for the
/// engine and its Flame bridge at [at] and saying since when a name is there.
void _writeFollowers(
  void Function(String path, String text) write,
  String at, {
  String? omit,
}) {
  for (final path in constraintFollowers) {
    if (path == omit) continue;
    write(
      path,
      '  flutter3d: ^$at\n'
      "  'flame_flutter3d': '^$at',\n"
      '// Since $at.\n'
      "const String buildMcpVersion = '$at';\n",
    );
  }
}

/// A library with the constants that say the package's version, at [at],
/// and a schema version that is not the package's and only looks like it.
String _versions(String at) =>
    "const String coreMcpVersion = '$at';\n"
    "const String flutter3dBuildVersionConstraint = '^$at';\n"
    "const String coreMcpSchemaVersion = '1.0.0-rc.1';\n";

Map<String, String> _plan(Directory root) => <String, String>{
  for (final edit in planBump(root, '1.0.0-rc.1', '1.0.0-rc.2'))
    edit.path: edit.after,
};

/// A tree of an engine package, a Flame bridge over it and an application
/// asking for the bridge, all at [at].
Directory _bridgeTree(String at) {
  final root = Directory.systemTemp.createTempSync('bump_version_bridge_');
  addTearDown(() => root.deleteSync(recursive: true));
  void write(String path, String text) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  write('packages/flutter3d/pubspec.yaml', 'name: flutter3d\nversion: $at\n');
  write('packages/flutter3d/CHANGELOG.md', '## $at\n\n- Engine.\n');
  write(
    'packages/flame_flutter3d/pubspec.yaml',
    'name: flame_flutter3d\nversion: $at\n'
        'dependencies:\n'
        '  flutter3d: ^$at\n',
  );
  write('packages/flame_flutter3d/CHANGELOG.md', '## $at\n\n- Bridge.\n');
  write(
    'apps/flutter3d_demo_river/pubspec.yaml',
    'name: flutter3d_demo_river\nversion: 0.1.0\n'
        'dependencies:\n'
        '  flame_flutter3d: ^$at\n'
        '  flutter3d: ^$at\n',
  );
  write(
    'tool/structure/repository.dart',
    'const String? nextPublication = null;\n',
  );
  _writeFollowers(write, at);
  for (final args in <List<String>>[
    <String>['init', '-q'],
    <String>['add', '.'],
  ]) {
    Process.runSync('git', args, workingDirectory: root.path);
  }
  return root;
}

void bridgeTests() {
  test('a Flame bridge moves with the engine while it is a candidate', () {
    final plan = <String, String>{
      for (final edit in planBump(
        _bridgeTree('1.0.0-rc.3'),
        '1.0.0-rc.3',
        '1.0.0',
      ))
        edit.path: edit.after,
    };
    final bridge = plan['packages/flame_flutter3d/pubspec.yaml']!;
    expect(bridge, contains('version: 1.0.0\n'));
    expect(bridge, contains('flutter3d: ^1.0.0\n'));
    expect(
      plan['packages/flame_flutter3d/CHANGELOG.md'],
      startsWith('## 1.0.0\n'),
    );
    expect(
      plan['apps/flutter3d_demo_river/pubspec.yaml'],
      contains('flame_flutter3d: ^1.0.0\n'),
    );
    expect(
      plan['packages/flutter3d_build/lib/src/template_versions.dart'],
      contains("'flame_flutter3d': '^1.0.0',"),
    );
  });

  test('after 1.0.0 a Flame bridge keeps its number and its pins', () {
    final plan = <String, String>{
      for (final edit in planBump(_bridgeTree('1.0.0'), '1.0.0', '1.1.0'))
        edit.path: edit.after,
    };
    // Mutation: drop `movesBridges`, and the bridge's version, its pin on
    // the engine and its notes move with the engine's minor.
    expect(plan.keys, isNot(contains('packages/flame_flutter3d/pubspec.yaml')));
    expect(plan.keys, isNot(contains('packages/flame_flutter3d/CHANGELOG.md')));
    expect(
      plan['packages/flutter3d/pubspec.yaml'],
      contains('version: 1.1.0\n'),
    );
    // An application's pin on the engine moves; its pin on the bridge, a
    // number the bridge does not move to, stays.
    final river = plan['apps/flutter3d_demo_river/pubspec.yaml']!;
    expect(river, contains('flutter3d: ^1.1.0\n'));
    expect(river, contains('flame_flutter3d: ^1.0.0\n'));
    // The templates ask for the engine's minor and keep the bridge's pin.
    final templates =
        plan['packages/flutter3d_build/lib/src/template_versions.dart']!;
    expect(templates, contains('  flutter3d: ^1.1.0\n'));
    expect(templates, contains("'flame_flutter3d': '^1.0.0',"));
  });

  test('only a move from a pre-release takes the bridges along', () {
    expect(movesBridges('1.0.0-rc.3'), isTrue);
    expect(movesBridges('1.0.0'), isFalse);
    expect(movesBridges('1.0.0+1'), isFalse);
    expect(isFlameBridge('flame_multiplayer_dashwire'), isTrue);
    expect(isFlameBridge('flutter3d_net'), isFalse);
  });
}

void main() {
  bridgeTests();
  test('a sibling floor at the old number moves; others stay as written', () {
    final after = bumpPubspec(
      "version: 1.0.0-rc.1\n  flutter3d_core: '>=1.0.0-rc.1 <1.1.0'\n"
          "  flutter3d_hardware: '>=0.9.0 <1.1.0'\n"
          "  outside: '>=1.0.0-rc.1 <1.1.0'\n",
      '1.0.0-rc.1',
      '1.0.0-rc.2',
      _siblings,
      ownVersion: true,
    );
    expect(after, contains('version: 1.0.0-rc.2\n'));
    expect(after, contains("flutter3d_core: '>=1.0.0-rc.2 <1.1.0'"));
    // Mutation: match any floor rather than `from`, and the floor somebody
    // chose on purpose moves with the rest.
    expect(after, contains("flutter3d_hardware: '>=0.9.0 <1.1.0'"));
    // Mutation: drop the sibling check, and a package that is not ours moves.
    expect(after, contains("outside: '>=1.0.0-rc.1 <1.1.0'"));
  });

  test('a move to the next minor moves the ceiling with the floor', () {
    expect(
      bumpPubspec(
        "  flutter3d_core: '>=1.0.0 <1.1.0'\n",
        '1.0.0',
        '1.1.0',
        _siblings,
        ownVersion: false,
      ),
      "  flutter3d_core: '>=1.1.0 <1.2.0'\n",
    );
  });

  test('the constants that say the version move; a schema version stays', () {
    expect(
      bumpVersionConstants(_versions('1.0.0-rc.1'), '1.0.0-rc.1', '1.0.0-rc.2'),
      "const String coreMcpVersion = '1.0.0-rc.2';\n"
      "const String flutter3dBuildVersionConstraint = '^1.0.0-rc.2';\n"
      // Mutation: move any constant at `from`, and a schema that did not
      // change reads as if it had.
      "const String coreMcpSchemaVersion = '1.0.0-rc.1';\n",
    );
    // A constant at another number was set on purpose and stays.
    expect(
      bumpVersionConstants(_versions('0.9.0'), '1.0.0-rc.1', '1.0.0-rc.2'),
      _versions('0.9.0'),
    );
  });

  test('the constraints a project is told to write move; history stays', () {
    const before =
        'flutter pub add flutter3d:^1.0.0-rc.1 dev:flutter3d_build:^1.0.0-rc.1\n'
        '  flutter3d_game:     ^1.0.0-rc.1\n'
        "  'flutter3d_core': '^1.0.0-rc.1',\n"
        'dart pub global activate flutter3d_lints 1.0.0-rc.1\n'
        'Move a project written against flutter3d 0.8 to 1.0.0-rc.1, with\n'
        'Your dependencies on 1.0.0-rc.1, your imports\n'
        'Declared in flutter3d_shaders since 1.0.0-rc.1.\n'
        '  flutter3d_sim: ^1.0.0-rc.10\n'
        '<!-- migration-table:start -->\n'
        'from 1.0.0-rc.1, on ^1.0.0-rc.1\n'
        '<!-- migration-table:end -->\n'
        '  flame_flutter3d: ^1.0.0-rc.1\n';
    final after = bumpConstraints(
      before,
      '1.0.0-rc.1',
      '1.0.0-rc.2',
      bridgesMove: true,
    );
    expect(
      after,
      'flutter pub add flutter3d:^1.0.0-rc.2 dev:flutter3d_build:^1.0.0-rc.2\n'
      '  flutter3d_game:     ^1.0.0-rc.2\n'
      "  'flutter3d_core': '^1.0.0-rc.2',\n"
      'dart pub global activate flutter3d_lints 1.0.0-rc.2\n'
      'Move a project written against flutter3d 0.8 to 1.0.0-rc.2, with\n'
      'Your dependencies on 1.0.0-rc.2, your imports\n'
      // Mutation: move every `<from>` in the file, and a sentence on since
      // when a name is there says the wrong release.
      'Declared in flutter3d_shaders since 1.0.0-rc.1.\n'
      // Mutation: drop the end guard, and rc.10 reads as rc.2 then 0.
      '  flutter3d_sim: ^1.0.0-rc.10\n'
      // Mutation: drop the generated block's guard, and the guide's table
      // of what changed in rc.1 says rc.2.
      '<!-- migration-table:start -->\n'
      'from 1.0.0-rc.1, on ^1.0.0-rc.1\n'
      '<!-- migration-table:end -->\n'
      '  flame_flutter3d: ^1.0.0-rc.2\n',
    );
    // Mutation: ignore `bridgesMove`, and a template written after 1.0 asks
    // for a bridge at a number the bridge never takes.
    expect(
      bumpConstraints(
        "  flutter3d: ^1.0.0\n  'flame_flutter3d': '^1.0.0',\n",
        '1.0.0',
        '1.1.0',
        bridgesMove: false,
      ),
      "  flutter3d: ^1.1.0\n  'flame_flutter3d': '^1.0.0',\n",
    );
  });

  test('the open table moves its constraint; a closed one keeps its own', () {
    const open =
        'from: 1.0.0-rc.2\nto: unchosen\npackages:\n  constraint: ^1.0.0-rc.2\n';
    expect(
      bumpOpenTable(open, '1.0.0-rc.2', '1.0.0-rc.3'),
      'from: 1.0.0-rc.2\nto: 1.0.0-rc.3\npackages:\n  constraint: ^1.0.0-rc.3\n',
    );
    // The table that ends at <from> says ^<from> because that is its end.
    const closed =
        'from: 1.0.0-rc.1\nto: 1.0.0-rc.2\npackages:\n  constraint: ^1.0.0-rc.2\n';
    expect(bumpOpenTable(closed, '1.0.0-rc.2', '1.0.0-rc.3'), closed);
  });

  test('a follower missing from the tree stops the run', () {
    final root = _tree(omitFollower: constraintFollowers.first);
    expect(
      () => _plan(root),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains(constraintFollowers.first),
        ),
      ),
    );
  });

  test('a top CHANGELOG heading at another number is refused', () {
    expect(
      bumpChangelog('## 1.0.0-rc.1\n\n- x\n', '1.0.0-rc.1', '1.0.0-rc.2'),
      '## 1.0.0-rc.2\n\n- x\n',
    );
    expect(bumpChangelog('## 1.0.0\n', '1.0.0-rc.1', '1.0.0-rc.2'), isNull);
  });

  test('a top CHANGELOG heading already at the new number stays', () {
    const written = '## 1.0.0-rc.2\n\n- new\n\n## 1.0.0-rc.1\n\n- old\n';
    // Mutation: refuse anything but `from`, and a tree whose notes were
    // written under the next number as they landed cannot move at all.
    expect(bumpChangelog(written, '1.0.0-rc.1', '1.0.0-rc.2'), written);
  });

  test('a package whose notes are under the new number moves the rest', () {
    final root = _tree(coreHeading: '## 1.0.0-rc.2\n\n- New.\n\n## 1.0.0-rc.1');
    final plan = _plan(root);
    // Its heading needs no edit; its pubspec still moves.
    expect(plan.keys, isNot(contains('packages/flutter3d_core/CHANGELOG.md')));
    expect(
      plan['packages/flutter3d_core/pubspec.yaml'],
      contains('version: 1.0.0-rc.2\n'),
    );
    expect(
      plan['packages/flutter3d_hardware/CHANGELOG.md'],
      startsWith('## 1.0.0-rc.2\n\n- Hardware.'),
    );
  });

  test(
    'the tree moves: versions, floors, headings, the number and the table',
    () {
      final plan = _plan(_tree());
      expect(plan.keys, <String>{
        'apps/flutter3d_editor/pubspec.yaml',
        'packages/flutter3d_build/pubspec.yaml',
        'packages/flutter3d_core/pubspec.yaml',
        'packages/flutter3d_hardware/pubspec.yaml',
        'packages/flutter3d_core/CHANGELOG.md',
        'packages/flutter3d_hardware/CHANGELOG.md',
        // Mutation: leave the constants out of the plan, and the servers and
        // `init` keep saying the old number, as they did after rc.4's move.
        'packages/flutter3d_core/lib/src/versions.dart',
        // Mutation: leave the followers out of the plan, and the templates,
        // the tutorials and the guide keep asking for the old number, as
        // they did after rc.4's move.
        ...constraintFollowers,
        'tool/structure/repository.dart',
        'packages/flutter3d_build/lib/migrations/1.0.0-rc.1_to_rc.2.yaml',
      });
      final core = plan['packages/flutter3d_core/pubspec.yaml']!;
      expect(core, contains('version: 1.0.0-rc.2\n'));
      expect(core, contains('flutter3d_hardware: ^1.0.0-rc.2\n'));
      expect(core, contains('meta: ^1.0.0-rc.1\n'));
      // An application moves its floors and keeps its own number.
      final editor = plan['apps/flutter3d_editor/pubspec.yaml']!;
      expect(editor, contains('version: 1.0.0-rc.1\n'));
      expect(editor, contains("flutter3d_core: '>=1.0.0-rc.2 <1.1.0'"));
      expect(
        plan['packages/flutter3d_core/CHANGELOG.md'],
        startsWith('## 1.0.0-rc.2\n\n- Core.\n\n## 0.8.0'),
      );
      expect(
        plan['packages/flutter3d_core/lib/src/versions.dart'],
        startsWith("const String coreMcpVersion = '1.0.0-rc.2';\n"),
      );
      expect(
        plan['tool/structure/repository.dart'],
        "const String? nextPublication = '1.0.0-rc.2';\n",
      );
      expect(
        plan['packages/flutter3d_build/lib/migrations/1.0.0-rc.1_to_rc.2.yaml'],
        'format: 1\nfrom: 1.0.0-rc.1\nto: 1.0.0-rc.2\n'
        'packages:\n  constraint: ^1.0.0-rc.2\n',
      );
      expect(
        plan['site/content/core/tutorial.md'],
        '  flutter3d: ^1.0.0-rc.2\n'
        "  'flame_flutter3d': '^1.0.0-rc.2',\n"
        '// Since 1.0.0-rc.1.\n'
        "const String buildMcpVersion = '1.0.0-rc.1';\n",
      );
      // Mutation: edit a follower from the file rather than from its
      // constants' edit, and one of the two moves is lost.
      expect(
        plan['packages/flutter3d_build/lib/src/template_versions.dart'],
        '  flutter3d: ^1.0.0-rc.2\n'
        "  'flame_flutter3d': '^1.0.0-rc.2',\n"
        '// Since 1.0.0-rc.1.\n'
        "const String buildMcpVersion = '1.0.0-rc.2';\n",
      );
    },
  );

  test('a package whose notes are not under the old number stops the run', () {
    final root = _tree(coreHeading: '## Unreleased');
    expect(
      () => _plan(root),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('packages/flutter3d_core/CHANGELOG.md'),
        ),
      ),
    );
  });
}
