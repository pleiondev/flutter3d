/// A save that is missing something loads without the rocket, not without the
/// game.
///
///     flutter test test/projectile_snapshot_test.dart
///
/// **The one restore in this repository that threw.** `Snapshot`'s own rule is
/// that a missing field takes its default and an unknown one is ignored, and
/// every other `restore` in the three genre packages follows it. This one read
/// `row['life']! as num`, so a save written before the field existed — or one
/// truncated, or one from a build where a rocket had no blast — took the whole
/// game down on load rather than one projectile.
library;

import 'package:flutter3d_game_shooter/flutter3d_game_shooter.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

ProjectileSystem _system() => ProjectileSystem(world: CollisionWorld());

void main() {
  test('a whole rocket survives the round trip', () {
    // The other half: leniency that dropped everything would pass every test
    // below and lose the game's state.
    final system = _system();
    system.spawn(
      position: Vector3(1.0, 2.0, 3.0),
      direction: Vector3(0.0, 0.0, 1.0),
      speed: 30.0,
      blast: const Blast(radius: 4.0, damage: 60.0),
    );

    final saved = system.entities.save();
    final loaded = _system()..entities.restore(saved);

    final rocket = loaded.entities
        .queryOf<InFlight>()
        .map((Entity e) => loaded.entities.get<InFlight>(e)!)
        .single;
    expect(rocket.position.x, closeTo(1.0, 1e-6));
    expect(rocket.blast.damage, 60.0);
  });

  test('and a row with no blast is one rocket lost, not a crash', () {
    final system = _system();
    system.spawn(
      position: Vector3.zero(),
      direction: Vector3(0.0, 0.0, 1.0),
      speed: 30.0,
      blast: const Blast(radius: 4.0, damage: 60.0),
    );

    final saved = system.entities.save();
    // Take the blast out, the way a save from a build without one would.
    final components = saved['components']! as Map;
    final rows = (components['inFlight']! as Map).values.first as Map;
    rows.remove('blast');

    final loaded = _system();
    expect(() => loaded.entities.restore(saved), returnsNormally);
    expect(
      loaded.entities.queryOf<InFlight>(),
      isEmpty,
      reason: 'a rocket that cannot be read is not a rocket at the origin',
    );
  });

  test('and a row with no place is not a rocket at the origin', () {
    // The other half of leniency, and the half that is easy to get wrong:
    // shrugging at a missing *position* would spawn a live rocket at the world
    // origin, which flies off and detonates on whatever is standing there. A
    // row without a place is not a rocket.
    final system = _system();
    system.spawn(
      position: Vector3(5.0, 1.0, 0.0),
      direction: Vector3(0.0, 0.0, 1.0),
      speed: 30.0,
      blast: const Blast(radius: 4.0, damage: 60.0),
    );

    final saved = system.entities.save();
    final components = saved['components']! as Map;
    final rows = (components['inFlight']! as Map).values.first as Map;
    rows.remove('at');

    final loaded = _system()..entities.restore(saved);

    expect(loaded.entities.queryOf<InFlight>(), isEmpty);
  });

  group('a rewind across a shot', () {
    // The launcher stands in the rocket's path, as a player's own capsule
    // does at the muzzle; the wall is where the rocket should land.
    _Room room() {
      final world = CollisionWorld();
      final launcher = world.addBox(Vector3(0.0, 0.0, 0.0), Vector3.all(1.0));
      world
        ..addBox(Vector3(0.0, 0.0, 6.0), Vector3(4.0, 4.0, 0.5))
        ..update();
      return _Room(world: world, launcher: launcher);
    }

    Detonation flyFrom(ProjectileSystem system) {
      for (var i = 0; i < 60; i++) {
        system.step(1.0 / 60.0);
        if (system.detonations.isNotEmpty) return system.detonations.single;
      }
      fail('the rocket never landed');
    }

    test('still ignores its launcher and still credits it', () {
      // Mutation: `components.exclude<FiredBy>` again, as it was — restore
      // clears the store, the rocket meets its own launcher a step out and
      // the blast credits nobody, so a resimulated step is another step.
      final built = room();
      final world = built.world;
      final launcher = built.launcher;
      final system = ProjectileSystem(world: world)
        ..nameOwner('player', launcher);
      system.spawn(
        position: Vector3(0.0, 0.0, -1.0),
        direction: Vector3(0.0, 0.0, 1.0),
        speed: 30.0,
        blast: const Blast(radius: 2.0, damage: 10.0),
        owner: launcher,
      );
      final saved = system.entities.save();
      system.step(1.0 / 60.0);
      system.entities.restore(saved);

      final landed = flyFrom(system);
      expect(landed.position.z, greaterThan(5.0));
      expect(landed.owner, same(launcher));
    });

    test("and an actor's rocket is the actor's, found by its entity", () {
      // Mutation: name every owner through `nameOwner` only — a monster's
      // rocket loses its owner on a rewind and the crowd stops turning on
      // itself in the replay.
      final world = room().world;
      final entities = EcsWorld();
      registerActorComponents(entities);
      final body = CharacterController(
        world: world,
        position: Vector3(0.0, 0.0, 0.0),
      );
      final actor = entities.spawn();
      entities.set(actor, CharacterBody(body));
      // What `ActorSystem.spawn` does: the collider says who it is.
      body.collider.userData = Actor(entities, actor);
      final system = ProjectileSystem(world: world, entities: entities);
      system.spawn(
        position: Vector3(0.0, 0.0, -1.0),
        direction: Vector3(0.0, 0.0, 1.0),
        speed: 30.0,
        blast: const Blast(radius: 2.0, damage: 10.0),
        owner: body.collider,
      );
      final saved = entities.save();
      system.step(1.0 / 60.0);
      entities.restore(saved);

      expect(flyFrom(system).owner, same(body.collider));
    });
  });

  test('and a row that is not a row at all is the same', () {
    final loaded = _system();

    expect(
      () => loaded.entities.restore(<String, Object?>{
        'generations': <int>[0],
        'free': <int>[],
        'components': <String, Object?>{
          'inFlight': <String, Object?>{'0': 'this is not a rocket'},
        },
      }),
      returnsNormally,
    );
    expect(loaded.entities.queryOf<InFlight>(), isEmpty);
  });

  // Mutation: answer null from `InFlight.fromJson` again, and the reader
  // gives no reason for the rocket it leaves out.
  test('a row with no blast is refused by name when read on its own', () {
    expect(
      () => InFlight.fromJson(<String, Object?>{
        'at': <double>[0, 0, 0],
      }),
      throwsA(
        isA<SnapshotFormatException>().having(
          (SnapshotFormatException e) => e.message,
          'message',
          contains('blast'),
        ),
      ),
    );
  });
}

/// A walled room and the launcher standing in the rocket's path.
final class _Room {
  const _Room({required this.world, required this.launcher});

  final CollisionWorld world;
  final Collider launcher;
}
