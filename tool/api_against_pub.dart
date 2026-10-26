/// The second half of `tool/api_against_pub.sh`: every break dart_apitool
/// found against a candidate on pub.dev, looked for where a break is owed.
///
///     dart run tool/api_against_pub.dart <reports-dir>
///
/// `<reports-dir>` holds one `<package>.json` per package, dart_apitool's
/// JSON report of the package now against the newest version pub.dev has.
///
/// **What the structure rules ask of the tag's snapshots, asked of pub.dev's
/// copy.** `a break in a published API is labelled and versioned` and the
/// migration rule read `api/<package>.api` at the newest tag; this reads
/// what dart_apitool resolved from the archive pub.dev serves, which is
/// what an application on the candidate actually compiled against. Each
/// top-level name with a breaking change has to be
///
///  * named as code in a `**Breaking:` entry of the top CHANGELOG section,
///    and
///  * the `symbol` (or `Name.member`) of an entry in the migration table
///    whose `from:` is that version,
///
/// in the package itself or in a sibling it re-exports (an
/// `export package:<sibling>/` line in its snapshot), since a name declared
/// in `flutter3d_core` breaks in `flutter3d` too and is labelled and
/// migrated once, where it lives.
///
/// **A member is owed where it is declared.** dart_apitool reports a
/// member on every type that has it: `PassEncoder.setViewport` changed, so
/// did `CommandEncoder.setViewport` on each encoder implementing it. The
/// label and the migration entry are written once, for the supertype, as
/// the structure rules read them, so a break of `Type.member` is owed by
/// `Type` or by any supertype the snapshots say declares `member`. And a
/// member reported removed that a supertype now declares is not a break at
/// all (the first non-break of `tool/structure/migration.dart`): it is
/// still there to call.
library;

import 'dart:convert';
import 'dart:io';

import 'structure/api.dart';
import 'structure/migration.dart';

/// One breaking change dart_apitool reported: the top-level name it is
/// about, the member when it is about one, and the line it printed.
typedef PubBreak = ({String subject, String? member, String what});

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/api_against_pub.dart <reports-dir>');
    exitCode = 64;
    return;
  }
  final root = File.fromUri(Platform.script).parent.parent;
  final reports =
      Directory(args.single)
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final tables = <MigrationTable>[
    for (final file in Directory(
      '${root.path}/packages/flutter3d_build/lib/migrations',
    ).listSync().whereType<File>())
      if (file.path.endsWith('.yaml'))
        readMigrationTable(file.readAsStringSync()),
  ];
  String read(String path) => switch (File('${root.path}/$path')) {
    final file when file.existsSync() => file.readAsStringSync(),
    _ => '',
  };
  final snapshots = <String, String>{
    for (final dir in Directory(
      '${root.path}/packages',
    ).listSync().whereType<Directory>())
      if (dir.uri.pathSegments.reversed.skip(1).first case final name
          when read('packages/$name/api/$name.api').isNotEmpty)
        name: read('packages/$name/api/$name.api'),
  };
  final declarations = declarationsIn(snapshots.values);
  final changelogs = <String, String>{
    for (final name in snapshots.keys)
      name: read('packages/$name/CHANGELOG.md'),
  };
  // The release's own snapshots, by the version a report compared against:
  // what a type change runs through and what a supertype declared then.
  final releases = <String, List<String>>{};
  List<String> releasedSnapshots(String version) => releases[version] ??=
      switch (Directory('${root.path}/tool/api/baseline/v$version')) {
        final dir when dir.existsSync() => <String>[
          for (final file in dir.listSync().whereType<File>())
            if (file.path.endsWith('.api')) file.readAsStringSync(),
        ],
        _ => const <String>[],
      };

  for (final report in reports) {
    final package = report.uri.pathSegments.last.replaceAll('.json', '');
    final json = jsonDecode(report.readAsStringSync()) as Map<String, Object?>;
    final from = baselineVersion(json);
    final problems = unownedBreaks(
      breaks: breaksIn(json),
      changelogs: <String, String>{
        for (final name in reexported(package, (n) => snapshots[n] ?? ''))
          name: changelogs[name] ?? '',
      },
      table: tables.where((t) => t.from == from).firstOrNull,
      declarations: declarations,
      siblings: changelogs,
      released: declarationsIn(releasedSnapshots(from)),
      outsideSemver: outsideSemverIn(releasedSnapshots(from)),
      entryPoints: entryPointsIn(snapshots[package] ?? ''),
      releasedEntryPoints: switch (read(
        'tool/api/baseline/v$from/$package.api',
      )) {
        '' => null,
        final snapshot => entryPointsIn(snapshot),
      },
    );
    stdout.writeln(
      problems.isEmpty
          ? '${package.padRight(28)} every break against $from is owed'
          : '${package.padRight(28)} FAILED against $from',
    );
    for (final problem in problems) {
      stdout.writeln('    $problem');
    }
    if (problems.isNotEmpty) exitCode = 1;
  }
}

