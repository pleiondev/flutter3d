import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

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
}
