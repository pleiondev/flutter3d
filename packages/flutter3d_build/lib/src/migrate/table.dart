/// A migration table — `lib/migrations/<from>_to_<to>.yaml` — read with the
/// real YAML parser: what the `migrate` command and the generators work from.
///
/// The file's layout and its kinds are described at its top. The structure
/// scan reads the same file without a parser (`tool/structure/migration.dart`
/// in the repository); `tool/generate_migrations.dart` refuses a table the two
/// readers see differently.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:yaml/yaml.dart';

import '../build_exceptions.dart';

/// The `to:` of the open table while the number of the next publication is
/// not chosen: the table ends at the release after its `from`, whatever it
/// is called.
const String unchosenRelease = 'unchosen';

/// One entry of a migration table.
final class MigrationEntry {
  /// Wraps the keys of one entry, as [MigrationTable.parse] read them.
  MigrationEntry(this.fields);

  /// Every key of the entry, as the YAML gave it: strings, lists, maps.
  final Map<String, Object?> fields;

  /// The entry's unique `id:`, never renumbered once written.
  String get id => fields['id']! as String;

  /// The entry's `kind:` (`rename`, `moved`, `parameters`, `rewrite`,
  /// `import`, `manual`, `none`…), which decides what the other keys mean
  /// and which tool acts on it.
  String get kind => fields['kind']! as String;

  /// The package that declared [symbol] at the release migrated from.
  String get package => (fields['package'] as String?) ?? '';

  /// `Name`, `Name.member`, or a library URI.
  String get symbol => (fields['symbol'] as String?) ?? '';

  /// The top-level name [symbol] is about, or the URI.
  String get topName => symbol.contains(':') ? symbol : symbol.split('.').first;

  /// The member of [topName] it is about, or null.
  String? get member {
    if (symbol.contains(':')) return null;
    final dot = symbol.indexOf('.');
    return dot < 0 ? null : symbol.substring(dot + 1);
  }

  /// The entry's `to:`: a `rename`'s new name, a `moved` or `import`
  /// entry's new library URI, a `subclassModifier`'s modifier, an
  /// `argument`'s new name. Null when the entry has none.
  String? get to => fields['to'] as String?;

  /// An `import` entry's old library URI; null for every other kind.
  String? get from => fields['from'] as String?;

  /// A `moved` entry's name in its new library, when it changed there;
  /// null when it kept its name.
  String? get name => fields['name'] as String?;

  /// The code a `rewrite` or `argument` entry writes, with `{target}`,
  /// `{0}`, `{value}` and the like for what it substitutes; null when the
  /// entry has none.
  String? get template => fields['template'] as String?;

  /// The text shown in the guide, the report and a `manual` entry's TODO;
  /// null when the entry gives none.
  String? get guidance => fields['guidance'] as String?;

  /// A `none` entry's word on why no caller has to act; null otherwise.
  String? get reason => fields['reason'] as String?;

  /// Which piece of the 1.0 work added the entry, a count; null when the
  /// entry names none. Never shown to a person.
  int? get wave => fields['wave'] as int?;

  /// An `internal` entry's word on what stays public in its place.
  String? get instead => fields['instead'] as String?;

  /// A `regroup`'s parameter that takes the options object.
  String? get into => fields['into'] as String?;

  /// A `regroup`'s options class.
  String? get options => fields['options'] as String?;

  /// A `nullToThrow`'s exception type.
  String? get exception => fields['exception'] as String?;

  /// A `regroup`'s named arguments that move into [options]; an
  /// `argument`'s parameters (or fields) whose value it rewrites.
  List<String> get arguments => <String>[
    for (final a
        in (fields['arguments'] as List<Object?>?) ?? const <Object?>[])
      '$a',
  ];

  /// An `argument`'s old types: it rewrites only a value of one of them.
  /// Empty for any value.
  List<String> get types => <String>[
    for (final t in (fields['types'] as List<Object?>?) ?? const <Object?>[])
      '$t',
  ];

  /// A `recordToClass`'s map from each record field (`$1`, `name`) to the
  /// class's getter.
  Map<String, String> get fieldMap => <String, String>{
    if (fields['fields'] case final Map<Object?, Object?> map)
      for (final e in map.entries) '${e.key}': '${e.value}',
  };

  /// An `argument`'s map from each member of the old type read off the
  /// field (`x`) to the new type's (`r`): a read of `.x` becomes `.r`.
  Map<String, String> get reads => <String, String>{
    if (fields['reads'] case final Map<Object?, Object?> map)
      for (final e in map.entries) '${e.key}': '${e.value}',
  };

  /// The libraries a `rewrite`'s template needs in scope.
  List<String> get imports => <String>[
    for (final i in (fields['imports'] as List<Object?>?) ?? const <Object?>[])
      '$i',
  ];

