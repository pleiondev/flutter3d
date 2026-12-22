/// Moves the tree from one published number to the next, in one command.
///
///     dart run tool/bump_version.dart 1.0.0-rc.1 1.0.0-rc.2 --dry-run
///     dart run tool/bump_version.dart 1.0.0-rc.1 1.0.0-rc.2
///
/// **Step 2 of the day was a `sed` and a list of things to do by hand.** The
/// `sed` moved the `version:` lines and nothing else; the top CHANGELOG
/// heading of 61 packages, the floor of every sibling constraint and the
/// `to:` of the open migration table were left to the person publishing, on
/// the day, in a hurry. Each of them has a structure rule or a pub.dev
/// check behind it, and each one missed is found after the upload rather
/// than before it. So this does all of them:
///
///  - `version: <from>` becomes `<to>` in every package's pubspec
///    (`packages/*/pubspec.yaml`); the examples and the applications carry
///    their own numbers and keep them.
///  - **A sibling constraint whose floor is `<from>` gets `<to>` as its
///    floor**, in every pubspec git tracks outside `test/`, the examples' and
///    the applications' included: `'>=<from> <1.1.0'` becomes
///    `'>=<to> <1.1.0'`, its ceiling the minor after `<to>`'s, and the HAL's
///    `^<from>` becomes `^<to>`. The old floor
///    would still admit the new number, but it also admits `<from>`, which is
///    on pub.dev for most packages: `dart pub downgrade`, which pana runs to
///    score a package, would pair a package's new version with a sibling's
///    old one, and a package that calls anything its sibling added since
///    fails to compile there. A floor that is not `<from>` is left alone;
///    somebody wrote it on purpose.
///  - Each package's top CHANGELOG heading, which must be `## <from>`,
///    becomes `## <to>`. **A top heading that is already `## <to>` stays as
///    it is:** once the next number is known while the work goes on, the
///    notes are written under it as they land, and the `<from>` section
///    below is what went up. A package whose top heading is anything else
///    stops the run before a file is written, because its notes are
///    somewhere this cannot guess. The line on what moved since `<from>`
///    went up is written by hand, before this runs, under the `<from>` or
///    the `<to>` heading.
///  - **The constants that say the package's version** move with it, in
///    every package's `lib/`: each server's
///    `const String <name>McpVersion = '<from>';` becomes `'<to>'`, and
///    `const String flutter3dBuildVersionConstraint = '^<from>';`,
///    what `init` writes, becomes `'^<to>'`. A test holds each to its pubspec,
///    and the rc.4 move left all seven behind for those tests to find. A
///    schema version
///    (`…McpSchemaVersion`, `vmSchemaVersion`) is not the package's and stays.
///    Each value is part of the published API, so the move still needs its
///    Breaking line, its `kind: none` migration entry and the API snapshots
///    (`dart run api_snapshot --update <package>` in `tool/api`).
///  - **The constraints a project is told to write** move too, in the files
///    of [constraintFollowers]: the templates of `init`, `create`, the
///    editor's scaffold and the plugin backend, the READMEs, the tutorials and
///    the migration guide, and the tests and the `migrate` fixture that read
///    what those write. In them `^<from>` becomes `^<to>`, and so does a bare
///    `<from>` after `activate <package> `, `0.8 to ` or `dependencies on `.
///    Nothing else in them moves: a sentence saying since when something is
///    there names its release on purpose, and the guide's generated tables
///    (between `<!-- migration-table:start -->` and its end) are history the
///    generator writes. The rc.4 move left them at rc.3 for
///    `template_versions_test` to find. The root README, the quickstart and
///    the other pages that say what is on pub.dev move on the day of the
///    publication, by hand, with the rest of their text.
///  - `nextPublication` in `tool/structure/repository.dart` becomes `<to>`.
///  - The open migration table's `to: unchosen` becomes `to: <to>`, and its
///    `packages: constraint: ^<from>` becomes `^<to>`, what `migrate` moves a
///    project to (the structure rule holds it to the release the table ends
///    at); and
///    `tool/generate_migrations.dart` in `flutter3d_build` regenerates what
///    it feeds (each package's `fix_data.yaml`, the lint's diagnostics, the
///    site's table), which name the release.
///
/// **The Flame bridges move only while the engine is a candidate.** The four
/// `flame_*` packages are numbered after Flame, not with the engine
/// (decision 2 of `tasks/1.0-stability.md`, 2026-12-07): they go out as
/// candidates with the engine up to 1.0.0 included, and after it their major
/// follows Flame's and the rest follows their own changes. So a move from a
/// pre-release takes them along like any package, and a move from a release
/// (1.0.0 to 1.0.1, 1.0 to 1.1) leaves everything under `packages/flame_*/`
/// as it is and every constraint on a bridge elsewhere too.
///
/// `--dry-run` prints every file it would change and writes nothing. Without
/// it, nothing is written either until every file has been read and found in
/// the shape above, so a refusal leaves the tree as it was.
library;

