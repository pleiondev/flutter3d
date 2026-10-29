/// Where the window's eye stands: behind the car, or turned round the falls
/// where the river drops off the plateau into the lagoon, to watch the
/// water fall as a sheet, throw its spray and push its rings over the
/// lagoon.
///
/// **The window's, never the run's.** The eye is not input: a run recorded
/// from the falls replays from behind the car, byte for byte, and the step
/// reads no more of it than the distance the ripples fade with.
library;

import 'package:flutter3d/flutter3d.dart' show Vector3;
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show Portable;

import 'terrain.dart';

/// What the eye follows.
enum HollowEye {
  /// Behind the car, turned with it.
  car,

  /// Round the falls, turned by the pointer alone.
  falls;

  /// The other one: what V switches to.
  HollowEye get next => switch (this) {
    car => falls,
    falls => car,
  };

  /// Where the eye starts looking from when it is switched to: round by
  /// `yaw`, up by `pitch`, `distance` metres off what it looks at.
  ({double yaw, double pitch, double distance}) get start => switch (this) {
    car => (yaw: 0.0, pitch: 0.35, distance: 10.0),
    falls => (yaw: 0.35, pitch: 0.4, distance: 22.0),
  };
}

/// What the falls view turns round: halfway down the cliff where the river
/// goes over it.
Vector3 get fallsTarget {
  final x = riverX(cliffTop);
  final lip = groundAt(x, cliffTop - 0.5);
  final foot = groundAt(x, cliffFoot + 1.0);
  return Vector3(x, 0.5 * (lip + foot), 0.5 * (cliffTop + cliffFoot));
}

/// The eye round [target], [yaw] round from the lagoon's side and [pitch]
/// up, [distance] off; lifted to stand a metre and a half over the ground
/// where a slope comes between.
Vector3 orbitEye(
  Vector3 target, {
  required double yaw,
  required double pitch,
  required double distance,
}) {
  final eye =
      target +
      Vector3(
            Portable.sin(yaw) * Portable.cos(pitch),
            Portable.sin(pitch),
            Portable.cos(yaw) * Portable.cos(pitch),
          ) *
          distance;
  final ground = groundAt(
    eye.x.clamp(0.0, hollowSize),
    eye.z.clamp(0.0, hollowSize),
  );
  if (eye.y < ground + 1.5) eye.y = ground + 1.5;
  return eye;
}
