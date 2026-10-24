import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_mesh/flutter3d_mesh.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support.dart';

/// A camera on +Z looking at the origin, with a pixel a hundredth of a unit
/// at one unit away: at five units, ten pixels are half a unit.
const double _pixel = 0.01;

Raycaster _aim(double x, double y, {double fromZ = 5}) =>
    Raycaster()..ray.setFrom(Vector3(x, y, fromZ), Vector3(0, 0, -1));

ViewScale _view({double fromZ = 5}) =>
    ViewScale(eye: Vector3(0, 0, fromZ), pixel: _pixel);

void main() {
  late Scene scene;

  setUp(() {
    scene = Scene()..add(cube('box', size: 2));
  });

  test('a pointer near a corner lands on the corner exactly', () {
    // The front face is z = 1, its corners at ±1. Ten pixels at four units
    // are 0.4: 0.9, 0.85 is within reach of (1, 1, 1).
    final snap = Snapper().pick(scene, _aim(0.9, 0.85), _view())!;
    expect(snap.kind, SnapKind.vertex);
    expect(snap.point.distanceTo(Vector3(1, 1, 1)), lessThan(1e-6));
    expect(snap.node!.name, 'box');
  });

  test('near the middle of an edge lands on the middle', () {
    final snap = Snapper().pick(scene, _aim(0.05, 0.9), _view())!;
    expect(snap.kind, SnapKind.edgeMidpoint);
    expect(snap.point.distanceTo(Vector3(0, 1, 1)), lessThan(1e-6));
    expect(snap.edgeFrom, isNotNull);
  });

  test('near an edge away from its middle lands on the edge', () {
    final snap = Snapper().pick(scene, _aim(0.5, 0.85), _view())!;
    expect(snap.kind, SnapKind.edge);
    expect(snap.point.y, closeTo(1, 1e-6));
    expect(snap.point.x, closeTo(0.5, 1e-6));
  });

  test("a face's diagonal is not an edge", () {
    // Every cuboid face is two triangles; a point on the diagonal between
    // them is in the middle of a flat face.
    // Mutation: count every triangle edge and this snaps to the diagonal.
    final snap = Snapper().pick(scene, _aim(0.02, -0.02), _view())!;
    expect(snap.kind, SnapKind.face);
    expect(snap.point.z, closeTo(1, 1e-6));
  });

  test('the reach is in pixels, so it shrinks as the camera closes in', () {
    final far = Snapper().pick(scene, _aim(0.8, 0.8), _view());
    expect(far!.kind, SnapKind.vertex);
    // Under two units from the hit, ten pixels are under 0.19: the corner,
    // 0.28 away, and both edges, 0.2 away, are out of reach.
    final near = Snapper().pick(
      scene,
      _aim(0.8, 0.8, fromZ: 2.5),
      _view(fromZ: 2.5),
    );
    expect(near!.kind, SnapKind.face);
  });

  test('a cut-away surface is looked past', () {
    // Cut away everything in front of z = 0: the front face is gone and the
    // ray reaches the back face from inside.
    final snapper = Snapper(
      sections: ViewSections(
        planes: <SectionPlane>[
          SectionPlane(point: Vector3.zero(), normal: Vector3(0, 0, -1)),
        ],
      ),
    );
    final caster = _aim(0.1, 0.2);
    final snap = snapper.pick(scene, caster, _view())!;
    // Mutation: snap the first hit regardless and z is 1.
    expect(snap.point.z, closeTo(-1, 1e-4));
    // The caster is handed back as it was.
    expect(caster.ray.origin.z, 5);
  });

  test('a grid step rounds a face point', () {
    final snapper = Snapper(
      kinds: const <SnapKind>{SnapKind.grid},
      gridStep: 0.25,
    );
    final snap = snapper.pick(scene, _aim(0.13, 0.36), _view())!;
    expect(snap.kind, SnapKind.grid);
    expect(snap.point.x, closeTo(0.25, 1e-9));
    expect(snap.point.y, closeTo(0.25, 1e-9));
  });

  test('an edited mesh snaps through its picker', () {
    final mesh = EditMesh.cuboid(size: Vector3.all(2));
    final plan = MeshLayoutPlan()..build(mesh);
    final picker = MeshPicker(mesh, MeshBvh(mesh, plan));
    final snapper = Snapper();
    final ray = LocalRay(Vector3(0.95, 0.97, 5), Vector3(0, 0, -1));

    final vertex = snapper.pickEditMesh(picker, ray, radius: 0.1)!;
    expect(vertex.kind, SnapKind.vertex);
    expect(vertex.point.distanceTo(Vector3(1, 1, 1)), lessThan(1e-6));

    final edge = snapper.pickEditMesh(
      picker,
      LocalRay(Vector3(0.4, 0.97, 5), Vector3(0, 0, -1)),
      radius: 0.1,
    )!;
    expect(edge.kind, SnapKind.edge);
    expect(edge.point.x, closeTo(0.4, 1e-6));

    final face = snapper.pickEditMesh(
      picker,
      LocalRay(Vector3(0.2, 0.3, 5), Vector3(0, 0, -1)),
      radius: 0.1,
      toScene: Matrix4.translationValues(10, 0, 0),
    )!;
    expect(face.kind, SnapKind.face);
    expect(face.point.x, closeTo(10.2, 1e-5));
  });
}
