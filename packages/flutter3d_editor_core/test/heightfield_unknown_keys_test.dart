/// A key a later version writes inside a level's `heightfield` survives
/// every way the engine rewrites the ground: read and written, cut into a
/// region, sculpted and painted in the editor.
///
///     dart test test/heightfield_unknown_keys_test.dart
///
/// Mutation: drop `unknown:` from `Heightfield.fromJson`, or from the field
/// `TerrainStroke` builds, and the sculpted level loses `x.later`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

const Map<String, Object?> _later = <String, Object?>{
  'x.later': <String, Object?>{'erosion': 3},
};

Map<String, Object?> _ground() => <String, Object?>{
  ...Heightfield(
    columns: 9,
    rows: 9,
    cellSize: 1.0,
    heights: Float32List(81),
  ).toJson(),
  ..._later,
};

Editing _open() => Editing.parse(
  jsonEncode(<String, Object?>{
    'version': 1,
    'name': 'hills',
    'brushes': <Object?>[
      <String, Object?>{
        'at': <double>[1.5, 0.5, 1.5],
        'size': <double>[1.0, 1.0, 1.0],
        'material': 'stone',
      },
    ],
    'heightfield': _ground(),
  }),
  path: 'hills.json',
)..select(Piece.brush, 0);

Object? _laterIn(Level level) =>
    (level.toJson()['heightfield']! as Map<String, Object?>)['x.later'];

void main() {
  test('read and written, the section keeps a key it does not know', () {
    final field = Heightfield.fromJson(_ground());
    expect(field.unknown, _later);
    expect(field.toJson()['x.later'], _later['x.later']);
    expect(field.region(0, 0, 4, 4).unknown, _later);
  });

  test('a sculpted level keeps it', () {
    final editing = _open();
    final stroke = TerrainStroke.begin(
      editing,
      TerrainTool.raise,
      const TerrainBrush(radius: 2.0, strength: 0.5),
    )!;
    expect(stroke.dab(4.0, 4.0), isTrue);
    expect(stroke.finish(), isTrue);
    expect(editing.level.heightfield!.heightAt(4.0, 4.0), greaterThan(0.0));
    expect(_laterIn(editing.level), _later['x.later']);
  });

  test('a painted level, which names its splat map, keeps it', () {
    final editing = _open();
    final stroke = TerrainPaintStroke.begin(
      editing,
      2,
      const TerrainBrush(radius: 2.0, strength: 1.0),
    )!..dab(4.0, 4.0);
    expect(stroke.finish(), isTrue);
    expect(editing.level.heightfield!.splatMap, isNotNull);
    expect(_laterIn(editing.level), _later['x.later']);
  });
}