/// The version a report compared against, without its build number: the
/// `from:` of the table that migrates from it.
String baselineVersion(Map<String, Object?> report) {
  final info = report['apiToolInfo']! as Map<String, Object?>;
  final old = (info['oldRef']! as String).split('/').last;
  return old.split('+').first;
}

/// Every breaking change in dart_apitool's [report].
///
/// A node is labelled with its kind and name (`Class Device`, `Method
/// draw`, `Field backendId`) and holds the changes under it; a change names
/// what it is about in quotes when it has no node of its own (`Method
/// "unmap" removed`, `Interface "Device" removed`).
List<PubBreak> breaksIn(Map<String, Object?> report) {
  final body = report['report']! as Map<String, Object?>;
  final breaking = body['breakingChanges'] as Map<String, Object?>?;
  // An operator as the snapshots name it: dart_apitool says `binary[]` and
  // `unary-` where a snapshot line says `operator []` and `operator -`.
  String asSnapshot(String name) => name.replaceFirstMapped(
    RegExp(r'^(?:binary|unary)(\W.*)$'),
    (match) => 'operator ${match[1]}',
  );
  String? quoted(String text) =>
      switch (RegExp(r'"([^"]+)"').firstMatch(text)) {
        final match? => asSnapshot(match[1]!),
        null => null,
      };
  // A type of a library imported with a prefix is labelled with it
  // (`Class device.CpuDevice`); the snapshots name it bare.
  String named(String label) => asSnapshot(
    label.split(' ').last.replaceFirst(RegExp(r'^[a-z_]\w*\.(?=[A-Z_])'), ''),
  );
  List<Map<String, Object?>> children(Map<String, Object?> node) =>
      ((node['children'] as List<Object?>?) ?? <Object?>[])
          .cast<Map<String, Object?>>();

  List<PubBreak> under(
    Map<String, Object?> node,
    String? subject,
    String? member,
  ) => <PubBreak>[
    for (final child in children(node))
      if (child['changeDescription'] case final String what)
        switch ((subject, member)) {
          (null, _) => (
            subject: quoted(what) ?? what,
            member: null,
            what: what,
          ),
          (final String s, null) => (
            subject: s,
            member: quoted(what),
            what: what,
          ),
          (final String s, final m) => (subject: s, member: m, what: what),
        }
      else if (child['label'] case final String label)
        ...under(
          child,
          subject ?? named(label),
          subject == null ? null : (member ?? named(label)),
        ),
  ];

  return breaking == null ? const <PubBreak>[] : under(breaking, null, null);
}

/// The names [snapshots] declare only in a library outside semver.
///
/// **`builtin.dart` and `internal.dart` change in any release** (the
/// structure rule classifies a change there as a minor's), so a name only
/// they declared is owed its migration entry, which the engine's packages
/// read, but no CHANGELOG label.
Set<String> outsideSemverIn(Iterable<String> snapshots) {
  final inside = <String>{};
  final outside = <String>{};
  for (final snapshot in snapshots) {
    for (final MapEntry(key: uri, value: library) in parseApi(
      snapshot,
    ).entries) {
      (isOutsideSemver(uri) ? outside : inside).addAll(
        library.declarations.keys,
      );
    }
  }
  return outside.difference(inside);
}

