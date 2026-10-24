/// A ray cast against the real world: where the floor, a table or a wall
/// the runtime has found is along it.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart' show RigidPose;
import 'package:vector_math/vector_math.dart' show Vector3;

import 'xr_anchor.dart';
import 'xr_session.dart';

/// What a ray cast against the real world is asked to be: from [origin]
/// along [direction], in [space].
///
/// **The viewer's space by default**, a ray from between the eyes straight
/// ahead: the reticle of a phone's AR, where a product is placed on the
/// floor it points at. A tap on the screen is the same ray turned through
/// the tapped point; a controller's is a ray in its aim's space, stated
/// in the session's.
///
/// **One object, so a minor can ask for more** (the kinds of surface a ray
/// may stop at, a ray that follows an input source every frame) without
/// breaking a session written against this one.
final class XrHitTestRequest {
  /// A ray from [origin] (the space's own origin when null) along
  /// [direction] (−z, ahead, when null), in [space]. Throws an
  /// [ArgumentError] for a direction of no length.
  XrHitTestRequest({
    this.space = XrSpace.viewer,
    Vector3? origin,
    Vector3? direction,
  }) : _origin = origin?.clone() ?? Vector3.zero(),
       _direction = _unit(direction ?? Vector3(0.0, 0.0, -1.0));

  static Vector3 _unit(Vector3 direction) {
    final length = direction.length;
    if (length == 0 || length.isNaN) {
      throw ArgumentError.value(direction, 'direction', 'has no length');
    }
    return direction / length;
  }

  /// The space [origin] and [direction] are in.
  final XrSpace space;

  final Vector3 _origin;
  final Vector3 _direction;

  /// Where the ray starts, meters in [space]; a copy.
  Vector3 get origin => _origin.clone();

  /// Which way it goes, a unit vector in [space]; a copy.
  Vector3 get direction => _direction.clone();

  @override
  String toString() => 'XrHitTestRequest($space, $_origin, $_direction)';
}

/// Where a ray met the real world.
///
/// **The pose is the surface's.** Its position is the point hit and its +y
/// the surface's normal there, as WebXR, ARCore and ARKit all state a hit;
/// an object placed at [pose] stands on the surface. [anchor] asks for that
/// point to be kept as the runtime learns the room.
final class XrHit {
  /// A hit at [pose] in [space].
  const XrHit({
    required this.pose,
    required this.space,
    this.distance,
    this.planeId,
  });

  /// The point hit, turned so +y is the surface's normal.
  final RigidPose pose;

  /// The space [pose] is in: the session's, as its frames are.
  final XrSpace space;

  /// Metres along the ray to the point, where the runtime says; null where
  /// it gives the point alone (WebXR orders its answers nearest first and
  /// states no distance).
  final double? distance;

  /// The id of the plane hit (`XrPlane.id`), where the runtime says which.
  final String? planeId;

  /// What an anchor at this point is asked to be ([XrSession.placeAnchor]).
  XrAnchorRequest get anchor => XrAnchorRequest(pose: pose, space: space);

  @override
  String toString() => 'XrHit($pose in $space)';
}
