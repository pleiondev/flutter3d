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

/// What the release declared where it differs from [_snapshot]: a record
/// typedef that is a class now, a member a supertype gave up, a member a
/// subtype keeps as it was, and a function of a library outside semver.
const String _released = '''
library package:flutter3d_hardware/flutter3d_hardware.dart

typedef Held = ({int key, double gain});

final class Voices
  void hold(Iterable<Held> heard)

base class Node
  Matrix4 get worldMatrix

final class CameraNode extends Node

sealed class Read

final class Found extends Read
  final Record record

final class Ruler
  T pick<T extends Enum>(T fallback)

typedef Post = Future<({int status})> Function(Uri url);

Post httpPost(Client client)

typedef Sample = ({double nDotL});

Sample? sampleLight(int index)

library package:flutter3d_hardware/builtin.dart

Pair bloomSource(Bindings b)
''';

const String _current = '''
library package:flutter3d_hardware/flutter3d_hardware.dart

final class Held

final class Voices
  void hold(Iterable<Held> heard)

base class Node
  Matrix4 get sceneMatrix

final class CameraNode extends Node

sealed class Read
  Record? get record

final class Found extends Read
  final Record record

final class Ruler
  T pick<T extends Enum>(T fallback)

abstract base class GraphNode
  bool get isReady

abstract base class RenderNode extends GraphNode
  abstract void draw()

typedef Post = Future<Answer> Function(Uri url);

Post httpPost(Client client)

final class Sample

Sample? sampleLight(int index)

final class Shader
  Vector3 lobe(Sample light)

library package:flutter3d_hardware/builtin.dart

BloomSource bloomSource(Bindings b)
''';

const String _sibling = '''
## 1.0.0-rc.2

- **Breaking: `Held`, `Post` and `Node.worldMatrix` changed.** Each, as said.
''';

List<String> _owed(
  List<Map<String, Object?>> breaking, {
  List<String>? table,
}) => unownedBreaks(
  breaks: breaksIn(_report(breaking)),
  changelogs: <String, String>{'flutter3d_hardware': _changelog},
  table: _table(table ?? <String>['PassEncoder.setViewport']),
  declarations: declarationsIn(<String>[_snapshot]),
);

