import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support.dart';

void main() {
  test('a plane keeps the side its normal faces, and the plane itself', () {
    final plane = SectionPlane(
      point: Vector3(1, 0, 0),
      normal: Vector3(1, 0, 0),
    );
    expect(plane.keeps(Vector3(2, 5, 5)), isTrue);
    expect(plane.keeps(Vector3(1, 0, 0)), isTrue);
    expect(plane.keeps(Vector3(0.5, 0, 0)), isFalse);
    expect(plane.flipped.keeps(Vector3(0.5, 0, 0)), isTrue);
    // The renderer's form: n·p + d.
    expect(plane.signedDistance(Vector3(3, 0, 0)), closeTo(2, 1e-9));
    expect(plane.offset(0.5).keeps(Vector3(1.2, 0, 0)), isFalse);
  });

  test('cuts intersect: a point survives only every one of them', () {
    final sections = ViewSections(
      planes: <SectionPlane>[
        SectionPlane(point: Vector3.zero(), normal: Vector3(0, 1, 0)),
      ],
      box: SectionBox(min: Vector3.all(-1), max: Vector3.all(1)),
    );
    expect(sections.keeps(Vector3(0, 0.5, 0)), isTrue);
    expect(sections.keeps(Vector3(0, -0.5, 0)), isFalse);
    expect(sections.keeps(Vector3(0, 2, 0)), isFalse);
    // Seven planes for a renderer with no box: one plus the box's six, all
    // of which keep the inside.
    final planes = sections.allPlanes;
    expect(planes, hasLength(7));
    expect(planes.every((p) => p.keeps(Vector3(0, 0.5, 0))), isTrue);
    expect(ViewSections.none.keeps(Vector3.all(1e6)), isTrue);
  });

  test('editing returns new sections and leaves the old ones', () {
    final one = SectionPlane(point: Vector3.zero(), normal: Vector3(1, 0, 0));
    final two = SectionPlane(point: Vector3.zero(), normal: Vector3(0, 0, 1));
    final first = ViewSections.none.withPlane(one);
    final second = first.withPlane(two).replacingPlane(0, one.flipped);
    expect(first.planes, <SectionPlane>[one]);
    expect(second.planes, <SectionPlane>[one.flipped, two]);
    expect(second.withoutPlane(0).planes, <SectionPlane>[two]);
    expect(second.withBox(null).box, isNull);
  });

  group('as the renderer\'s clipping', () {
    final sections = ViewSections(
      planes: <SectionPlane>[
        SectionPlane(point: Vector3(0, 0.25, 0), normal: Vector3(0, 1, 1)),
      ],
      box: SectionBox(min: Vector3(-1, -0.5, -2), max: Vector3(1.5, 1, 0.5)),
    );

    test('cuts exactly what the sections cut', () {
      // Mutation: hand the box over as its corner and its size rather than
      // its middle and half its size, and points near its faces disagree.
      final clipping = sections.toClipping();
      expect(clipping.planes, hasLength(1));
      expect(clipping.box?.keep, ClipBoxKeep.inside);
      for (var x = -2.0; x <= 2.0; x += 0.3) {
        for (var y = -2.0; y <= 2.0; y += 0.3) {
          for (var z = -2.5; z <= 2.0; z += 0.3) {
            final p = Vector3(x, y, z);
            expect(
              clipping.clips(WorldPosition(x, y, z)),
              !sections.keeps(p),
              reason: 'at $p',
            );
          }
        }
      }
      expect(ViewSections.none.toClipping().enabled, isFalse);
    });

    test('lands where the scene space starts', () {
      // Mutation: ignore the origin, and a scene far from home is cut
      // somewhere else.
      const origin = WorldPosition(1000, 0, -500);
      final clipping = sections.toClipping(origin: origin);
      expect(clipping.clips(origin.translated(0, 0.5, 0)), isFalse);
      expect(clipping.clips(origin.translated(0, -0.5, 0)), isTrue);
      expect(clipping.clips(const WorldPosition(0, 0.5, 0)), isTrue);
    });

    test('a ray through the cut half of a part hits the part behind it', () {
      // Mutation: drop the planes from toClipping, and the front cube
      // answers.
      final scene = Scene()
        ..add(cube('front', z: 1))
        ..add(cube('back', z: -1));
      final cut = ViewSections(
        planes: <SectionPlane>[
          SectionPlane(point: Vector3.zero(), normal: Vector3(0, 0, -1)),
        ],
      );
      Raycaster aim() =>
          Raycaster()..ray.setFrom(Vector3(0, 0, 5), Vector3(0, 0, -1));
      expect(aim().intersectScene(scene)?.node?.name, 'front');
      final hit = (aim()..clipping = cut.toClipping()).intersectScene(scene);
      expect(hit?.node?.name, 'back');
    });

    test('a flat box still cuts to its plane', () {
      final flat = ViewSections(
        box: SectionBox(min: Vector3(-1, 0, -1), max: Vector3(1, 0, 1)),
      ).toClipping();
      expect(flat.clips(WorldPosition.origin), isFalse);
      expect(flat.clips(const WorldPosition(0, 0.01, 0)), isTrue);
    });
  });
}
