// Every `recordToClass` entry of the shipped tables keys on the class the
// record became: the class the lints match a `.$1` read's receiver against,
// `to:` where it is given and the symbol's own name otherwise. A method, a
// field or a function that answered a record names the class that declares
// it or the function itself, never what it answers, so without `to:` its
// reads were never rewritten; it says the class in `to:`. The class has to
// have every getter the entry maps a field to, at the release the table
// migrates to.
import 'dart:io';

import 'package:flutter3d_build/src/migrate/table.dart';
import 'package:test/test.dart';

void main() {
  test('each recordToClass entry names the class the record became, with '
      'every getter its fields map to', () {
    final problems = <String>[];
    for (final file
        in Directory('lib/migrations')
            .listSync()
            .whereType<File>()
            .where((File f) => f.path.endsWith('.yaml'))) {
      final table = MigrationTable.parse(file.readAsStringSync());
      final classes = _classesAt(table.to);
      for (final e in table.entries.where(
        (MigrationEntry e) => e.kind == 'recordToClass',
      )) {
        // A member's or a function's own name is never what it answers.
        if (_closedWithout.containsKey(e.id)) continue;
        if (e.to == null &&
            (e.symbol.contains('.') || e.symbol.startsWith(RegExp('[a-z]')))) {
          problems.add(
            '${e.id}: `${e.symbol}` answers or takes the class; say which '
            'in `to:`',
          );
          continue;
        }
        final key = e.to ?? e.topName;
        final members = classes[key];
        if (members == null) {
          problems.add('${e.id}: `$key` is no class at ${table.to}');
          continue;
        }
        final missing = <String>[
          for (final getter in e.fieldMap.values)
            if (!members.contains(getter)) getter,
        ];
        if (missing.isNotEmpty) {
          problems.add(
            '${e.id}: `$key` has no ${missing.map((String m) => '`$m`').join(', ')}',
          );
        }
      }
    }
    // Mutation: drop `to: PixelExtent` from `core-AbsolutePixels-resolve-
    // record`, or map `$1` to `wide`, and the entry is named here.
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}

/// Entries of a table closed at its release that key on the class their
/// member is on, each with why it stands: a tagged table is not edited.
const Map<String, String> _closedWithout = <String, String>{
  'sim-LevelCollision-playerStart':
      '0.8 to 1.0, closed at v1.0.0-rc.1: `position` and `yaw` keep their '
      'names, so a read of the answer needs no rewrite',
  'rc-core-DrawableGeometry-clusters-class':
      '0.8 to 1.0, closed at v1.0.0-rc.1: `table` and `indices` keep their '
      'names, so a read of the field needs no rewrite',
  'rc-core-DeviceMesh-clusters-class':
      '0.8 to 1.0, closed at v1.0.0-rc.1: `table` and `indices` keep their '
      'names, so a read of the field needs no rewrite',
};

/// Each class of the published snapshots at [version], with the names of
/// its members: the release's baseline where it is tagged, the snapshots
/// in the packages where it is the release being made.
Map<String, Set<String>> _classesAt(String version) {
  final root = Directory.current.parent.parent.path;
  final baseline = Directory('$root/tool/api/baseline/v$version');
  final snapshots = baseline.existsSync()
      ? baseline.listSync().whereType<File>()
      : Directory('$root/packages')
            .listSync()
            .whereType<Directory>()
            .map(
              (Directory d) => File(
                '${d.path}/api/${d.uri.pathSegments.reversed.skip(1).first}.api',
              ),
            )
            .where((File f) => f.existsSync());
  final out = <String, Set<String>>{};
  for (final file in snapshots.where((File f) => f.path.endsWith('.api'))) {
    Set<String>? current;
    for (final line in file.readAsLinesSync()) {
      if (line.isEmpty) {
        current = null;
      } else if (!line.startsWith(' ')) {
        final declared = RegExp(
          r'\b(?:class|mixin|extension type)\s+([A-Za-z_$][\w$]*)',
        ).firstMatch(line);
        current = line.startsWith('typedef ') || declared == null
            ? null
            : out.putIfAbsent(declared.group(1)!, () => <String>{});
      } else if (current != null) {
        final name = RegExp(r'([A-Za-z_$][\w$]*)\s*$').firstMatch(line.trim());
        if (name != null) current.add(name.group(1)!);
      }
    }
  }
  return out;
}
