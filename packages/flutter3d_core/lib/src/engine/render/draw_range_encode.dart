/// How the renderer's passes draw a [MeshNode] under its
/// [MeshNode.drawRange]: one place, so the colour, shadow, motion and outline
/// passes cannot disagree about which window a node draws.
///
/// Not exported: the renderer's own, as the passes are.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import '../geometry/device_mesh.dart' show DrawableGeometry;
import '../scene/instanced_mesh_node.dart';
import '../scene/mesh_node.dart';

/// Draws a mesh node through its range.
extension MeshNodeDraw on PassEncoder {
  /// Draws [node]'s mesh, already bound with [bound] indices (the mesh's own
  /// count when null), through its [MeshNode.drawRange] — the shadow window
  /// when [shadow] — and every instance of an instanced node unless the range
  /// says fewer. A node with no range draws exactly as `draw` did.
  ///
  /// Answers how many indices were drawn, for a pass's counters.
  int drawMeshNode(MeshNode node, {bool shadow = false, int? bound}) {
    final available = node is InstancedMeshNode ? node.count : 1;
    final range = node.drawRange;
    final indices = bound ?? _indexCountOf(node);
    if (range == null) {
      draw(instanceCount: available);
      return indices;
    }
    final chosen = shadow ? range.forShadow : range;
    final window = chosen.windowIn(indices);
    final instances = chosen.instancesOf(available);
    if (window.count == 0 || instances == 0) return 0;
    draw(
      instanceCount: instances,
      firstIndex: window.first,
      indexCount: window.count,
    );
    return window.count;
  }

  static int _indexCountOf(MeshNode node) => switch (node.mesh) {
    final DrawableGeometry geometry => geometry.indexCount,
    _ => 0,
  };
}
