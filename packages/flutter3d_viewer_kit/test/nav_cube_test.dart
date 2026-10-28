import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  final cube = NavCube();

  test('there are six faces, twelve edges and eight corners', () {
    expect(NavCubeRegion.all, hasLength(26));
    expect(NavCubeRegion.all.where((r) => r.isFace), hasLength(6));
    expect(NavCubeRegion.all.where((r) => r.isEdge), hasLength(12));
    expect(NavCubeRegion.all.where((r) => r.isCorner), hasLength(8));
    expect(NavCubeRegion(1, 1, 1).label, 'Top Front Right');
    expect(() => NavCubeRegion(0, 0, 0), throwsArgumentError);
  });

  test('looking from the front, the middle is the front face', () {
    expect(cube.hit(0, 0, yaw: 0, pitch: 0), NavCubeRegion(0, 0, 1));
    // The right-hand band of the front face is the front-right edge, and the
    // top-right corner of the face is the corner.
    expect(cube.hit(0.58, 0, yaw: 0, pitch: 0), NavCubeRegion(1, 0, 1));
    expect(cube.hit(0.58, 0.58, yaw: 0, pitch: 0), NavCubeRegion(1, 1, 1));
    expect(cube.hit(0.95, 0.95, yaw: 0, pitch: 0), isNull);
  });

  test('the cube turns with the camera', () {
    // A quarter turn round to the right: the camera looks from +X, so the
    // middle of the cube is its right face, and the screen's right is the
    // back.
    expect(cube.hit(0, 0, yaw: math.pi / 2, pitch: 0), NavCubeRegion(1, 0, 0));
    expect(
      cube.hit(0.58, 0, yaw: math.pi / 2, pitch: 0),
      NavCubeRegion(1, 0, -1),
    );
    // From high above, the middle is the top.
    expect(cube.hit(0, 0, yaw: 0, pitch: 1.4), NavCubeRegion(0, 1, 0));
  });

  test('a region swings an orbit to look from its own direction', () {
    final scene = Scene();
    final camera = scene.add(CameraNode());
    final orbit = OrbitController(camera, distance: 5, yaw: 0.2, pitch: 0.1);
    for (final region in NavCubeRegion.all) {
      region.view(currentYaw: orbit.yaw).applyTo(orbit, seconds: 0);
      final seen = camera.readScenePosition()..normalize();
      if (region.x == 0 && region.z == 0) {
        expect(seen.y.abs(), greaterThan(0.999), reason: region.label);
      } else {
        // Mutation: swap the arguments of the yaw's atan2 and the left and
        // front regions trade places.
        expect(
          seen.distanceTo(region.direction),
          lessThan(1e-3),
          reason: region.label,
        );
      }
    }
  });

  test('straight down keeps the yaw it had', () {
    final view = NavCubeRegion(0, 1, 0).view(currentYaw: 1.25);
    expect(view.yaw, 1.25);
    expect(view.pitch, lessThan(math.pi / 2));
  });

  test('faces come farthest first and the front faces the viewer', () {
    final faces = cube.faces(yaw: 0.3, pitch: 0.4);
    expect(faces, hasLength(6));
    final nearest = faces.last;
    expect(nearest.facing, greaterThan(0));
    for (var i = 1; i < faces.length; i++) {
      expect(faces[i - 1].depth, greaterThanOrEqualTo(faces[i].depth));
    }
    // Looking at it head on, the front face is a square the cube's size.
    final front = cube
        .faces(yaw: 0, pitch: 0)
        .firstWhere((f) => f.region == NavCubeRegion(0, 0, 1));
    expect(front.facing, closeTo(1, 1e-9));
    final xs = front.corners.map((c) => c.x).toList()..sort();
    expect(xs.first, closeTo(-1 / cube.extent, 1e-6));
    expect(xs.last, closeTo(1 / cube.extent, 1e-6));
    expect(front.corners.first, isA<Vector2>());
  });
  test('a face turns a pose the short way and keeps its target', () {
    // Mutation: hand back the face's yaw as it is, and a pose a turn and a
    // half round flies the long way.
    final from = OrbitPose(
      target: Vector3(1.0, 0.0, 2.0),
      distance: 7.0,
      yaw: 2 * math.pi + 0.1,
      pitch: 0.2,
    );
    final to = NavCubeRegion(1, 0, 0).view().poseFrom(from);
    expect(to.yaw, closeTo(2 * math.pi + math.pi / 2, 1e-9));
    expect(to.pitch, closeTo(0.0, 1e-9));
    expect(to.target, Vector3(1.0, 0.0, 2.0));
    expect(to.distance, 7.0);
  });
}
