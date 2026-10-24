/// The level as columns of solid voxels, and the filters that decide which
/// tops of them are floors.
///
/// **Sampled at cell centres, the way `NavGrid` samples.** A brush gives a
/// column a floor only when the column's centre is inside it; a brush that
/// only clips the column still fills it, as a span nobody stands on. That is
/// `NavGrid`'s rule — a thin wall crossing a cell blocks it even when no
/// centre lands inside — said in spans, and it is why the two bakes of one
/// level can be held against each other cell by cell.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart';

import '../../level/brush.dart';
import '../../level/heightfield.dart';
import '../../math/tolerances.dart';
import 'nav_triangles.dart';
import 'navmesh_config.dart';

/// The area of a span nobody walks on.
const int nullArea = 0;

/// One run of solid voxels in a column, `[min, max)` in voxels.
final class SolidSpan {
  /// A span from voxel [min] up to, not including, [max], topped by
  /// [area].
  SolidSpan(this.min, this.max, this.area);

  /// The lowest voxel of the run, counted up from the lattice's origin.
  final int min;

  /// The voxel just above the run: the span's top, where a floor would be.
  final int max;

  /// What the top of this span is, as a walking surface; [nullArea] when it
  /// is not one. The one field the filters change.
  int area;
}

/// The lattice a mesh is baked on: where its corner is and how many cells.
///
/// Taken from the level when a mesh is first baked — its corner at the least
/// x and z any solid brush reaches, its count the extent over the cell size
/// rounded up, terrain widening it — and kept by the mesh, so that a part of
/// it baked again later lands on the same cells.
final class NavLattice {
  /// A lattice with its lowest corner at the origin given and [columns] by
  /// [rows] cells.
  const NavLattice({
    required this.originX,
    required this.originY,
    required this.originZ,
    required this.columns,
    required this.rows,
  });

  /// The lattice of [brushes]' solid ones and [ground] — `NavGrid.bake`'s —
  /// widened to [triangles] when given, with a voxel of room under their
  /// lowest point for the floor laid there.
  factory NavLattice.of(
    Iterable<Brush> brushes, {
    required NavMeshSettings settings,
    Heightfield? ground,
    NavTriangles? triangles,
  }) {
    final solid = <Brush>[
      for (final brush in brushes)
        if (brush.solid) brush,
    ];
    final meshed = triangles == null || triangles.isEmpty
        ? null
        : _trianglesBox(triangles, settings.cellHeight);
    if (solid.isEmpty && ground == null && meshed == null) return empty;
    final samples = ground?.copyOfSamples();
    final groundLow = samples == null || samples.isEmpty
        ? null
        : samples.reduce(math.min).toDouble();
    final brushed = solid.fold(
      ground == null
          ? const _PlanBox(
              minX: double.infinity,
              minY: double.infinity,
              minZ: double.infinity,
              maxX: double.negativeInfinity,
              maxZ: double.negativeInfinity,
            )
          : _PlanBox(
              minX: ground.origin.x,
              minY: groundLow!,
              minZ: ground.origin.z,
              maxX: ground.origin.x + ground.width,
              maxZ: ground.origin.z + ground.depth,
            ),
      (box, brush) => _PlanBox(
        minX: math.min(box.minX, brush.min.x),
        minY: math.min(box.minY, brush.min.y),
        minZ: math.min(box.minZ, brush.min.z),
        maxX: math.max(box.maxX, brush.max.x),
        maxZ: math.max(box.maxZ, brush.max.z),
      ),
    );
    final box = meshed == null ? brushed : brushed.union(meshed);
    final cs = settings.cellSize;
    return NavLattice(
      originX: box.minX,
      originY: box.minY,
      originZ: box.minZ,
      columns: math.max(1, ((box.maxX - box.minX) / cs).ceil()),
      rows: math.max(1, ((box.maxZ - box.minZ) / cs).ceil()),
    );
  }