import 'dart:io';

void main(List<String> args) {
  final dryRun = args.contains('--dry-run');
  final numbers = args.where((arg) => !arg.startsWith('--')).toList();
  if (numbers.length != 2 ||
      !_version.hasMatch(numbers[0]) ||
      !_version.hasMatch(numbers[1])) {
    stderr.writeln(
      'usage: dart run tool/bump_version.dart <from> <to> [--dry-run]\n'
      '  e.g. dart run tool/bump_version.dart 1.0.0-rc.1 1.0.0-rc.2',
    );
    exitCode = 64;
    return;
  }
  final root = File.fromUri(Platform.script).parent.parent;
  final List<FileEdit> edits;
  try {
    edits = planBump(root, numbers[0], numbers[1]);
  } on FormatException catch (error) {
    stderr.writeln('bump_version: ${error.message}\nNothing was written.');
    exitCode = 1;
    return;
  }
  for (final edit in edits) {
    stdout.writeln('${dryRun ? 'would change' : 'changes'} ${edit.path}');
    if (!dryRun) {
      File('${root.path}/${edit.path}').writeAsStringSync(edit.after);
    }
  }
  stdout.writeln(
    '${edits.length} files ${dryRun ? 'would change' : 'changed'}.',
  );
  if (dryRun) return;

  final generator = Process.runSync(Platform.resolvedExecutable, <String>[
    'run',
    'tool/generate_migrations.dart',
  ], workingDirectory: '${root.path}/packages/flutter3d_build');
  stdout.write(generator.stdout);
  stderr.write(generator.stderr);
  if (generator.exitCode != 0) {
    stderr.writeln(
      'bump_version: tool/generate_migrations.dart failed; the generated '
      'migrations still name the old release.',
    );
    exitCode = generator.exitCode;
    return;
  }
  stdout.writeln(
    'Next: git diff --stat, dart run tool/structure.dart, the suites.',
  );
}

/// A file of the tree, by its path from the root, and what it becomes.
final class FileEdit {
  const FileEdit(this.path, this.after);

  final String path;
  final String after;
}

final RegExp _version = RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$');

