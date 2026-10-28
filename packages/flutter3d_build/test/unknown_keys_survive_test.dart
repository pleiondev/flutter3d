/// Every engine format keeps what a later minor wrote: a key it does not
/// know, at the top and inside each nested object an editor or a tool
/// rewrites, survives the format's real reader and writer.
///
///     dart test test/unknown_keys_survive_test.dart
///
/// **The clause that makes a format's growth additive.** A 1.0 reader that
/// drops a 1.1 key on save loses it for good, and nothing repairs a reader
/// already shipped, so each format is opened through the class an
/// application opens it with and written back through the method that saves
/// it, not through `FormatSpec.lift`. The table names every enveloped
/// format `formatsByPackage` lists, or why it has no reader and writer to
/// pair, so a new format cannot leave it.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_build/src/migrate/data.dart';
import 'package:flutter3d_core/flutter3d_core.dart'
    show FrameCapture, PipelineDocument, readFmat, writeFmat;
import 'package:flutter3d_education/experiment.dart' show ExperimentDocument;
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_matter/flutter3d_matter.dart' show PhysicalMaterial;
import 'package:flutter3d_particles/flutter3d_particles.dart'
    show EffectDocument;
import 'package:flutter3d_plugin_runtime/flutter3d_plugin_runtime.dart'
    show DataPluginDocument;
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show
        Demo,
        Heightfield,
        InputTape,
        Level,
        LevelCellManifest,
        LevelVisibility,
        RuleDocument,
        ShareBundle,
        Snapshot,
        TelemetryUpload;
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart'
    show BookmarkShelf;
import 'package:flutter3d_voxel/flutter3d_voxel.dart' show VoxelWorld;
import 'package:test/test.dart';

/// A document read and written back by its format's own classes.
typedef RoundTrip = Map<String, Object?> Function(Map<String, Object?> json);

/// One step into a document: a key of an object or an index of a list.
typedef Step = Object;

/// What one format's row says: how it is read and written, which nested
/// objects keep their keys (as paths from the top), and what the fixture
/// needs added to hold every one of them.
typedef Row = ({
  RoundTrip roundTrip,
  List<List<Step>> nested,
  Map<String, Object?> Function(Map<String, Object?> fixture)? prepare,
});

Row _row(
  RoundTrip roundTrip, {
  List<List<Step>> nested = const <List<Step>>[],
  Map<String, Object?> Function(Map<String, Object?> fixture)? prepare,
}) => (roundTrip: roundTrip, nested: nested, prepare: prepare);

/// Every enveloped engine format with its reader and writer.
final Map<String, Row> _rows = <String, Row>{
  'f3d.fmat': _row(
    (Map<String, Object?> json) =>
        jsonDecode(
              writeFmat(
                readFmat(Uint8List.fromList(utf8.encode(jsonEncode(json)))),
              ),
            )
            as Map<String, Object?>,
  ),
  'f3d.frameCapture': _row(
    (Map<String, Object?> json) => FrameCapture.fromJson(json).toJson(),
  ),
  'f3d.pipeline': _row(
    (Map<String, Object?> json) => PipelineDocument.fromJson(json).toJson(),
    nested: <List<Step>>[
      <Step>['nodes', 0],
    ],
  ),
  'f3d.level': _row(
    (Map<String, Object?> json) => Level.fromJson(json).toJson(),
    nested: <List<Step>>[
      <Step>['brushes', 0],
      <Step>['lights', 0],
      <Step>['entities', 0],
      <Step>['materials', 'floor'],
      <Step>['prefabs', 'lamp'],
      <Step>['heightfield'],
    ],
    prepare: (Map<String, Object?> fixture) => <String, Object?>{
      ...fixture,
      'requires': <String>[Level.heightfieldRequirement],
      'heightfield': Heightfield(
        columns: 2,
        rows: 2,
        cellSize: 1.0,
        heights: Float32List(4),
      ).toJson(),
    },
  ),
  'f3d.visibility': _row(
    (Map<String, Object?> json) => LevelVisibility.fromJson(json).toJson(),
  ),
  'f3d.run': _row((Map<String, Object?> json) => Demo.fromJson(json).toJson()),
  'f3d.save': _row(
    (Map<String, Object?> json) => Snapshot.fromJson(json).toJson(),
    // The fixture is a save from before the envelope, which the snapshot
    // reader takes only once `migrate --data` has given it one.
    prepare: (Map<String, Object?> fixture) => <String, Object?>{
      ...Snapshot.format.envelope(),
      ...fixture,
    },
  ),
  'f3d.share': _row(
    (Map<String, Object?> json) => ShareBundle.fromJson(json).toJson(),
  ),
  'f3d.inputTape': _row(
    (Map<String, Object?> json) => InputTape.fromJson(json).toJson(),
  ),
  'f3d.telemetry': _row(
    (Map<String, Object?> json) => TelemetryUpload.fromJson(json).toJson(),
  ),
  'f3d.rule': _row(
    (Map<String, Object?> json) => RuleDocument.fromJson(json).toJson(),
  ),
  'f3d.levelCells': _row(
    (Map<String, Object?> json) => LevelCellManifest.fromJson(json).toJson(),
  ),
  'f3d.effect': _row(
    (Map<String, Object?> json) => EffectDocument.fromJson(json).toJson(),
  ),
  'f3d.plugin': _row(
    (Map<String, Object?> json) => DataPluginDocument.fromJson(json).toJson(),
    nested: <List<Step>>[
      <Step>['phases', 0],
      <Step>['events', 0],
    ],
  ),
  'f3d.physicalMaterial': _row(
    (Map<String, Object?> json) => PhysicalMaterial.fromJson(json).toJson(),
  ),
  'f3d.voxelWorld': _row(
    (Map<String, Object?> json) => VoxelWorld.fromJson(json).toJson(),
  ),
  'f3d.experiment': _row(
    (Map<String, Object?> json) => ExperimentDocument.fromJson(json).toJson(),
  ),
  'f3d.viewBookmarks': _row(
    (Map<String, Object?> json) => BookmarkShelf.fromJson(json).toJson(),
    nested: <List<Step>>[
      <Step>['bookmarks', 0],
      <Step>['bookmarks', 0, 'orbit'],
    ],
  ),
};

