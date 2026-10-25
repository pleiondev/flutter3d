import 'package:flutter3d_hardware/flutter3d_hardware.dart' show IndexWindow;

/// The part of a mesh's index buffer a `MeshNode` draws — `MeshNode.drawRange`.
///
/// **One buffer, any run of it.** A slicer that shows layers 1 to N of a
/// print uploads every layer once, ordered by layer, and moves [count] as
/// the slider moves; a build-up animation does the same with time. Nothing
/// is uploaded again and nothing is rebuilt: the draw reads a window of the
/// indices already on the device, the HAL's `IndexWindow`, on every backend.
///
/// [first] and [count] are counted in indices, not triangles, so a triangle
/// mesh wants both multiples of three. A window that reaches past the end of
/// the mesh is drawn to the end rather than refused, so a range written for a
/// longer mesh still draws after the mesh is swapped for a shorter one.
///
/// **Per pass.** The colour image draws this window — and so do the passes
/// that follow it pixel for pixel: the motion, outline and pick passes. The
/// shadow maps draw [shadow] when it is given, so a cut-away can still cast
/// the whole model's shadow, or a proxy run of the buffer cast for the rest.
final class DrawRange {
  /// [count] indices from index [first], or to the end when [count] is null;
  /// [instanceCount] instances of an instanced node, or all of them when
  /// null; [shadow] the window the shadow maps draw, or this one when null.
  const DrawRange({this.first = 0, this.count, this.instanceCount, this.shadow})
    : assert(first >= 0, 'A draw range starts at index 0 or later.'),
      assert(count == null || count >= 0, 'A draw range is not negative.'),
      assert(
        instanceCount == null || instanceCount >= 0,
        'A draw range draws no fewer than no instances.',
      );

  /// The first index drawn, from the start of the mesh's index buffer.
  final int first;

  /// How many indices are drawn from [first]; null draws to the end.
  final int? count;

  /// How many of an instanced node's instances are drawn, from the first;
  /// null draws every one. A node that is not instanced is one instance, and
  /// nought draws nothing.
  final int? instanceCount;

  /// The window the shadow maps draw; null draws the same as the colour image.
  final DrawRange? shadow;

  /// The window the shadow passes draw: [shadow], or this one.
  DrawRange get forShadow => shadow ?? this;

  /// The window of a buffer of [bound] indices this range reads: [first] and
  /// [count] held inside it.
  IndexWindow windowIn(int bound) {
    final start = first > bound ? bound : first;
    final left = bound - start;
    final n = count;
    return IndexWindow(first: start, count: n == null || n > left ? left : n);
  }

  /// How many of [available] instances this range draws.
  int instancesOf(int available) {
    final n = instanceCount;
    return n == null || n > available ? available : n;
  }

  @override
  bool operator ==(Object other) =>
      other is DrawRange &&
      other.first == first &&
      other.count == count &&
      other.instanceCount == instanceCount &&
      other.shadow == shadow;

  @override
  int get hashCode => Object.hash(first, count, instanceCount, shadow);

  @override
  String toString() =>
      'DrawRange(first: $first, count: $count'
      '${instanceCount == null ? '' : ', instanceCount: $instanceCount'}'
      '${shadow == null ? '' : ', shadow: $shadow'})';
}
