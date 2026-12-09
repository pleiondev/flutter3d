/// Writes and checks `api/<package>.build` for every published package with
/// a build contract: the user defines its hook reads, the asset paths it
/// names and its entry points.
///
/// ```
/// cd tool/api
/// dart run api_snapshot:build_snapshot                    # check them all
/// dart run api_snapshot:build_snapshot --update           # rewrite them all
/// dart run api_snapshot:build_snapshot --update flutter3d_build
/// dart run api_snapshot:build_snapshot --print flutter3d_wgpu
/// dart run api_snapshot:build_snapshot --diff old.build new.build
/// dart run api_snapshot:build_snapshot --base v1.0.0-rc.3
/// ```
///
/// `--check` is the default, as for `api_snapshot`: it exits 1 when a
/// committed snapshot differs from what the source makes, printing each
/// difference classified by `tool/structure/build_contract.dart`, and
/// `--brief` makes that one line per package, for the structure rule that
/// runs this. A snapshot left behind by a package that no longer has a
/// build contract is reported too.
///
/// **`--base <tag>`** records what a release tag that predates the
/// snapshots promised: the tag's packages are taken out with `git archive`
/// into `.dart_tool/` and snapshotted by today's code, and each lands in
/// `tool/api/build_base/<tag>/<package>.build` with
/// `# Recorded from <tag> (<commit>)` on its first line. The release rule reads it where the
/// tag has no `api/<package>.build`; a tag that has them needs none.
library;

import 'dart:io';

import 'package:api_snapshot/api_snapshot.dart';
import 'package:api_snapshot/build_snapshot.dart';

import '../../structure/api.dart';
import '../../structure/build_contract.dart';

const String _usage = '''
Writes and checks api/<package>.build: the user defines, asset paths and
entry points of every published package that has them.

  dart run api_snapshot:build_snapshot [--check] [--brief] [package ...]
  dart run api_snapshot:build_snapshot --update [package ...]
  dart run api_snapshot:build_snapshot --print <package>
  dart run api_snapshot:build_snapshot --diff <old.build> <new.build>
  dart run api_snapshot:build_snapshot --base <tag>
''';

void main(List<String> args) {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.write(_usage);
    return;
  }
  final named = args.where((String a) => !a.startsWith('--')).toList();

  if (args.contains('--diff')) {
    if (named.length != 2) {
      stderr.write(_usage);
      exitCode = 2;
      return;
    }
    stdout.writeln(
      describeApiChanges(
        classifyBuild(
          File(named[0]).readAsStringSync(),
          File(named[1]).readAsStringSync(),
        ),
      ),
    );
    return;
  }

  final root = repositoryRootFrom(Directory.current);
  if (args.contains('--base')) {
    if (named.length != 1) {
      stderr.write(_usage);
      exitCode = 2;
      return;
    }
    exitCode = _recordBase(root, named.single);
    return;
  }

  final packages = repositoryPackages(root);
  final unknown = named.where((String n) => !packages.containsKey(n));
  if (unknown.isNotEmpty) {
    stderr.writeln('no package named ${unknown.join(', ')}\n\n$_usage');
    exitCode = 2;
    return;
  }
  final wanted = named.isNotEmpty
      ? named
      : (packages.keys.where((String n) => isPublished(packages[n]!)).toList()
          ..sort());
  final snapshotter = BuildSnapshotter(packages);

  if (args.contains('--print')) {
    for (final name in wanted) {
      stdout.write(snapshotter.snapshot(name) ?? '');
    }
    return;
  }

  final update = args.contains('--update');
  final brief = args.contains('--brief');
  var stale = 0;
  for (final name in wanted) {
    final String? current;
    try {
      current = snapshotter.snapshot(name);
    } on BuildSnapshotException catch (error) {
      stdout.writeln(brief ? '$name\t$error' : '$name: $error');
      stale++;
      continue;
    }
    final path = buildSnapshotPathOf(name);
    final file = File('${packages[name]!.path}/$path');
    final committed = file.existsSync() ? file.readAsStringSync() : null;
    if (committed == current) continue;
    if (update) {
      if (current == null) {
        file.deleteSync();
        stdout.writeln('removed ${_where(root, file)}');
      } else {
        file
          ..createSync(recursive: true)
          ..writeAsStringSync(current);
        stdout.writeln('wrote ${_where(root, file)}');
      }
      continue;
    }
    stale++;
    if (committed == null) {
      stdout.writeln(
        brief ? '$name\tthere is no $path' : '$name: there is no $path.',
      );
      continue;
    }
    final changes = classifyBuild(committed, current ?? '');
    if (brief) {
      final breaking = changes.where((ApiChange c) => c.bump == Bump.major);
      stdout.writeln(
        '$name\t$path is not what the source makes: '
        '${breaking.length} breaking, ${changes.length - breaking.length} '
        'other${changes.isEmpty ? ' (only the text moved)' : ''}',
      );
    } else {
      stdout
        ..writeln('$name: $path is not what the source makes.')
        ..writeln(describeApiChanges(changes))
        ..writeln();
    }
  }
  if (stale > 0) {
    if (!brief) {
      stdout.writeln(
        'If a change is deliberate, decide the version it needs, write it in '
        'the CHANGELOG (a break under a "**Breaking:**" entry), and run '
        '`dart run api_snapshot:build_snapshot --update <package>` in '
        'tool/api.',
      );
    }
    exitCode = 1;
  }
}

int _recordBase(Directory root, String tag) {
  String? git(List<String> command) {
    final result = Process.runSync('git', command, workingDirectory: root.path);
    return result.exitCode == 0 ? result.stdout as String : null;
  }

  final commit = git(<String>['rev-list', '-n', '1', tag])?.trim();
  if (commit == null) {
    stderr.writeln('$tag is not a tag here: tag the release first');
    return 1;
  }
  final checkout = Directory(
    '${root.path}/tool/api/.dart_tool/build_base/$tag',
  );
  if (checkout.existsSync()) checkout.deleteSync(recursive: true);
  checkout.createSync(recursive: true);
  final archive = File('${checkout.path}.tar');
  final made = Process.runSync('git', <String>[
    'archive',
    '--output',
    archive.path,
    tag,
    // What the snapshot reads, and not the packages' goldens and fixtures.
    for (final part in <String>[
      'pubspec.yaml',
      'lib/**',
      'hook/**',
      'tool/hook/**',
      'bin/*.dart',
    ])
      ':(glob)packages/*/$part',
  ], workingDirectory: root.path);
  if (made.exitCode != 0) {
    stderr.writeln('git archive $tag failed: ${made.stderr}');
    return 1;
  }
  Process.runSync('tar', <String>['-xf', archive.path, '-C', checkout.path]);
  archive.deleteSync();
  final packages = repositoryPackages(checkout);
  final snapshotter = BuildSnapshotter(packages);
  final out = Directory('${root.path}/tool/api/build_base/$tag');
  if (out.existsSync()) out.deleteSync(recursive: true);
  for (final name
      in packages.keys.where((String n) => isPublished(packages[n]!)).toList()
        ..sort()) {
    final text = snapshotter.snapshot(name);
    if (text == null) continue;
    final file = File('${out.path}/$name.build')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '# Recorded from $tag (${commit.substring(0, 12)}) by '
        '`dart run api_snapshot:build_snapshot --base $tag`.\n$text',
      );
    stdout.writeln('recorded ${_where(root, file)}');
  }
  checkout.deleteSync(recursive: true);
  return 0;
}

String _where(Directory root, File file) =>
    file.absolute.path.substring(root.absolute.path.length + 1);
