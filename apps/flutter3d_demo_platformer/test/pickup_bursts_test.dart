/// The coin and key bursts of `assets/effects/pickups.f3dfx`, whose sparks
/// set off sub-emitters.
///
///     flutter test test/pickup_bursts_test.dart
library;

import 'dart:io';

import 'package:flutter3d_demo_platformer/src/effects.dart';
import 'package:flutter3d_demo_platformer/src/reactions.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_platformer/flutter3d_game_platformer.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart'
    show EffectDocument, SubEmitterTrigger;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the pickup bursts', () {
    test('the document is version 3 and its bursts set off sub-emitters', () {
      final text = File(PickupBursts.asset).readAsStringSync();
      expect(EffectDocument.parse(text).writtenVersion, 3);
      final bursts = PickupBursts.parse(text);
      expect(bursts.coin.subEmitters.map((s) => s.trigger), <SubEmitterTrigger>[
        SubEmitterTrigger.trail,
        SubEmitterTrigger.death,
      ]);
      expect(bursts.key.subEmitters, isNotEmpty);
    });

    test('a coin taken bursts the document\'s coin; a key its key', () {
      // Mutation: leave `_pickupOf` answering `Effects.coin`.
      final world = CollisionWorld();
      Collectible take(String? key) => Collectible(
        what: key == null ? 'coin' : 'key',
        key: key,
        collider: world.add(
          Collider(
            shape: CollisionBox(Vector3.all(0.3)),
            position: Vector3(1.0, 1.0, 1.0),
            kind: ColliderKind.trigger,
          ),
        ),
      );
      final reactions = Reactions();
      final events = <GameEvent>[
        CollectibleTaken(take(null), 1),
        CollectibleTaken(take('blue'), 0),
      ];
      expect(
        reactions.placed.react(events).bursts.map((s) => s.effect),
        everyElement(same(Effects.coin)),
        reason: 'the plain flash while the looks are off',
      );
      final bursts = PickupBursts.parse(
        File(PickupBursts.asset).readAsStringSync(),
      );
      reactions.pickups = bursts;
      expect(
        reactions.placed.react(events).bursts.map((s) => s.effect),
        <Object>[same(bursts.coin), same(bursts.key)],
      );
    });
  });
}
