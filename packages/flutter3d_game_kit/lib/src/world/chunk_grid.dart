import 'dart:math' as math;

/// The pieces of an open world that are built right now, by square cell on
/// the ground: grass, rocks, trees, the ground's own tiles.
///
/// **What a scrolling game's streamer is, on two axes.** A level that
/// scrolls one way keeps a range of indices built; a world the player walks
/// across keeps a patch of cells round them. The rule is the same: build
/// what comes into reach, let go of what has left it, never drop a piece
/// still in reach nor build one twice, and [cover] or [coverAround] is the
/// one place that decides. The game says only how a piece is built and let
/// go.
///
/// A plain class: what a piece holds (scene nodes, instances, buffers) is
/// the game's, and [build] and [drop] are where it adds and removes them.
/// Call [coverAround] once a frame with where the eye is.
final class ChunkGrid<C> {
  /// A grid holding no pieces yet, making them with [build] and letting
  /// them go with [drop].
  ChunkGrid({required this.build, required this.drop});

  /// Makes the piece at the request's cell, adding whatever it holds to the
  /// game.
  final C Function(ChunkGridBuild request) build;

  /// Takes the piece at a cell out of the game, and lets go of what it
  /// holds.
  final void Function(ChunkGridDrop<C> dropped) drop;

  final Map<ChunkCell, C> _chunks = <ChunkCell, C>{};

  /// The piece at [cell], if it is built.
  C? operator [](ChunkCell cell) => _chunks[cell];

  /// The cells built, in no particular order.
  Iterable<ChunkCell> get cells => _chunks.keys;

  /// The pieces built, in no particular order.
  Iterable<C> get chunks => _chunks.values;

  /// How many pieces are built.
  int get length => _chunks.length;

  /// Makes the cells from [min] to [max], inclusive on both axes, the ones
  /// built: drops every other, then builds the missing ones row by row.
  void cover(ChunkCell min, ChunkCell max) {
    _dropWhere((c) => c.x < min.x || c.x > max.x || c.z < min.z || c.z > max.z);
    for (var z = min.z; z <= max.z; z++) {
      for (var x = min.x; x <= max.x; x++) {
        final cell = ChunkCell(x, z);
        if (!_chunks.containsKey(cell)) {
          _chunks[cell] = build(ChunkGridBuild(cell: cell));
        }
      }
    }
  }

  /// Keeps built the cells of [cellSize] metres a side that come within
  /// [radius] metres of `(x, z)`: drops every other, then builds the
  /// missing ones nearest first, at most [budget] of them when given, so a
  /// teleport spreads its building over several frames rather than one.
  ///
  /// Cell `(i, j)` covers `[i·cellSize, (i+1)·cellSize)` along x and the
  /// same along z.
  void coverAround(
    double x,
    double z, {
    required double cellSize,
    required double radius,
    int? budget,
  }) {
    assert(cellSize > 0.0 && radius >= 0.0);
    double distance(ChunkCell c) {
      final x0 = c.x * cellSize, z0 = c.z * cellSize;
      final dx = x < x0 ? x0 - x : (x > x0 + cellSize ? x - x0 - cellSize : 0);
      final dz = z < z0 ? z0 - z : (z > z0 + cellSize ? z - z0 - cellSize : 0);
      return math.sqrt(dx * dx + dz * dz);
    }

    _dropWhere((c) => distance(c) > radius);
    final lowX = ((x - radius) / cellSize).floor();
    final highX = ((x + radius) / cellSize).floor();
    final lowZ = ((z - radius) / cellSize).floor();
    final highZ = ((z + radius) / cellSize).floor();
    final missing = <(ChunkCell, double)>[
      for (var j = lowZ; j <= highZ; j++)
        for (var i = lowX; i <= highX; i++)
          if (!_chunks.containsKey(ChunkCell(i, j)))
            if (distance(ChunkCell(i, j)) case final d when d <= radius)
              (ChunkCell(i, j), d),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final count = budget == null
        ? missing.length
        : math.min(budget, missing.length);
    for (final (cell, _) in missing.take(count)) {
      _chunks[cell] = build(ChunkGridBuild(cell: cell));
    }
  }

  /// Drops every piece: for a restart, which the next cover builds afresh.
  void clear() => _dropWhere((_) => true);

  void _dropWhere(bool Function(ChunkCell cell) leaving) {
    for (final cell in _chunks.keys.where(leaving).toList()) {
      drop(ChunkGridDrop<C>(cell: cell, chunk: _chunks.remove(cell) as C));
    }
  }
}

/// A square of the ground, by its column [x] and row [z].
final class ChunkCell {
  /// The cell in column [x] and row [z].
  const ChunkCell(this.x, this.z);

  /// Its column, along +X.
  final int x;

  /// Its row, along +Z.
  final int z;

  @override
  bool operator ==(Object other) =>
      other is ChunkCell && other.x == x && other.z == z;

  @override
  int get hashCode => Object.hash(x, z);

  @override
  String toString() => 'ChunkCell($x, $z)';
}

/// What [ChunkGrid.build] is handed: the cell to build.
///
/// **One object, as [ChunkGridDrop] is, so a minor can say more** (how far
/// the cell is from the eye, the ring of detail it falls in, the frame's
/// budget) without breaking a game written against 1.0.
final class ChunkGridBuild {
  /// The piece at [cell].
  const ChunkGridBuild({required this.cell});

  /// The cell to build the piece at.
  final ChunkCell cell;
}

/// What [ChunkGrid.drop] is handed: the piece let go, and its cell.
///
/// **One object, so a minor can say more** (why it was dropped) without
/// breaking a game written against 1.0.
final class ChunkGridDrop<C> {
  /// [chunk], built at [cell].
  const ChunkGridDrop({required this.cell, required this.chunk});

  /// The cell the piece was built at.
  final ChunkCell cell;

  /// The piece, to take out of the game.
  final C chunk;
}
