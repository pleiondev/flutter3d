/// `ScriptedHeadTracker` behaves as a sensor does: seen only while followed.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_stereo/flutter3d_stereo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('a turn is seen only while the tracker follows the head', () async {
    // Mutation: set the pose in `turnTo` whether following or not — a
    // stopped tracker would still move the view.
    final tracker = ScriptedHeadTracker();
    addTearDown(tracker.dispose);
    final turned = RigidPose(
      position: Vector3.zero(),
      orientation: Quaternion.axisAngle(Vector3(0, 1, 0), 0.5),
    );
    tracker.turnTo(turned);
    expect(tracker.pose.value.orientation, Quaternion.identity());
    await tracker.start();
    tracker.turnTo(turned);
    expect(tracker.isFollowing, isTrue);
    await tracker.stop();
    expect(tracker.pose.value, same(turned));
    expect((tracker.starts, tracker.stops), (1, 1));
  });
}
