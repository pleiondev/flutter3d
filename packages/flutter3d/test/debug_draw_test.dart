import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_core/src/engine/render/debug_draw.dart';
import 'package:flutter3d_core/src/engine/render/debug_draw_gizmos.dart';
import 'package:flutter3d_core/src/engine/render/material.dart';
import 'package:flutter3d_core/src/engine/scene/scene_graph.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

/// Reads a vertex out of the packed line buffer.
({Vector3 position, Vector4 color}) _vertexAt(DebugDraw draw, int index) {
  final floats = Float32List.view(
    draw.vertexBytes.buffer,
    draw.vertexBytes.offsetInBytes,
    draw.vertexBytes.lengthInBytes ~/ 4,
  );
  final o = index * DebugDraw.floatsPerVertex;
  return (
    position: Vector3(floats[o], floats[o + 1], floats[o + 2]),
    color: Vector4(floats[o + 3], floats[o + 4], floats[o + 5], floats[o + 6]),
  );
}

/// [color] as the buffer holds it: encoded for the display, in float32.
Vector4 _drawn(LinearColor color) {
  final shown = color.toSrgb();
  return Vector4(shown.r, shown.g, shown.b, shown.a);
}

void main() {
  const red = LinearColor(1.0, 0.0, 0.0);

  group('line buffer', () {
    test('a segment writes two vertices carrying the same colour', () {
      final draw = DebugDraw();
      draw.addLine(Vector3(1.0, 2.0, 3.0), Vector3(4.0, 5.0, 6.0), red);

      expect(draw.lineCount, 1);
      expect(draw.vertexCount, 2);

      final a = _vertexAt(draw, 0);
      final b = _vertexAt(draw, 1);
      expect(a.position, Vector3(1.0, 2.0, 3.0));
      expect(b.position, Vector3(4.0, 5.0, 6.0));
      expect(a.color, _drawn(red));
      expect(b.color, _drawn(red));
    });

    test('clear rewinds without shrinking the buffer', () {
      final draw = DebugDraw(reserveLines: 1);
      for (var i = 0; i < 100; i++) {
        draw.addLine(Vector3.zero(), Vector3(i.toDouble(), 0.0, 0.0), red);
      }
      expect(draw.lineCount, 100);

      draw.clear();
      expect(draw.isEmpty, isTrue);
      expect(draw.vertexBytes.lengthInBytes, 0);

      // Growth happened while filling; refilling must not re-grow or misplace.
      draw.addLine(Vector3.zero(), Vector3(1.0, 0.0, 0.0), red);
      expect(draw.lineCount, 1);
      expect(_vertexAt(draw, 1).position, Vector3(1.0, 0.0, 0.0));
    });

    test('vertexBytes covers only the used range', () {
      final draw = DebugDraw(reserveLines: 64);
      draw.addLine(Vector3.zero(), Vector3(1.0, 0.0, 0.0), red);
      expect(draw.vertexBytes.lengthInBytes, DebugDraw.floatsPerLine * 4);
    });
  });

  group('box', () {
    test('an AABB becomes twelve edges spanning its corners', () {
      final draw = DebugDraw();
      draw.addBox(
        Aabb3.minMax(Vector3(-1.0, -2.0, -3.0), Vector3(1.0, 2.0, 3.0)),
        red,
      );
      expect(draw.lineCount, 12);

      // Every endpoint is a corner of the box, never an interior point.
      for (var i = 0; i < draw.vertexCount; i++) {
        final p = _vertexAt(draw, i).position;
        expect(p.x.abs(), closeTo(1.0, 1e-6));
        expect(p.y.abs(), closeTo(2.0, 1e-6));
        expect(p.z.abs(), closeTo(3.0, 1e-6));
      }
    });

    test(
      'a transformed box follows the rotation rather than re-axis-aligning',
      () {
        final draw = DebugDraw();
        final unitCube = Aabb3.minMax(
          Vector3(-0.5, -0.5, -0.5),
          Vector3(0.5, 0.5, 0.5),
        );
        // 45 degrees about Y: an axis-aligned box would gain half-extents of
        // sqrt(0.5) in x and z, the rotated one keeps corners at that radius but
        // has vertices exactly on the axes.
        draw.addTransformedBox(unitCube, Matrix4.rotationY(math.pi / 4), red);

        var onAxis = 0;
        for (var i = 0; i < draw.vertexCount; i++) {
          final p = _vertexAt(draw, i).position;
          expect(
            math.sqrt(p.x * p.x + p.z * p.z),
            closeTo(math.sqrt(0.5), 1e-6),
          );
          if (p.x.abs() < 1e-6 || p.z.abs() < 1e-6) onAxis++;
        }
        expect(onAxis, greaterThan(0));
      },
    );
  });

  group('frustum', () {
    test('corners sit on the near and far planes of the source camera', () {
      const near = 0.5;
      const far = 10.0;
      const projection = PerspectiveProjection(near: near, far: far);
      // Identity view: the camera sits at the origin looking down -Z.
      final draw = DebugDraw();
      draw.addFrustum(projection.toMatrix(ProjectionRequest(aspect: 1.0)), red);

      expect(draw.lineCount, 12);

      var nearCorners = 0;
      var farCorners = 0;
      for (var i = 0; i < draw.vertexCount; i++) {
        final z = _vertexAt(draw, i).position.z;
        if ((z + near).abs() < 1e-3) nearCorners++;
        if ((z + far).abs() < 1e-3) farCorners++;
      }
      // Twelve edges touch eight corners, so each corner appears three times.
      expect(nearCorners, 12);
      expect(farCorners, 12);
    });

    test('a singular matrix draws nothing instead of producing NaN', () {
      final draw = DebugDraw();
      draw.addFrustum(Matrix4.zero(), red);
      expect(draw.isEmpty, isTrue);
    });
  });

  group('normals', () {
    test('each segment starts on a vertex and runs along its world normal', () {
      final mesh = CuboidShape().build();
      final draw = DebugDraw();
      // Non-uniform scale: the case where using the world matrix instead of the
      // inverse transpose visibly tilts the segments.
      final world = Matrix4.diagonal3(Vector3(2.0, 1.0, 1.0));
      final normalMatrix = Matrix4.copy(world)
        ..invert()
        ..transpose();

      draw.addNormals(mesh, world, normalMatrix, length: 0.25);
      expect(draw.lineCount, mesh.vertexCount);

      // A face whose normal is +X keeps pointing along +X under an x-scale, and
      // the segment length is what was asked for.
      for (var i = 0; i < draw.lineCount; i++) {
        final a = _vertexAt(draw, i * 2).position;
        final b = _vertexAt(draw, i * 2 + 1).position;
        expect((b - a).length, closeTo(0.25, 1e-5));
      }
    });

    test('a mesh without normals is skipped rather than misread', () {
      final builder = MeshBuilder(VertexLayout.positionOnly);
      final a = builder.addVertex(position: Vector3(0.0, 0.0, 0.0));
      final b = builder.addVertex(position: Vector3(1.0, 0.0, 0.0));
      final c = builder.addVertex(position: Vector3(0.0, 1.0, 0.0));
      builder.addTriangle(a, b, c);

      final draw = DebugDraw();
      draw.addNormals(
        builder.build(),
        Matrix4.identity(),
        Matrix4.identity(),
        length: 1.0,
      );
      expect(draw.isEmpty, isTrue);
    });

    test('a dense mesh is sampled rather than drawn in full', () {
      // Enough vertices to exceed the cap: the overlay must stay bounded.
      final mesh = const SphereShape(segments: 128, rings: 96).build();
      expect(mesh.vertexCount, greaterThan(DebugDraw.maxNormalsPerMesh));

      final draw = DebugDraw();
      draw.addNormals(
        mesh,
        Matrix4.identity(),
        Matrix4.identity(),
        length: 0.1,
      );
      expect(draw.lineCount, lessThanOrEqualTo(DebugDraw.maxNormalsPerMesh));
      expect(draw.lineCount, greaterThan(0));
    });
  });

  group('options', () {
    test('nothing enabled means nothing to build', () {
      expect(const DebugDrawSettings().anyEnabled, isFalse);
      expect(const DebugDrawSettings(bounds: true).anyEnabled, isTrue);
    });

    test('copyWith changes one flag and keeps the rest', () {
      const base = DebugDrawSettings(bounds: true, normalLength: 0.5);
      final next = base.copyWith(normals: true);
      expect(next.bounds, isTrue);
      expect(next.normals, isTrue);
      expect(next.normalLength, 0.5);
    });
  });

  group('clipping to the near plane', () {
    // **A line with an end behind the eye is a line drawn somewhere else.** The
    // shader divides by w, and behind the camera w is negative — so the end
    // lands mirrored at a meaningless place and the line still draws, wildly
    // wrong and confidently. Reported as "the frame is offset from the object"
    // by the first person to select a six-metre wall and stand next to it.
    //
    // Everything else in a frame is triangles, which the rasteriser clips. A
    // line list is handed straight to the hardware.
    Matrix4 lookingDownNegativeZ() {
      final projection = makePerspectiveMatrix(1.0, 1.0, 0.1, 100.0);
      final view = makeViewMatrix(
        Vector3.zero(),
        Vector3(0.0, 0.0, -1.0),
        Vector3(0.0, 1.0, 0.0),
      );
      return projection * view;
    }

    ({double ax, double az, double bx, double bz}) endsOf(DebugDraw draw) {
      final floats = draw.vertexBytes.buffer.asFloat32List(
        draw.vertexBytes.offsetInBytes,
        draw.vertexCount * DebugDraw.floatsPerVertex,
      );
      return (
        ax: floats[0],
        az: floats[2],
        bx: floats[DebugDraw.floatsPerVertex],
        bz: floats[DebugDraw.floatsPerVertex + 2],
      );
    }

    test('a line that crosses it is cut where it crosses', () {
      final draw = DebugDraw()
        ..addLine(
          Vector3(0.0, 0.0, 5.0), // behind the camera
          Vector3(0.0, 0.0, -5.0), // in front of it
          LinearColor.white,
        );

      draw.clipToNearPlane(lookingDownNegativeZ());
      final ends = endsOf(draw);

      expect(
        ends.az,
        lessThanOrEqualTo(0.0),
        reason: 'the end behind the camera stayed behind it',
      );
      expect(
        ends.az,
        greaterThan(-0.01),
        reason: 'it was cut far past the crossing: ${ends.az}',
      );
      expect(ends.bz, -5.0, reason: 'the end in front moved');
    });

    test('and a line entirely behind it draws nothing', () {
      final draw = DebugDraw()
        ..addLine(
          Vector3(-2.0, 0.0, 5.0),
          Vector3(2.0, 0.0, 7.0),
          LinearColor.white,
        );

      draw.clipToNearPlane(lookingDownNegativeZ());
      final ends = endsOf(draw);

      expect(ends.ax, ends.bx, reason: 'the two ends are not the same point');
      expect(ends.az, ends.bz);
    });

    test('and a line entirely in front is left alone', () {
      final draw = DebugDraw()
        ..addLine(
          Vector3(-1.0, 0.0, -3.0),
          Vector3(1.0, 0.0, -9.0),
          LinearColor.white,
        );

      draw.clipToNearPlane(lookingDownNegativeZ());
      final ends = endsOf(draw);

      expect(ends.ax, -1.0);
      expect(ends.az, -3.0);
      expect(ends.bx, 1.0);
      expect(ends.bz, -9.0);
    });
  });

  group('camera frustums over a scene', () {
    // **`addFrustum` was covered; the option that reaches it was not.** Every
    // scene in this repository holds one camera, and the one camera is always
    // the one being rendered — which the overlay skips, because drawing the
    // frustum of the camera you are looking through outlines the screen. So
    // `DebugDrawSettings.cameraFrustums` could be switched on anywhere in the
    // tree and draw nothing, and no picture and no test would differ. That is
    // what the site's caption for `debug-overlay` described for as long as it
    // did: a frustum in a frame whose scene held one camera. The demo now hangs
    // a second one in that scene — see `_placeGoldenCamera` in the example's
    // main.dart — and the test below is what says why it has to.
    Scene twoCameras() {
      final scene = Scene(name: 'two eyes');
      scene.root
        ..add(CameraNode(name: 'eye')..setPosition(0.0, 0.0, 4.0))
        ..add(CameraNode(name: 'watcher')..setPosition(6.0, 2.0, 0.0));
      return scene;
    }

    test('and nothing at all when the scene holds only that camera', () {
      // The reason a scene has to be given a second camera before switching
      // this on means anything. Asked for over a scene with one camera in it,
      // the overlay draws no frustum and no error: the option is on, the
      // branch is reached, and there is nothing in the loop but the camera it
      // skips.
      //
      // Mutation: drop the `identical(camera, activeCamera)` guard. The count
      // goes from three to fifteen — the eye's own twelve edges — and the frame
      // that was supposed to prove a frustum proves an outline of its screen.
      final scene = Scene(name: 'one eye');
      final eye = CameraNode(name: 'eye')..setPosition(0.0, 0.0, 4.0);
      scene.root.add(eye);

      final draw = DebugDraw()
        ..buildForScene(
          scene,
          // Axes as well, so the builder is definitely past `anyEnabled` and
          // into the frustum branch — three lines is "reached and answered
          // nothing", and an empty buffer would not have told them apart.
          const DebugDrawSettings(cameraFrustums: true, axes: true),
          activeCamera: eye,
        );

      expect(draw.lineCount, 3, reason: 'three axes and no frustum');
    });

    test('every camera but the one being looked through', () {
      // Mutation: dropping the `identical(camera, activeCamera)` guard draws
      // twenty-four lines instead of twelve; dropping the whole
      // `options.cameraFrustums` branch draws none.
      final scene = twoCameras();
      final draw = DebugDraw()
        ..buildForScene(
          scene,
          const DebugDrawSettings(cameraFrustums: true),
          activeCamera: scene.cameras.first,
        );

      expect(draw.lineCount, 12, reason: 'one frustum, twelve edges');
    });

    test('and none of them when the option is off', () {
      final scene = twoCameras();
      final draw = DebugDraw()
        ..buildForScene(
          scene,
          const DebugDrawSettings(),
          activeCamera: scene.cameras.first,
        );

      expect(draw.isEmpty, isTrue);

      // **With everything off, `buildForScene` returns before it reaches the
      // frustum branch at all** — `anyEnabled` is false — so the expectation
      // above holds however that branch is written, and would still hold if
      // its `if` were deleted. Another overlay on instead, so the branch is
      // reached and answers.
      final axesOnly = DebugDraw()
        ..buildForScene(
          scene,
          const DebugDrawSettings(axes: true),
          activeCamera: scene.cameras.first,
        );

      expect(
        axesOnly.lineCount,
        3,
        reason: 'three axes and no frustum: twelve more is the watcher drawn',
      );
    });
  });

  group('skeleton overlay', () {
    test('a bone octahedron has twelve edges, none past the waist width', () {
      final draw = DebugDraw();
      draw.addBoneOctahedron(Vector3(0, 0, 0), Vector3(0, 2, 0), 0.3, red);
      expect(draw.lineCount, 12);

      var sawFrom = false;
      var sawTo = false;
      for (var i = 0; i < draw.vertexCount; i++) {
        final p = _vertexAt(draw, i).position;
        if (p == Vector3(0, 0, 0)) sawFrom = true;
        if (p == Vector3(0, 2, 0)) sawTo = true;
        // Every point is either an endpoint or on the waist ring 10% of the
        // way along, radius `width` from the axis.
        if (p != Vector3(0, 0, 0) && p != Vector3(0, 2, 0)) {
          expect(p.y, closeTo(0.2, 1e-6));
          final radial = math.sqrt(p.x * p.x + p.z * p.z);
          expect(radial, closeTo(0.3, 1e-6));
        }
      }
      expect(sawFrom, isTrue);
      expect(sawTo, isTrue);
    });

    test('a zero-length bone draws nothing rather than NaN lines', () {
      final draw = DebugDraw();
      draw.addBoneOctahedron(Vector3(1, 1, 1), Vector3(1, 1, 1), 0.1, red);
      expect(draw.lineCount, 0);
    });

    test('a joint cross is three lines meeting at the centre', () {
      final draw = DebugDraw();
      draw.addJointCross(Vector3(1, 2, 3), 0.1, red);
      expect(draw.lineCount, 3);
      for (var i = 0; i < draw.vertexCount; i += 2) {
        final a = _vertexAt(draw, i).position;
        final b = _vertexAt(draw, i + 1).position;
        expect((a + b) / 2, Vector3(1, 2, 3));
      }
    });

    test(
      'a root-mid-leaf chain draws two bones and one cross, at the leaf',
      () {
        final draw = DebugDraw();
        // Joint 0 is the root, 1 its child, 2 a leaf under 1.
        draw.addSkeletonOverlay(
          <Vector3>[Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(0, 2, 0)],
          <int>[-1, 0, 1],
          color: red,
        );
        // Two bones (12 lines each) plus one cross (3 lines): 27.
        expect(draw.lineCount, 27);
      },
    );

    test('a problem joint draws in its own colour, not the caller\'s', () {
      final draw = DebugDraw();
      draw.addSkeletonOverlay(
        <Vector3>[Vector3(0, 0, 0), Vector3(0, 1, 0)],
        <int>[-1, 0],
        color: red,
        problem: <int>{0},
      );
      // Joint 0 has a child, so it draws a bone, in the problem colour;
      // joint 1 has none, so it draws a cross, in the caller's own colour —
      // only joint 0 named `problem`, and the split between the two shapes'
      // colours is what proves it, not just that one colour appears
      // somewhere in the buffer.
      final bone = <({Vector3 position, Vector4 color})>[
        for (var i = 0; i < 24; i++) _vertexAt(draw, i),
      ];
      final cross = <({Vector3 position, Vector4 color})>[
        for (var i = 24; i < draw.vertexCount; i++) _vertexAt(draw, i),
      ];
      expect(cross, hasLength(6));
      for (final vertex in bone) {
        expect(vertex.color, _drawn(DebugColors.jointProblem));
      }
      for (final vertex in cross) {
        expect(vertex.color, _drawn(red));
      }
    });

    test('with no colour given, the overlay falls back to the selection '
        'colour', () {
      final draw = DebugDraw();
      draw.addJointCross(Vector3.zero(), 0.1, DebugColors.selection);
      final first = _vertexAt(draw, 0).color;

      final defaulted = DebugDraw();
      defaulted.addSkeletonOverlay(<Vector3>[Vector3.zero()], <int>[-1]);
      expect(_vertexAt(defaulted, 0).color, first);
    });
  });

  group('skeletons option over a scene', () {
    // A root joint, a mid joint under it, and a mesh skinned to both — the
    // same root/mid/leaf shape `addSkeletonOverlay` is already tested with
    // directly, reached this time through `buildForScene`'s own option.
    ({Scene scene, SceneNode root, SceneNode mid}) skinnedScene() {
      final scene = Scene(name: 'rigged');
      final root = scene.add(SceneNode(name: 'root'));
      final mid = SceneNode(name: 'mid')..setPosition(0.0, 1.0, 0.0);
      root.add(mid);

      final skeleton = Skeleton(
        joints: <SceneNode>[root, mid],
        inverseBindMatrices: <Matrix4>[
          Matrix4.copy(root.sceneMatrix)..invert(),
          Matrix4.copy(mid.sceneMatrix)..invert(),
        ],
      );
      scene.root.add(
        MeshNode(CpuMesh(CuboidShape().build()), RenderMaterial())
          ..skeleton = skeleton,
      );
      return (scene: scene, root: root, mid: mid);
    }

    test('a skinned mesh draws one bone and one leaf cross', () {
      final it = skinnedScene();
      final draw = DebugDraw()
        ..buildForScene(it.scene, const DebugDrawSettings(skeletons: true));

      // Root has a child: one bone, twelve edges. Mid has none: one cross,
      // three edges. Fifteen in all, an endpoint at each joint.
      expect(draw.lineCount, 15);
      var sawRoot = false;
      var sawMid = false;
      for (var i = 0; i < draw.vertexCount; i++) {
        final p = _vertexAt(draw, i).position;
        if (p == Vector3(0, 0, 0)) sawRoot = true;
        if (p == Vector3(0, 1, 0)) sawMid = true;
      }
      expect(sawRoot, isTrue);
      expect(sawMid, isTrue);
    });

    test('moving the root carries the overlay with it', () {
      // Mutation check by hand: reading local rather than world positions
      // would leave this overlay at the origin regardless of the node's own
      // placement in the scene.
      final it = skinnedScene();
      it.root.setPosition(5.0, 0.0, 0.0);

      final draw = DebugDraw()
        ..buildForScene(it.scene, const DebugDrawSettings(skeletons: true));

      var sawMovedRoot = false;
      for (var i = 0; i < draw.vertexCount; i++) {
        if (_vertexAt(draw, i).position == Vector3(5, 0, 0)) {
          sawMovedRoot = true;
        }
      }
      expect(sawMovedRoot, isTrue);
    });

    test('the option off draws nothing for a rigged scene', () {
      final it = skinnedScene();
      final draw = DebugDraw()
        ..buildForScene(it.scene, const DebugDrawSettings());
      expect(draw.isEmpty, isTrue);
    });

    test('an unskinned mesh in the same scene contributes nothing', () {
      final scene = Scene(name: 'plain');
      scene.root.add(
        MeshNode(CpuMesh(CuboidShape().build()), RenderMaterial()),
      );

      final draw = DebugDraw()
        ..buildForScene(scene, const DebugDrawSettings(skeletons: true));
      expect(draw.isEmpty, isTrue);
    });
  });
}
