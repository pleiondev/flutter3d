import 'dart:math' as math;

import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_core/src/engine/render/material.dart';
import 'package:flutter3d_core/src/engine/scene/scene_graph.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

MeshNode level(String name) =>
    MeshNode(CpuMesh(CuboidShape().build()), RenderMaterial(), name: name);

({Scene scene, LodGroup group, CameraNode camera}) build({
  double crossFade = LodGroup.defaultCrossFade,
}) {
  final scene = Scene();
  final group = LodGroup(
    name: 'rock',
    crossFade: crossFade,
    levels: <LodLevel>[
      // Finest first, and deliberately declared out of order so the
      // constructor's sort is doing something.
      LodLevel(node: level('medium'), maxScreenFraction: 0.2),
      LodLevel(node: level('high'), maxScreenFraction: 1.0),
      LodLevel(node: level('low'), maxScreenFraction: 0.05),
    ],
  );
  scene.add(group);

  final camera = scene.add(CameraNode(name: 'camera'))
    ..projection = const PerspectiveProjection(fieldOfView: math.pi / 2);
  camera.setPosition(0.0, 0.0, 5.0);
  camera.lookAt(Vector3.zero());

  return (scene: scene, group: group, camera: camera);
}

void main() {
  group('choosing a level', () {
    test('levels are ordered coarsest threshold first', () {
      final (:group, :scene, :camera) = build();
      expect(group.levels.map((l) => l.node.name), <String>[
        'high',
        'medium',
        'low',
      ]);
    });

    test('only one level is ever visible without a cross-fade', () {
      final (:group, :scene, :camera) = build(crossFade: 0.0);
      for (final distance in <double>[1.0, 5.0, 30.0, 300.0]) {
        camera.setPosition(0.0, 0.0, distance);
        group.select(camera);
        expect(
          group.levels.where((l) => l.node.isVisible).length,
          1,
          reason: 'more than one level visible at distance $distance',
        );
      }
    });

    test('a near object gets the finest level', () {
      final (:group, :scene, :camera) = build();
      camera.setPosition(0.0, 0.0, 1.5);
      group.select(camera);
      expect(group.activeNode.name, 'high');
    });

    test('a distant object gets the coarsest', () {
      final (:group, :scene, :camera) = build();
      camera.setPosition(0.0, 0.0, 400.0);
      group.select(camera);
      expect(group.activeNode.name, 'low');
    });

    test('the level only ever coarsens as the camera pulls back', () {
      final (:group, :scene, :camera) = build();
      var previous = -1;
      for (var distance = 1.0; distance < 200.0; distance *= 1.3) {
        camera.setPosition(0.0, 0.0, distance);
        final chosen = group.select(camera);
        expect(
          chosen,
          greaterThanOrEqualTo(previous),
          reason: 'level went finer at distance $distance',
        );
        previous = chosen;
      }
      expect(previous, group.levels.length - 1);
    });

    test('a wider field of view makes the same object smaller on screen', () {
      // The reason the threshold is a screen fraction and not a distance: the
      // same object at the same distance is worth different detail through
      // different lenses.
      final (:group, :scene, :camera) = build();
      camera.setPosition(0.0, 0.0, 6.0);

      final narrow = group.screenFraction(
        camera,
        verticalFieldOfView: math.pi / 8,
      );
      final wide = group.screenFraction(
        camera,
        verticalFieldOfView: math.pi / 2,
      );
      expect(narrow, greaterThan(wide));
    });

    test('an orthographic camera measures against its own height', () {
      final (:group, :scene, :camera) = build();
      camera.projection = const OrthographicProjection(height: 4.0);

      final near = group.screenFraction(camera);
      camera.setPosition(0.0, 0.0, 500.0);
      final far = group.screenFraction(camera);

      // Distance does not change an orthographic object's size, and treating it
      // as if it did is the classic way a LOD misbehaves in a plan view.
      expect(far, closeTo(near, 1e-9));
    });

    test('a camera inside the object sees it filling the frame', () {
      final (:group, :scene, :camera) = build();
      camera.setPosition(0.0, 0.0, 0.0);
      expect(group.screenFraction(camera), 1.0);
      expect(group.select(camera), 0);
    });

    test('an object jittering across a threshold keeps its level', () {
      // Under a 90° lens a bounding sphere of radius r covers r / d of the
      // frame, so the 0.2 threshold between high and medium sits at d = 5r. A
      // camera wobbling a hair either side of that used to swap the mesh every
      // frame.
      final (:group, :scene, :camera) = build();
      final edge = group.levels.first.node.worldBoundsRadius / 0.2;

      camera.setPosition(0.0, 0.0, edge * 1.02);
      expect(group.select(camera), 1, reason: 'just under the threshold');
      for (var frame = 0; frame < 8; frame++) {
        final wobble = frame.isEven ? 0.98 : 1.02;
        camera.setPosition(0.0, 0.0, edge * wobble);
        expect(group.select(camera), 1, reason: 'flipped on frame $frame');
      }

      // A clear step past the band still brings the finer level back, and
      // pulling out again coarsens at the threshold itself.
      camera.setPosition(0.0, 0.0, edge * 0.85);
      expect(group.select(camera), 0);
      camera.setPosition(0.0, 0.0, edge * 0.98);
      expect(group.select(camera), 0, reason: 'held by the band');
      camera.setPosition(0.0, 0.0, edge * 1.02);
      expect(group.select(camera), 1);
    });

    test('a zero band is the hard switch', () {
      final group = LodGroup(
        hysteresis: 0.0,
        levels: <LodLevel>[
          LodLevel(node: level('high'), maxScreenFraction: 1.0),
          LodLevel(node: level('medium'), maxScreenFraction: 0.2),
        ],
      );
      final scene = Scene()..add(group);
      final camera = scene.add(CameraNode())
        ..projection = const PerspectiveProjection(fieldOfView: math.pi / 2);
      final edge = group.levels.first.node.worldBoundsRadius / 0.2;

      camera.setPosition(0.0, 0.0, edge * 1.02);
      expect(group.select(camera), 1);
      camera.setPosition(0.0, 0.0, edge * 0.98);
      expect(group.select(camera), 0);
    });

    test('a negative band is refused', () {
      expect(
        () => LodGroup(
          hysteresis: -0.1,
          levels: <LodLevel>[
            LodLevel(node: level('only'), maxScreenFraction: 1.0),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('the group refuses to be built with no levels', () {
      expect(() => LodGroup(levels: const <LodLevel>[]), throwsArgumentError);
    });
  });

  group('switching by measured error', () {
    // Under a 90° lens and a 1000-pixel viewport a unit at distance `s` from
    // the object's nearest point covers 1000 / (2 s) pixels, so a level
    // wrong by 0.01 is under a pixel from s = 5 out and one wrong by 0.05
    // from s = 25.
    const viewport = 1000.0;

    ({Scene scene, LodGroup group, CameraNode camera}) measured({
      double pixelError = LodGroup.defaultPixelError,
      double lowError = 0.05,
      bool lowMeasured = true,
    }) {
      final scene = Scene();
      final group = LodGroup(
        pixelError: pixelError,
        levels: <LodLevel>[
          LodLevel(node: level('high'), maxScreenFraction: 1.0, error: 0.0),
          LodLevel(node: level('medium'), maxScreenFraction: 0.2, error: 0.01),
          LodLevel(
            node: level('low'),
            maxScreenFraction: 0.05,
            error: lowMeasured ? lowError : null,
          ),
        ],
      );
      scene.add(group);
      final camera = scene.add(CameraNode())
        ..projection = const PerspectiveProjection(fieldOfView: math.pi / 2);
      return (scene: scene, group: group, camera: camera);
    }

    /// Puts [camera] [gap] units from [group]'s nearest point.
    void standOff(CameraNode camera, LodGroup group, double gap) => camera
        .setPosition(0.0, 0.0, group.levels.first.node.worldBoundsRadius + gap);

    test('a perspective view switches where the error reaches a pixel', () {
      final (:group, :scene, :camera) = measured();
      standOff(camera, group, 4.8);
      expect(group.select(camera, viewportHeight: viewport), 0);
      standOff(camera, group, 5.2);
      expect(group.select(camera, viewportHeight: viewport), 1);
      standOff(camera, group, 24.0);
      expect(group.select(camera, viewportHeight: viewport), 1);
      standOff(camera, group, 26.0);
      expect(group.select(camera, viewportHeight: viewport), 2);
      expect(
        group.pixelsPerUnit(camera, viewportHeight: viewport),
        // Positions are single precision.
        closeTo(viewport / (2 * 26.0), 1e-4),
      );
    });

    test('where the screen fraction would already have gone coarse, the '
        'error holds the finer level; without a viewport the fraction '
        'rule is back', () {
      final (:group, :scene, :camera) = measured();
      // The bounding sphere covers well under 5% of the frame here, which
      // alone would pick the coarsest level; the coarsest is 1.25 pixels
      // wrong at this distance, so the error does not.
      standOff(camera, group, 20.0);
      expect(group.screenFraction(camera), lessThan(0.05));
      expect(group.select(camera, viewportHeight: viewport), 1);
      expect(group.select(camera), 2);
    });

    test('a larger viewport keeps a finer level at the same distance', () {
      final (:group, :scene, :camera) = measured();
      standOff(camera, group, 10.0);
      expect(group.select(camera, viewportHeight: viewport), 1);
      expect(group.select(camera, viewportHeight: viewport * 4), 0);
    });

    test('an orthographic view counts pixels by its own height, at any '
        'distance', () {
      final (:group, :scene, :camera) = measured();
      // 1000 pixels over 4 units: 250 a unit, medium 2.5 pixels wrong.
      camera.projection = const OrthographicProjection(height: 4.0);
      for (final gap in <double>[1.0, 100.0, 5000.0]) {
        standOff(camera, group, gap);
        expect(group.select(camera, viewportHeight: viewport), 0);
      }
      // Over 40 units: 25 a unit, medium a quarter of a pixel and low 1.25.
      camera.projection = const OrthographicProjection(height: 40.0);
      for (final gap in <double>[1.0, 100.0, 5000.0]) {
        standOff(camera, group, gap);
        expect(group.select(camera, viewportHeight: viewport), 1);
      }
      expect(
        group.pixelsPerUnit(camera, viewportHeight: viewport),
        closeTo(25.0, 1e-9),
      );
    });

    test('an object jittering across a pixel of error keeps its level', () {
      final (:group, :scene, :camera) = measured();
      standOff(camera, group, 5.1);
      expect(group.select(camera, viewportHeight: viewport), 1);
      for (var frame = 0; frame < 8; frame++) {
        standOff(camera, group, frame.isEven ? 4.9 : 5.1);
        expect(
          group.select(camera, viewportHeight: viewport),
          1,
          reason: 'flipped on frame $frame',
        );
      }
      // A clear step inside the band brings the finer level back, and
      // backing off coarsens at the pixel itself.
      standOff(camera, group, 4.4);
      expect(group.select(camera, viewportHeight: viewport), 0);
      standOff(camera, group, 4.9);
      expect(group.select(camera, viewportHeight: viewport), 0);
      standOff(camera, group, 5.1);
      expect(group.select(camera, viewportHeight: viewport), 1);
    });

    test('a level with no error in the same chain switches by its '
        'fraction', () {
      // The shape a converted chain ending in an impostor has.
      final (:group, :scene, :camera) = measured(lowMeasured: false);
      standOff(camera, group, 20.0);
      expect(group.select(camera, viewportHeight: viewport), 2);
      standOff(camera, group, 10.0);
      expect(group.select(camera, viewportHeight: viewport), 1);
    });

    test('the error scales with the group, and the threshold is '
        'configurable', () {
      final (:group, :scene, :camera) = measured();
      standOff(camera, group, 7.0);
      expect(group.select(camera, viewportHeight: viewport), 1);
      // Twice the size, twice the error in world units: 1.43 pixels.
      group.setScale(2.0, 2.0, 2.0);
      standOff(camera, group, 7.0);
      expect(group.select(camera, viewportHeight: viewport), 0);

      final loose = measured(pixelError: 4.0);
      standOff(loose.camera, loose.group, 7.0);
      expect(loose.group.select(loose.camera, viewportHeight: viewport), 2);
      expect(
        () => LodGroup(
          pixelError: -1.0,
          levels: <LodLevel>[
            LodLevel(node: level('only'), maxScreenFraction: 1.0),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('inside the bounding sphere no measured level is good enough', () {
      final (:group, :scene, :camera) = measured();
      camera.setPosition(0.0, 0.0, 0.0);
      expect(
        group.pixelsPerUnit(camera, viewportHeight: viewport),
        double.infinity,
      );
      expect(group.select(camera, viewportHeight: viewport), 0);
    });
  });

  group('interaction with the rest of the scene', () {
    test('hidden levels are skipped by culling and picking', () {
      // The point of hiding rather than detaching: everything downstream
      // already respects visibility, so nothing else has to learn about LODs.
      final (:group, :scene, :camera) = build();
      camera.setPosition(0.0, 0.0, 400.0);
      group.select(camera);

      final caster = Raycaster()
        ..ray.setFrom(Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, -1.0));
      final hit = caster.intersectScene(scene);

      expect(hit, isNotNull);
      expect(hit!.node!.name, 'low');
    });

    test('every level is still a child of the group', () {
      final (:group, :scene, :camera) = build();
      expect(scene.meshes.length, 3);
      for (final l in group.levels) {
        expect(l.node.parent, same(group));
      }
    });

    test('moving the group moves every level with it', () {
      final (:group, :scene, :camera) = build();
      group.setPosition(10.0, 0.0, 0.0);
      for (final l in group.levels) {
        expect(l.node.readWorldPosition().x, closeTo(10.0, 1e-6));
      }
    });
  });

  group('the scene knows its LOD groups', () {
    test('a group registers itself when it joins a scene', () {
      // Without this nothing can drive selection, which is exactly the state
      // the feature shipped in: written, tested, and never actually run,
      // because select() had no caller and every group sat on its finest level
      // for ever.
      final harness = build();

      expect(harness.scene.lodGroups, contains(harness.group));
    });

    test('and unregisters when it leaves', () {
      final harness = build();
      harness.group.removeFromParent();

      expect(harness.scene.lodGroups, isEmpty);
    });

    test('two groups both appear', () {
      final harness = build();
      final second = LodGroup(
        name: 'barrel',
        levels: <LodLevel>[
          LodLevel(node: level('near'), maxScreenFraction: 1.0),
          LodLevel(node: level('far'), maxScreenFraction: 0.1),
        ],
      );
      harness.scene.add(second);

      expect(harness.scene.lodGroups, hasLength(2));
    });
  });

  group('a group built from materials', () {
    RenderMaterial tinted(double value) => RenderMaterial(
      baseColor: LinearColor.fromSrgb(value, value, value, 1.0),
    );

    test('shares one geometry across every level', () {
      // The whole point: a texture LOD should upload its buffers once however
      // many texture sets it has.
      final mesh = CpuMesh(CuboidShape().build());
      final group = LodGroup.forMaterials(
        mesh: mesh,
        materials: <RenderMaterial>[tinted(1.0), tinted(0.5)],
        maxScreenFractions: <double>[1.0, 0.15],
        name: 'chest',
      );

      expect(group.levels, hasLength(2));
      for (final level in group.levels) {
        expect(identical(level.node.mesh, mesh), isTrue);
      }
    });

    test('each level carries its own material', () {
      final group = LodGroup.forMaterials(
        mesh: CpuMesh(CuboidShape().build()),
        materials: <RenderMaterial>[tinted(1.0), tinted(0.25)],
        maxScreenFractions: <double>[1.0, 0.15],
      );

      // Held linear and read back through the sRGB curve: equal to the
      // last bit of a double, not exactly.
      expect(
        group.levels[0].node.material.baseColor.toSrgb().r,
        closeTo(1.0, 1e-9),
      );
      expect(
        group.levels[1].node.material.baseColor.toSrgb().r,
        closeTo(0.25, 1e-9),
      );
    });

    test('the coarse material takes over as the object shrinks', () {
      final scene = Scene();
      final group = LodGroup.forMaterials(
        mesh: CpuMesh(CuboidShape().build()),
        materials: <RenderMaterial>[tinted(1.0), tinted(0.25)],
        maxScreenFractions: <double>[1.0, 0.15],
      );
      scene.add(group);

      final camera = scene.add(CameraNode())
        ..projection = const PerspectiveProjection(fieldOfView: math.pi / 2);

      camera.setPosition(0.0, 0.0, 1.5);
      camera.lookAt(Vector3.zero());
      expect(group.select(camera), 0);

      camera.setPosition(0.0, 0.0, 40.0);
      camera.lookAt(Vector3.zero());
      expect(group.select(camera), 1);
      expect(group.activeNode.material.baseColor.toSrgb().r, 0.25);
    });

    test('mismatched lists are refused rather than silently truncated', () {
      expect(
        () => LodGroup.forMaterials(
          mesh: CpuMesh(CuboidShape().build()),
          materials: <RenderMaterial>[tinted(1.0), tinted(0.5)],
          maxScreenFractions: <double>[1.0],
        ),
        throwsArgumentError,
      );
    });
  });

  group('a projection that is neither perspective nor orthographic', () {
    // The case a headset brings: an off-axis frustum, whose field of view is
    // whatever the runtime says and is never the 45 degrees this used to
    // assume for anything it could not name.
    test('is asked for its field of view rather than assumed to have 45°', () {
      final (:group, :scene, :camera) = build();
      camera.setPosition(0.0, 0.0, 6.0);
      camera.lookAt(Vector3.zero());

      // The same frustum stated two ways. If the fraction were taken from a
      // hardcoded angle, the wide camera would agree with the narrow one — and
      // an object seen through a wide lens covers less of the frame, not the
      // same.
      final narrow = OffAxisProjection.symmetric(fieldOfView: math.pi / 6);
      final wide = OffAxisProjection.symmetric(fieldOfView: math.pi / 2);

      camera.projection = narrow;
      final throughNarrow = group.screenFraction(camera);
      camera.projection = wide;
      final throughWide = group.screenFraction(camera);

      expect(throughWide, lessThan(throughNarrow));
      expect(
        throughWide,
        closeTo(
          group.screenFraction(camera, verticalFieldOfView: math.pi / 2),
          1e-12,
        ),
      );
    });

    test('an eye and the perspective camera of the same angle agree', () {
      final (:group, :scene, :camera) = build();
      camera.setPosition(0.0, 0.0, 12.0);
      camera.lookAt(Vector3.zero());

      camera.projection = const PerspectiveProjection(fieldOfView: 1.1);
      final perspective = group.select(camera);
      final perspectiveFraction = group.screenFraction(camera);

      camera.projection = OffAxisProjection.symmetric(fieldOfView: 1.1);
      expect(group.select(camera), perspective);
      expect(group.screenFraction(camera), closeTo(perspectiveFraction, 1e-12));
    });
  });
}
