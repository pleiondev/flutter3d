import 'dart:typed_data';

import '../scene/mesh_node.dart';

/// Which mesh drew every pixel of one frame — what
/// `Renderer.captureObjectIds` answers with.
///
/// **The pick pass read back whole.** `Renderer.pickPixel` asks the id
/// target for one pixel; this is the same target, the same ids and the same
/// rules — a masked hole is a hole, a blended surface counts as a surface, an
/// instanced batch is one id with its instance beside it in [instances] —
/// kept for the whole frame, so a tool with no
/// pointer can ask what is on the screen everywhere at once: how many pixels
/// a wall owns, where on the screen it is, and what stands in front of it.
///
/// **Drawn with the engine's own vertex stages**, the plain, skinned and
/// instanced ones, never a material's: geometry a material's vertex block
/// moves — a wave, glyphs laid along a path, a polyline widened on screen —
/// is named where it was built, not where it was drawn, and a polyline's
/// band, which only its own stage widens, owns no pixel here at all. The
/// velocity pass makes the same choice, and `Raycaster` the same answer on
/// the CPU.
///
/// Rows run from the top, like every picture this engine reads back.
final class ObjectIdFrame {
  /// A [width] by [height] frame of [ids], with the [nodes] they name and,
  /// optionally, the [instances] of the batches among them.
  const ObjectIdFrame({
    required this.width,
    required this.height,
    required this.ids,
    required this.nodes,
    this.instances,
  });

  /// Width of the frame in pixels.
  final int width;

  /// Height of the frame in pixels.
  final int height;

  /// One id per pixel, row-major from the top: zero where nothing was drawn,
  /// otherwise a one-based index into [nodes].
  final Uint32List ids;

  /// Every mesh the id pass drew this frame, in the order drawn. Id `n` is
  /// `nodes[n - 1]`.
  final List<MeshNode> nodes;

  /// One instance index per pixel, row-major from the top, beside [ids]:
  /// which copy of an instanced batch drew the pixel, and -1 where the mesh
  /// there is not instanced or nothing was drawn. Null for a frame built
  /// without them, which answers every pixel's instance as null.
  ///
  /// `Renderer.captureObjectIds` always fills it.
  final Int32List? instances;

  /// The id at ([x], [y]), zero for nothing.
  int idAt(int x, int y) => ids[y * width + x];

  /// The mesh drawn at ([x], [y]), or null where nothing was.
  MeshNode? nodeAt(int x, int y) {
    final id = idAt(x, y);
    return id == 0 ? null : nodes[id - 1];
  }

  /// Which instance of the batch at ([x], [y]) drew the pixel — its index
  /// in the batch, as `PickResult.instanceIndex` answers it — or null where the
  /// mesh there is not instanced, or nothing was drawn.
  int? instanceAt(int x, int y) {
    final instance = instances?[y * width + x] ?? -1;
    return instance < 0 ? null : instance;
  }

  /// How many pixels each id owns, indexed by id; entry zero is the pixels
  /// nothing reached.
  Uint32List pixelCounts() {
    final counts = Uint32List(nodes.length + 1);
    for (final id in ids) {
      counts[id]++;
    }
    return counts;
  }
}
