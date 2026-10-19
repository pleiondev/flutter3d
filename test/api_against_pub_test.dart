/// `tool/api_against_pub.dart`: a break dart_apitool finds against the
/// candidate on pub.dev is owed a CHANGELOG label and a migration entry,
/// where the snapshots say it is declared.
///
///     dart test test/api_against_pub_test.dart
library;

import 'package:test/test.dart';

import '../tool/api_against_pub.dart';
import '../tool/structure/migration.dart';

/// dart_apitool's JSON report, trimmed to what the reader takes.
Map<String, Object?> _report(List<Map<String, Object?>> breaking) =>
    <String, Object?>{
      'apiToolInfo': <String, Object?>{
        'oldRef': 'pub://flutter3d_hardware/1.0.0-rc.1+1',
      },
      'report': <String, Object?>{
        'breakingChanges': <String, Object?>{
          'label': 'BREAKING CHANGES',
          'children': breaking,
        },
      },
    };

Map<String, Object?> _node(String label, List<Map<String, Object?>> under) =>
    <String, Object?>{'label': label, 'children': under};

Map<String, Object?> _change(String what) => <String, Object?>{
  'changeDescription': what,
  'isBreaking': true,
};

const String _snapshot = '''
library package:flutter3d_hardware/flutter3d_hardware.dart

abstract interface class PassEncoder
  abstract void setViewport(PassViewport viewport)

final class CommandEncoder implements PassEncoder
  void setViewport(PassViewport viewport)

base mixin ShaderLibrary
  abstract ShaderHandle? operator [](String name)

final class FakeShaderLibrary with ShaderLibrary
  ShaderHandle? operator [](String name)

final class Device
  void draw(int count)
''';

const String _changelog = '''
## 1.0.0-rc.1

- **Breaking: `PassEncoder.setViewport` takes a `PassViewport`.** Pass one.

## 0.8.0
''';

MigrationTable _table(List<String> symbols) => readMigrationTable(
  'format: 1\nfrom: 1.0.0-rc.1\nto: unchosen\n'
  'date: 2026-10-14\nguide: https://example.com\n'
  'packages:\n  constraint: ^1.0.0-rc.1\n  versions:\n  renamed:\n'
  '  removed:\n\nentries:\n\n'
  '${[for (final (i, s) in symbols.indexed) '  - id: e$i\n    package: flutter3d_hardware\n    symbol: $s\n    kind: manual\n    guidance: >-\n      Do it.\n'].join('\n')}',
);

List<String> _owed(
  List<Map<String, Object?>> breaking, {
  List<String>? table,
}) => unownedBreaks(
  breaks: breaksIn(_report(breaking)),
  changelogs: <String, String>{'flutter3d_hardware': _changelog},
  table: _table(table ?? <String>['PassEncoder.setViewport']),
  declarations: declarationsIn(<String>[_snapshot]),
);

void main() {
  test('the version compared against is the table it migrates from', () {
    expect(baselineVersion(_report(const [])), '1.0.0-rc.1');
  });

  test('a member owed by the supertype that declares it is owed', () {
    // dart_apitool names the change on every implementer.
    final breaking = <Map<String, Object?>>[
      for (final type in <String>['PassEncoder', 'CommandEncoder'])
        _node('Class $type', <Map<String, Object?>>[
          _node('Method setViewport', <Map<String, Object?>>[
            _change('Parameter "rect" removed'),
          ]),
        ]),
    ];
    // Mutation: read only the subject's own name in [unownedBreaks], and
    // `CommandEncoder` is reported twice over.
    expect(_owed(breaking), isEmpty);
  });

  test('an unlabelled break without a migration is named twice', () {
    final problems = _owed(<Map<String, Object?>>[
      _node('Class Device', <Map<String, Object?>>[
        _change('Method "draw" removed'),
      ]),
    ]);
    expect(problems, <String>[
      '`Device` is in no **Breaking: entry of the CHANGELOG',
      '`Device` has no entry in the migration table from 1.0.0-rc.1',
    ]);
  });

  test('a labelled break still needs its migration entry', () {
    final problems = _owed(<Map<String, Object?>>[
      _node('Class PassEncoder', <Map<String, Object?>>[
        _node('Method setViewport', <Map<String, Object?>>[
          _change('Parameter "rect" removed'),
        ]),
      ]),
    ], table: const <String>[]);
    expect(problems, <String>[
      '`PassEncoder` has no entry in the migration table from 1.0.0-rc.1',
    ]);
  });

  test('an operator a mixin now declares is not removed', () {
    // dart_apitool calls `operator []` `binary[]`. Mutation: drop the
    // renaming in [breaksIn], and the supertype is not found.
    expect(
      _owed(<Map<String, Object?>>[
        _node('Class FakeShaderLibrary', <Map<String, Object?>>[
          _change('Method "binary[]" removed'),
        ]),
      ]),
      isEmpty,
    );
  });

  test('a re-exported sibling is reached through the snapshot', () {
    final snapshots = <String, String>{
      'flutter3d': 'export package:flutter3d_core/flutter3d_core.dart\n',
      'flutter3d_core':
          'export package:flutter3d_hardware/flutter3d_hardware.dart\n',
    };
    expect(reexported('flutter3d', (name) => snapshots[name] ?? ''), <String>{
      'flutter3d',
      'flutter3d_core',
      'flutter3d_hardware',
    });
  });
}
