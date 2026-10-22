import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Severity, WorldPosition, WorldPositionVector;
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:vector_math/vector_math.dart';

import 'platformer_entities.dart';

/// A box the runner can shove about.
///
/// Almost nothing: `RigidBody` in `flutter3d_physics` does mass, gravity,
/// resting, stacking and sleeping, and `PlatformerSimulation` already takes a
/// `Dynamics`, steps it and calls `push` with the runner's velocity — that
/// wiring was written and then left unused because nobody had made a body for
/// it. This is the body.
///
/// The stage-1 limits are worth knowing before authoring with it: **a crate
/// does not rotate.** It will not tip, it will not roll, and a stack of them
/// stays square. That is a decision recorded in ARCHITECTURE.md §10, not an oversight,
/// and it is why a crate is a crate here rather than a barrel.
final class Crate {
  /// A crate standing at [at] in [world], [size] metres to a side
  /// ([defaultSize] when null) and weighing [mass] kilograms.
  Crate({
    required CollisionWorld world,
    required Vector3 at,
    Vector3? size,
    double mass = 30.0,
    Object? userData,
  }) : body = RigidBody(
         world: world,
         shape: CollisionBox((size ?? defaultSize) / 2.0),
         position: at,
         mass: mass,
         friction: 0.8,
         layer: CollisionLayers.world,
         userData: userData,
       );

  /// Big enough to climb on, light enough to move: a crate that is neither is
  /// scenery.
  static Vector3 get defaultSize => Vector3(1.2, 1.2, 1.2);

  /// The rigid body that falls, rests and is shoved; it never rotates.
  final RigidBody body;

  /// The box the body collides as, on the world layer.
  Collider get collider => body.collider;

  /// Where the crate's middle is, in world metres; a copy.
  Vector3 get position => body.collider.position.clone();
}

/// A crate in a level document.
///
/// Holds its [dynamics] mutably, the way `MonsterKind` holds a bestiary and for
/// the same reason: one registry has to validate a document before there is a
/// world to spawn it into, and two registries could disagree about what a
/// document may contain.
final class CrateKind extends EntityKind {
  /// A player has to be able to get to one of these. See
  /// [EntityKind.mustBeReachable] — and the fourteen that were inside walls.
  @override
  bool get mustBeReachable => true;

  /// The kind, spawning into [dynamics] once there is one.
  CrateKind({this.dynamics}) : super(PlatformerEntities.crate);

  /// Where a crate goes once there is a world. Null while validating.
  RigidDynamics? dynamics;

  @override
  void validate(EntityCheck check) {
    final entity = check.entity;
    final scope = check.scope;
    final out = check.out;
    final mass = entity.number('mass');
    if (mass != null && mass <= 0.0) {
      out.add(
        LevelIssue(
          Severity.error,
          'has a mass of $mass, and a crate with no mass is a wall',
          where: scope.describe(entity),
        ),
      );
    }
  }

  @override
  void spawn(EntitySpawn spawn) {
    final entity = spawn.entity;
    final context = spawn.context;
    final world = dynamics;
    if (world == null) return;
    final size = entity.vector('size') ?? Crate.defaultSize;
    final crate = Crate(
      world: context.world,
      // The document points at the floor, as it does for a spawn and a
      // checkpoint; a body is a box about its middle.
      at:
          entity.position.toVector3Relative(WorldPosition.origin) +
          Vector3(0.0, size.y / 2.0, 0.0),
      size: size,
      mass: entity.number('mass') ?? 30.0,
    );
    crate.body.userData = crate;
    world.add(crate.body);
    context.reveal(entity, collider: crate.collider, size: size);
  }
}

extension on RigidBody {
  set userData(Object? value) => collider.userData = value;
}
