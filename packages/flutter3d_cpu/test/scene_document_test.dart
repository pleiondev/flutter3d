/// `sceneToModelDocument`: a scene built in code saved through the writers,
/// its line sets as the document's lines and so as glTF `LINES`.
///
///     dart test test/scene_document_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';

CpuDevice _device() => CpuDevice(
  width: 8,
  height: 8,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// A part with its edges: a cube, and under a moved group, two coloured
/// segments and a live set of points with room for eight and three drawn.
Scene _part(CpuDevice device) {
  final edges = LineSetNode(
    device: device,
    positions: Float32List.fromList(<double>[0, 0, 0, 1, 0, 0, 1, 1, 0]),
    indices: Uint32List.fromList(<int>[0, 1, 1, 2]),
    colors: Float32List.fromList(<double>[
      1, 0, 0, 1, //
      0, 1, 0, 1, //
      0, 0, 1, 1, //
    ]),
    name: 'edges',
  );
  final probes = LineSetNode.live(
    device: device,
    capacity: 8,
    points: true,
    color: const LinearColor(1, 1, 0),
    name: 'probes',
  )..write(Float32List.fromList(<double>[0, 2, 0, 0, 3, 0, 0, 4, 0]));
  final group = SceneNode(name: 'group')
    ..setPosition(0, 5, 0)
    ..add(edges)
    ..add(probes);
  return Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape().build()),
        RenderMaterial(name: 'steel', metallic: 1, roughness: 0.25),
        name: 'cube',
      ),
    )
    ..add(group);
}

void main() {
  test('nodes, the mesh and the line sets come out in one document', () {
    final document = sceneToModelDocument(_part(_device()).root);
    expect(document.nodes.map((n) => n.name), <String?>[
      'cube',
      'group',
      'edges',
      'probes',
    ]);
    expect(document.roots, <int>[0, 1]);
    expect(document.nodes[1].children, <int>[2, 3]);
    expect(document.nodes[1].translation.y, 5);
    expect(document.surfaces.single.mesh.triangleCount, 12);
    expect(document.materials.single.metallic, 1);
    expect(document.materials.single.roughness, 0.25);
    expect(document.warnings, isEmpty);

    // Mutation: leave line sets out of the walk — `lines` is empty.
    expect(document.lines, hasLength(2));
    final segments = document.lines.first;
    expect(segments.node, 2);
    expect(segments.points, isFalse);
    expect(segments.count, 2);
    // Each segment's own two ends, as the node keeps them.
    expect(segments.positions, <double>[0, 0, 0, 1, 0, 0, 1, 0, 0, 1, 1, 0]);
    expect(segments.colors!.sublist(0, 4), <double>[1, 0, 0, 1]);
    expect(segments.transform.getTranslation().y, 5);

    // Mutation: write a live set's capacity — eight points, five of them
    // never written.
    final points = document.lines.last;
    expect(points.points, isTrue);
    expect(points.count, 3);
    expect(points.colors!.sublist(0, 4), <double>[1, 1, 0, 1]);
  });

  test(
    'written as glTF, the lines are read back as LINES and POINTS',
    () async {
      final document = sceneToModelDocument(_part(_device()).root);
      final writer = GltfWriter(document);
      final bytes = writer.writeGlb();
      expect(writer.warnings, isEmpty);
      expect(await validateGltfExport(bytes), isEmpty);

      final read = await GltfLoader().load(bytes);
      expect(read.surfaces, hasLength(1));
      expect(read.lines, hasLength(2));
      final segments = read.lines.firstWhere((l) => !l.points);
      expect(segments.count, 2);
      expect(read.nodes[segments.node].name, 'edges');
      expect(segments.transform.getTranslation().y, 5);
      expect(read.lines.firstWhere((l) => l.points).count, 3);
    },
  );

  test('what a file cannot carry is named, and the rest still written', () {
    final device = _device();
    final scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape().build(),
            keepSourceData: false,
          ),
          RenderMaterial(),
          name: 'streamed',
        ),
      )
      ..add(
        LineSetNode(
          device: device,
          positions: Float32List.fromList(<double>[0, 0, 0, 1, 0, 0]),
        ),
      );
    final document = sceneToModelDocument(scene.root);
    expect(document.surfaces, isEmpty);
    expect(document.lines, hasLength(1));
    expect(document.warnings.single, contains('streamed'));
  });

  test('a subtree comes out at its own origin', () {
    final scene = _part(_device());
    final group = scene.root.childrenView.last;
    final document = sceneToModelDocument(group);
    expect(document.nodes.map((n) => n.name), <String?>['edges', 'probes']);
    expect(document.lines.first.transform.getTranslation().y, 0);
  });
}
