import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:vector_math/vector_math.dart';

import '../render/material.dart';
import 'billboard_node.dart';
import 'impostor_node.dart';
import 'instanced_mesh_node.dart';
import 'line_set_node.dart';
import 'line_strip_node.dart';
import 'mesh_node.dart';
import 'scene_node.dart';

/// The nodes under [root] as a [ModelDocument] the writers take — what a
/// scene built in code, or edited at run time, is saved through:
/// `encodeModel`, `exportToGlb`, `GltfWriter`. Since 1.0.0-rc.3.
///
/// **What it carries.** Every node under [root], with its name and its
/// placement relative to [root] (whose own placement is left out, so a
/// scene's `root` and a model's own node both come out at the origin); each
/// mesh whose geometry keeps its source data (`DeviceMesh.upload`'s
/// default) as a surface, in a material of its numbers — base colour,
/// metalness, roughness, emission, alpha, sides, unlit — shared where the
/// nodes share one; and each [LineSetNode] as [ModelDocument.lines], the
/// segments or points it draws now (a live set's [LineSetNode.count], not
/// its capacity) with their colours. The glTF writer writes those as
/// `LINES` and `POINTS`, so a CAD part drawn with its edges keeps them in
/// the file. A line's width is not written: glTF's lines are a pixel
/// across, and a reader widens them as it likes.
///
/// An [InstancedMeshNode] comes out as its mesh on a node whose
/// [ModelNode.instances] are its drawn copies, which glTF writes as
/// `EXT_mesh_gpu_instancing`.
///
/// **What it leaves out, and says so** in [ModelDocument.warnings]: a
/// material's textures, a skinned mesh, the tints of an instanced mesh's
/// copies, a `LineStripNode`'s band, a billboard's or impostor's card, and
/// geometry uploaded without its source. Lights and cameras come out as
/// plain nodes.
ModelDocument sceneToModelDocument(SceneNode root) {
  final order = <SceneNode>[];
  final indexOf = <SceneNode, int>{};
  final pending = <SceneNode>[...root.childrenView.reversed];
  while (pending.isNotEmpty) {
    final node = pending.removeLast();
    indexOf[node] = order.length;
    order.add(node);
    pending.addAll(node.childrenView.reversed);
  }

  final toRoot = Matrix4.copy(root.inverseSceneMatrix);
  final surfaces = <ModelSurface>[];
  final materials = <SurfaceMaterial>[];
  final materialIndex = <RenderMaterial, int>{};
  final lines = <ModelLines>[];
  final warnings = <String>[];
  final nodes = <ModelNode>[];

  for (var i = 0; i < order.length; i++) {
    final node = order[i];
    final placement = toRoot.clone()..multiply(node.sceneMatrix);
    final own = <int>[];
    final label = node.name ?? 'node $i';
    switch (node) {
      case final LineSetNode set:
        if (set.count > 0) lines.add(_linesOf(set, i, placement));
      case LineStripNode():
        warnings.add('$label: a line strip is a band, not written');
      case BillboardNode() || ImpostorNode():
        warnings.add('$label: a card turned to the eye, not written');
      case final MeshNode mesh:
        final source = mesh.mesh.source;
        if (source == null) {
          warnings.add('$label: its geometry kept no source data');
        } else if (mesh.skeleton != null || source.layout.isSkinned) {
          warnings.add('$label: a skinned mesh, not written');
        } else if (mesh.material.lighting == LightingModel.polyline) {
          warnings.add('$label: a polyline band, not written');
        } else {
          final material = mesh.material;
          final index = materialIndex[material] ??= () {
            materials.add(_materialOf(material));
            if (_hasTextures(material)) {
              warnings.add(
                '${material.name ?? 'material ${materials.length - 1}'}: '
                'its textures are not written',
              );
            }
            return materials.length - 1;
          }();
          own.add(surfaces.length);
          surfaces.add(
            ModelSurface(
              mesh: source,
              transform: placement,
              materialIndex: index,
              name: mesh.name,
              morphWeights: List<double>.of(mesh.morphWeights),
            ),
          );
        }
      default:
        break;
    }
    nodes.add(
      ModelNode(
        name: node.name,
        translation: node.readPosition(),
        rotation: node.readRotation(),
        scale: node.readScale(),
        children: <int>[for (final child in node.childrenView) indexOf[child]!],
        surfaces: own,
        instances: node is InstancedMeshNode && own.isNotEmpty
            ? _copiesOf(node, label, warnings)
            : null,
      ),
    );
  }

  return PlainModelDocument(
    surfaces: surfaces,
    materials: materials,
    nodes: nodes,
    lines: lines,
    warnings: warnings,
  );
}

/// [batch]'s drawn copies as placements in its own space, the
/// [ModelNode.instances] a writer writes; [warnings] hears when a copy's
/// tint is not white, since glTF's instancing has no word for it.
List<Matrix4> _copiesOf(
  InstancedMeshNode batch,
  String label,
  List<String> warnings,
) {
  final data = batch.instanceData;
  final tinted = Iterable<int>.generate(batch.count).any((i) {
    final at = i * InstancedMeshNode.floatsPerInstance + 12;
    return data[at] != 1 ||
        data[at + 1] != 1 ||
        data[at + 2] != 1 ||
        data[at + 3] != 1;
  });
  if (tinted) warnings.add('$label: its copies\' tints are not written');
  Matrix4 copy(int i) {
    final m = Matrix4.zero();
    batch.readTransform(i, m);
    return m;
  }

  return <Matrix4>[for (var i = 0; i < batch.count; i++) copy(i)];
}

/// [set]'s drawn primitives as the lines of node [node].
ModelLines _linesOf(LineSetNode set, int node, Matrix4 placement) {
  final points = set.count * (set.points ? 1 : 2);
  return ModelLines(
    node: node,
    positions: Float32List.fromList(set.positions.sublist(0, points * 3)),
    indices: Uint32List.fromList(<int>[for (var i = 0; i < points; i++) i]),
    colors: Float32List.fromList(set.colors.sublist(0, points * 4)),
    points: set.points,
    transform: placement,
  );
}

SurfaceMaterial _materialOf(RenderMaterial material) => SurfaceMaterial(
  name: material.name,
  baseColor: material.baseColor,
  metallic: material.metallic,
  roughness: material.roughness,
  emissive: material.emissive,
  alphaMode:
      SurfaceAlphaMode.byName(material.alphaMode.name) ??
      SurfaceAlphaMode.opaque,
  alphaCutoff: material.alphaCutoff,
  doubleSided: material.doubleSided,
  unlit: material.lighting == LightingModel.unlit,
);

bool _hasTextures(RenderMaterial m) =>
    m.albedo != null ||
    m.normal != null ||
    m.metallicRoughness != null ||
    m.occlusion != null ||
    m.emissiveTexture != null ||
    m.lightmap != null ||
    m.coatMap != null ||
    m.sheenMap != null;
