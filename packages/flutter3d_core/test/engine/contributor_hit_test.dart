// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A pick names what a contributor drew: `PassContributor.hitTest` handed a
/// `ContributorHitContext`, answering a `ContributorHit` beside the mesh's
/// `PickResult`, gathered in a `ContributorHits`.
///
///     dart test test/engine/contributor_hit_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Opaque round splats of radius [radius] at [centers], unrotated.
SplatCloud _splats(List<Vector3> centers, {double radius = 0.2}) {
  final n = centers.length;
  return SplatCloud(
    centers: Float32List.fromList(<double>[
      for (final c in centers) ...<double>[c.x, c.y, c.z],
    ]),
    colors: Float32List.fromList(<double>[
      for (var i = 0; i < n; i++) ...<double>[1.0, 1.0, 1.0, 1.0],
    ]),
    scales: Float32List.fromList(<double>[
      for (var i = 0; i < n; i++) ...<double>[radius, radius, radius],
    ]),
    rotations: Float32List.fromList(<double>[
      for (var i = 0; i < n; i++) ...<double>[0.0, 0.0, 0.0, 1.0],
    ]),
  );
}

/// A camera at the origin looking down −Z through [projection].
CameraNode _camera([
  Projection projection = const PerspectiveProjection(
    fieldOfView: 1.0,
    near: 0.1,
    far: 100.0,
  ),
]) => CameraNode(projection: projection);

/// The question a 100 by 100 view of [camera] asks along the ray from
/// ([x], [y], −0.1) down −Z.
ContributorHitContext _down(CameraNode camera, {double x = 0, double y = 0}) =>
    ContributorHitContext(
      ray: LocalRay(Vector3(x, y, -0.1), Vector3(0.0, 0.0, -1.0)),
      view: CameraView(camera: camera),
      request: const PickRequest(0.5, 0.5),
      viewportWidth: 100,
      viewportHeight: 100,
    );

final class _Silent extends PassContributor {
  @override
  void encode(ContributorFrame frame) {}
}