/// [breaking] against [_released] and [_current], with [_sibling]'s
/// labels and a table of [table].
List<String> _owedSince(
  List<Map<String, Object?>> breaking, {
  required List<String> table,
}) => unownedBreaks(
  breaks: breaksIn(_report(breaking)),
  changelogs: const <String, String>{'flutter3d_hardware': ''},
  siblings: const <String, String>{'flutter3d_core': _sibling},
  table: _table(table),
  declarations: declarationsIn(<String>[_current]),
  released: declarationsIn(<String>[_released]),
  outsideSemver: outsideSemverIn(<String>[_released]),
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

  test('a signature naming a typedef the release had is owed by it', () {
    // `Held` was a record typedef and is a class: dart_apitool reports the
    // change on every signature that names it, which the snapshot reads as
    // unchanged. Mutation: take only the subject as an owner, and `Voices`
    // is named twice.
    expect(
      _owedSince(
        <Map<String, Object?>>[
          _node('Class Voices', <Map<String, Object?>>[
            _node('Method hold', <Map<String, Object?>>[
              _change(
                'Type of parameter "heard" changed. '
                'Iterable<({double gain, int key})> -> Iterable<Held>',
              ),
            ]),
          ]),
        ],
        table: const <String>['Held'],
      ),
      isEmpty,
    );
  });

  test('a member a supertype declared at the release is owed by it', () {
    // Mutation: read the supertypes only as they are now, and `CameraNode`
    // is named twice.
    expect(
      _owedSince(
        <Map<String, Object?>>[
          _node('Class CameraNode', <Map<String, Object?>>[
            _change('Field "worldMatrix" removed'),
          ]),
        ],
        table: const <String>['Node.worldMatrix'],
      ),
      isEmpty,
    );
  });

  test('what dart_apitool reads that the snapshots say did not change is '
      'no break', () {
    // A member added with a body to a base class, a type that reads the
    // same on both sides, a subtype's field a supertype's new getter widens
    // in dart_apitool's eyes only, a type no library of the release
    // exported, and a member of a type no library exports on either side.
    // Mutation: drop any of the five, and its subject is named.
    expect(
      _owedSince(<Map<String, Object?>>[
        _node('Class RasterScratch', <Map<String, Object?>>[
          _node('Method derivativesFor', <Map<String, Object?>>[
            _change(
              'Return type changed. (Float32List, Float32List) -> '
              'ScreenDerivatives',
            ),
          ]),
        ]),
        _node('Class RenderNode', <Map<String, Object?>>[
          _change('Field "isReady" added (required)'),
        ]),
        _node('Class Ruler', <Map<String, Object?>>[
          _node('Method pick', <Map<String, Object?>>[
            _change('Type of parameter "fallback" changed. T -> T'),
          ]),
        ]),
        _node('Class Found', <Map<String, Object?>>[
          _node('Field record', <Map<String, Object?>>[
            _change('Type of field changed. Record -> Record?'),
          ]),
        ]),
        _change('Interface "CopyShader" removed'),
      ], table: const <String>[]),
      isEmpty,
    );
    // An abstract member added is still a break.
    expect(
      _owedSince(<Map<String, Object?>>[
        _node('Class RenderNode', <Map<String, Object?>>[
          _change('Method "draw" added (required)'),
        ]),
      ], table: const <String>[]),
      hasLength(2),
    );
  });

  test('an entry point the snapshots say did not lose a name has not lost '
      'it', () {
    // dart_apitool said every kit type was removed from `model.dart` when
    // `kit.dart` gained an export, both the ones `model.dart` still shows
    // and the ones its `show` list never named, and every post addon from
    // `standard.dart`, which still exports each one. Mutation: drop either
    // half of the entry-point check in [unownedBreaks], and `Ruler` is named
    // twice.
    List<String> owed(
      String library, {
      Map<String, Set<String>>? releasedEntryPoints,
    }) => unownedBreaks(
      breaks: breaksIn(
        _report(<Map<String, Object?>>[
          _node('Class Ruler', <Map<String, Object?>>[
            _change('Entry point removed: $library'),
          ]),
        ]),
      ),
      changelogs: const <String, String>{'flutter3d_hardware': ''},
      table: _table(const <String>[]),
      declarations: declarationsIn(<String>[_current]),
      released: declarationsIn(<String>[_released]),
      entryPoints: entryPointsIn(_current),
      releasedEntryPoints: releasedEntryPoints,
    );
    expect(
      entryPointsIn(_current)['flutter3d_hardware.dart'],
      contains('Ruler'),
    );
    // Still declared there now.
    expect(owed('flutter3d_hardware.dart'), isEmpty);
    // Never declared there: the release's `builtin.dart` had no `Ruler`.
    expect(
      owed('builtin.dart', releasedEntryPoints: entryPointsIn(_released)),
      isEmpty,
    );
    // Declared there at the release and not now: a removal, still owed,
    // and owed too when there is no release snapshot to ask.
    expect(
      owed(
        'builtin.dart',
        releasedEntryPoints: const <String, Set<String>>{
          'builtin.dart': <String>{'Ruler'},
        },
      ),
      hasLength(2),
    );
    expect(owed('builtin.dart'), hasLength(2));
  });

  test('a name only a library outside semver declared needs no label', () {
    // `builtin.dart` changes in any release, as the structure rule
    // classifies it, but it still migrates. Mutation: drop
    // [outsideSemverIn], and `bloomSource` wants a label.
    expect(
      _owedSince(
        <Map<String, Object?>>[
          _node('Method bloomSource', <Map<String, Object?>>[
            _change('Return type changed. Pair -> BloomSource'),
          ]),
        ],
        table: const <String>['bloomSource'],
      ),
      isEmpty,
    );
  });

  test('a library prefix in a label is not part of the name', () {
    final [change] = breaksIn(
      _report(<Map<String, Object?>>[
        _node('Class device.CpuDevice', <Map<String, Object?>>[
          _node('Field backendId', <Map<String, Object?>>[
            _change('Type of field changed. String -> BackendId'),
          ]),
        ]),
      ]),
    );
    expect(change.subject, 'CpuDevice');
  });

  test('a function typedef the release named is owed for what it '
      'answers', () {
    // dart_apitool expands `Post`, so its name is in neither side of the
    // change; the release's line names it. Mutation: read only the
    // change's text, and `httpPost` is named twice.
    expect(
      _owedSince(
        <Map<String, Object?>>[
          _node('Method httpPost', <Map<String, Object?>>[
            _change(
              'Return type changed. Future<({int status})> Function(Uri) -> '
              'Future<Answer> Function(Uri)',
            ),
          ]),
        ],
        table: const <String>['Post'],
      ),
      isEmpty,
    );
  });

  test('a member a base supertype added with a body breaks no subtype', () {
    // Mutation: read the line only on the subject, and `RenderNode` is
    // named for `isReady`, which `GraphNode` declares.
    expect(
      _owedSince(<Map<String, Object?>>[
        _node('Class RenderNode', <Map<String, Object?>>[
          _change('Field "isReady" added (required)'),
        ]),
      ], table: const <String>[]),
      isEmpty,
    );
  });

  test('a class a record became is migrated by the entry naming it in '
      'to:', () {
    // `Shader.lobe` takes a `Sample`, which `sampleLight`'s entry says the
    // record became. Mutation: read only the symbols, and it is named.
    final table = readMigrationTable(
      'format: 1\nfrom: 1.0.0-rc.1\nto: unchosen\n'
      'date: 2026-10-14\nguide: https://example.com\n'
      'packages:\n  constraint: ^1.0.0-rc.1\n  versions:\n  renamed:\n'
      '  removed:\n\nentries:\n\n'
      '  - id: e0\n    package: flutter3d_hardware\n    symbol: sampleLight\n'
      '    kind: recordToClass\n    to: Sample\n    fields:\n'
      '      nDotL: nDotL\n    guidance: >-\n      Do it.\n',
    );
    expect(
      unownedBreaks(
        breaks: breaksIn(
          _report(<Map<String, Object?>>[
            _node('Class Shader', <Map<String, Object?>>[
              _node('Method lobe', <Map<String, Object?>>[
                _change(
                  'Type of parameter "light" changed. ({double nDotL}) -> '
                  'Sample',
                ),
              ]),
            ]),
          ]),
        ),
        changelogs: const <String, String>{'flutter3d_hardware': ''},
        siblings: const <String, String>{
          'flutter3d_core':
              '## 1.0.0-rc.2\n\n- **Breaking: `Sample` is a '
              'class.** As said.\n',
        },
        table: table,
        declarations: declarationsIn(<String>[_current]),
        released: declarationsIn(<String>[_released]),
      ),
      isEmpty,
    );
  });
}
