/// Reading a real GLB with `GltfLoader`, into meshes this page draws.
///
/// Quoted by `gltf_load.md` and shown whole in the Source tab.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `gltf-load` page: the meshes of a GLB fixture, loaded and drawn. Its
/// check is the number of surfaces, that they have vertices, and that both
/// are drawn.
final class GltfLoadDemo extends ShowcaseDemo {
  late final GltfAsset _asset;
  final LabelReader _labels = LabelReader();

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 3.0
      ..pitch = 0.35
      ..yaw = 0.6;
  }

  @override
  Future<void> prepare(DemoContext context) async {
    // #region write
    // A real GLB, written by this engine's own `GltfWriter` so this page
    // needs no bundled asset to read: two surfaces, one material each.
    final source = PlainModelDocument(
      surfaces: <ModelSurface>[
        ModelSurface(
          mesh: CuboidShape(size: Vector3.all(0.9)).build(),
          materialIndex: 0,
        ),
        ModelSurface(
          mesh: SphereShape(segments: 32, rings: 16).build(),
          materialIndex: 1,
        ),
      ],
      materials: <SurfaceMaterial>[
        SurfaceMaterial(baseColor: LinearColor.fromSrgb(0.8, 0.4, 0.3, 1.0)),
        SurfaceMaterial(
          baseColor: LinearColor.fromSrgb(0.3, 0.6, 0.8, 1.0),
          metallic: 0.8,
          roughness: 0.3,
        ),
      ],
      nodes: <ModelNode>[
        ModelNode(surfaces: <int>[0]),
        ModelNode(
          surfaces: <int>[1],
          translation: Vector3(1.6, 0.0, 0.0),
          // A vendor's own extension block, kept as the file has it.
          extensionData: const <String, Object?>{
            'ACME_label': <String, Object?>{'text': 'the blue ball'},
          },
        ),
      ],
    );
    final bytes = GltfWriter(source).writeGlb();
    // #endregion write

    // #region load
    // `GltfLoader.load` reads the container, walks its accessors and
    // materials, and hands back a `GltfAsset`, whatever wrote the file.
    _asset = await GltfLoader(
      extensionReaders: <GltfExtensionReader>[_labels],
    ).load(bytes);
    // #endregion load
  }

  @override
  Scene build(DemoContext context) {
    // #region upload
    // `GltfAsset` is a `ModelDocument`: a list of surfaces, each with an
    // index into the document's materials, plus a node hierarchy that
    // places them. This page uploads each surface by hand rather than
    // through `ModelAsset`, to keep the loader itself the whole story; the
    // `model-asset` page shows the upload path a real application uses,
    // textures included.
    final scene = Scene();
    for (final ModelNode node in _asset.nodes) {
      for (final int surfaceIndex in node.surfaces) {
        final ModelSurface surface = _asset.surfaces[surfaceIndex];
        final SurfaceMaterial? material = surface.materialIndex == null
            ? null
            : _asset.materials[surface.materialIndex!];
        scene.add(
          MeshNode(
            DeviceMesh.upload(context.device, surface.mesh),
            RenderMaterial(
              name: material?.name,
              baseColor:
                  material?.baseColor ?? LinearColor.fromSrgb(0.8, 0.8, 0.8),
              metallic: material?.metallic ?? 0.0,
              roughness: material?.roughness ?? 0.6,
            ),
            name: surface.name,
          )..setPositionFrom(node.translation),
        );
      }
    }
    // #endregion upload

    scene.add(
      LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
        ..setLocalForward(Vector3(-0.4, -1.0, -0.3)),
    );
    return scene;
  }

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region check
    if (_asset.surfaces.length != 2) {
      throw StateError('the GLB decoded to the wrong number of surfaces');
    }
    if (_asset.vertexCount == 0) {
      throw StateError('the decoded mesh has no vertices');
    }
    if (frame.drawCalls < 2) {
      throw StateError('both surfaces were not drawn');
    }
    // The vendor's block survived the round trip, and its reader saw it.
    if (_asset.nodes[1].extensionData['ACME_label'] == null ||
        _labels.labels[1] != 'the blue ball') {
      throw StateError('the ACME_label block did not come back');
    }
    // #endregion check
  }
}

// #region reader
/// Reads `ACME_label`, a vendor's own glTF extension, off every node that
/// carries one. A plugin registers the same reader with
/// `GltfExtensionReaders`, and a file that requires the extension loads.
final class LabelReader extends GltfExtensionReader {
  /// The label of each node that had one, by the node's index in the file.
  final Map<int, String> labels = <int, String>{};

  @override
  String get extension => 'ACME_label';

  @override
  void read(GltfExtensionReadContext context) {
    final Object? block = context.block;
    if (context.target == GltfExtensionTarget.node &&
        block is Map<String, Object?> &&
        block['text'] is String) {
      labels[context.index] = block['text']! as String;
    }
  }
}
// #endregion reader
