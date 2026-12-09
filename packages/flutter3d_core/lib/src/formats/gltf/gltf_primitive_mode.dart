import 'dart:typed_data';

import '../format_exceptions.dart';

/// glTF primitive topology.
///
/// The conversion to a triangle list lives here rather than as a static helper on
/// the loader: it is entirely determined by the topology, and keeping it on the
/// enum means the switch is exhaustive by construction.
///
/// **Closed for good**: glTF 2.0's seven primitive modes, numbered by the
/// format: the specification is versioned, and a file naming an eighth is not
/// glTF 2.0. No member can be added without changing what the type means, so it
/// stays an enum and a `switch` over it may name every case.
enum GltfPrimitiveMode {
  /// Each index a point; makes no triangles.
  points(0),

  /// Each pair of indices a line; makes no triangles.
  lines(1),

  /// A closed polyline through the indices; makes no triangles.
  lineLoop(2),

  /// An open polyline through the indices; makes no triangles.
  lineStrip(3),

  /// Each three indices a triangle, the default.
  triangles(4),

  /// A triangle for each index after the first two, sharing an edge with
  /// the one before.
  triangleStrip(5),

  /// A triangle for each index after the first two, all sharing the first.
  triangleFan(6);

  const GltfPrimitiveMode(this.code);

  /// The number glTF's `primitive.mode` writes for this topology.
  final int code;

  /// Returns the mode glTF numbers [code]. Throws a [GltfFormatException]
  /// for a number outside nought to six.
  static GltfPrimitiveMode fromCode(int code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    throw GltfFormatException('Unknown glTF primitive mode $code.');
  }

  /// Whether this topology produces triangles at all.
  bool get isTriangles =>
      this == triangles || this == triangleStrip || this == triangleFan;

  /// Whether this topology draws segments: [lines], [lineStrip], [lineLoop].
  bool get isLines => this == lines || this == lineStrip || this == lineLoop;

  /// Rewrites the indices of a line topology as separate segments, each two
  /// indices one — what `ModelLines` holds. [points] comes back as it is,
  /// one index a point; a triangle topology makes no segments.
  ///
  /// A trailing index that completes no segment is dropped, as one that
  /// completes no triangle is; a strip or a loop of fewer than two indices
  /// draws nothing, and a loop of two draws its one segment there and back.
  Uint32List toLineList(Uint32List indices) {
    switch (this) {
      case GltfPrimitiveMode.points:
        return indices;

      case GltfPrimitiveMode.lines:
        final usable = indices.length - indices.length % 2;
        return usable == indices.length
            ? indices
            : Uint32List.sublistView(indices, 0, usable);

      case GltfPrimitiveMode.lineStrip:
      case GltfPrimitiveMode.lineLoop:
        if (indices.length < 2) return Uint32List(0);
        final closed = this == GltfPrimitiveMode.lineLoop;
        final segments = indices.length - 1 + (closed ? 1 : 0);
        final out = Uint32List(segments * 2);
        for (var i = 0; i < segments; i++) {
          out
            ..[i * 2] = indices[i]
            ..[i * 2 + 1] = indices[(i + 1) % indices.length];
        }
        return out;

      case GltfPrimitiveMode.triangles:
      case GltfPrimitiveMode.triangleStrip:
      case GltfPrimitiveMode.triangleFan:
        return Uint32List(0);
    }
  }

  /// Rewrites the indices as an ordinary triangle list.
  ///
  /// Doing it here keeps the renderer on a single primitive type and avoids a
  /// pipeline permutation per topology, which matters when pipelines are built
  /// ahead of time.
  Uint32List toTriangleList(Uint32List indices) {
    switch (this) {
      case GltfPrimitiveMode.triangles:
        // Trailing indices that do not complete a triangle are dropped.
        final usable = indices.length - (indices.length % 3);
        return usable == indices.length
            ? indices
            : Uint32List.sublistView(indices, 0, usable);

      case GltfPrimitiveMode.triangleStrip:
        if (indices.length < 3) return Uint32List(0);
        final out = Uint32List((indices.length - 2) * 3);
        var w = 0;
        for (var i = 0; i + 2 < indices.length; i++) {
          // Every other triangle is wound backwards; swapping two indices
          // restores a consistent orientation for the whole strip.
          if (i.isEven) {
            out[w++] = indices[i];
            out[w++] = indices[i + 1];
            out[w++] = indices[i + 2];
          } else {
            out[w++] = indices[i + 1];
            out[w++] = indices[i];
            out[w++] = indices[i + 2];
          }
        }
        return out;

      case GltfPrimitiveMode.triangleFan:
        if (indices.length < 3) return Uint32List(0);
        final out = Uint32List((indices.length - 2) * 3);
        var w = 0;
        for (var i = 1; i + 1 < indices.length; i++) {
          out[w++] = indices[0];
          out[w++] = indices[i];
          out[w++] = indices[i + 1];
        }
        return out;

      case GltfPrimitiveMode.points:
      case GltfPrimitiveMode.lines:
      case GltfPrimitiveMode.lineLoop:
      case GltfPrimitiveMode.lineStrip:
        return Uint32List(0);
    }
  }
}