  /// Nothing to stand on: no columns.
  static const NavLattice empty = NavLattice(
    originX: 0.0,
    originY: 0.0,
    originZ: 0.0,
    columns: 0,
    rows: 0,
  );

  /// The world position of voxel `(0, 0, 0)`'s lowest corner: its X, in
  /// metres.
  final double originX;

  /// That corner's Y, in metres.
  final double originY;

  /// That corner's Z, in metres.
  final double originZ;

  /// Count of cells along X; nought for [empty].
  final int columns;

  /// Count of cells along Z; nought for [empty].
  final int rows;

  /// Whether the lattice has no cells at all.
  bool get isEmpty => columns == 0 || rows == 0;

  @override
  bool operator ==(Object other) =>
      other is NavLattice &&
      other.originX == originX &&
      other.originY == originY &&
      other.originZ == originZ &&
      other.columns == columns &&
      other.rows == rows;

  @override
  int get hashCode => Object.hash(originX, originY, originZ, columns, rows);
}

/// The bounds [NavLattice.of] gathers over the brushes and the ground: the
/// lowest corner and the far side in plan, in metres.
final class _PlanBox {
  const _PlanBox({
    required this.minX,
    required this.minY,
    required this.minZ,
    required this.maxX,
    required this.maxZ,
  });

  /// The lowest corner's x, in metres.
  final double minX;

  /// The lowest corner's y, in metres.
  final double minY;

  /// The lowest corner's z, in metres.
  final double minZ;

  /// The far side's x, in metres.
  final double maxX;

  /// The far side's z, in metres.
  final double maxZ;

  /// The box round this and [other].
  _PlanBox union(_PlanBox other) => _PlanBox(
    minX: math.min(minX, other.minX),
    minY: math.min(minY, other.minY),
    minZ: math.min(minZ, other.minZ),
    maxX: math.max(maxX, other.maxX),
    maxZ: math.max(maxZ, other.maxZ),
  );
}

/// The box round [triangles]' vertices, its floor a voxel of [cellHeight]
/// below the lowest, so a floor face there has a voxel of solid under it.
_PlanBox _trianglesBox(NavTriangles triangles, double cellHeight) {
  final p = triangles.positions;
  var minX = double.infinity;
  var minY = double.infinity;
  var minZ = double.infinity;
  var maxX = double.negativeInfinity;
  var maxZ = double.negativeInfinity;
  for (final i in triangles.indices) {
    minX = math.min(minX, p[i * 3]);
    minY = math.min(minY, p[i * 3 + 1]);
    minZ = math.min(minZ, p[i * 3 + 2]);
    maxX = math.max(maxX, p[i * 3]);
    maxZ = math.max(maxZ, p[i * 3 + 2]);
  }
  return _PlanBox(
    minX: minX,
    minY: minY - cellHeight,
    minZ: minZ,
    maxX: maxX,
    maxZ: maxZ,
  );
}

/// A rectangle of a lattice's columns, `[x0, x1)` by `[z0, z1)` — or of its
/// tiles, where the caller says so.
final class NavWindow {
  /// The rectangle from column [x0], row [z0] up to, not including, column
  /// [x1], row [z1].
  const NavWindow({
    required this.x0,
    required this.z0,
    required this.x1,
    required this.z1,
  });

  /// The first column, counted from the lattice's column nought.
  final int x0;

  /// The first row, counted from the lattice's row nought.
  final int z0;

  /// The column past the last.
  final int x1;

  /// The row past the last.
  final int z1;
}

/// Solid voxels, column by column, lowest span first.
final class SpanField {
  SpanField._({
    required this.originX,
    required this.originY,
    required this.originZ,
    required this.cellSize,
    required this.cellHeight,
    required this.columns,
    required this.rows,
    required this.offsetX,
    required this.offsetZ,
    required this.spans,
  });

  /// The world position of the lattice's voxel `(0, 0, 0)`'s lowest corner —
  /// the lattice's, not this field's first column's, when the field is a
  /// window onto it. Its X, in metres.
  final double originX;

