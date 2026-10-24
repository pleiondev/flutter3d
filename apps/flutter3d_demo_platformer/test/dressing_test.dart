/// A level's water and fires come from the level document: what each pit
/// holds is said on its hazard, and where braziers stand at the level's top.
///
///     flutter test test/dressing_test.dart
///
/// Until rc.3 they came from a table in the game keyed by the level's name,
/// so a level renamed in the editor lost its water, and a new level could
/// not have any without a change to the game.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_demo_platformer/src/dressing.dart';
import 'package:flutter3d_demo_platformer/src/staging.dart';
import 'package:flutter3d_game_platformer/flutter3d_game_platformer.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// [asset] as shipped, under the name [name] when one is given.
Level _level(String asset, {String? name}) {
  final json =
      jsonDecode(File(asset).readAsStringSync()) as Map<String, Object?>;
  return Level.fromJson(<String, Object?>{...json, 'name': ?name});
}

Staged _stage(Level level) {
  final world = CollisionWorld();
  level.addTo(world);
  final staged = stage(
    level,
    world,
    input: InputState(),
    registry: platformerRegistry(),
  );
  addTearDown(() {
    staged.elements?.dispose();
    if (staged.dynamics case final NativeDynamics native) native.dispose();
  });
  return staged;
}

void main() {
  setUpAll(() => startPhysics(asked: 'native'));

  test('a level renamed keeps its water and its fires', () {
    // Mutation: key the dressing by `level.name` again.
    final elements = _stage(
      _level('assets/levels/cisterns.json', name: 'The Old Cisterns'),
    ).elements;

    expect(elements, isNotNull);
    expect(elements!.pools.map((p) => p.name), <String>[
      'the shallows',
      'the race',
      'the deep',
      'the spill',
    ]);
    expect(elements.pools.every((p) => !p.molten), isTrue);
    expect(elements.afloat, hasLength(7));
    expect(elements.afloat.where((a) => a.raft), hasLength(3));
    expect(elements.beds.where((b) => b.brazier), hasLength(6));
  });

  test('the foundry\'s pits hold metal, with coal burning in them', () {
    final elements = _stage(_level('assets/levels/foundry.json')).elements!;

    expect(
      elements.pools.map((p) => (p.name, p.molten, p.surface)),
      <(String, bool, double)>[
        ('the shallow pour', true, -2.44),
        ('the tap hole', true, -5.7),
      ],
    );
    expect(elements.beds.where((b) => !b.brazier), hasLength(6));
    expect(elements.pools.map((p) => p.pours.length), <int>[1, 1]);
  });

  test('a level that says nothing of water is dressed in nothing, whatever '
      'it is called', () {
    // The name the table knew, on a level whose hazards say nothing.
    final level = Level.fromJson(<String, Object?>{
      'version': 1,
      'name': 'Cisterns',
      'brushes': <Object?>[
        <String, Object?>{
          'at': <double>[0.0, -0.5, 0.0],
          'size': <double>[20.0, 1.0, 20.0],
        },
      ],
      'entities': <Object?>[
        <String, Object?>{
          'type': 'player_spawn',
          'at': <double>[0.0, 0.0, 0.0],
        },
        <String, Object?>{
          'type': 'hazard',
          'name': 'the deep',
          'at': <double>[0.0, -2.0, 8.0],
          'size': <double>[20.0, 4.0, 4.0],
        },
      ],
    });

    expect(Dressing.of(level).isEmpty, isTrue);
    expect(_stage(level).elements, isNull);
  });

  test('every pit the shipped levels fill is a hazard of that level', () {
    // A pour or a piece of wood is said on the pit it belongs to, so it can
    // no longer name a pit the level does not have.
    for (final asset in <String>[
      'assets/levels/cisterns.json',
      'assets/levels/foundry.json',
      'assets/levels/ascent.json',
    ]) {
      final level = _level(asset);
      final dressing = Dressing.of(level);
      final hazards = <String>{
        for (final e in level.entities)
          if (e.type == PlatformerEntities.hazard) ?e.name,
      };
      expect(dressing.isEmpty, isFalse, reason: asset);
      expect(
        hazards,
        containsAll(<String>[...dressing.water.keys, ...dressing.molten.keys]),
        reason: asset,
      );
    }
  });
}
