import 'package:flutter3d_game_kit/world.dart'
    show ChunkCell, ChunkGrid, ChunkGridBuild, ChunkGridDrop;

/// The pieces of an endless world that are built right now, by index: a
/// river's stretches, a road's segments, a scrolling level's screens.
///
/// **What every game that scrolls wrote by hand.** Build what comes into
/// view, let go of what has left it, rebuild from scratch on a restart, and
/// find the one piece a point falls in. Each got the edges wrong once: a
/// piece dropped while still in view behind the player, or built twice when
/// the window moved by less than a piece. [cover] is the one place that
/// decides, and the game says only how a piece is built and let go.
///
/// A plain class rather than a component: what a piece holds (scene nodes,
/// Flame components, buffers) is the game's, and [build] and [drop] are
/// where it adds and removes them. Call [cover] from the game's `update`,
/// with the range of indices the camera can see.
///
/// **One row of `ChunkGrid`.** The open world's streamer keeps cells on two
/// axes by the same rule; this one keeps the cells of row nought, so the
/// edges a scrolling game and a walking one get right are decided in one
/// place.
final class ChunkStreamer<C> {
  /// A streamer holding no pieces yet, making them with [build] and letting
  /// them go with [drop].
  ChunkStreamer({required this.build, required this.drop}) {
    _grid = ChunkGrid<C>(
      build: (ChunkGridBuild request) => build(request.cell.x),
      drop: (ChunkGridDrop<C> gone) =>
          drop(ChunkDrop<C>(index: gone.cell.x, chunk: gone.chunk)),
    );
  }

  /// Makes the piece at an index, adding whatever it holds to the game.
  final C Function(int index) build;

  /// Takes the piece at an index out of the game, and lets go of what it
  /// holds.
  final void Function(ChunkDrop<C> dropped) drop;

  late final ChunkGrid<C> _grid;

  /// The piece at [index], if it is built.
  C? operator [](int index) => _grid[ChunkCell(index, 0)];

  /// The indices built, in no particular order.
  Iterable<int> get indices => _grid.cells.map((ChunkCell cell) => cell.x);

  /// The pieces built, in no particular order.
  Iterable<C> get chunks => _grid.chunks;

  /// Makes the pieces from [from] to [to] inclusive the ones built: drops
  /// every other, then builds the missing ones in order of index, so a
  /// piece's [build] can look at the one before it.
  void cover(int from, int to) =>
      _grid.cover(ChunkCell(from, 0), ChunkCell(to, 0));

  /// Drops every piece: for a restart, which [cover] then builds afresh.
  void clear() => _grid.clear();
}

/// What [ChunkStreamer.drop] is handed: the piece let go, and its index.
///
/// **One object, so a minor can say more** (why it was dropped: out of
/// view, or a restart) without breaking a game written against 1.0.
final class ChunkDrop<C> {
  /// [chunk], built at [index].
  const ChunkDrop({required this.index, required this.chunk});

  /// The index the piece was built at.
  final int index;

  /// The piece, to take out of the game.
  final C chunk;
}