  /// That corner's Y, in metres.
  final double originY;

  /// That corner's Z, in metres.
  final double originZ;

  /// A voxel's side across the ground, in metres.
  final double cellSize;

  /// A voxel's height, in metres.
  final double cellHeight;

  /// Count of this field's columns along X.
  final int columns;

  /// Count of this field's rows along Z.
  final int rows;

  /// The lattice column and row of this field's column `(0, 0)`.
  final int offsetX;

  /// The lattice row of this field's row nought.
  final int offsetZ;

  /// Per column, `cz * columns + cx`, merged and sorted by height.
  final List<List<SolidSpan>> spans;

  /// Whether the field has no columns at all.
  bool get isEmpty => columns == 0 || rows == 0;

  /// Rasterises the solid [brushes] and the [ground] into columns of spans,
  /// over [window] of [lattice] — all of it unless told otherwise.
  ///
  /// [areaOf] names a brush's walking surface; [groundArea] is the terrain's.
  /// A surface steeper than `config.maxSlope` is solid and not a floor.
  ///
  /// **The lattice is `NavGrid.bake`'s** unless one is given — see
  /// [NavLattice.of]. **A column of a window is the same column of the whole**,
  /// bit for bit: every position is worked out from the lattice's origin and
  /// the column's index in the lattice, never from the window's corner, so a
  /// part baked again agrees with the whole baked once.
  ///
  /// [triangles] are rasterised beside the brushes — see [NavTriangles] for
  /// which of their faces are floors.
  static SpanField rasterise(
    Iterable<Brush> brushes, {
    required NavMeshSettings settings,
    Heightfield? ground,
    required int Function(Brush brush) areaOf,
    required int groundArea,
    NavLattice? lattice,
    NavWindow? window,
    NavTriangles? triangles,
  }) {
    final solid = <Brush>[
      for (final brush in brushes)
        if (brush.solid) brush,
    ];
    final cs = settings.cellSize;
    final ch = settings.cellHeight;
    final grid =
        lattice ??
        NavLattice.of(
          solid,
          settings: settings,
          ground: ground,
          triangles: triangles,
        );
    final samples = ground?.copyOfSamples();
    final groundLow = samples == null || samples.isEmpty
        ? null
        : samples.reduce(math.min).toDouble();

    final w =
        window ?? NavWindow(x0: 0, z0: 0, x1: grid.columns, z1: grid.rows);
    final columns = math.max(0, w.x1 - w.x0);
    final rows = math.max(0, w.z1 - w.z0);
    if (grid.isEmpty || columns == 0 || rows == 0) {
      return SpanField._(
        originX: grid.originX,
        originY: grid.originY,
        originZ: grid.originZ,
        cellSize: cs,
        cellHeight: ch,
        columns: 0,
        rows: 0,
        offsetX: w.x0,
        offsetZ: w.z0,
        spans: const <List<SolidSpan>>[],
      );
    }

    final minX = grid.originX;
    final minY = grid.originY;
    final minZ = grid.originZ;
    final raw = List<List<SolidSpan>>.generate(
      columns * rows,
      (_) => <SolidSpan>[],
    );

    int floorVoxel(double y) =>
        math.max(0, (((y - minY) / ch) + GeometryTolerance.gridBias).floor());
    int topVoxel(double y) =>
        (((y - minY) / ch) - GeometryTolerance.gridBias).ceil();

    // Compared as a ratio rather than as an angle, so the only transcendental
    // in the whole bake is this one portable tangent.
    final steepest = Portable.tan(settings.maxSlope);

    for (final brush in solid) {
      final lo = brush.min;
      final hi = brush.max;
      final ramp = brush.ramp;
      final rampWalkable =
          ramp == null ||
          brush.size.y <=
              steepest * (ramp.x != 0.0 ? brush.size.x : brush.size.z);
      final area = areaOf(brush);

      // Every column the brush overlaps by more than a hair, exactly as
      // `NavGrid` buckets them; then only those in the window.
      final x0 = math.max(
        w.x0,
        _clamp(
          ((lo.x - minX) / cs + GeometryTolerance.gridBias).floor(),
          grid.columns,
        ),
      );
      final x1 = math.min(
        w.x1 - 1,
        _clamp(
          ((hi.x - minX) / cs - GeometryTolerance.gridBias).floor(),
          grid.columns,
        ),
      );
      final z0 = math.max(
        w.z0,
        _clamp(
          ((lo.z - minZ) / cs + GeometryTolerance.gridBias).floor(),
          grid.rows,
        ),
      );
      final z1 = math.min(
        w.z1 - 1,
        _clamp(
          ((hi.z - minZ) / cs - GeometryTolerance.gridBias).floor(),
          grid.rows,
        ),
      );

      for (var cz = z0; cz <= z1; cz++) {
        final pz = minZ + (cz + 0.5) * cs;
        for (var cx = x0; cx <= x1; cx++) {
          final px = minX + (cx + 0.5) * cs;
          final centred = px >= lo.x && px < hi.x && pz >= lo.z && pz < hi.z;
          final top = ramp == null
              ? hi.y
              : _rampHeight(brush, ramp.x, ramp.z, px, pz);
          final bottom = floorVoxel(lo.y);
          raw[(cz - w.z0) * columns + (cx - w.x0)].add(
            SolidSpan(
              bottom,
              math.max(bottom, topVoxel(top)),
              centred && rampWalkable ? area : nullArea,
            ),
          );
        }
      }
    }

    if (ground != null) {
      final bottom = floorVoxel(groundLow!);
      for (var cz = math.max(0, w.z0); cz < math.min(grid.rows, w.z1); cz++) {
        final pz = minZ + (cz + 0.5) * cs;
        for (
          var cx = math.max(0, w.x0);
          cx < math.min(grid.columns, w.x1);
          cx++
        ) {
          final px = minX + (cx + 0.5) * cs;
          // Off the field is not ground, for `bakeHeightfield`'s reason: the
          // field answers beyond its edge with the edge's height, and a floor
          // laid on that answer is a floor that is not there.
          if (!ground.contains(px, pz)) continue;
          raw[(cz - w.z0) * columns + (cx - w.x0)].add(
            SolidSpan(
              bottom,
              math.max(bottom, topVoxel(ground.heightAt(px, pz))),
              ground.slopeAt(px, pz) <= settings.maxSlope
                  ? groundArea
                  : nullArea,
            ),
          );
        }
      }
    }

    if (triangles != null && !triangles.isEmpty) {
      _rasteriseTriangles(
        triangles,
        raw,
        grid: grid,
        window: w,
        columns: columns,
        cellSize: cs,
        steepest: steepest,
        floorVoxel: floorVoxel,
        topVoxel: topVoxel,
      );
    }

    return SpanField._(
      originX: minX,
      originY: minY,
      originZ: minZ,
      cellSize: cs,
      cellHeight: ch,
      columns: columns,
      rows: rows,
      offsetX: w.x0,
      offsetZ: w.z0,
      spans: <List<SolidSpan>>[for (final column in raw) _merged(column)],
    );
  }

