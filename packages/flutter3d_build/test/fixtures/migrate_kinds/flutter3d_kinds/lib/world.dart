/// A place in the world and its crossings, in a library of their own the
/// way `flutter3d_foundation` holds them: a project that imports only the
/// package's main library cannot see them, so a migration that writes one
/// imports it.
library;

import 'flutter3d_kinds.dart' show Vector3;

/// A place in the world, in doubles.
final class WorldPosition {
  const WorldPosition(this.x, this.y, this.z);
  final double x;
  final double y;
  final double z;
  static const WorldPosition origin = WorldPosition(0, 0, 0);
}

extension WorldPositionVector on WorldPosition {
  Vector3 toVector3Relative(WorldPosition origin) =>
      Vector3(x - origin.x, y - origin.y, z - origin.z);
}

extension Vector3Foundation on Vector3 {
  WorldPosition toWorldPosition() => WorldPosition(x, y, z);
}