/// The names each library of [snapshot] declares, keyed by its path under
/// `lib/` (`standard.dart`, `src/x.dart`), the way dart_apitool names an
/// entry point.
Map<String, Set<String>> entryPointsIn(
  String snapshot,
) => <String, Set<String>>{
  for (final MapEntry(key: uri, value: library) in parseApi(snapshot).entries)
    uri.substring(uri.indexOf('/') + 1): library.declarations.keys.toSet(),
};

/// Every declaration of [snapshots], by name, wherever it is.
Map<String, List<ApiBlock>> declarationsIn(Iterable<String> snapshots) {
  final out = <String, List<ApiBlock>>{};
  for (final snapshot in snapshots) {
    for (final library in parseApi(snapshot).values) {
      for (final MapEntry(:key, :value) in library.declarations.entries) {
        (out[key] ??= <ApiBlock>[]).add(value);
      }
    }
  }
  return out;
}

/// [package] and every sibling its snapshot re-exports, through
/// [snapshotOf], which answers a package's `api/<package>.api`.
Set<String> reexported(String package, String Function(String) snapshotOf) {
  final reach = <String>{package};
  final queue = <String>[package];
  while (queue.isNotEmpty) {
    for (final match in RegExp(
      r'^export package:(\w+)/',
      multiLine: true,
    ).allMatches(snapshotOf(queue.removeLast()))) {
      if (reach.add(match[1]!)) queue.add(match[1]!);
    }
  }
  return reach;
}

/// Every supertype of [type] that declares [member], nearest first, read
/// from [declarations].
List<String> declaringSupertypes(
  String type,
  String member,
  Map<String, List<ApiBlock>> declarations,
) {
  final seen = <String>{type};
  final queue = <String>[type];
  final found = <String>[];
  while (queue.isNotEmpty) {
    for (final block in declarations[queue.removeAt(0)] ?? const <ApiBlock>[]) {
      for (final parent in supertypeNames(block.header)) {
        if (!seen.add(parent)) continue;
        queue.add(parent);
        if ((declarations[parent] ?? const <ApiBlock>[]).any(
          (p) => p.members.any((m) => memberName(m) == member),
        )) {
          found.add(parent);
        }
      }
    }
  }
  return found;
}