  /// Each triangle of [triangles] into the columns of [window] it reaches:
  /// clipped to each column's square in plan, edges included, a span from
  /// the lowest to the highest of what is left, topped by the triangles'
  /// area where the face is a floor.
  ///
  /// **Edges included**, so a wall standing on the line between two columns
  /// fills both: a vertical face has no area in plan, and a clip that kept
  /// only what is strictly inside would let it fall between them.
  static void _rasteriseTriangles(
    NavTriangles triangles,
    List<List<SolidSpan>> raw, {
    required NavLattice grid,
    required NavWindow window,
    required int columns,
    required double cellSize,
    required double steepest,
    required int Function(double y) floorVoxel,
    required int Function(double y) topVoxel,
  }) {
    final p = triangles.positions;
    final index = triangles.indices;
    final cs = cellSize;
    // Scratch for the clip, three numbers a point: a triangle clipped by
    // four lines has at most seven corners.
    var from = Float64List(7 * 3);
    var to = Float64List(7 * 3);

    for (var t = 0; t < index.length; t += 3) {
      final a = index[t] * 3;
      final b = index[t + 1] * 3;
      final c = index[t + 2] * 3;
      final ux = p[b] - p[a];
      final uy = p[b + 1] - p[a + 1];
      final uz = p[b + 2] - p[a + 2];
      final vx = p[c] - p[a];
      final vy = p[c + 1] - p[a + 1];
      final vz = p[c + 2] - p[a + 2];
      // The face's normal, up when it is wound counter-clockwise seen from
      // above; a floor when it is up and no steeper than the slope allows.
      final nx = uy * vz - uz * vy;
      final ny = uz * vx - ux * vz;
      final nz = ux * vy - uy * vx;
      final floor = ny > 0.0 && math.sqrt(nx * nx + nz * nz) <= steepest * ny;
      final area = floor ? triangles.area : nullArea;

      final lowX = math.min(p[a], math.min(p[b], p[c]));
      final highX = math.max(p[a], math.max(p[b], p[c]));
      final lowZ = math.min(p[a + 2], math.min(p[b + 2], p[c + 2]));
      final highZ = math.max(p[a + 2], math.max(p[b + 2], p[c + 2]));
      // Every column whose square touches the box, edges included.
      final x0 = math.max(window.x0, ((lowX - grid.originX) / cs).ceil() - 1);
      final x1 = math.min(window.x1 - 1, ((highX - grid.originX) / cs).floor());
      final z0 = math.max(window.z0, ((lowZ - grid.originZ) / cs).ceil() - 1);
      final z1 = math.min(window.z1 - 1, ((highZ - grid.originZ) / cs).floor());

      for (var cz = math.max(0, z0); cz <= math.min(grid.rows - 1, z1); cz++) {
        final squareZ0 = grid.originZ + cz * cs;
        final squareZ1 = squareZ0 + cs;
        for (
          var cx = math.max(0, x0);
          cx <= math.min(grid.columns - 1, x1);
          cx++
        ) {
          final squareX0 = grid.originX + cx * cs;
          final squareX1 = squareX0 + cs;
          for (final (i, corner) in <int>[a, b, c].indexed) {
            from[i * 3] = p[corner];
            from[i * 3 + 1] = p[corner + 1];
            from[i * 3 + 2] = p[corner + 2];
          }
          var n = 3;
          // x ≥ x0, x ≤ x1, z ≥ z0, z ≤ z1, each as `sign * (coordinate −
          // bound) ≥ 0`.
          for (final (axis, bound, sign) in <(int, double, double)>[
            (0, squareX0, 1.0),
            (0, squareX1, -1.0),
            (2, squareZ0, 1.0),
            (2, squareZ1, -1.0),
          ]) {
            n = _clip(from, n, to, axis, bound, sign);
            final swap = from;
            from = to;
            to = swap;
            if (n == 0) break;
          }
          if (n == 0) continue;
          var lowY = double.infinity;
          var highY = double.negativeInfinity;
          for (var i = 0; i < n; i++) {
            lowY = math.min(lowY, from[i * 3 + 1]);
            highY = math.max(highY, from[i * 3 + 1]);
          }
          // A voxel under the face, so a floor is the top of something.
          final bottom = math.max(0, floorVoxel(lowY) - 1);
          raw[(cz - window.z0) * columns + (cx - window.x0)].add(
            SolidSpan(bottom, math.max(bottom + 1, topVoxel(highY)), area),
          );
        }
      }
    }
  }