/// Every edit that moves the tree at [root] from [from] to [to], read in full
/// before anything is written; throws a [FormatException] naming every file
/// that is not in the shape the move expects.
List<FileEdit> planBump(Directory root, String from, String to) {
  final packageDirs = _packageDirs(root)
      .where((dir) => File('${dir.path}/pubspec.yaml').existsSync())
      .toList();
  final bridgesMove = movesBridges(from);
  final siblings = <String>{
    for (final dir in packageDirs)
      ?_name(File('${dir.path}/pubspec.yaml').readAsStringSync()),
  }..removeWhere((name) => !bridgesMove && isFlameBridge(name));
  final problems = <String>[];

  final pubspecEdits = <FileEdit>[
    for (final path in _trackedPubspecs(root))
      if (bridgesMove || !_underBridge(path))
        ?_edited(
          path,
          File('${root.path}/$path').readAsStringSync(),
          (text) => bumpPubspec(
            text,
            from,
            to,
            siblings,
            ownVersion: RegExp(r'^packages/[^/]+/pubspec\.yaml$')
                .hasMatch(path),
          ),
        ),
  ];

  final changelogEdits = <FileEdit>[];
  for (final dir in packageDirs) {
    final changelog = File('${dir.path}/CHANGELOG.md');
    final pubspec = File('${dir.path}/pubspec.yaml').readAsStringSync();
    // Only a package that is moving: one at another number keeps its notes,
    // and so does a bridge once the engine is released.
    if (!changelog.existsSync() ||
        (!bridgesMove && isFlameBridge(_name(pubspec) ?? '')) ||
        !RegExp(
          '^version: ${RegExp.escape(from)}\\s*\$',
          multiLine: true,
        ).hasMatch(pubspec)) {
      continue;
    }
    final path = _relative(root, changelog);
    final before = changelog.readAsStringSync();
    final after = bumpChangelog(before, from, to);
    if (after == null) {
      problems.add(
        '$path: the top heading is not `## $from`, so the notes of $from '
        'are not where the move expects them',
      );
    } else if (after != before) {
      changelogEdits.add(FileEdit(path, after));
    }
  }

  final constantEdits = <FileEdit>[
    for (final dir in packageDirs)
      for (final source in _libSources(dir))
        if (bridgesMove || !_underBridge(_relative(root, source)))
          ?_edited(
            _relative(root, source),
            source.readAsStringSync(),
            (text) => text.contains(from)
                ? bumpVersionConstants(text, from, to)
                : text,
          ),
  ];

  // A follower under a package's lib/ may hold a version constant too: its
  // one edit carries both moves.
  final constantsByPath = <String, FileEdit>{
    for (final edit in constantEdits) edit.path: edit,
  };
  final followerEdits = <FileEdit>[];
  for (final path in constraintFollowers) {
    final follower = File('${root.path}/$path');
    if (!follower.existsSync()) {
      problems.add(
        '$path: listed in constraintFollowers and not in the tree; take it '
        'out of the list or name where its text went',
      );
      continue;
    }
    final before = follower.readAsStringSync();
    final after = bumpConstraints(
      constantsByPath.remove(path)?.after ?? before,
      from,
      to,
      bridgesMove: bridgesMove,
    );
    if (after != before) followerEdits.add(FileEdit(path, after));
  }

  const repository = 'tool/structure/repository.dart';
  final repositoryFile = File('${root.path}/$repository');
  final repositoryText = repositoryFile.existsSync()
      ? repositoryFile.readAsStringSync()
      : '';
  if (!_nextPublicationLine.hasMatch(repositoryText)) {
    problems.add('$repository: no `const String? nextPublication` line');
  }
  final repositoryEdit = _edited(
    repository,
    repositoryText,
    (text) => bumpNextPublication(text, to),
  );

  final migrations = Directory(
    '${root.path}/packages/flutter3d_build/lib/migrations',
  );
  final tableEdits = <FileEdit>[
    if (migrations.existsSync())
      for (final table in migrations.listSync().whereType<File>())
        if (table.path.endsWith('.yaml'))
          ?_edited(
            _relative(root, table),
            table.readAsStringSync(),
            (text) => bumpOpenTable(text, from, to),
          ),
  ];

  if (problems.isNotEmpty) {
    throw FormatException(problems.join('\n'));
  }
  return <FileEdit>[
    ...pubspecEdits,
    ...changelogEdits,
    ...constantsByPath.values,
    ...followerEdits,
    ?repositoryEdit,
    ...tableEdits,
  ];
}

