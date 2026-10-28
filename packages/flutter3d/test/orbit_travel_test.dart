/// An orbit that flies to a point and stays inside the angles it is given.
///
///     flutter test test/orbit_travel_test.dart
///
/// `animateTo` used to turn the view only, so a fly-to-this-part button moved
/// the target and the distance in a jump of its own beside an eased turn.
/// And the pitch limit was a private constant: a product viewer that must
/// not show the underside of a car had no way to say so.
///
/// Mutation: drop the clamp from `rotate` and the pitch climbs past 0.3;
/// drop the target from `update` and the halfway target stays at the origin.
library;

import 'package:flutter3d_core/src/engine/scene/scene_graph.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  group('animateTo with a target and a distance', () {
    test('travels on the ease and arrives exactly', () {
      final orbit = OrbitController(SceneNode(), distance: 3.0);
      orbit.animateTo(
        target: Vector3(1.0, 0.0, 0.0),
        distance: 5.0,
        seconds: 1.0,
      );
      expect(orbit.isTurning, isTrue);

      orbit.update(0.25);
      // Smoothstep at a quarter: 0.15625 of the way.
      expect(orbit.target.x, closeTo(0.15625, 1e-9));
      expect(orbit.distance, closeTo(3.0 + 2.0 * 0.15625, 1e-9));

      orbit.update(0.25);
      expect(orbit.target.x, closeTo(0.5, 1e-9));
      expect(orbit.distance, closeTo(4.0, 1e-9));

      orbit.update(0.5);
      expect(orbit.isTurning, isFalse);
      expect(orbit.target, Vector3(1.0, 0.0, 0.0));
      expect(orbit.distance, 5.0);
      final offset = orbit.node.readScenePosition() - orbit.target;
      expect(offset.length, closeTo(5.0, 1e-5));
    });

    test('keeps the orthographic height in step with the distance', () {
      final orbit = OrbitController(SceneNode(), distance: 2.0);
      final height = orbit.orthoHeight;
      orbit.animateTo(distance: 4.0, seconds: 0.0);
      expect(orbit.orthoHeight, closeTo(height * 2.0, 1e-9));
    });

    test('a distance past maxDistance lands at maxDistance', () {
      final orbit = OrbitController(SceneNode(), maxDistance: 10.0);
      orbit.animateTo(distance: 50.0, seconds: 1.0);
      orbit.update(1.0);
      expect(orbit.distance, 10.0);
    });

    test('a pan cancels the target\'s travel, not the turn', () {
      final orbit = OrbitController(SceneNode());
      orbit.animateTo(yaw: 1.0, target: Vector3(4.0, 0.0, 0.0), seconds: 1.0);
      orbit.pan(0.0, 0.0);
      orbit.update(1.0);
      expect(orbit.yaw, closeTo(1.0, 1e-9));
      expect(orbit.target.x, 0.0);
    });
  });

  group('limits on pitch and yaw', () {
    test('rotate stops at maxPitch', () {
      final orbit = OrbitController(SceneNode(), pitch: 0.0)..maxPitch = 0.3;
      orbit.rotate(0.0, 1.0 / orbit.rotateSensitivity);
      expect(orbit.pitch, 0.3);
    });

    test('animateTo lands on the yaw limit', () {
      final orbit = OrbitController(SceneNode(), minYaw: -0.5, maxYaw: 0.5);
      orbit.animateTo(yaw: 2.0, seconds: 1.0);
      orbit.update(0.5);
      expect(orbit.yaw, lessThanOrEqualTo(0.5));
      orbit.update(0.5);
      expect(orbit.yaw, 0.5);
    });

    test('rotate stops at the yaw limits', () {
      final orbit = OrbitController(SceneNode(), minYaw: -0.5, maxYaw: 0.5);
      orbit.rotate(1e6, 0.0);
      expect(orbit.yaw, -0.5);
      orbit.rotate(-1e6, 0.0);
      expect(orbit.yaw, 0.5);
    });

    test('frameBounds brings an angle outside the limits back in', () {
      final orbit = OrbitController(SceneNode(), pitch: 1.0)..maxPitch = 0.2;
      orbit.frameBounds(Aabb3.minMax(Vector3.all(-1.0), Vector3.all(1.0)));
      expect(orbit.pitch, 0.2);
    });

    test('with no yaw limits a turn still takes the short way round', () {
      final orbit = OrbitController(SceneNode(), yaw: 3.0);
      orbit.animateTo(yaw: -3.0, seconds: 1.0);
      orbit.update(1.0);
      expect(orbit.yaw, closeTo(3.0 + (2 * 3.141592653589793 - 6.0), 1e-9));
    });
  });
  group('a pose', () {
    test('is where the orbit stands, as a value of its own', () {
      // Mutation: hand out the orbit's own target vector, and a turn after
      // the read moves the pose the caller kept.
      final orbit = OrbitController(
        SceneNode(),
        target: Vector3(1.0, 2.0, 3.0),
        distance: 4.0,
        yaw: 0.5,
        pitch: 0.25,
      );
      final pose = orbit.pose;
      expect(
        pose,
        OrbitPose(
          target: Vector3(1.0, 2.0, 3.0),
          distance: 4.0,
          yaw: 0.5,
          pitch: 0.25,
        ),
      );
      orbit.target.x = 9.0;
      orbit.animateTo(yaw: 1.0, seconds: 0.0);
      expect(pose.target.x, 1.0);
      expect(pose.yaw, 0.5);
      pose.target.y = 7.0;
      expect(pose.target.y, 2.0, reason: 'each read is a copy');
      expect(pose.copyWith(distance: 6.0).distance, 6.0);
      expect(pose.copyWith(distance: 6.0).target, Vector3(1.0, 2.0, 3.0));
    });
  });
}
