/// A level's places are `WorldPosition`s: read in doubles, written back in
/// doubles, from the same `[x, y, z]` every earlier build wrote.
///
///     dart test test/level_world_positions_test.dart
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

/// The v5 level, minted at 1.0.0-rc.1 and never re-minted.
Map<String, Object?> _rc1Level() =>
    jsonDecode(File('test/fixtures/v5/first.level.json').readAsStringSync())
        as Map<String, Object?>;

WorldPosition _place(Object? row) {
  final at = (row! as Map<String, Object?>)['at']! as List<Object?>;
  return WorldPosition(
    (at[0]! as num).toDouble(),
    (at[1]! as num).toDouble(),
    (at[2]! as num).toDouble(),
  );
}

double _float32(double value) => (Float32List(1)..[0] = value)[0];

void main() {
  group('an rc.1 level', () {
    test('reads every place as the doubles the file says', () {
      final json = _rc1Level();
      final level = Level.fromJson(json);

      final brushes = json['brushes']! as List<Object?>;
      final entities = json['entities']! as List<Object?>;
      final lights = json['lights']! as List<Object?>;
      expect(level.brushes.map((Brush b) => b.center), <WorldPosition>[
        for (final row in brushes) _place(row),
      ]);
      expect(level.entities.map((EntityDef e) => e.position), <WorldPosition>[
        for (final row in entities)
          (row! as Map<String, Object?>).containsKey('at')
              ? _place(row)
              : WorldPosition.origin,
      ]);
      expect(level.lights.map((LevelLight l) => l.position), <WorldPosition>[
        for (final row in lights)
          (row! as Map<String, Object?>).containsKey('at')
              ? _place(row)
              : WorldPosition.origin,
      ]);
    });

    test('writes back what it read', () {
      final json = _rc1Level();
      // Through text, so a number this build holds differently from the file
      // (a float32 rounding, `4.0` for `4`) shows as a changed byte.
      expect(
        jsonEncode(Level.fromJson(json).toJson()['brushes']),
        jsonEncode(json['brushes']),
      );
      expect(
        jsonEncode(Level.fromJson(json).toJson()['entities']),
        jsonEncode(json['entities']),
      );
      expect(
        jsonEncode(Level.fromJson(json).toJson()['lights']),
        jsonEncode(json['lights']),
      );
    });

    test('keeps the float32 spelling an rc.1 writer left in a file', () {
      // What rc.1 wrote for a brush at 0.1 built from a `Vector3`.
      final row = <String, Object?>{
        'id': 'k3f9a2b1',
        'at': <double>[0.10000000149011612, 2.0, -0.30000001192092896],
        'size': <double>[1.0, 1.0, 1.0],
      };
      final brush = Brush.fromJson(row);
      expect(brush.center.x, 0.10000000149011612);
      expect(brush.toJson()['at'], row['at']);
    });

    test('derives the ids it derived, for a level that names none', () {
      // A prefab override or an editor selection names an entity by its
      // derived id, so the doubles must derive what the float32s did.
      final brush = Brush.fromJson(<String, Object?>{
        'at': <double>[0.1, 2.5, -7.3],
        'size': <double>[1.0, 2.0, 3.0],
      });
      expect(
        brush.id,
        LevelIds.derive(<Object?>[
          'brush',
          _float32(0.1),
          _float32(2.5),
          _float32(-7.3),
          1.0,
          2.0,
          3.0,
          'default',
        ]),
      );
      final entity = EntityDef.fromJson(<String, Object?>{
        'type': 'torch',
        'at': <double>[0.1, 0.0, 0.7],
      });
      expect(
        entity.id,
        LevelIds.derive(<Object?>[
          'entity',
          'torch',
          null,
          _float32(0.1),
          0.0,
          _float32(0.7),
          0.0,
        ]),
      );
      final light = LevelLight.fromJson(<String, Object?>{
        'at': <double>[1.3, 2.9, 0.0],
      });
      expect(
        light.id,
        LevelIds.derive(<Object?>[
          'light',
          'point',
          null,
          _float32(1.3),
          _float32(2.9),
          0.0,
        ]),
      );
    });
  });

  group('ten kilometres out', () {
    const far = <double>[12345.678901, 2.5, -9876.543219];

    test('a brush, an entity and a light keep their millimetres', () {
      // Through a `Vector3` the brush came back at 12345.6787109375.
      final level = Level.fromJson(<String, Object?>{
        'version': 5,
        'brushes': <Object?>[
          <String, Object?>{
            'id': 'b',
            'at': far,
            'size': <double>[1, 1, 1],
          },
        ],
        'entities': <Object?>[
          <String, Object?>{'id': 'e', 'type': 'torch', 'at': far},
        ],
        'lights': <Object?>[
          <String, Object?>{'id': 'l', 'at': far},
        ],
      });
      const expected = WorldPosition(12345.678901, 2.5, -9876.543219);
      expect(level.brushes.single.center, expected);
      expect(level.entities.single.position, expected);
      expect(level.lights.single.position, expected);
      expect(level.toJson()['brushes'], <Object?>[
        <String, Object?>{
          'id': 'b',
          'at': far,
          'size': <double>[1, 1, 1],
        },
      ]);
    });

    test('a move smaller than a float32 step is written', () {
      // At twelve kilometres a float32 step is a millimetre; a move of
      // 0.2 mm compared at float32 reads as no move, and the document kept
      // the old place.
      final row = <String, Object?>{
        'id': 'b',
        'at': far,
        'size': <double>[1.0, 1.0, 1.0],
      };
      final read = Brush.fromJson(row);
      final moved = Brush(
        id: read.id,
        center: read.center.translated(0.0002, 0.0, 0.0),
        size: read.size,
        source: row,
      );
      expect(moved.toJson()['at'], <double>[
        12345.678901 + 0.0002,
        2.5,
        -9876.543219,
      ]);
    });

    test('a heightfield corner and a prefab instance keep theirs in the '
        'document, and build from the float32 they always built from', () {
      final instance = PrefabInstance.create(
        'pair',
        at: const WorldPosition(12345.678901, 2.5, -9876.543219),
      );
      expect(instance.toJson()['at'], far);
      final level = expandPrefabs(
        Level.fromJson(<String, Object?>{
          'version': 5,
          'prefabs': <String, Object?>{
            'pair': <String, Object?>{
              'entities': <Object?>[
                <String, Object?>{
                  'type': 'marker',
                  'name': 'm',
                  'at': <double>[0.5, 0.0, 0.0],
                },
              ],
            },
          },
          'entities': <Object?>[instance.toJson()],
        }),
      );
      // What a level is built into stays float32 relative to the world
      // origin for 1.x, so an rc.1 recording on it replays.
      expect(
        level.entities.single.position,
        WorldPosition(
          _float32(_float32(12345.678901) + 0.5),
          2.5,
          _float32(-9876.543219),
        ),
      );
      final ground = Heightfield.fromJson(<String, Object?>{
        'columns': 2,
        'rows': 2,
        'cellSize': 1.0,
        'origin': far,
        'heights': base64Encode(Float32List(4).buffer.asUint8List()),
      });
      expect(
        ground.origin,
        const WorldPosition(12345.678901, 2.5, -9876.543219),
      );
      expect(ground.toJson()['origin'], far);
    });
  });
}
