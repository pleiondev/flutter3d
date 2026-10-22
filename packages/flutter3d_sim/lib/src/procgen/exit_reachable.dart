import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Severity, WorldPosition, WorldPositionVector;

import '../level/entity_types.dart';
import '../level/level_issue.dart';
import '../level/level_rule.dart';
import '../nav/navmesh/navmesh.dart';
import '../nav/navmesh/navmesh_config.dart';

/// A level whose exit no walk from the player's start reaches is refused:
/// the navigation mesh is baked, and a route asked of it from the start to
/// each exit until one arrives.
///
/// **On the mesh a monster walks, not on a guess.** A level can have every
/// room joined in its document and still be closed — a doorway a step too
/// high, a corridor a hand narrower than a body — and the bake is what
/// knows. It is the rule a generator holds its levels to before handing one
/// over, and one a game whose levels are hand-built can add to its own.
///
/// Says nothing of a level with no start or no exit: those are other rules'
/// to say ([ExactlyOne], [AtLeastOne]).
final class ExitReachable extends LevelRule {
  /// A rule baking its mesh for the body [settings] describes, the default
  /// settings when not given.
  const ExitReachable({this.settings = const NavMeshSettings()});

  /// What the mesh is baked as: the body that has to make the walk.
  final NavMeshSettings settings;

  @override
  void check(LevelCheck check) {
    final level = check.level;
    final out = check.out;
    final starts = level.ofType(EntityTypes.playerSpawn);
    final exits = level.ofType(EntityTypes.exit);
    if (starts.isEmpty || exits.isEmpty) return;
    final mesh = NavMesh.bakeLevel(level, settings: settings);
    // The mesh is baked in the level's float32 frame, relative to the world
    // origin.
    final from = starts.first.position.toVector3Relative(WorldPosition.origin);
    for (final exit in exits) {
      final route = mesh.route(
        from,
        exit.position.toVector3Relative(WorldPosition.origin),
      );
      if (route != null && route.complete) return;
    }
    out.add(
      LevelIssue(
        Severity.error,
        'no walk from the player\'s start reaches '
        '${exits.length == 1 ? 'the exit' : 'any of the ${exits.length} exits'}'
        ', so the level cannot be finished',
        where: 'navigation',
      ),
    );
  }
}