  /// The polygon of [n] points in [from] cut by the line where coordinate
  /// [axis] is [bound], keeping the side where `sign * (coordinate − bound)`
  /// is nought or more, into [to]; answers how many points are left.
  static int _clip(
    Float64List from,
    int n,
    Float64List to,
    int axis,
    double bound,
    double sign,
  ) {
    var out = 0;
    for (var i = 0; i < n; i++) {
      final j = (i + 1) % n;
      final di = sign * (from[i * 3 + axis] - bound);
      final dj = sign * (from[j * 3 + axis] - bound);
      if (di >= 0.0) {
        to[out * 3] = from[i * 3];
        to[out * 3 + 1] = from[i * 3 + 1];
        to[out * 3 + 2] = from[i * 3 + 2];
        out++;
      }
      if ((di >= 0.0) != (dj >= 0.0) && di != dj) {
        final s = di / (di - dj);
        for (var k = 0; k < 3; k++) {
          to[out * 3 + k] =
              from[i * 3 + k] + (from[j * 3 + k] - from[i * 3 + k]) * s;
        }
        out++;
      }
    }
    return out;
  }

  /// Joins spans that overlap or touch.
  ///
  /// **Sorted before it is merged, so the order brushes are listed in cannot
  /// matter.** Merging in arrival order makes the area of a shared top
  /// depend on which brush came first; merging in sorted order makes it the
  /// largest area among the spans that reach the top, whoever listed them.
  static List<SolidSpan> _merged(List<SolidSpan> column) {
    if (column.length < 2) return column;
    column.sort(
      (a, b) => a.min != b.min
          ? a.min - b.min
          : (a.max != b.max ? a.max - b.max : a.area - b.area),
    );
    final out = <SolidSpan>[];
    var current = column.first;
    for (final next in column.skip(1)) {
      if (next.min > current.max) {
        out.add(current);
        current = next;
      } else if (next.max > current.max) {
        current = SolidSpan(current.min, next.max, next.area);
      } else if (next.max == current.max) {
        current = SolidSpan(
          current.min,
          current.max,
          math.max(current.area, next.area),
        );
      }
    }
    out.add(current);
    return out;
  }