  /// A `parameters` entry's changes, each a map.
  List<Map<String, Object?>> get changes => <Map<String, Object?>>[
    for (final c in (fields['changes'] as List<Object?>?) ?? const <Object?>[])
      if (c is Map)
        <String, Object?>{for (final e in c.entries) '${e.key}': e.value},
  ];

  /// What a person reads about this entry: its guidance, or its reason.
  String get text => (guidance ?? reason ?? '').trim();
}

/// A whole migration table.
final class MigrationTable {
  /// Builds a table from its parts; [MigrationTable.parse] reads one from
  /// its YAML and [merge] folds a chain into one.
  MigrationTable({
    required this.format,
    required this.from,
    required this.to,
    required this.guide,
    required this.date,
    required this.constraint,
    required this.versions,
    required this.renamedPackages,
    required this.removedPackages,
    required this.entries,
  });

  /// [text] read as a table; [source] names it in an error.
  factory MigrationTable.parse(String text, {String source = 'table'}) {
    final doc = loadYaml(text, sourceUrl: Uri.file(source));
    if (doc is! Map) {
      throw MigrationTableException('$source is not a YAML map');
    }
    Map<String, String> strings(Object? node) => <String, String>{
      if (node is Map)
        for (final e in node.entries) '${e.key}': '${e.value}',
    };
    final packages = doc['packages'] is Map
        ? doc['packages'] as Map
        : const <Object?, Object?>{};
    return MigrationTable(
      format: (doc['format'] as int?) ?? 1,
      from: '${doc['from']}',
      to: '${doc['to']}',
      guide: '${doc['guide'] ?? ''}',
      date: '${doc['date'] ?? ''}',
      constraint:
          '${packages['constraint'] ?? '^${doc['to'] == unchosenRelease ? doc['from'] : doc['to']}'}',
      versions: strings(packages['versions']),
      renamedPackages: strings(packages['renamed']),
      removedPackages: strings(packages['removed']),
      entries: <MigrationEntry>[
        for (final e in (doc['entries'] as List<Object?>?) ?? const <Object?>[])
          if (e is Map)
            MigrationEntry(<String, Object?>{
              for (final f in e.entries) '${f.key}': _plain(f.value),
            }),
      ],
    );
  }

  /// Every table shipped in this package's `lib/migrations/`, as a [chain].
  static Future<List<MigrationTable>> shipped() async {
    final lib = await Isolate.resolvePackageUri(
      Uri.parse('package:flutter3d_build/migrations/'),
    );
    if (lib == null) {
      throw StateError('flutter3d_build is not resolvable from here');
    }
    final dir = Directory.fromUri(lib);
    return chain(<MigrationTable>[
      for (final file in dir.listSync().whereType<File>())
        if (file.path.endsWith('.yaml'))
          MigrationTable.parse(file.readAsStringSync(), source: file.path),
    ]);
  }

  /// [tables] in the order a project crosses them: each one's `from` is the
  /// one before's `to`. The file names do not decide it, since
  /// `1.0.0-rc.10_to_…` sorts before `1.0.0-rc.2_to_…`.
  ///
  /// Throws a [StateError] naming the release where the chain breaks: a
  /// table that starts where no other ends would leave a project on that
  /// release with nothing to cross.
  static List<MigrationTable> chain(Iterable<MigrationTable> tables) {
    final ordered = tables.toList()
      ..sort(
        (MigrationTable a, MigrationTable b) => compareReleases(a.from, b.from),
      );
    for (var i = 1; i < ordered.length; i++) {
      if (ordered[i - 1].unchosen ||
          compareReleases(ordered[i - 1].to, ordered[i].from) != 0) {
        throw StateError(
          'the migration tables do not chain: one ends at '
          '${ordered[i - 1].to} and the next starts at ${ordered[i].from}',
        );
      }
    }
    return ordered;
  }

  /// The tables of [chain] a project on [release] still has to cross: every
  /// one whose `to` is newer. A release the first table's `from` names only
  /// by its minor (`0.8.3` under `from: 0.8.5`) crosses it too. A table
  /// whose `to` is [unchosenRelease] ends after its `from`, so a project on
  /// that release or before crosses it.
  static List<MigrationTable> after(
    String release,
    List<MigrationTable> chain,
  ) => <MigrationTable>[
    for (final table in chain)
      if (table.unchosen
          ? compareReleases(table.from, release) >= 0
          : compareReleases(table.to, release) > 0)
        table,
  ];

