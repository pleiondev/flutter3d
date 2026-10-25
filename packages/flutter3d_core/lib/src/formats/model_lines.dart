import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

/// Lines or points a node of a decoded model carries — glTF's `LINES`,
/// `LINE_STRIP`, `LINE_LOOP` and `POINTS` primitives, which make no
/// triangles and so are no `MeshData`.
///
/// **Separate segments, whatever the file wrote.** A strip and a loop are
/// rewritten as the pairs they draw, so a reader has one shape to handle: for
/// lines, each two of [indices] are a segment; for [points], each index is a
/// point. A CAD export carries a model's edges this way, a scan its points.
final class ModelLines {
  /// The primitive at [node], its points in [positions] (three floats a
  /// point, the node's own space) joined by [indices]; a null [transform] is
  /// the identity.
  ModelLines({
    required this.node,
    required this.positions,
    required this.indices,
    this.colors,
    this.points = false,
    this.materialIndex,
    Matrix4? transform,
    this.meshIndex,
  }) : transform = transform ?? Matrix4.identity() {
    if (positions.length % 3 != 0) {
      throw ArgumentError(
        '${positions.length} position floats are not whole points.',
      );
    }
    if (!points && indices.length.isOdd) {
      throw ArgumentError('${indices.length} indices are not whole segments.');
    }
    if (colors case final c? when c.length != positions.length ~/ 3 * 4) {
      throw ArgumentError(
        '${c.length} colour floats for ${positions.length ~/ 3} points.',
      );
    }
  }

  /// Index into `ModelDocument.nodes` of the node that carries it.
  final int node;

  /// The points, three floats each, in the node's own space.
  final Float32List positions;

  /// Pairs of points for lines, single points for [points], indexing
  /// [positions] by point.
  final Uint32List indices;

  /// Four linear floats a point — glTF's `COLOR_0`, an alpha of one added
  /// where it had three — or null where the file gave none.
  final Float32List? colors;

  /// Whether each index is a point rather than half a segment.
  final bool points;

  /// The material the file gave it, by index into `ModelDocument.materials`:
  /// its base colour is the lines' colour, multiplied into [colors]. Null for
  /// the format's default material.
  final int? materialIndex;

  /// The node's placement relative to the model's origin, as
  /// `ModelSurface.transform` is a surface's.
  final Matrix4 transform;

  /// The source mesh's index, when the format has meshes. Two nodes drawing
  /// one mesh share its lists.
  final int? meshIndex;

  /// How many segments, or points, there are.
  int get count => points ? indices.length : indices.length ~/ 2;

  @override
  String toString() =>
      'ModelLines(node $node, $count ${points ? 'points' : 'segments'})';
}
