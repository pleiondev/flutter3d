/// From a picked node back to the file, and from a material's name to the
/// material an instance wears.
///
///     flutter test test/model_instance_lookup_test.dart
///
/// A BIM viewer picks a wall and wants its IFC id from the node's `extras`;
/// a configurator wants the material called `paint` without walking every
/// mesh. The asset keeps both, and before these two lookups an app reached
/// them by matching nodes by hand.
///
/// Mutation: make `indexOf` stop at the mesh node instead of climbing to its
/// owner and the hit answers null; make `materialNamed` skip the instance's
/// copy and the unshared instance hands back the asset's material.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const String _ifc = r'2O2Fr$t4X7Zf8NOew3FLOH';

MeshData _quad() => MeshData(
  layout: VertexLayout.standard,
  vertices: Float32List.fromList(<double>[
    -1,
    -1,
    0,
    0,
    0,
    1,
    0,
    0,
    1,
    0,
    0,
    1,
    1,
    1,
    1,
    1,
    1,
    -1,
    0,
    0,
    0,
    1,
    1,
    0,
    1,
    0,
    0,
    1,
    1,
    1,
    1,
    1,
    1,
    1,
    0,
    0,
    0,
    1,
    1,
    1,
    1,
    0,
    0,
    1,
    1,
    1,
    1,
    1,
    -1,
    1,
    0,
    0,
    0,
    1,
    0,
    1,
    1,
    0,
    0,
    1,
    1,
    1,
    1,
    1,
  ]),
  indices: Uint32List.fromList(<int>[0, 1, 2, 0, 2, 3]),
);

/// A site node holding a wall whose `extras` carry an IFC id, the wall drawn
/// in a material called `paint`; written as a GLB and read back.
Future<ModelAsset> _building() async {
  final source = PlainModelDocument(
    surfaces: <ModelSurface>[ModelSurface(mesh: _quad(), materialIndex: 0)],
    materials: <SurfaceMaterial>[SurfaceMaterial(name: 'paint')],
    nodes: <ModelNode>[
      ModelNode(name: 'site', children: <int>[1]),
      ModelNode(
        name: 'wall',
        surfaces: <int>[0],
        extras: const <String, Object?>{'ifc': _ifc},
      ),
    ],
  );
  final document = await GltfLoader().load(GltfWriter(source).writeGlb());
  return ModelAsset.fromDocument(document, device: FakeBackend());
}

void main() {
  test('a hit on a mesh leads back to its node and its extras', () async {
    final asset = await _building();
    final scene = Scene();
    final instance = asset.instantiate(scene);
    final other = asset.instantiate(Scene());

    final caster = Raycaster();
    caster.ray.origin.setValues(0.0, 0.0, 10.0);
    caster.ray.direction.setValues(0.0, 0.0, -1.0);
    final hit = caster.intersectScene(scene)!;

    expect(instance.indexOf(hit.node!), 1);
    expect(instance.extrasOf(hit.node!)?['ifc'], _ifc);
    expect(instance.indexOf(instance.nodes[0]), 0);
    expect(instance.extrasOf(instance.nodes[0]), isNull);

    expect(instance.indexOf(other.meshes.single), isNull);
    expect(instance.extrasOf(other.meshes.single), isNull);
    expect(instance.indexOf(instance.root), isNull);
  });

  test('materialNamed finds what the instance wears', () async {
    final asset = await _building();
    final shared = asset.instantiate(Scene());
    expect(shared.materialNamed('paint'), same(asset.parts.single.material));
    expect(shared.materialNamed('chrome'), isNull);

    final a = asset.instantiate(Scene(), shareMaterials: false);
    final b = asset.instantiate(Scene(), shareMaterials: false);
    final paint = a.materialNamed('paint')!;
    expect(paint, isNot(same(asset.parts.single.material)));
    expect(paint, same(a.meshes.single.material));

    final before = b.materialNamed('paint')!.baseColor;
    paint.baseColor = const LinearColor(1.0, 0.0, 0.0, 1.0);
    expect(b.materialNamed('paint')!.baseColor, before);
  });
}