  /// [chain] read as one table, the way a project several releases behind
  /// crosses it in one run: the newest constraint and versions, every entry
  /// in order, and renames and moved libraries followed to where they end,
  /// so a package renamed twice goes straight to its last name.
  ///
  /// **The versions are the newest table's alone.** The structure rule holds
  /// the open table to name every published package off the engine's
  /// number, so an older table's `versions:` is what was true at its own
  /// release and stale since; a package that has come back to the engine's
  /// number (`pad_input`, at 0.5 at 0.8) moves with [constraint], not to
  /// the version a closed table gave it.
  ///
  /// [crossed] are the tables before [chain] that the project is past: a
  /// package one of them named off the engine's number is still ours, and
  /// moves with [constraint] (`pad_input`, at 0.5 at 1.0.0-rc.1 too, which
  /// the rc.1 table alone does not name).
  static MigrationTable merge(
    List<MigrationTable> chain, {
    List<MigrationTable> crossed = const <MigrationTable>[],
  }) {
    final table = _merged(chain);
    final back = <String, String>{
      for (final earlier in crossed)
        for (final package in earlier.versions.keys)
          if (!table.versions.containsKey(package) &&
              !table.renamedPackages.containsKey(package) &&
              !table.removedPackages.containsKey(package))
            package: table.constraint,
    };
    if (back.isEmpty) return table;
    return MigrationTable(
      format: table.format,
      from: table.from,
      to: table.to,
      guide: table.guide,
      date: table.date,
      constraint: table.constraint,
      versions: <String, String>{...back, ...table.versions},
      renamedPackages: table.renamedPackages,
      removedPackages: table.removedPackages,
      entries: table.entries,
    );
  }

  static MigrationTable _merged(List<MigrationTable> chain) {
    if (chain.length == 1) return chain.single;
    final renamed = <String, String>{
      for (final table in chain) ...table.renamedPackages,
    };
    String follow(String name) {
      final seen = <String>{name};
      var at = name;
      for (var next = renamed[at]; next != null && seen.add(next);) {
        at = next;
        next = renamed[at];
      }
      return at;
    }

    final composed = <String, String>{
      for (final key in renamed.keys) key: follow(key),
    };
    final removed = <String, String>{
      for (final table in chain) ...table.removedPackages,
    };
    for (final MapEntry(:key, :value) in composed.entries) {
      if (removed[value] case final why?) removed[key] = why;
    }
    final last = chain.last;
    final merged = MigrationTable(
      format: last.format,
      from: chain.first.from,
      to: last.to,
      guide: last.guide,
      date: last.date,
      constraint: last.constraint,
      // A package an older table named off the engine's number and the
      // newest does not is back on it: still one of ours, whatever
      // constraint a project wrote for it (`pad_input: ^0.8.0`, which no
      // release had), and moved to the engine's.
      versions: <String, String>{
        for (final table in chain)
          for (final package in table.versions.keys) package: last.constraint,
        ...last.versions,
      },
      renamedPackages: composed,
      removedPackages: removed,
      entries: <MigrationEntry>[for (final table in chain) ...table.entries],
    );
    // An import moved by one table and moved again, or renamed with its
    // package, by a later one lands where the last one put it.
    return MigrationTable(
      format: merged.format,
      from: merged.from,
      to: merged.to,
      guide: merged.guide,
      date: merged.date,
      constraint: merged.constraint,
      versions: merged.versions,
      renamedPackages: merged.renamedPackages,
      removedPackages: merged.removedPackages,
      entries: <MigrationEntry>[
        for (final e in merged.entries)
          if (e.kind == 'import' && e.to != null)
            MigrationEntry(<String, Object?>{
              ...e.fields,
              'to': merged._settled(e.to!),
            })
          else
            e,
      ],
    );
  }

  /// [uri] moved by [movedUri] until nothing moves it further.
  String _settled(String uri) {
    final seen = <String>{uri};
    var at = uri;
    for (var next = movedUri(at); seen.add(next); next = movedUri(at)) {
      at = next;
    }
    return at;
  }

  /// The layout version of the file, its `format:`; 1 when the file
  /// leaves it out.
  final int format;

  /// The release the table starts at: code written against it is what the
  /// table migrates.
  final String from;

  /// The release the table ends at, or [unchosenRelease].
  final String to;

  /// Whether [to] is [unchosenRelease]: the number of the next publication
  /// is not chosen yet.
  bool get unchosen => to == unchosenRelease;

  /// [to] as a person reads it: the number, or "the release after" [from]
  /// while it is not chosen.
  String get toName => unchosen ? 'the release after $from' : to;

  /// The migration guide on the site.
  final String guide;

  /// The date each generated `dart fix` transform carries.
  final String date;

  /// What a dependency on a package of the engine moves to.
  final String constraint;

  /// Packages not on the engine's number, and what a dependency on each
  /// moves to.
  final Map<String, String> versions;

