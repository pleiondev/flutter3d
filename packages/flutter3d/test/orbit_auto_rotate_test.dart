/// An orbit that turns by itself, the turntable a product page idles on.
///
///     flutter test test/orbit_auto_rotate_test.dart
///
/// Mutation: leave `_autoRotate` out of `update` and the yaw never moves;
/// clamp without flipping the sign and the sweep sticks at the limit.
library;

import 'package:flutter3d_core/src/engine/scene/scene_graph.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nought holds the view still, and is the default', () {
    final orbit = OrbitController(SceneNode(), yaw: 0.2);
    expect(orbit.autoRotateSpeed, 0.0);
    expect(orbit.isMoving, isFalse);
    orbit.update(1.0);
    expect(orbit.yaw, 0.2);
  });

  test('turns the yaw by the speed times the seconds, and moves the node', () {
    final node = SceneNode();
    final orbit = OrbitController(node, distance: 2.0, pitch: 0.0)
      ..autoRotateSpeed = 0.5;
    expect(orbit.isMoving, isTrue);
    final before = node.readPosition();
    orbit.update(0.5);
    expect(orbit.yaw, closeTo(0.25, 1e-12));
    expect(node.readPosition().distanceTo(before), greaterThan(0.1));
  });

  test('waits while a fly-to plays, and resumes when it has landed', () {
    final orbit = OrbitController(SceneNode(), yaw: 0.0)
      ..autoRotateSpeed = 1.0
      ..animateTo(yaw: 0.5, seconds: 0.5);
    orbit.update(0.25);
    orbit.update(0.25);
    expect(orbit.yaw, closeTo(0.5, 1e-12), reason: 'the turn alone');
    orbit.update(0.1);
    expect(orbit.yaw, closeTo(0.6, 1e-12));
  });

  test('swings back at a yaw limit rather than sticking there', () {
    final orbit = OrbitController(
      SceneNode(),
      yaw: 0.0,
      minYaw: -0.3,
      maxYaw: 0.3,
    )..autoRotateSpeed = 1.0;
    orbit.update(0.5);
    expect(orbit.yaw, 0.3);
    expect(orbit.autoRotateSpeed, -1.0);
    orbit.update(0.2);
    expect(orbit.yaw, closeTo(0.1, 1e-12));
  });
}