void main() {
  test('a contributor that says nothing is never hit', () {
    // Mutation: a default that answers a hit — every particle system and
    // overlay would be picked.
    expect(_Silent().hitTest(_down(_camera())), isNull);
  });

  test('a splat is hit, the nearest of those the ray passes through', () {
    // Mutation: keep the last splat found rather than the nearest — the far
    // one answers; test against splatReach rather than one deviation — the
    // splat beside the ray answers.
    final camera = _camera();
    Scene().add(camera);
    final splats = SplatContributor(
      _splats(<Vector3>[
        Vector3(0.0, 0.0, -9.0),
        Vector3(0.0, 0.0, -4.0),
        Vector3(0.5, 0.0, -2.0),
      ]),
    );

    final hit = splats.hitTest(_down(camera))!;
    expect(identical(hit.contributor, splats), isTrue);
    expect(hit.element, 1);
    expect(hit.node, isNull, reason: 'a cloud hung from nothing');
    // Entered 0.2 before its centre, measured from the near plane.
    expect(hit.distance, closeTo(3.7, 1e-5));
    expect(hit.point!.z, closeTo(-3.8, 1e-5));

    expect(
      splats.hitTest(_down(camera, x: 1.0)),
      isNull,
      reason: 'a ray between them misses all three',
    );
  });

  test("a splat is placed and widened by its node's matrix", () {
    // Mutation: ignore the node — the cloud is tested where it is stored,
    // two metres off the ray; widen by nothing — the splat at 0.35 of the
    // ray, inside its doubled radius, is missed.
    final camera = _camera();
    final holder = SceneNode()
      ..setPosition(2.0, 0.0, 0.0)
      ..setScale(2.0, 2.0, 2.0);
    Scene()
      ..add(camera)
      ..add(holder);
    final splats = SplatContributor(
      _splats(<Vector3>[Vector3(-1.0, 0.0, -3.0)]),
      node: holder,
    );

    final hit = splats.hitTest(_down(camera, x: 0.35));
    expect(hit?.element, 0);
    expect(identical(hit!.node, holder), isTrue);
  });

  test('a splat with no alpha is not there to hit', () {
    // Mutation: skip the alpha test — the invisible splat in front answers.
    final camera = _camera();
    Scene().add(camera);
    final cloud = _splats(<Vector3>[
      Vector3(0.0, 0.0, -2.0),
      Vector3(0.0, 0.0, -5.0),
    ]);
    cloud.colors[3] = 0.0;
    expect(SplatContributor(cloud).hitTest(_down(camera))?.element, 1);
  });

  test('a cloud sized in metres is hit at half its point size', () {
    // Mutation: test at the whole point size — the point 0.3 off the ray
    // answers.
    final camera = _camera();
    final cloud = PointCloudNode(
      PointCloud(
        positions: Float32List.fromList(<double>[0.3, 0, -2, 0.1, 0, -6]),
      ),
      pointSize: 0.4,
      sizing: PointSizing.scene,
    );
    Scene()
      ..add(camera)
      ..add(cloud);
    final points = PointCloudContributor(cloud);

    final hit = points.hitTest(_down(camera))!;
    expect(hit.element, 1);
    expect(identical(hit.node, cloud), isTrue);
    expect(hit.distance, closeTo(5.9, 1e-5));
    expect(hit.point!.x, closeTo(0.1, 1e-6));
  });

  test('a cloud sized in pixels is hit at its size where each point is', () {
    // A view a radian tall over a hundred pixels spans 0.010926 m a pixel
    // a metre out; four pixels across are 0.0437 m of radius at two metres
    // and 0.0874 m at four. The point at two metres lies 0.05 off the ray,
    // the one at four as well.
    //
    // Mutation: answer the widest cast's first point — the near point,
    // outside its own two pixels, answers; read the size as metres — the
    // near point answers too; ignore the depth — both miss.
    final camera = _camera();
    final cloud = PointCloudNode.live(capacity: 2, pointSize: 4.0)
      ..write(Float32List.fromList(<double>[0.05, 0, -2, 0.05, 0, -4]));
    Scene()
      ..add(camera)
      ..add(cloud);

    final hit = PointCloudContributor(cloud).hitTest(_down(camera));
    expect(hit?.element, 1);
    expect(hit!.distance, closeTo(3.9, 1e-4));
  });

  test('a pixel spans what the lens makes of it at a depth', () {
    // Mutation: drop the depth — every perspective pixel spans what it
    // spans a metre out; read p[0] for p[5] — a wide view's pixel is
    // measured across rather than down.
    final perspective = _down(_camera());
    final across = 2.0 * math.tan(0.5) / 100.0;
    expect(perspective.metersPerPixel(1.0), closeTo(across, 1e-9));
    expect(perspective.metersPerPixel(3.0), closeTo(3.0 * across, 1e-9));

    final wide = ContributorHitContext(
      ray: LocalRay.zero(),
      view: CameraView(camera: _camera()),
      request: const PickRequest(0.5, 0.5),
      viewportWidth: 200,
      viewportHeight: 100,
    );
    expect(wide.metersPerPixel(1.0), closeTo(across, 1e-9));

    final flat = _down(_camera(const OrthographicProjection()));
    expect(flat.metersPerPixel(1.0), closeTo(0.02, 1e-9));
    expect(flat.metersPerPixel(50.0), closeTo(0.02, 1e-9));
  });

  test('the hits are held nearest first, the silent ones last', () {
    // Mutation: keep the order given — the far hit is nearest; sort a hit
    // with no distance first — it hides every measured one.
    final a = _Silent();
    final b = _Silent();
    final c = _Silent();
    final d = _Silent();
    final hits = ContributorHits();
    expect(hits.wasAnswered, isFalse);
    expect(hits.nearest, isNull);

    hits.fill(<ContributorHit>[
      ContributorHit(a),
      ContributorHit(b, distance: 5.0),
      ContributorHit(c),
      ContributorHit(d, distance: 2.0),
    ]);
    expect(hits.wasAnswered, isTrue);
    expect(
      <PassContributor>[for (final hit in hits.all) hit.contributor],
      <PassContributor>[d, b, a, c],
    );
    expect(identical(hits.nearest!.contributor, d), isTrue);
    expect(() => hits.all.add(ContributorHit(a)), throwsUnsupportedError);
  });
}
