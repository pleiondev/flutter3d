/// What a change to a package's build contract means for its version number,
/// read from two `api/<package>.build` snapshots: the keys a build hook reads
/// under `hooks: user_defines:`, the asset paths the build writes and the
/// engine reads, and the command-line entry points the release promises.
///
/// **None of it compiles against anything.** A project sets `textures: bc` in
/// its pubspec, bundles `flutter3d_generated/shaders/` in `flutter: assets:`
/// and runs `dart run flutter3d_build:convert` in a CI script; a rename of any
/// of them passes every test here, and the project goes on building, with the
/// setting ignored or the asset missing at run time. So a rename is written
/// down here and is a version decision, like a Dart name's.
///
/// Plain Dart over text, like `api.dart` and `schema.dart`: the structure
/// scan runs it before `pub get`, and `tool/api` imports it to print the
/// same verdict. The format it reads is the one
/// `tool/api/lib/build_snapshot.dart` writes:
///
/// ```text
/// # comment lines
///
/// defines under <project>          <- whose pubspec block the keys are under
/// define textures TextureFamily    <- a key the hook reads, and its type
///   choice bc                      <- a value it accepts, for a closed set
/// define fullShaders bool
///
/// asset flutter3d_generated/shaders/flutter3d.f3dshaders
///                                  <- a path the build writes and a reader
///                                     reads, `<name>` where it varies
/// run convert                      <- `dart run <package>:convert`
/// ```
library;

import 'api.dart';

/// One block of a build snapshot: its header and its indented lines.
typedef BuildBlock = ({
  String kind,
  String name,
  String rest,
  Set<String> choices,
});

/// The blocks of [text], by `<kind> <name>`.
Map<String, BuildBlock> parseBuild(String text) {
  final blocks = <String, BuildBlock>{};
  BuildBlock? current;
  for (final line in text.split('\n')) {
    if (line.startsWith('#') || line.trim().isEmpty) continue;
    if (line.startsWith('  ')) {
      final words = line.trim().split(' ');
      if (current != null && words.first == 'choice' && words.length > 1) {
        current.choices.add(words.skip(1).join(' '));
      }
      continue;
    }
    final words = line.split(' ');
    final kind = words.first == 'defines' ? 'defines' : words.first;
    final name = kind == 'defines'
        ? 'under'
        : (words.length > 1 ? words[1] : '');
    final rest = words.skip(2).join(' ');
    current = (kind: kind, name: name, rest: rest, choices: <String>{});
    blocks['$kind $name'] = current;
  }
  return blocks;
}

/// Every difference between [before] and [after], classified.
///
/// **A break**: a user define gone (renamed is gone and new), its type
/// changed, or a value it accepted no longer accepted; the namespace the
/// keys are read under moved; an asset path gone; an entry point gone.
/// **An addition**: a new define, a new accepted value, a new asset path,
/// a new entry point. An older build warns about a key it does not read,
/// so a key added in a minor costs a project on the older release a
/// warning, not a build.
List<ApiChange> classifyBuild(String before, String after) {
  final old = parseBuild(before);
  final now = parseBuild(after);
  final changes = <ApiChange>[];
  for (final key in <String>{...old.keys, ...now.keys}.toList()..sort()) {
    final a = old[key];
    final b = now[key];
    final block = (b ?? a)!;
    final (where, noun) = switch (block.kind) {
      'define' || 'defines' => ('user_defines', 'the user define'),
      'asset' => ('assets', 'the asset path'),
      'run' => ('entry points', 'the entry point'),
      _ => ('build', 'the line'),
    };
    void add(String what, Bump bump) =>
        changes.add(ApiChange(where, block.name, what, bump));
    if (block.kind == 'defines') {
      if (a != null && b != null && a.rest != b.rest) {
        add(
          'the user defines moved from under `${a.rest}` to under '
          '`${b.rest}`: every project that sets one builds without it',
          Bump.major,
        );
      } else if (a == null) {
        add('user defines read under `${b!.rest}`', Bump.minor);
      } else if (b == null) {
        add('no user define is read any more', Bump.major);
      }
      continue;
    }
    if (a == null) {
      add('$noun `${block.name}` is new', Bump.minor);
      continue;
    }
    if (b == null) {
      add(
        '$noun `${block.name}` is gone: a project that relies on it '
        'goes on building without it',
        Bump.major,
      );
      continue;
    }
    if (a.rest != b.rest) {
      add('$noun `${block.name}` was ${a.rest}, is ${b.rest}', Bump.major);
    }
    for (final choice in a.choices.difference(b.choices)) {
      add('$noun `${block.name}` no longer accepts `$choice`', Bump.major);
    }
    for (final choice in b.choices.difference(a.choices)) {
      add('$noun `${block.name}` accepts `$choice`', Bump.minor);
    }
  }
  return changes;
}

/// The classifier read against its fixtures, for `proveDetectorsWork`:
/// each pair is what broke and how.
List<(String, String)> proveBuildDetectorsWork() {
  final broken = <(String, String)>[];
  const base =
      'defines under <project>\n'
      'define textures TextureFamily\n  choice bc\n  choice etc2\n'
      'define fullShaders bool\n'
      'asset flutter3d_generated/shaders/flutter3d.f3dshaders\n'
      'run convert\n';
  void expect(String after, Bump want, String fixture) {
    final got = requiredBump(classifyBuild(base, after));
    if (got != want) {
      broken.add(('build classifier', 'said ${got.name} for $fixture'));
    }
  }

  expect(base, Bump.none, 'the same snapshot');
  expect('# a comment moved\n$base', Bump.none, 'a comment added');
  expect(
    base.replaceFirst('define textures', 'define texture'),
    Bump.major,
    'a define renamed',
  );
  expect(
    base.replaceFirst('fullShaders bool', 'fullShaders String'),
    Bump.major,
    'a define retyped',
  );
  expect(
    base.replaceFirst('  choice etc2\n', ''),
    Bump.major,
    'a choice dropped',
  );
  expect(
    base.replaceFirst('under <project>', 'under flutter3d_build'),
    Bump.major,
    'the defines moved to another namespace',
  );
  expect(
    base.replaceFirst('flutter3d.f3dshaders', 'engine.f3dshaders'),
    Bump.major,
    'an asset path renamed',
  );
  expect(base.replaceFirst('run convert\n', ''), Bump.major, 'an entry gone');
  expect('${base}define multiview bool\n', Bump.minor, 'a define added');
  expect(
    base.replaceFirst('  choice bc\n', '  choice astc\n  choice bc\n'),
    Bump.minor,
    'a choice added',
  );
  expect('${base}run render\n', Bump.minor, 'an entry point added');
  final subjects = classifyBuild(
    base,
    base.replaceFirst('define textures', 'define texture'),
  ).where((ApiChange c) => c.bump == Bump.major).map((c) => c.subject);
  if (!subjects.contains('textures')) {
    broken.add((
      'build classifier',
      'did not name `textures` as the subject of its rename: a '
          'CHANGELOG entry has to name the key projects set',
    ));
  }
  return broken;
}