/// Why each of [breaks] is not owed where it should be: no `**Breaking:`
/// entry in the top section of any of [changelogs] (package to text) names
/// its subject or a supertype declaring its member, or no entry of [table]
/// from one of those packages has either as its symbol.
List<String> unownedBreaks({
  required List<PubBreak> breaks,
  required Map<String, String> changelogs,
  required MigrationTable? table,
  required Map<String, List<ApiBlock>> declarations,
  Map<String, String> siblings = const <String, String>{},
  Map<String, List<ApiBlock>> released = const <String, List<ApiBlock>>{},
  Set<String> outsideSemver = const <String>{},
  Map<String, Set<String>> entryPoints = const <String, Set<String>>{},
  Map<String, Set<String>>? releasedEntryPoints,
}) {
  // The line of [subject]'s [member] in [blocks], or null.
  String? lineOf(
    Map<String, List<ApiBlock>> blocks,
    String subject,
    String member,
  ) => <String?>[
    for (final block in blocks[subject] ?? const <ApiBlock>[])
      for (final line in block.members)
        if (memberName(line) == member) line,
  ].firstOrNull;

  bool brokeItself(String name) =>
      (released[name] ?? const <ApiBlock>[]).any(
        (b) => b.header.startsWith('typedef '),
      ) ||
      (released.containsKey(name) && !declarations.containsKey(name));

  // The names a type change runs through that broke themselves: a typedef
  // of the release (a record that became a class, an alias that became the
  // type), or a type the release declared and nothing declares now. Read
  // in the change and in the release's own line, where a typedef
  // dart_apitool expanded is still named.
  Set<String> typesThrough(PubBreak change) => <String>{
    for (final text in <String?>[
      RegExp(r'changed\. (.*)$').firstMatch(change.what)?[1],
      switch (change.member) {
        final member? => lineOf(released, change.subject, member),
        null =>
          (released[change.subject] ?? const <ApiBlock>[])
              .map((b) => b.header)
              .firstOrNull,
      },
    ])
      if (text != null)
        for (final name in RegExp(
          r'\b[A-Z][\w$]*',
        ).allMatches(text).map((n) => n[0]!))
          if (name != change.subject && brokeItself(name)) name,
  };

  // Each subject, with every name its breaks may be owed under.
  final owners = <String, Set<String>>{};
  for (final change in breaks) {
    final member = change.member;
    // **An entry point the snapshots say did not lose the name.**
    // dart_apitool reports a type as dropped from a library when another
    // library starts exporting it too: `kit.dart` gaining an export made
    // every kit type "removed" from `model.dart`, which still exports the
    // ones its `show` list names and never exported the rest. So a removal
    // is believed only when the release's snapshot had the name in that
    // library and the current one does not. With no release snapshot
    // ([releasedEntryPoints] null) only the second half is asked.
    if (RegExp(r'^Entry point removed: (.+)$').firstMatch(change.what)
        case final removed?
        when member == null &&
            ((entryPoints[removed[1]!]?.contains(change.subject) ?? false) ||
                (releasedEntryPoints != null &&
                    !(releasedEntryPoints[removed[1]!]?.contains(
                          change.subject,
                        ) ??
                        false)))) {
      continue;
    }
    final declaring = member == null
        ? const <String>[]
        : declaringSupertypes(change.subject, member, declarations);
    if (member != null &&
        declaring.isNotEmpty &&
        change.what.endsWith(' removed')) {
      continue;
    }
    final through = typesThrough(change);
    if (released.isNotEmpty && through.isEmpty) {
      // What the snapshots say did not change, dart_apitool aside: a type
      // no library of the release exported (it reaches types through the
      // signatures that use them), a member whose line reads as it did, and
      // a member added with a body to a class an outsider can only extend.
      // A type neither snapshot declares is one no library exports, on
      // either side, whatever dart_apitool says of it or of its members.
      if (!released.containsKey(change.subject) &&
          !declarations.containsKey(change.subject) &&
          (member != null || change.what.endsWith(' removed'))) {
        continue;
      }
      if (member != null) {
        final then = lineOf(released, change.subject, member);
        final now = <String?>[
          for (final type in <String>[change.subject, ...declaring])
            lineOf(declarations, type, member),
        ].nonNulls.firstOrNull;
        if (then != null && then == now) continue;
        if (change.what.endsWith(' added (required)') &&
            now != null &&
            !now.trimLeft().startsWith('abstract ') &&
            (declarations[change.subject] ?? const <ApiBlock>[]).every(
              (b) => RegExp(r'(^|\s)base\s').hasMatch(b.header),
            )) {
          continue;
        }
      }
    }
    (owners[change.subject] ??= <String>{change.subject})
      ..addAll(declaring)
      ..addAll(through)
      ..addAll(
        member == null
            ? const <String>[]
            : declaringSupertypes(change.subject, member, released),
      );
  }

  bool names(String text, Iterable<String> these) =>
      unnamedBreaks(<ApiChange>[
        for (final name in these) ApiChange('', name, '', Bump.major),
      ], topSection(text).text).length <
      these.length;
  // A name declared outside semver is labelled by nobody; another owner
  // than the subject may be labelled in the package that declares it.
  bool labelled(String subject, Set<String> owned) =>
      owned.any(outsideSemver.contains) ||
      changelogs.values.any((text) => names(text, owned)) ||
      siblings.values.any(
        (text) => names(text, owned.where((n) => n != subject)),
      );
  bool migrated(String subject, Set<String> names) =>
      table?.entries.any(
        (entry) => names.any(
          (name) =>
              (name != subject || changelogs.containsKey(entry.package)) &&
              (entry.symbol == name ||
                  entry.symbol.startsWith('$name.') ||
                  // The class a record became, said by the entry of the
                  // member that answered it (`to: LightSample`).
                  (name != subject &&
                      entry.kind == 'recordToClass' &&
                      entry.fields['to'] == name)),
        ),
      ) ??
      false;

  return <String>[
    for (final MapEntry(key: subject, value: names)
        in owners.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key))) ...<String>[
      if (!labelled(subject, names))
        '`$subject` is in no **Breaking: entry of the CHANGELOG',
      if (!migrated(subject, names))
        table == null
            ? '`$subject` broke and no migration table starts at the version'
            : '`$subject` has no entry in the migration table from '
                  '${table.from}',
    ],
  ];
}
