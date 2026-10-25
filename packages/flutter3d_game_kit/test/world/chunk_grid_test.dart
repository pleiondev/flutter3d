/// The pieces of an open world built round the eye, by cell.
///
///     flutter test test/world/chunk_grid_test.dart
///
/// What comes into reach is built, nearest first and within a budget; what
/// leaves it is dropped; nothing in reach is dropped and nothing is built
/// twice.
library;

import 'package:flutter3d_game_kit/world.dart';
import 'package:test/test.dart';

/// A grid that records what it built and dropped.
final class _Log {
  final List<ChunkCell> built = <ChunkCell>[];
  final List<ChunkCell> dropped = <ChunkCell>[];

  late final ChunkGrid<String> grid = ChunkGrid<String>(
    // Mutation: hand the builder the bare cell, and a ring or a budget a
    // later minor adds has nowhere to go.
    build: (ChunkGridBuild request) {
      built.add(request.cell);
      return '${request.cell}';
    },
    drop: (d) => dropped.add(d.cell),
  );
}

void main() {
  test('cover keeps a rectangle built and drops what left it', () {
    final log = _Log();
    log.grid.cover(const ChunkCell(0, 0), const ChunkCell(1, 1));
    expect(log.grid.length, 4);
    log.built.clear();
    log.grid.cover(const ChunkCell(1, 0), const ChunkCell(2, 1));
    expect(
      log.dropped,
      unorderedEquals(<ChunkCell>[
        const ChunkCell(0, 0),
        const ChunkCell(0, 1),
      ]),
    );
    expect(
      log.built,
      unorderedEquals(<ChunkCell>[
        const ChunkCell(2, 0),
        const ChunkCell(2, 1),
      ]),
    );
    expect(log.grid[const ChunkCell(1, 1)], 'ChunkCell(1, 1)');
  });

  test('coverAround builds the cells in reach, nearest first', () {
    final log = _Log();
    log.grid.coverAround(5.0, 5.0, cellSize: 10.0, radius: 12.0);
    // The cell under the eye first.
    expect(log.built.first, const ChunkCell(0, 0));
    // Every cell within 12 m of (5, 5) and none further: the eight round
    // it, and none of the next ring, whose nearest edge is 15 m away.
    expect(log.grid.length, 9);
    for (final cell in log.grid.cells) {
      expect(cell.x.abs() <= 1 && cell.z.abs() <= 1, isTrue, reason: '$cell');
    }
  });

  test('a small move builds and drops nothing', () {
    final log = _Log();
    log.grid.coverAround(5.0, 5.0, cellSize: 10.0, radius: 12.0);
    log.built.clear();
    log.grid.coverAround(5.5, 4.5, cellSize: 10.0, radius: 12.0);
    expect(log.built, isEmpty);
    expect(log.dropped, isEmpty);
  });

  test('a teleport spreads its building over the budget', () {
    final log = _Log();
    log.grid.coverAround(5.0, 5.0, cellSize: 10.0, radius: 12.0);
    log.built.clear();
    log.grid.coverAround(1005.0, 5.0, cellSize: 10.0, radius: 12.0, budget: 2);
    // Everything behind is dropped at once; ahead, two this frame.
    expect(log.dropped, hasLength(9));
    expect(log.built, <ChunkCell>[
      const ChunkCell(100, 0),
      ...log.built.skip(1),
    ]);
    expect(log.built, hasLength(2));
    for (var frame = 0; frame < 4; frame++) {
      log.grid.coverAround(
        1005.0,
        5.0,
        cellSize: 10.0,
        radius: 12.0,
        budget: 2,
      );
    }
    expect(log.grid.length, 9);
    expect(log.built, hasLength(9), reason: 'none built twice');
  });

  test('clear drops everything', () {
    final log = _Log();
    log.grid.cover(const ChunkCell(0, 0), const ChunkCell(2, 2));
    log.grid.clear();
    expect(log.grid.length, 0);
    expect(log.dropped, hasLength(9));
  });
}
