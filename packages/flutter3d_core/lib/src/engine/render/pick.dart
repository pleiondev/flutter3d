import '../scene/mesh_node.dart';

/// What `Renderer.pick` is asked: a point of the frame.
///
/// **The question grows by fields, never by a second method.** A minor adds
/// what a pick may ask (a radius, a layer mask, a wish for depth) as optional
/// fields here, and what it reports (an instance, a depth, a world position,
/// a contributor) as fields of [PickResult]; a caller written against 1.0
/// asks and reads the same way.
final class PickRequest {
  /// A question about the point [u], [v] of the frame.
  const PickRequest(this.u, this.v);

  /// Where across the frame, as a 0..1 fraction of its width from the left.
  /// A point outside 0..1 is clamped to the frame's edge.
  final double u;

  /// Where down the frame, as a 0..1 fraction of its height from the top.
  final double v;
}

/// What `Renderer.pick` answers: what is drawn at the point asked.
///
/// A pick that finds nothing answers null rather than a result with no
/// node, so every result names what was hit.
final class PickResult {
  /// The answer that [node] is drawn at the point.
  const PickResult(this.node);

  /// The mesh whose pixel is under the point. An instanced batch answers as
  /// the batch.
  final MeshNode node;
}