/// [pubspec] with every sibling floor at [from] moved to [to], and its own
/// `version:` too when [ownVersion] says the file is a package's.
String bumpPubspec(
  String pubspec,
  String from,
  String to,
  Set<String> siblings, {
  required bool ownVersion,
}) {
  final escaped = RegExp.escape(from);
  final ceiling = _nextMinor(to);
  final versioned = ownVersion
      ? pubspec.replaceAll(
          RegExp('^version: $escaped([ \\t]*)\$', multiLine: true),
          'version: $to',
        )
      : pubspec;
  return versioned
      .replaceAllMapped(
        RegExp(
          "^(  ([a-z0-9_]+):[ \\t]*)'>=$escaped <[0-9]+\\.[0-9]+\\.0'",
          multiLine: true,
        ),
        (match) => siblings.contains(match[2])
            ? "${match[1]}'>=$to <$ceiling'"
            : match[0]!,
      )
      .replaceAllMapped(
        RegExp(
          '^(  ([a-z0-9_]+):[ \\t]*)\\^$escaped([ \\t]*)\$',
          multiLine: true,
        ),
        (match) => siblings.contains(match[2]) ? '${match[1]}^$to' : match[0]!,
      );
}

/// Whether [package] is a Flame bridge, numbered after Flame once the
/// engine is released: the `flame_*` packages.
bool isFlameBridge(String package) => package.startsWith('flame_');

/// Whether a move from [from] takes the Flame bridges along: only from a
/// pre-release, so up to 1.0.0 included and never after it.
bool movesBridges(String from) => from.split('+').first.contains('-');

bool _underBridge(String path) {
  final parts = path.split('/');
  return parts.length > 2 && parts[0] == 'packages' && isFlameBridge(parts[1]);
}

/// [changelog] with its top heading moved from [from] to [to]; as it is when
/// that heading is [to] already; null when the top heading is neither.
String? bumpChangelog(String changelog, String from, String to) {
  final top = RegExp(
    r'^## (.*?)[ \t]*$',
    multiLine: true,
  ).firstMatch(changelog);
  if (top != null && top[1] == to) return changelog;
  if (top == null || top[1] != from) return null;
  return changelog.replaceRange(top.start, top.end, '## $to');
}

/// [source] with every `const String <name>McpVersion = '<from>';` at [to]
/// and `const String flutter3dBuildVersionConstraint = '^<from>';` at
/// `^<to>`: the constants that say the package's own version. Any other
/// constant at [from], a schema version among them, stays.
String bumpVersionConstants(String source, String from, String to) {
  final escaped = RegExp.escape(from);
  return source
      .replaceAllMapped(
        RegExp(
          "^(const String [a-z][A-Za-z0-9]*McpVersion = )'$escaped';",
          multiLine: true,
        ),
        (match) => "${match[1]}'$to';",
      )
      .replaceAllMapped(
        RegExp(
          "^(const String flutter3dBuildVersionConstraint = )'\\^$escaped';",
          multiLine: true,
        ),
        (match) => "${match[1]}'^$to';",
      );
}

/// The files that write, or read back, the constraint a project is told to
/// ask for, by path from the root. Each must exist: a file that moved stops
/// the run until the list says where it went.
const List<String> constraintFollowers = <String>[
  'apps/flutter3d_editor/test/scaffold_test.dart',
  'packages/flutter3d/example/example.md',
  'packages/flutter3d_build/README.md',
  'packages/flutter3d_build/lib/src/migrate/command.dart',
  'packages/flutter3d_build/lib/src/plugin_template.dart',
  'packages/flutter3d_build/lib/src/template_versions.dart',
  'packages/flutter3d_build/test/fixtures/migrate_0_8/after/pubspec.yaml',
  'packages/flutter3d_editor_core/lib/src/scaffold_templates.dart',
  'packages/flutter3d_lints/README.md',
  'site/content/core/own-material.md',
  'site/content/core/tutorial.md',
  'site/content/platformer/tutorial.md',
  'site/content/racing/tutorial.md',
  'site/content/reference/migrating-to-1.0.md',
  'site/content/shooter/tutorial.md',
  'tool/init/test/init_writer_test.dart',
];

