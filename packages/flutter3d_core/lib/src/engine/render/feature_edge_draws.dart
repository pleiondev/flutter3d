import 'package:flutter3d_core/formats.dart'
    show LightingModel, materialDepthLayerLimit;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import '../../geometry/feature_edges.dart';
import '../../geometry/mesh_data.dart';
import '../geometry/device_mesh.dart';
import '../scene/billboard_node.dart';
import '../scene/impostor_node.dart';
import '../scene/instanced_mesh_node.dart';
import '../scene/line_set_node.dart';
import '../scene/line_strip_node.dart';
import '../scene/mesh_node.dart';
import 'render_settings.dart';

/// The line sets `RenderSettings.edges` draws over the meshes — the
/// renderer's own, never in the scene.
///
/// **One buffer per source mesh, one node per mesh drawn.** The edges of a
/// mesh are found and uploaded once, for the crease angle and rim choice
/// they were found with and the colour written into them; each node drawing that mesh gets a
/// `LineSetNode.sharing` of them, which carries its own width and is placed
/// where its node is. Neither is part of the scene: a pick, a shadow, an
/// export and a walk of the graph never meet them.
///
/// **Kept while drawn.** A buffer no frame has asked for in [_keepFrames]
/// frames is given back, as is a node whose mesh has gone or changed; so a
/// streamed level does not hold the edges of what it unloaded, and a buffer
/// is never given back while a frame in flight may still read it.
final class FeatureEdgeDraws {
  /// Edges drawn through [device], the renderer's.
  FeatureEdgeDraws(this.device);

  /// The device the edge buffers are uploaded to.
  final GraphicsDevice device;

  /// Frames a buffer is kept after the last one that drew it: more than any
  /// backend keeps in flight.
  static const int _keepFrames = 4;

  final Map<_EdgeKey, _Edges> _edges = <_EdgeKey, _Edges>{};
  final Map<MeshNode, _Placed> _placed = <MeshNode, _Placed>{};
  int _frame = 0;
  EdgeSettings _settings = const EdgeSettings();

  /// How many edge buffers are held, for a test of what is given back.
  int get heldBuffers => _edges.length;

  /// Starts a frame drawn with [settings]: retires what earlier frames
  /// stopped drawing.
  void beginFrame(EdgeSettings settings) {
    _frame++;
    _settings = settings;
    if (_edges.isEmpty) return;
    _placed.removeWhere((_, placed) => _frame - placed.frame > _keepFrames);
    _edges.removeWhere((_, edges) {
      if (_frame - edges.frame <= _keepFrames) return false;
      edges.dispose();
      return true;
    });
  }

  /// The line set drawing [node]'s edges this frame, placed where [node] is,
  /// or null where it has none to draw.
  LineSetNode? edgesOf(MeshNode node) {
    final settings = _settings;
    if (!settings.enabled) return null;
    if ((node.layerMask & settings.layerMask) == 0) return null;
    if (node is LineSetNode ||
        node is LineStripNode ||
        node is InstancedMeshNode ||
        node is BillboardNode ||
        node is ImpostorNode ||
        node.skeleton != null ||
        node.morph != null ||
        node.drawsTransparent ||
        node.material.lighting == LightingModel.polyline) {
      return null;
    }
    final source = node.mesh.source;
    if (source == null) return null;

    final key = _EdgeKey(
      source,
      settings.creaseAngle,
      settings.boundaries,
      settings.color,
    );
    final edges = _edges[key] ??= _Edges.find(device, source, settings);
    edges.frame = _frame;
    final base = edges.node;
    if (base == null) return null;

    var placed = _placed[node];
    if (placed == null || !identical(placed.edges, base)) {
      placed = _placed[node] = _Placed(base);
    }
    placed.frame = _frame;
    final lines = placed.node;
    if (lines.width != settings.width) lines.width = settings.width;
    // Only on a move: setting the matrix counts as a change to the graph,
    // and one a frame would have the spatial tree repack every frame.
    final version = node.matrixVersion;
    if (version != placed.version) {
      placed.version = version;
      lines.setLocalMatrix(node.sceneMatrix);
    }
    return lines;
  }

  /// Gives every buffer back.
  void dispose() {
    for (final edges in _edges.values) {
      edges.dispose();
    }
    _edges.clear();
    _placed.clear();
  }
}

/// A source mesh, the two choices its edges were found with and the colour
/// they were written in.
final class _EdgeKey {
  const _EdgeKey(this.source, this.creaseAngle, this.boundaries, this.color);

  final MeshData source;
  final double creaseAngle;
  final bool boundaries;
  final LinearColor color;

  @override
  bool operator ==(Object other) =>
      other is _EdgeKey &&
      identical(other.source, source) &&
      other.creaseAngle == creaseAngle &&
      other.boundaries == boundaries &&
      other.color == color;

  @override
  int get hashCode =>
      Object.hash(identityHashCode(source), creaseAngle, boundaries, color);
}

/// One source mesh's edges, uploaded; [node] is null for a mesh with none.
final class _Edges {
  _Edges(this.node);

  factory _Edges.find(
    GraphicsDevice device,
    MeshData source,
    EdgeSettings settings,
  ) {
    final segments = findFeatureEdges(
      source,
      creaseAngle: settings.creaseAngle,
      boundaries: settings.boundaries,
    );
    if (segments.isEmpty) return _Edges(null);
    final node = LineSetNode(
      device: device,
      positions: segments,
      color: settings.color,
      width: settings.width,
      name: 'feature edges',
    );
    // Over the faces they bound: a band laid exactly on its own surface
    // would fight it for depth.
    node.material.depthLayer = materialDepthLayerLimit;
    return _Edges(node);
  }

  final LineSetNode? node;
  int frame = 0;

  void dispose() => (node?.mesh as DeviceMesh?)?.dispose();
}

/// One mesh node's share of its mesh's edges.
final class _Placed {
  _Placed(this.edges)
    : node = LineSetNode.sharing(edges)
        ..material.depthLayer = materialDepthLayerLimit;

  final LineSetNode edges;
  final LineSetNode node;
  int frame = 0;
  int version = -1;
}