/// Enveloped formats with no reader and writer to pair, and why.
const Map<String, String> _unpaired = <String, String>{
  'f3d.assets':
      'a YAML file a person writes; the build reads it and never writes one',
  'f3d.convertReport':
      'a report `convert` writes for a person or a tool; nothing in the '
      'engine reads one back',
  'f3d.frameGraph':
      'a snapshot of one frame\'s graph the engine writes for an editor, an '
      'agent or a test to read; nothing reads one and writes it back, so a '
      'later key has no round trip to be lost on',
};

final Directory _repository = Directory.current.parent.parent;

/// The fixture [spec] keeps at its newest version, decoded.
Map<String, Object?> _newestFixture(String package, FormatSpec spec) {
  final file = File(
    '${_repository.path}/packages/$package/'
    '${spec.fixture!.replaceAll('<N>', '${spec.version}')}',
  );
  return (jsonDecode(file.readAsStringSync()) as Map).cast<String, Object?>();
}

/// The object at [path] in [document], or null when there is none.
Object? _at(Object? document, List<Step> path) => path.fold<Object?>(
  document,
  (Object? here, Step step) => switch ((here, step)) {
    (final Map<Object?, Object?> map, final String key) => map[key],
    (final List<Object?> list, final int index) when index < list.length =>
      list[index],
    _ => null,
  },
);

/// [document], deep-copied, with `x.later` added at the top and in each
/// object of [nested].
Map<String, Object?> _withLaterKeys(
  Map<String, Object?> document,
  List<List<Step>> nested,
) {
  final copy = (jsonDecode(jsonEncode(document)) as Map)
      .cast<String, Object?>();
  copy['x.later'] = _later('top');
  for (final path in nested) {
    final target = _at(copy, path);
    if (target is! Map) {
      fail('the fixture has no object at $path to put a later key in');
    }
    target['x.later'] = _later(path.join('.'));
  }
  return copy;
}

Map<String, Object?> _later(String where) => <String, Object?>{
  'from': 'a later minor',
  'at': where,
};

void main() {
  final enveloped = <String, (String, FormatSpec)>{
    for (final MapEntry(key: package, value: specs) in formatsByPackage.entries)
      for (final spec in specs)
        if (spec.enveloped) spec.id: (package, spec),
  };

  // Mutation: add an enveloped format to `formatsByPackage` without a row,
  // and this names it.
  test('every enveloped engine format has a row, or says why not', () {
    expect(
      enveloped.keys.toSet().difference(<String>{
        ..._rows.keys,
        ..._unpaired.keys,
      }),
      isEmpty,
      reason: 'formats with no reader and writer named here',
    );
    expect(
      <String>{
        ..._rows.keys,
        ..._unpaired.keys,
      }.difference(enveloped.keys.toSet()),
      isEmpty,
      reason: 'rows for formats formatsByPackage does not list',
    );
  });

  // Mutation: drop `unknown` from any reader in the table, or a nested
  // object's `nestedUnknownIn`, and its row names the key it lost.
  for (final MapEntry(key: id, value: row) in _rows.entries) {
    test('$id keeps a later key at the top and in every nested object it '
        'rewrites', () {
      final (package, spec) = enveloped[id]!;
      final fixture = _newestFixture(package, spec);
      final base = row.prepare?.call(fixture) ?? fixture;
      final written = row.roundTrip(_withLaterKeys(base, row.nested));
      expect(written['x.later'], _later('top'), reason: '$id at the top');
      for (final path in row.nested) {
        expect(
          _at(written, <Step>[...path, 'x.later']),
          _later(path.join('.')),
          reason: '$id at ${path.join('.')}',
        );
      }
      // And once more: what a second save of the first save writes.
      expect(row.roundTrip(written), written, reason: '$id read twice');
    });
  }
}
