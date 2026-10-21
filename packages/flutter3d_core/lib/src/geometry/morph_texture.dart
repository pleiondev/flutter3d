import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'mesh_data.dart';

/// A mesh's morph deltas, packed the way `lib/morph.glsl` reads them.
///
/// **A texture rather than vertex attributes, and the layout is structural.**
/// The `in` declarations of `mesh.vert` *are* the vertex layout, and one layout
/// serves every model so that a lighting model costs one pipeline instead of
/// one per attribute set. Deltas as attributes would mean a second layout, and
/// with it a second vertex shader for each of six lighting models. A texture
/// costs one sampler and no layout — which is only an option because a vertex
/// stage can sample one, measured on all three backends by
/// `checkVertexTextureSampling` rather than assumed.
///
/// ## The layout
///
/// `r32g32b32a32Float`, one texel per vertex, three streams per target:
///
///     stream 0   position delta, xyz, w unused
///     stream 1   normal delta
///     stream 2   tangent delta, xyz only — w is a handedness and glTF does
///                not morph it
///
/// **A stream is [bands] rows, wrapped at the device's widest texture.** The
/// width is the vertex count up to `maxTextureDimension2D` (8192 on most
/// devices), and a mesh with more vertices continues on the stream's next
/// row: vertex v of stream s of target t is texel `(v % width,
/// (t * 3 + s) * bands + v ~/ width)`. A mesh that fits in one row is one
/// band, which is the layout this always had. One column a vertex with no
/// wrap was a texture the device refused past 8192 vertices, and an ARKit
/// head of ten thousand loaded expressionless.
///
/// Three rows always, even for a target that morphs positions alone. That
/// costs two rows of zeros and buys arithmetic instead of a lookup table: the
/// shader finds a target's first row by multiplying. A face of ten thousand
/// vertices with four targets is 10000 × 12 texels — about two megabytes, once,
/// for the life of the mesh.
///
/// **Full floats and not halves.** A delta is small next to the vertex it moves
/// — a millimetre on a model measured in metres — and a half float's precision
/// is relative to its own value, so the deltas themselves would survive. What
/// would not is the sum: eight targets at a weight apiece, each rounded, added
/// onto a position that is already large. The surface buffer paid for exactly
/// that arithmetic two days ago.
final class MorphTexture {
  MorphTexture._({
    required this.width,
    required this.height,
    required this.bands,
    required this.pixels,
    required this.targetCount,
    required this.reaches,
  });

  /// Packs [mesh]'s targets, or null when it has none.
  ///
  /// [limit] is the most targets the shader can blend — `kMorphMax` in
  /// `lib/morph.glsl`. A mesh carrying more is packed up to it rather than
  /// refused, and [dropped] says how many were left out, so a caller can warn
  /// once instead of a model failing to load over an expression nobody uses.
  ///
  /// [maxWidth] is the widest texture the device makes,
  /// `DeviceLimits.maxTextureDimension2D`; a mesh with more vertices wraps
  /// into further rows — see the class's layout. The targets kept are the
  /// first [limit], in the mesh's order.
  static MorphTexture? pack(
    MeshData mesh, {
    int limit = 8,
    int maxWidth = 8192,
  }) {
    if (mesh.morphTargets.isEmpty) return null;
    if (maxWidth < 1) {
      throw ArgumentError.value(maxWidth, 'maxWidth', 'must be at least 1');
    }

    final used = mesh.morphTargets.length < limit
        ? mesh.morphTargets.length
        : limit;
    final vertices = mesh.vertexCount;
    final width = vertices < maxWidth ? vertices : maxWidth;
    final bands = (vertices + width - 1) ~/ width;
    final height = used * rowsPerTarget * bands;
    final pixels = Float32List(width * height * 4);

    for (var t = 0; t < used; t++) {
      final target = mesh.morphTargets[t];
      final base = t * rowsPerTarget * bands;
      _stream(pixels, width, base, target.positions);
      _stream(pixels, width, base + bands, target.normals);
      _stream(pixels, width, base + bands * 2, target.tangents);
    }

    return MorphTexture._(
      width: width,
      height: height,
      bands: bands,
      pixels: pixels,
      targetCount: used,
      reaches: <Aabb3>[
        for (var t = 0; t < used; t++) mesh.morphTargets[t].displacement,
      ],
    );
  }

  /// Rows one target occupies. Matches `kMorphRows` in `lib/morph.glsl`, and
  /// the two have to move together.
  static const int rowsPerTarget = 3;

  /// Three floats a vertex into a stream's rows of four-float texels, from
  /// [row] on.
  ///
  /// The rows of one stream are consecutive, so vertex v lands at texel
  /// `row * width + v` — `v % width` across and `v ~/ width` down — and one
  /// running offset writes the wrap. A null stream leaves the rows as zeros,
  /// which is what a target that morphs only positions means: the shader adds
  /// nothing to the normal.
  static void _stream(
    Float32List pixels,
    int width,
    int row,
    Float32List? deltas,
  ) {
    if (deltas == null) return;
    final start = row * width * 4;
    final count = deltas.length ~/ 3;
    for (var v = 0; v < count; v++) {
      final from = v * 3;
      final into = start + v * 4;
      pixels[into] = deltas[from];
      pixels[into + 1] = deltas[from + 1];
      pixels[into + 2] = deltas[from + 2];
    }
  }

  /// Width in texels: one column per vertex of the mesh, up to the device's
  /// widest texture.
  final int width;

  /// Height in texels: [rowsPerTarget] streams per packed target, [bands]
  /// rows each.
  final int height;

  /// Rows one stream takes: the vertex count over [width], rounded up. One
  /// for a mesh no wider than the device's widest texture. The renderer
  /// hands it to the shader in `MorphInfo.morph_params.w`.
  final int bands;

  /// The texels, four floats each, ready for `createTextureFromPixels`.
  final Float32List pixels;

  /// How many targets are in the texture, which is what the shader is told.
  final int targetCount;

  /// How far each packed target moves the vertex it moves most, so a bounding
  /// box can be told what an expression reaches — see `MorphState.reach`.
  final List<Aabb3> reaches;

  /// How many the mesh had that did not fit.
  int dropped(MeshData mesh) => mesh.morphTargets.length - targetCount;

  /// [pixels] as bytes for upload, a view rather than a copy.
  ByteData get bytes =>
      pixels.buffer.asByteData(pixels.offsetInBytes, pixels.lengthInBytes);

  @override
  String toString() =>
      'MorphTexture($targetCount targets, $width x $height texels)';
}