  /// Packages renamed at this release, old name to new; `migrate` moves a
  /// dependency and its imports to the new name.
  final Map<String, String> renamedPackages;

  /// Packages gone at this release, each name to the word on what to use
  /// instead.
  final Map<String, String> removedPackages;

  /// The table's entries, in the order the file lists them.
  final List<MigrationEntry> entries;

  /// Whether [package] is one of this repository's: a dependency on it
  /// moves with the release.
  bool owns(String package) =>
      package == 'flutter3d' ||
      package.startsWith('flutter3d_') ||
      package.startsWith('flame_flutter3d') ||
      package.startsWith('flame_multiplayer') ||
      versions.containsKey(package) ||
      renamedPackages.containsKey(package) ||
      removedPackages.containsKey(package);

  /// The constraint a dependency on [package] moves to.
  String constraintFor(String package) => versions[package] ?? constraint;

  /// The `import` entries, from URI to URI: a whole library, or a directory
  /// when the URI ends in `/`.
  Map<String, String> get importMoves => <String, String>{
    for (final e in entries)
      if (e.kind == 'import' && e.from != null && e.to != null) e.from!: e.to!,
  };

  /// [uri] where a migrated project imports it: the `import` entry that
  /// names it, the longest directory entry it is under, or its package's
  /// new name; [uri] itself when none of them moved it.
  String movedUri(String uri) {
    final moves = importMoves;
    if (moves[uri] case final to?) return to;
    final directories = <String>[
      for (final from in moves.keys)
        if (from.endsWith('/') && uri.startsWith(from)) from,
    ]..sort((String a, String b) => b.length.compareTo(a.length));
    if (directories.isNotEmpty) {
      final from = directories.first;
      return '${moves[from]}${uri.substring(from.length)}';
    }
    final package = RegExp(r'^package:(\w+)/').firstMatch(uri)?.group(1);
    if (renamedPackages[package] case final renamed?) {
      return uri.replaceFirst('package:$package/', 'package:$renamed/');
    }
    return uri;
  }

  /// The link to [entry]'s line in the guide.
  String linkFor(MigrationEntry entry) => '$guide#${entry.id}';
}

/// Two release numbers in semver's order: by the three numbers (a missing
/// one is 0, so `0.8` is `0.8.0`), then a pre-release below its release,
/// its parts compared as numbers where both are (`rc.2` < `rc.10`).
int compareReleases(String a, String b) {
  (List<int>, List<String>) parts(String v) {
    final core = v.trim().split('+').first;
    final pre = core.indexOf('-');
    final numbers = (pre < 0 ? core : core.substring(0, pre)).split('.');
    return (
      <int>[
        for (var i = 0; i < 3; i++)
          int.tryParse(numbers.elementAtOrNull(i) ?? '') ?? 0,
      ],
      pre < 0 ? const <String>[] : core.substring(pre + 1).split('.'),
    );
  }

  final (x, xPre) = parts(a);
  final (y, yPre) = parts(b);
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  if (xPre.isEmpty || yPre.isEmpty) {
    return (xPre.isEmpty ? 1 : 0) - (yPre.isEmpty ? 1 : 0);
  }
  for (var i = 0; i < xPre.length && i < yPre.length; i++) {
    final c = switch ((int.tryParse(xPre[i]), int.tryParse(yPre[i]))) {
      (final int l, final int r) => l.compareTo(r),
      (int(), null) => -1,
      (null, int()) => 1,
      _ => xPre[i].compareTo(yPre[i]),
    };
    if (c != 0) return c;
  }
  return xPre.length.compareTo(yPre.length);
}

/// The release a project is on, read from its `pubspec.lock`: the oldest
/// version it resolves of a package [tables] move with the engine's number.
/// A package on its own number (`pad_input`) says nothing about the
/// engine's. Null for a lock that names none, or is no lock.
String? lockedRelease(String lock, List<MigrationTable> tables) {
  final Object? doc;
  try {
    doc = loadYaml(lock);
  } on YamlException {
    return null;
  }
  if (doc is! Map || doc['packages'] is! Map) return null;
  final own = <String>{for (final t in tables) ...t.versions.keys};
  final found = <String>[
    for (final MapEntry(:key, :value) in (doc['packages'] as Map).entries)
      if (value is Map &&
          value['version'] != null &&
          !own.contains('$key') &&
          tables.any((MigrationTable t) => t.owns('$key')))
        '${value['version']}',
  ]..sort(compareReleases);
  return found.firstOrNull;
}

/// [node] with YAML's wrappers taken off.
Object? _plain(Object? node) => switch (node) {
  final YamlList list => <Object?>[for (final v in list) _plain(v)],
  final YamlMap map => <String, Object?>{
    for (final e in map.entries) '${e.key}': _plain(e.value),
  },
  _ => node,
};
