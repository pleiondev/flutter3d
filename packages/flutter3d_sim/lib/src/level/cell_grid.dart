/// A world cut into square cells of one size, each keyed by where it lies:
/// the grid a streamed level is split along and loaded by.
library;

import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition;

/// Which cell of a [WorldCellGrid]: whole steps of the grid's size from its
/// origin, along X and Z, and along Y for a layered grid.
///
/// **A key, not a place.** Integers, so two positions a millimetre apart
/// on either side of an edge get different keys and two in one cell the
/// same, at any distance from the origin; the grid turns a key back into a
/// place ([WorldCellGrid.cornerOf]).
final class CellKey implements Comparable<CellKey> {
  /// The cell [x] steps along X and [z] along Z from the grid's origin,
  /// and [y] up for a layered grid (0 for a grid of columns).
  const CellKey(this.x, this.z, {this.y = 0});

  /// Reads back what [name] wrote, or null for a string that is not a
  /// cell's name.
  static CellKey? tryParse(String name) {
    final parts = name.split('_');
    if (parts.length != 2 && parts.length != 3) return null;
    final numbers = <int>[];
    for (final part in parts) {
      final number = int.tryParse(part);
      if (number == null) return null;
      numbers.add(number);
    }
    return numbers.length == 2
        ? CellKey(numbers[0], numbers[1])
        : CellKey(numbers[0], numbers[2], y: numbers[1]);
  }

  /// Steps along X.
  final int x;

  /// Steps along Y, which is up; 0 in a grid of columns.
  final int y;

  /// Steps along Z.
  final int z;

  /// The stable name a file, a snapshot or a log writes for this cell:
  /// `x_z` for a column, `x_y_z` for a layered cell off the ground layer.
  String get name => y == 0 ? '${x}_$z' : '${x}_${y}_$z';

  /// X first, then Z, then Y: the order a split lists its cells in, so
  /// what is written from them is the same on every run.
  @override
  int compareTo(CellKey other) {
    final byX = x.compareTo(other.x);
    if (byX != 0) return byX;
    final byZ = z.compareTo(other.z);
    return byZ != 0 ? byZ : y.compareTo(other.y);
  }

  @override
  bool operator ==(Object other) =>
      other is CellKey && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'CellKey($name)';
}

/// Square cells of [size] metres from [origin], in columns that run the
/// whole height of the world, or in cubes when [layered].
///
/// **Columns by default**, because most streamed worlds are walked across
/// rather than climbed: a tower stays one cell, and a step off a cliff
/// loads nothing new. A world that is deep as well as wide (a cave system,
/// a space station) asks for [layered].
///
/// **Measured in doubles, keyed in integers.** A position is turned into
/// its offset from [origin] in doubles before it is divided, so a cell edge
/// ten thousand kilometres out is still exact to the millimetre, by
/// CONTRACTS' **World positions are `WorldPosition`**.
///
/// [distanceTo] and [cellsWithin] have the shapes a streaming scheduler
/// takes as functions (`CellStreamer` in `flutter3d_core`), so a grid's
/// tear-offs are handed to it as they are.
final class WorldCellGrid {
  /// Cells of [size] metres a side, counted from [origin], in columns or,
  /// when [layered], in cubes.
  ///
  /// Throws an [ArgumentError] for a size that is not a positive, finite
  /// number of metres.
  WorldCellGrid(
    this.size, {
    this.origin = WorldPosition.origin,
    this.layered = false,
  }) {
    if (!(size > 0) || !size.isFinite) {
      throw ArgumentError.value(size, 'size', 'a cell is a positive size');
    }
  }

  /// The length of a cell's side, in metres.
  final double size;

  /// Where cell `(0, 0)`'s lowest corner is.
  final WorldPosition origin;

  /// Whether the grid is cut in height too; false gives columns.
  final bool layered;

  /// The cell [position] lies in. A position on an edge belongs to the cell
  /// it is the lowest corner of.
  CellKey cellOf(WorldPosition position) {
    final offset = position.relativeTo(origin);
    return CellKey(
      (offset.x / size).floor(),
      (offset.z / size).floor(),
      y: layered ? (offset.y / size).floor() : 0,
    );
  }

  /// [cell]'s lowest corner: its least X, Z and, when [layered], Y. A
  /// column's corner is at the origin's height.
  WorldPosition cornerOf(CellKey cell) => WorldPosition(
    origin.x + cell.x * size,
    origin.y + (layered ? cell.y * size : 0),
    origin.z + cell.z * size,
  );

  /// The middle of [cell]; a column's at the origin's height.
  WorldPosition centerOf(CellKey cell) =>
      cornerOf(cell).translated(size / 2, layered ? size / 2 : 0, size / 2);

  /// How far [from] is from the nearest point of [cell], in metres: 0
  /// inside it. A column is measured across the ground alone.
  double distanceTo(CellKey cell, WorldPosition from) {
    final corner = cornerOf(cell);
    double gap(double at, double low) =>
        at < low ? low - at : (at > low + size ? at - low - size : 0.0);
    final dx = gap(from.x, corner.x);
    final dz = gap(from.z, corner.z);
    final dy = layered ? gap(from.y, corner.y) : 0.0;
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }

  /// Every cell some point of which is within [radius] metres of [center],
  /// nearest first, ties in key order; none for a negative radius.
  ///
  /// Throws an [ArgumentError] for a radius that is not a finite number:
  /// every cell of an endless world is not a list.
  List<CellKey> cellsWithin(WorldPosition center, double radius) {
    if (!radius.isFinite) {
      throw ArgumentError.value(radius, 'radius', 'a radius is finite');
    }
    if (radius < 0) return const <CellKey>[];
    final low = cellOf(center.translated(-radius, -radius, -radius));
    final high = cellOf(center.translated(radius, radius, radius));
    final found =
        <(double, CellKey)>[
          for (var x = low.x; x <= high.x; x++)
            for (var z = low.z; z <= high.z; z++)
              for (var y = low.y; y <= high.y; y++)
                if (distanceTo(CellKey(x, z, y: y), center) case final distance
                    when distance <= radius)
                  (distance, CellKey(x, z, y: y)),
        ]..sort((a, b) {
          final nearer = a.$1.compareTo(b.$1);
          return nearer != 0 ? nearer : a.$2.compareTo(b.$2);
        });
    return <CellKey>[for (final (_, cell) in found) cell];
  }

  @override
  String toString() =>
      'WorldCellGrid($size m${layered ? ', layered' : ''} from $origin)';
}
