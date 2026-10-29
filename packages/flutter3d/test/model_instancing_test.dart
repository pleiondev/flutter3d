/// A node with `ModelNode.instances` (glTF's `EXT_mesh_gpu_instancing`) is
/// drawn by an instantiated model as one `InstancedMeshNode` per surface,
/// a copy at each placement.
///
///     flutter test test/model_instancing_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

CpuDevice _device() => CpuDevice(
  width: 8,
  height: 8,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

ModelSurface _triangle() => ModelSurface(
  mesh: MeshData(
    layout: VertexLayout.positionOnly,
    vertices: Float32List.fromList(<double>[0, 0, 0, 1, 0, 0, 0, 1, 0]),
    indices: Uint32List.fromList(<int>[0, 1, 2]),
  ),
  transform: Matrix4.identity(),
);

void main() {
  test('a node\'s instances draw as one batch of copies', () async {
    // Mutation: build a MeshNode whatever the node says, and the field is
    // one triangle.
    final asset = await ModelAsset.fromDocument(
      PlainModelDocument(
        surfaces: <ModelSurface>[_triangle(), _triangle()],
        nodes: <ModelNode>[
          ModelNode(
            name: 'field',
            surfaces: <int>[0],
            instances: <Matrix4>[
              Matrix4.identity(),
              Matrix4.translationValues(2, 0, 0),
              Matrix4.translationValues(0, 3, 0),
            ],
          ),
          ModelNode(name: 'single', surfaces: <int>[1]),
        ],
      ),
      device: _device(),
    );
    final instance = asset.instantiate(Scene());

    final batches = instance.meshes.whereType<InstancedMeshNode>().toList();
    expect(batches, hasLength(1));
    final batch = batches.single;
    expect(batch.count, 3);
    final copy = Matrix4.zero();
    batch.readTransform(2, copy);
    expect(copy.getTranslation(), Vector3(0, 3, 0));
    expect(instance.meshes, hasLength(2));
  });
}
