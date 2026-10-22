import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Severity, WorldPosition, WorldPositionVector;
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:vector_math/vector_math.dart';

import '../enemy.dart';
import '../platformer_entities.dart';

/// Something that walks a route. See [Patrol] and [Leaper].
///
/// The route is the entity's own position followed by whatever `route` lists,
/// so the simplest enemy a level can author is a position and one more point.
/// A `kind` of `leaper` jumps the gaps in that route instead of turning at
/// them.
final class EnemyKind extends EntityKind {
  /// The kind, under the type `PlatformerEntities.enemy`.
  const EnemyKind() : super(PlatformerEntities.enemy);

  /// Shorter than the runner, so a stomp reads as landing *on* something.
  static Vector3 get defaultSize => Vector3(0.7, 0.7, 0.7);

  @override
  void validate(EntityCheck check) {
    final entity = check.entity;
    final scope = check.scope;
    final out = check.out;
    final kind = entity.string('kind');
    if (kind != null &&
        kind != 'patrol' &&
        kind != 'leaper' &&
        kind != 'hunter') {
      out.add(
        LevelIssue(
          Severity.error,
          'is a "$kind", and this game knows "patrol", "leaper" and "hunter"',
          where: scope.describe(entity),
        ),
      );
    }
    // A hunter goes where the player is and holds no route of its own; a
    // route on one is not an error, only unread.
    if (kind == 'hunter') return;

    final route = entity.properties['route'];
    if (route is! List || route.isEmpty) {
      out.add(
        LevelIssue(
          Severity.error,
          'has no "route", so it is a thing standing in one place — which is a '
          'hazard, and cheaper',
          where: scope.describe(entity),
        ),
      );
    }
    // **Each row, not just the list.** `spawn` reads three numbers out of every
    // row, and a row that is not three numbers used to leave by one of two bad
    // doors: an unchecked `as num` threw a `TypeError` out of `spawnInto`,
    // which the application reports as "that level would not load" with a cast
    // message; or a short row was dropped in silence, and if that left fewer
    // than two points the enemy was simply not in the level, with nothing said.
    // A registry exists to turn both of those into a sentence naming the file.
    if (route is List) {
      for (var i = 0; i < route.length; i++) {
        final row = route[i];
        final ok =
            row is List &&
            row.length >= 3 &&
            row[0] is num &&
            row[1] is num &&
            row[2] is num;
        if (ok) continue;
        out.add(
          LevelIssue(
            Severity.error,
            'has a route whose point $i is not three numbers, and every point '
            'is a place in the world',
            where: scope.describe(entity),
          ),
        );
      }
    }
  }

  @override
  void spawn(EntitySpawn spawn) {
    final entity = spawn.entity;
    final context = spawn.context;
    final actors = context.actors;
    final kind = entity.string('kind');
    final rows = entity.properties['route'];
    // Read defensively even so: `validate` is what names a bad row to the
    // author, and this is what stops a document that skipped validation from
    // taking the level down with a cast error instead.
    final route = <Vector3>[
      entity.position.toVector3Relative(WorldPosition.origin),
    ];
    if (rows is List) {
      for (final row in rows) {
        if (row is! List || row.length < 3) continue;
        final x = row[0];
        final y = row[1];
        final z = row[2];
        if (x is! num || y is! num || z is! num) continue;
        route.add(Vector3(x.toDouble(), y.toDouble(), z.toDouble()));
      }
    }
    if (kind != 'hunter' && route.length < 2) return;

    final size = entity.vector('size') ?? defaultSize;
    final body = CharacterController(
      world: context.world,
      shape: CollisionBox(size / 2.0),
      // The document points at the floor, as it does for everything else.
      position:
          entity.position.toVector3Relative(WorldPosition.origin) +
          Vector3(0.0, size.y / 2.0, 0.0),
      layer: CollisionLayers.actor,
    );

    final speed = entity.number('speed') ?? 0.55;
    final actor = actors.spawn(
      body: body,
      health: Health(entity.number('health') ?? 20.0),
      facing: Facing(),
      brain: switch (kind) {
        'leaper' => Leaper(route: route, speed: speed),
        'hunter' => Hunter(
          sight: entity.number('sight') ?? 14.0,
          patienceSeconds: entity.number('patience') ?? 3.0,
        ),
        _ => Patrol(route: route, speed: speed),
      },
      name: entity.name,
    );

    context.reveal(entity, collider: body.collider, size: size);
    // So a stomp can find what it landed on: the runner reads `ground.userData`
    // and everything else in this genre puts its own mechanism there.
    body.collider.userData = actor;
  }
}
