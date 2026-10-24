/// Two coplanar quads are named by the probe — `A5`: the pair of nodes, the
/// area they share and where; a quad lifted clear of the depth buffer's
/// steps, one on another depth layer, and one facing away are not.
///
///     dart test test/engine/depth_conflicts_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

/// A square of side [size] in the plane z = [z], centred on [x], [y],
/// facing +z, or -z when [flipped].
CoplanarSurface _square(
  String label, {
  double x = 0.0,
  double y = 0.0,
  double z = 0.0,
  double size = 1.0,
  bool flipped = false,
  bool doubleSided = false,
  int depthLayer = 0,
}) {
  final h = size / 2;
  return CoplanarSurface(
    label: label,
    positions: Float32List.fromList(<double>[
      x - h, y - h, z, //
      x + h, y - h, z,
      x + h, y + h, z,
      x - h, y + h, z,
    ]),
    indices: flipped ? <int>[0, 2, 1, 0, 3, 2] : <int>[0, 1, 2, 0, 2, 3],
    doubleSided: doubleSided,
    depthLayer: depthLayer,
  );
}

void main() {
  const finder = CoplanarOverlapFinder();

  test('two quads in one plane are named with the area they share', () {
    // Mutation: compare only the normals and not the planes' distance, and
    // the lifted quad is reported too; drop the clipping and two quads that
    // meet along an edge share an area.
    final found = finder.find(<CoplanarSurface>[
      _square('Bottle'),
      _square('Label', x: 0.25, size: 0.5),
      _square('Lifted', x: -0.25, z: 0.01, size: 0.5),
      _square('Beside', x: 1.0),
    ]);
    expect(found, hasLength(1));
    final pair = found.single;
    expect((pair.a.label, pair.b.label), ('Bottle', 'Label'));
    expect(pair.area, closeTo(0.25, 1e-6));
    expect(pair.gap, 0.0);
    expect(pair.at.x, closeTo(0.25, 0.25));
    expect(pair.toString(), contains('"Bottle" and "Label"'));
    expect(pair.toJson()['area'], closeTo(0.25, 1e-6));
  });

  test('a depth layer orders them, and a face turned away is culled', () {
    expect(
      finder.find(<CoplanarSurface>[
        _square('Wall'),
        _square('Poster', size: 0.5, depthLayer: 1),
      ]),
      isEmpty,
    );
    expect(
      finder.find(<CoplanarSurface>[
        _square('Front'),
        _square('Back', flipped: true),
      ]),
      isEmpty,
    );
    // Unless one of them draws its back.
    expect(
      finder.find(<CoplanarSurface>[
        _square('Front'),
        _square('Card', flipped: true, doubleSided: true),
      ]),
      hasLength(1),
    );
  });

  test('the probe names the nodes that fight, seen from a camera', () {
    // Mutation: hold the gap to the finder's fixed distance rather than the
    // depth buffer's steps at the camera's distance, and the floor lifted
    // by a hair is missed while the poster a centimetre out is taken.
    final device = FakeBackend();
    final plane = DeviceMesh.upload(device, const PlaneShape().build());
    final camera = CameraNode()..setPosition(0.0, 2.0, 40.0);
    final floor = MeshNode(plane, RenderMaterial(), name: 'Floor');
    final copy = MeshNode(plane, RenderMaterial(), name: 'Floor copy')
      ..setPosition(0.0, 0.00001, 0.0);
    final rug = MeshNode(plane, RenderMaterial(), name: 'Rug')
      ..setPosition(0.0, 0.01, 0.0);
    final scene = Scene()
      ..add(floor)
      ..add(copy)
      ..add(rug)
      ..add(camera);

    final found = const DepthConflictProbe().find(scene, camera);
    expect(found, hasLength(1));
    expect(found.single.a.owner, same(floor));
    expect(found.single.b.owner, same(copy));
    expect(found.single.area, closeTo(1.0, 1e-4));

    // The same lift seen from a metre away is told apart.
    camera.setPosition(0.0, 1.0, 0.0);
    expect(const DepthConflictProbe().find(scene, camera), isEmpty);
  });

  test('a node without its geometry on the CPU is left out', () {
    final device = FakeBackend();
    final plane = DeviceMesh.upload(
      device,
      const PlaneShape().build(),
      keepSourceData: false,
    );
    final camera = CameraNode()..setPosition(0.0, 2.0, 4.0);
    final scene = Scene()
      ..add(MeshNode(plane, RenderMaterial(), name: 'A'))
      ..add(MeshNode(plane, RenderMaterial(), name: 'B'))
      ..add(camera);
    expect(const DepthConflictProbe().find(scene, camera), isEmpty);
  });
}