  /// The ramp's surface over `(x, z)`, held inside its footprint so that a
  /// column the ramp only clips is filled to the nearest height it has.
  static double _rampHeight(
    Brush brush,
    double uphillX,
    double uphillZ,
    double x,
    double z,
  ) {
    final lo = brush.min;
    final size = brush.size;
    final along = uphillX != 0.0 ? (x - lo.x) / size.x : (z - lo.z) / size.z;
    final t = (uphillX + uphillZ > 0.0 ? along : 1.0 - along).clamp(0.0, 1.0);
    return lo.y + size.y * t;
  }

  /// A top that is not a floor becomes one when it is a step up from a floor
  /// in the same column.
  ///
  /// What it is for is a ledge the slope test refused and the agent can still
  /// step onto — a kerb on a hillside, the lip of a steep ramp. Decided from
  /// what each span was before this pass, so a stack of such tops does not
  /// climb itself one step at a time.
  void filterLowHangingObstacles(int climb) {
    for (final column in spans) {
      var belowWalkable = false;
      var belowArea = nullArea;
      var belowTop = 0;
      for (final span in column) {
        final walkable = span.area != nullArea;
        if (!walkable &&
            belowWalkable &&
            (span.max - belowTop).abs() <= climb) {
          span.area = belowArea;
        }
        belowWalkable = walkable;
        belowArea = span.area;
        belowTop = span.max;
      }
    }
  }

  /// A floor with less room above it than [height] is not a floor.
  void filterLowHeight(int height) {
    for (final column in spans) {
      for (var i = 0; i < column.length; i++) {
        final ceiling = i + 1 < column.length ? column[i + 1].min : sky;
        if (ceiling - column[i].max < height) column[i].area = nullArea;
      }
    }
  }

  /// The height of open sky, in voxels: more room than any agent asks for.
  static const int sky = 0x3fffffff;

  static int _clamp(int value, int count) =>
      value < 0 ? 0 : (value >= count ? count - 1 : value);
}