/// [text], one of [constraintFollowers], with every `^<from>` at `^<to>`
/// and every bare `<from>` after `activate <package> `, `0.8 to ` or
/// `dependencies on ` at `<to>`. A line between
/// `<!-- migration-table:start -->` and `<!-- migration-table:end -->` stays,
/// and so does a line naming a Flame bridge unless [bridgesMove].
String bumpConstraints(
  String text,
  String from,
  String to, {
  required bool bridgesMove,
}) {
  final escaped = RegExp.escape(from);
  // Not a longer number that starts with this one: rc.3 is not rc.30.
  const end = r'(?![0-9A-Za-z+-]|\.[0-9A-Za-z])';
  final caret = RegExp('\\^$escaped$end');
  final bare = RegExp(
    '(activate [a-z0-9_]+ |0\\.8 to |dependencies on )$escaped$end',
  );
  final bridge = RegExp(r'\bflame_[a-z0-9_]*');
  var generated = false;
  return text
      .split('\n')
      .map((line) {
        if (line.contains('<!-- migration-table:start -->')) generated = true;
        if (line.contains('<!-- migration-table:end -->')) generated = false;
        if (generated || (!bridgesMove && bridge.hasMatch(line))) return line;
        return line
            .replaceAll(caret, '^$to')
            .replaceAllMapped(bare, (match) => '${match[1]}$to');
      })
      .join('\n');
}

/// `repository.dart` with `nextPublication` set to [to].
String bumpNextPublication(String repository, String to) =>
    repository.replaceFirst(
      _nextPublicationLine,
      "const String? nextPublication = '$to';",
    );

final RegExp _nextPublicationLine = RegExp(
  r'^const String\? nextPublication = [^;]*;',
  multiLine: true,
);

/// A migration table with `to:` moved from `unchosen` to [to] and its
/// `packages: constraint: ^<from>` to `^<to>`, when the table is the open one
/// that starts at [from]; any other table as it is, an older one whose
/// constraint is `^<from>` because it ends there among them.
String bumpOpenTable(String table, String from, String to) =>
    RegExp(
      '^from: ${RegExp.escape(from)}[ \\t]*\$',
      multiLine: true,
    ).hasMatch(table)
    ? table
          .replaceFirst(
            RegExp(r'^to: unchosen[ \t]*$', multiLine: true),
            'to: $to',
          )
          .replaceFirst(
            RegExp(
              '^  constraint: \\^${RegExp.escape(from)}[ \\t]*\$',
              multiLine: true,
            ),
            '  constraint: ^$to',
          )
    : table;

/// `M.(m+1).0` for [version]: the ceiling that keeps a sibling within its
/// minor.
String _nextMinor(String version) {
  final parts = version.split('-').first.split('.');
  return '${parts[0]}.${int.parse(parts[1]) + 1}.0';
}

FileEdit? _edited(String path, String before, String Function(String) change) {
  final after = change(before);
  return after == before ? null : FileEdit(path, after);
}

List<Directory> _packageDirs(Directory root) {
  final packages = Directory('${root.path}/packages');
  if (!packages.existsSync()) return <Directory>[];
  return packages.listSync().whereType<Directory>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

/// Every Dart file under the package at [dir]'s `lib/`, in path order.
List<File> _libSources(Directory dir) {
  final lib = Directory('${dir.path}/lib');
  if (!lib.existsSync()) return <File>[];
  return lib
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

String? _name(String pubspec) =>
    RegExp(r'^name:[ \t]*(\S+)', multiLine: true).firstMatch(pubspec)?[1];

/// Every pubspec git tracks under [root], outside a `test/` directory: a
/// fixture there is the input of a test and says what it says on purpose.
List<String> _trackedPubspecs(Directory root) {
  final listed = Process.runSync('git', <String>[
    'ls-files',
    '*pubspec.yaml',
  ], workingDirectory: root.path);
  if (listed.exitCode != 0) {
    throw FormatException('git ls-files failed: ${listed.stderr}');
  }
  return (listed.stdout as String)
      .split('\n')
      .where((path) => path.endsWith('pubspec.yaml'))
      .where((path) => !path.split('/').contains('test'))
      .toList();
}

String _relative(Directory root, File file) =>
    file.path.substring(root.path.length + 1);
