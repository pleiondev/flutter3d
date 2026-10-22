/// Where an agent can stand, baked once from the level's brushes.
///
/// ## A grid, and a navigation mesh beside it
///
/// This grid was the whole of navigation for as long as a level was boxes:
/// over axis-aligned brushes a navmesh is a voxelise → region → contour →
/// triangulate pipeline whose output is the rectangles a grid rasterises
/// directly. The level stopped being only boxes. A brush can be a ramp, which
/// this grid reads as the top of its box and so as a riser as tall as the ramp;
/// ground can be a `Heightfield`; and a walkway over a floor is a level this
/// grid can only warn about (see below). `NavMesh` in `navmesh/` is the
/// pipeline, baked from the same brushes on the same lattice, and it is
/// beside this grid rather than instead of it.
///
/// **What the mesh is for.** It keeps every floor in a column, so a walkway
/// and the floor under it are both there to walk on. It follows a ramp's
/// surface. And it is a few dozen convex polygons where this is thousands of
/// cells, which is what a single agent's search wants: across a convex polygon
/// the way is a straight line, so a path over the mesh comes out as the few
/// corners it turns at rather than as a staircase of cell centres.
///
/// **What the grid stays for.** A flow field answers every agent at once from
/// one sweep, which is what a horde wants and a search per agent cannot match,
/// and its clearance and headroom filters let one bake serve every size of
/// body. The two agree where they overlap, and a test holds them to it: the
/// mesh is eroded by this grid's own rule — [clearanceForRadius] over the same
/// eight-neighbour edges — so it covers exactly the cells a field for a body
/// of the same radius accepts.
///
/// ## Why it is baked from brushes and not from the collision world
///
/// The collision world contains doors and lifts. Baking from it would freeze
/// whatever position they happened to be in — a closed door would become a
/// permanent wall, and every monster in the level would path around a room it
/// can walk into.
///
/// The brushes are the level's architecture, which is the thing that does not
/// move. A closed door is then something an agent walks *into* and the
/// mechanism deals with, which is what a player does too.
///
/// ## The third dimension, stated rather than guessed
///
/// One height per column. Where a column has more than one surface an agent
/// could stand on, the **lowest** one wins.
///
/// Lowest, not highest, and the reason is the roof: an enclosed room's ceiling
/// brush has open sky above its top face, which makes that face a perfectly
/// good standing surface by every local test there is. Taking the highest span
/// would send every monster in the level onto the roof.
///
/// Where that choice is actually wrong — a walkway over a floor, both of them
/// under a ceiling — the bake says so, through a [LevelIssue] warning, the same
/// way `LevelValidator` reports everything else it cannot decide for you.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:vector_math/vector_math.dart';

import '../level/heightfield.dart';
import '../level/level.dart';
import '../level/level_issue.dart';
import '../math/tolerances.dart';
import 'jump_links.dart';

/// A lattice of standing places, and how much room each one has.
final class NavGrid {
  // ignore_for_file: prefer_initializing_formals
  NavGrid._({
    required this.originX,
    required this.originZ,
    required this.cellSize,
    required this.columns,
    required this.rows,
    required this.agentHeight,
    required this.stepHeight,
    required this.maxFall,
    required Float32List floor,
    required Float32List headroom,
    required Uint8List clearance,
  }) : _floor = floor,
       _headroom = headroom,
       _clearance = clearance;

  /// The world position of the corner of cell `(0, 0)`: its X, in metres.
  final double originX;

  /// The corner of cell `(0, 0)`'s Z, in metres.
  final double originZ;

  /// A cell's side, in metres.
  final double cellSize;

  /// Count of cells along X.
  final int columns;

  /// Count of cells along Z.
  final int rows;

  /// The shortest agent the bake considered. A cell with less room than this
  /// above its floor is not in the grid at all.
  ///
  /// Taller agents are handled by [headroomAt] rather than by a second bake:
  /// a flow field refuses cells that do not clear its own agent's head.
  final double agentHeight;

  /// How far up a neighbouring cell may be before it is a wall rather than a
  /// step. Matches `CharacterTuning.stepHeight`, and must: a grid that promises
  /// a step the controller will not take sends monsters into walls for ever.
  final double stepHeight;

  /// How far down a neighbouring cell may be before the drop is a cliff.
  final double maxFall;

  final Float32List _floor;
  final Float32List _headroom;
  final Uint8List _clearance;

  final List<JumpLink> _jumpLinks = <JumpLink>[];
  Map<int, List<int>>? _linksInto;

  /// Every jump the bake found, when it was asked to look — see
  /// [bake]'s `jumps`. Empty for a grid baked without a reach, which is every
  /// grid a shooter bakes, and then no field ever sends anything into the air.
  List<JumpLink> get jumpLinks => List<JumpLink>.unmodifiable(_jumpLinks);

  /// Indices into [jumpLinks] of the links that land in [cell].
  ///
  /// The direction a flow field wants: the sweep runs outward from the goal,
  /// so it reaches a landing cell first and asks which take-offs lead here.
  List<int> linksInto(int cell) {
    final into = _linksInto ??= () {
      final map = <int, List<int>>{};
      for (var i = 0; i < _jumpLinks.length; i++) {
        map.putIfAbsent(_jumpLinks[i].to, () => <int>[]).add(i);
      }
      return map;
    }();
    return into[cell] ?? const <int>[];
  }

  /// Count of cells in the grid, walkable or not: [columns] times [rows].
  int get cellCount => columns * rows;

  /// True when there is nothing to walk on anywhere — an empty level, or one
  /// built entirely from non-solid decoration.
  bool get isEmpty => cellCount == 0;

  /// The index of the cell in column [cx] and row [cz]; rows run along Z.
  /// Not checked against the grid's bounds.
  int cellIndex(int cx, int cz) => cz * columns + cx;

  /// The column of cell [index], counted along X from nought.
  int cellX(int index) => index % columns;

  /// The row of cell [index], counted along Z from nought.
  int cellZ(int index) => index ~/ columns;

  /// The cell containing a world point, or `-1` when it is off the grid.
  int cellAtPoint(double x, double z) {
    if (isEmpty) return -1;
    final cx = ((x - originX) / cellSize).floor();
    if (cx < 0 || cx >= columns) return -1;
    final cz = ((z - originZ) / cellSize).floor();
    if (cz < 0 || cz >= rows) return -1;
    return cz * columns + cx;
  }

  /// The cell under [point], by its X and Z, or `-1` off the grid.
  int cellAt(Vector3 point) => cellAtPoint(point.x, point.z);

  /// The height of the surface in a cell. Meaningless where [isWalkable] is
  /// false.
  double floorAt(int index) => _floor[index];

  /// Free space above the floor, capped: open sky reports [maxHeadroom] rather
  /// than a number that depends on how tall the level happens to be.
  double headroomAt(int index) => _headroom[index];

  /// How many cells of walkable space surround this one, counting itself.
  ///
  /// One means "walkable, but something is adjacent to it"; three means the
  /// 5×5 block centred here is entirely walkable. Compare against
  /// [clearanceForRadius] to ask whether a body of a given width fits.
  int clearanceAt(int index) => _clearance[index];

  /// Whether cell [index] has a floor with any room above it.
  bool isWalkable(int index) => _headroom[index] > 0.0;

  /// The centre of a cell, at its floor height, as a fresh vector. For a
  /// test or a bake; a step uses [centerOf] and its own scratch.
  Vector3 centerOfCell(int index) {
    final out = Vector3.zero();
    centerOf(index, out);
    return out;
  }

  /// The centre of a cell, at its floor height.
  void centerOf(int index, Vector3 out) {
    final cx = index % columns;
    final cz = index ~/ columns;
    out.setValues(
      originX + (cx + 0.5) * cellSize,
      _floor[index],
      originZ + (cz + 0.5) * cellSize,
    );
  }

  /// The [clearanceAt] a body of this radius needs.
  ///
  /// A cell of clearance `k` guarantees a walkable square of half-width
  /// `(k - 0.5) * cellSize` around its centre, so a radius of `r` needs
  /// `k >= r / cellSize + 0.5`. Never less than one, because zero means
  /// "not walkable at all" rather than "narrow".
  int clearanceForRadius(double radius) =>
      math.max(1, (radius / cellSize + 0.5).ceil());

  /// Whether the height difference between two cells is one an agent can take.
  ///
  /// Asymmetric on purpose: you can fall further than you can climb.
  bool canMove(int from, int to) {
    final rise = _floor[to] - _floor[from];
    if (rise > stepHeight) return false;
    if (rise < -maxFall) return false;
    return true;
  }

  /// Open sky, and the largest number [headroomAt] will report, in metres.
  static const double maxHeadroom = 8.0;

  /// Rasterises a [Heightfield] into a lattice of standing places.
  ///
  /// **A second source rather than a wider first one.** [bake] measures its
  /// grid from the brushes it is given and stamps each cell with whatever
  /// solid is under it; ground made of samples has no brushes to stamp and its
  /// extent is the field's own, so the two share the cell format and nothing
  /// else. A map that is terrain *and* buildings wants both walked together,
  /// and that is a third thing to write on the day a map has both — it does
  /// not exist yet, and guessing its shape now would be guessing.
  ///
  /// **Steepness is what makes ground unwalkable here**, where a level makes it
  /// a ceiling too low to stand under. [maxSlope] is in radians from flat, and
  /// it is the caller's number because `Heightfield.slopeAt` refuses to have an
  /// opinion: a tank and a scout disagree about the same hillside. The default
  /// is forty degrees, which is steeper than anything a person walks up
  /// comfortably and gentler than the sixty the character controller allows.
  ///
  /// [blocked] refuses ground for a reason that is not its shape — a building's
  /// footprint, a lake, a scenario's boundary. Separate from [maxSlope] because
  /// the two are different questions: one asks whether the ground *can* be
  /// stood on, the other whether it *may* be.
  ///
  /// A cell whose centre falls outside the field is not walkable. The field
  /// answers for points beyond its edge — the nearest edge's height, so that
  /// walking off the map meets the ground it can see — and a bake that took
  /// that answer would lay standing places over ground that is not there.
  static NavGrid bakeHeightfield(
    Heightfield field, {
    double cellSize = 0.5,
    double agentHeight = 1.7,
    double? stepHeight,
    double maxFall = 2.0,
    double maxSlope = 0.698,
    bool Function(double x, double z)? blocked,
  }) {
    // **Derived from the slope, not taken as a number for stairs.** A step
    // height is how far up a *ledge* an agent will climb, and on terrain the
    // rise between neighbouring cells is not a ledge — it is the hillside the
    // slope test just allowed. Left at the 0.4 a level uses, a two-metre grid
    // over ground of one part in five refuses every uphill move: the rise is
    // 0.4 exactly, `canMove` compares it against the same number, and a unit
    // sent up the hill stands still while the field says the way is blocked.
    // So the default is the tallest rise the steepest walkable cell can have,
    // with a hair of room for the arithmetic that produced it.
    final double rise = stepHeight ?? Portable.tan(maxSlope) * cellSize * 1.001;
    final columns = math.max(1, (field.width / cellSize).ceil());
    final rows = math.max(1, (field.depth / cellSize).ceil());
    final count = columns * rows;

    final floor = Float32List(count);
    final headroom = Float32List(count);

    for (var cz = 0; cz < rows; cz++) {
      for (var cx = 0; cx < columns; cx++) {
        final x = field.origin.x + (cx + 0.5) * cellSize;
        final z = field.origin.z + (cz + 0.5) * cellSize;
        final index = cz * columns + cx;
        if (!field.contains(x, z)) continue;
        floor[index] = field.heightAt(x, z);
        // Ground refused for a reason that is not its shape: what a building
        // stands on, what a lake covers, what a scenario forbids. Asked before
        // the slope because it is cheaper and because it cannot be argued with
        // — a flat courtyard inside a wall is still not somewhere to walk.
        if (blocked != null && blocked(x, z)) continue;
        // Open sky over ground: there is nothing above a hillside to duck
        // under, so every walkable cell reports the cap.
        if (field.slopeAt(x, z) <= maxSlope) headroom[index] = maxHeadroom;
      }
    }

    return NavGrid._(
      originX: field.origin.x,
      originZ: field.origin.z,
      cellSize: cellSize,
      columns: columns,
      rows: rows,
      agentHeight: agentHeight,
      stepHeight: rise,
      maxFall: maxFall,
      floor: floor,
      headroom: headroom,
      clearance: _clearances(floor, headroom, columns, rows, rise, maxFall),
    );
  }

  /// Rasterises the solid brushes into a lattice of standing places.
  ///
  /// [issues] collects what the bake could not decide — see the library
  /// comment on columns with more than one surface.
  ///
  /// [jumps] is the most capable jump any body on this grid will make, and
  /// asking for it bakes the [jumpLinks]: every gap and ledge that reach
  /// clears, each recorded with what it needs so a field can hand a lesser
  /// body only the ones it takes. Null bakes none, which is what a level whose
  /// bodies never leave the ground wants.
  static NavGrid bake(
    Iterable<Brush> brushes, {
    double cellSize = 0.5,
    double agentHeight = 1.7,
    double stepHeight = 0.4,
    double maxFall = 2.0,
    JumpReach? jumps,
    List<LevelIssue>? issues,
  }) {
    final grid = _bakeCells(
      brushes,
      cellSize: cellSize,
      agentHeight: agentHeight,
      stepHeight: stepHeight,
      maxFall: maxFall,
      issues: issues,
    );
    if (jumps != null) grid._jumpLinks.addAll(bakeJumpLinks(grid, jumps));
    return grid;
  }

  /// The cells [brush] may matter to, on a grid of [columns] by [rows] from
  /// ([minX], [minZ]): what [bake] stamps it into and what [rebake] asks.
  static _CellRange _cellsUnder(
    Brush brush,
    double minX,
    double minZ,
    double cellSize,
    int columns,
    int rows,
  ) => _CellRange(
    // A boundary hit exactly is a zero-width overlap, which is not one.
    x0: _clampInt(
      (((brush.min.x - minX) / cellSize) + GeometryTolerance.gridBias).floor(),
      0,
      columns - 1,
    ),
    x1: _clampInt(
      (((brush.max.x - minX) / cellSize) - GeometryTolerance.gridBias).floor(),
      0,
      columns - 1,
    ),
    z0: _clampInt(
      (((brush.min.z - minZ) / cellSize) + GeometryTolerance.gridBias).floor(),
      0,
      rows - 1,
    ),
    z1: _clampInt(
      (((brush.max.z - minZ) / cellSize) - GeometryTolerance.gridBias).floor(),
      0,
      rows - 1,
    ),
  );

  /// The grid [bake] would make of [brushes], made by baking again only the
  /// columns over the box from ([minX], [minZ]) to ([maxX], [maxZ]) — where
  /// a wall was broken — and measuring the room around every cell again,
  /// which is two sweeps and cheap: a level's whole bake is the columns.
  ///
  /// **The same grid, not a close one.** A column is [_column] of the same
  /// brushes in either, and a cell outside the box has the same brushes
  /// over it before and after a hole, which only takes solid away inside it.
  /// Where the hole changes the level's extent — a wall at its edge gone —
  /// the lattice itself moves, and this bakes the whole level instead.
  ///
  /// [jumps] as [bake] takes it: the links are found again over the whole
  /// grid, since a hole can open a gap anywhere along a ledge.
  NavGrid rebake(
    Iterable<Brush> brushes, {
    required double minX,
    required double minZ,
    required double maxX,
    required double maxZ,
    JumpReach? jumps,
  }) {
    NavGrid whole() => bake(
      brushes,
      cellSize: cellSize,
      agentHeight: agentHeight,
      stepHeight: stepHeight,
      maxFall: maxFall,
      jumps: jumps,
    );
    final solid = <Brush>[
      for (final brush in brushes)
        if (brush.solid) brush,
    ];
    if (solid.isEmpty || columns == 0) return whole();
    final box = solid.fold(
      const _PlanBounds(
        lowX: double.infinity,
        lowZ: double.infinity,
        highX: double.negativeInfinity,
        highZ: double.negativeInfinity,
      ),
      (box, Brush b) => _PlanBounds(
        lowX: math.min(box.lowX, b.min.x),
        lowZ: math.min(box.lowZ, b.min.z),
        highX: math.max(box.highX, b.max.x),
        highZ: math.max(box.highZ, b.max.z),
      ),
    );
    final lowX = box.lowX;
    final lowZ = box.lowZ;
    final highX = box.highX;
    final highZ = box.highZ;
    if (lowX != originX ||
        lowZ != originZ ||
        math.max(1, ((highX - lowX) / cellSize).ceil()) != columns ||
        math.max(1, ((highZ - lowZ) / cellSize).ceil()) != rows) {
      return whole();
    }

    // A cell's bucket reaches a cell past what its centre covers, so the
    // box grows by one each way.
    int cell(double at, double origin, int count) =>
        _clampInt(((at - origin) / cellSize).floor(), 0, count - 1);
    final x0 = math.max(0, cell(minX, originX, columns) - 1);
    final x1 = math.min(columns - 1, cell(maxX, originX, columns) + 1);
    final z0 = math.max(0, cell(minZ, originZ, rows) - 1);
    final z1 = math.min(rows - 1, cell(maxZ, originZ, rows) + 1);

    final floor = Float32List.fromList(_floor);
    final headroom = Float32List.fromList(_headroom);
    final under = <_BrushCells>[
      for (var b = 0; b < solid.length; b++)
        if (_cellsUnder(solid[b], originX, originZ, cellSize, columns, rows)
            case final c
            when c.x1 >= x0 && c.x0 <= x1 && c.z1 >= z0 && c.z0 <= z1)
          _BrushCells(b, c),
    ];
    final tops = <double>[];
    for (var cz = z0; cz <= z1; cz++) {
      for (var cx = x0; cx <= x1; cx++) {
        final index = cz * columns + cx;
        // In the order a whole bake stamps them: by brush.
        final bucket = <int>[
          for (final u in under)
            if (cx >= u.cells.x0 &&
                cx <= u.cells.x1 &&
                cz >= u.cells.z0 &&
                cz <= u.cells.z1)
              u.brush,
        ];
        final column = bucket.isEmpty
            ? null
            : _column(
                solid,
                bucket,
                originX + (cx + 0.5) * cellSize,
                originZ + (cz + 0.5) * cellSize,
                agentHeight,
                tops,
              );
        floor[index] = column?.floor ?? 0.0;
        headroom[index] = column?.room ?? 0.0;
      }
    }

    final grid = NavGrid._(
      originX: originX,
      originZ: originZ,
      cellSize: cellSize,
      columns: columns,
      rows: rows,
      agentHeight: agentHeight,
      stepHeight: stepHeight,
      maxFall: maxFall,
      floor: floor,
      headroom: headroom,
      clearance: _clearances(
        floor,
        headroom,
        columns,
        rows,
        stepHeight,
        maxFall,
      ),
    );
    if (jumps != null) grid._jumpLinks.addAll(bakeJumpLinks(grid, jumps));
    return grid;
  }

  static NavGrid _bakeCells(
    Iterable<Brush> brushes, {
    required double cellSize,
    required double agentHeight,
    required double stepHeight,
    required double maxFall,
    required List<LevelIssue>? issues,
  }) {
    final solid = <Brush>[
      for (final brush in brushes)
        if (brush.solid) brush,
    ];
    if (solid.isEmpty) {
      return NavGrid._(
        originX: 0.0,
        originZ: 0.0,
        cellSize: cellSize,
        columns: 0,
        rows: 0,
        agentHeight: agentHeight,
        stepHeight: stepHeight,
        maxFall: maxFall,
        floor: Float32List(0),
        headroom: Float32List(0),
        clearance: Uint8List(0),
      );
    }

    var minX = double.infinity;
    var minZ = double.infinity;
    var maxX = double.negativeInfinity;
    var maxZ = double.negativeInfinity;
    for (final brush in solid) {
      minX = math.min(minX, brush.min.x);
      minZ = math.min(minZ, brush.min.z);
      maxX = math.max(maxX, brush.max.x);
      maxZ = math.max(maxZ, brush.max.z);
    }

    final columns = math.max(1, ((maxX - minX) / cellSize).ceil());
    final rows = math.max(1, ((maxZ - minZ) / cellSize).ceil());
    final count = columns * rows;

    // Which brushes could possibly matter to which cell. Stamped once, so the
    // per-cell work below is proportional to what is actually there rather
    // than to the whole level.
    final buckets = List<List<int>>.generate(count, (_) => <int>[]);
    for (var b = 0; b < solid.length; b++) {
      final _CellRange(:x0, :x1, :z0, :z1) = _cellsUnder(
        solid[b],
        minX,
        minZ,
        cellSize,
        columns,
        rows,
      );
      for (var cz = z0; cz <= z1; cz++) {
        final row = cz * columns;
        for (var cx = x0; cx <= x1; cx++) {
          buckets[row + cx].add(b);
        }
      }
    }

    final floor = Float32List(count);
    final headroom = Float32List(count);
    var ambiguous = 0;
    String? firstAmbiguous;
    final tops = <double>[];

    for (var index = 0; index < count; index++) {
      final bucket = buckets[index];
      if (bucket.isEmpty) continue;

      final px = minX + (index % columns + 0.5) * cellSize;
      final pz = minZ + (index ~/ columns + 0.5) * cellSize;
      final column = _column(solid, bucket, px, pz, agentHeight, tops);
      if (column == null) continue;
      floor[index] = column.floor;
      headroom[index] = column.room;

      // Two *enclosed* surfaces is the case a single height cannot express: a
      // walkway over a floor, both under a ceiling. One enclosed surface plus
      // open sky is just a room with a roof, and there is nothing to report.
      if (column.enclosed >= 2) {
        ambiguous++;
        firstAmbiguous ??=
            '(${px.toStringAsFixed(2)}, '
            '${pz.toStringAsFixed(2)})';
      }
    }

    if (ambiguous > 0 && issues != null) {
      issues.add(
        LevelIssue(
          Severity.warning,
          '$ambiguous navigation ${ambiguous == 1 ? 'column has' : 'columns '
                    'have'} more than one enclosed surface; the grid keeps the lowest, '
          'so nothing will path across the upper one. First at '
          '$firstAmbiguous.',
          where: 'navigation',
        ),
      );
    }

    return NavGrid._(
      originX: minX,
      originZ: minZ,
      cellSize: cellSize,
      columns: columns,
      rows: rows,
      agentHeight: agentHeight,
      stepHeight: stepHeight,
      maxFall: maxFall,
      floor: floor,
      headroom: headroom,
      clearance: _clearances(
        floor,
        headroom,
        columns,
        rows,
        stepHeight,
        maxFall,
      ),
    );
  }

  /// The standing place of the column at ([px], [pz]): its floor, the room
  /// above it and how many enclosed surfaces it has, or null when nothing
  /// there can be stood on. [bucket] is the brushes of [solid] that may
  /// matter to it, and [tops] scratch. One function for [bake] and
  /// [rebake], so a column rebaked is the column a whole bake makes.
  static _StandingPlace? _column(
    List<Brush> solid,
    List<int> bucket,
    double px,
    double pz,
    double agentHeight,
    List<double> tops,
  ) {
    // The surfaces directly underfoot. A brush that merely clips the corner
    // of this cell is not something you stand on — but it may still be in
    // the way, which is why the headroom pass below looks at the whole
    // bucket. Conservative in the direction that matters: a thin wall
    // crossing a cell blocks it even when no cell centre lands inside it.
    tops.clear();
    for (final b in bucket) {
      final brush = solid[b];
      if (px < brush.min.x || px >= brush.max.x) continue;
      if (pz < brush.min.z || pz >= brush.max.z) continue;
      tops.add(brush.max.y);
    }
    if (tops.isEmpty) return null;
    tops.sort();

    // **Nothing chosen yet is null, not a negative number.** It was −1.0,
    // and −1.0 is a height: a room whose floor is under the origin — a
    // sunken basin, a cellar — answered "nothing chosen" at every cell in
    // it, so the next surface up won instead, and in a room with a ceiling
    // that is the top of the roof. The grid then said the whole room was
    // eight metres above where anybody stands, which reads as a level with
    // no floor in it and nothing else at all.
    double? chosen;
    var chosenRoom = 0.0;
    var enclosed = 0;
    var previous = double.negativeInfinity;

    for (final top in tops) {
      if ((top - previous).abs() < GeometryTolerance.sameSurface) continue;
      previous = top;

      var ceiling = top + maxHeadroom;
      var blocked = false;
      for (final b in bucket) {
        final other = solid[b];
        // Entirely at or below the surface, including the brush whose top
        // this is.
        if (other.max.y <= top + GeometryTolerance.sameSurface) continue;
        if (other.min.y <= top + GeometryTolerance.sameSurface) {
          blocked = true;
          break;
        }
        ceiling = math.min(ceiling, other.min.y);
      }
      if (blocked) continue;

      final room = ceiling - top;
      if (room < agentHeight) continue;

      if (room < maxHeadroom) enclosed++;
      if (chosen == null) {
        chosen = top;
        chosenRoom = room;
      }
    }

    if (chosen == null) return null;
    return _StandingPlace(floor: chosen, room: chosenRoom, enclosed: enclosed);
  }

  /// How much room each cell has around it, as a Chebyshev radius in cells.
  ///
  /// Two sweeps rather than a breadth-first search, which is the standard
  /// chamfer transform and gives the exact answer for this metric because the
  /// eight-neighbour distance to any point is reached by a monotone path.
  ///
  /// ## A wall is not only a place with no floor
  ///
  /// The top of a wall is a surface, and by every local test it is a perfectly
  /// good one — it has a floor and open sky above it. Measuring room by
  /// walkability alone therefore counts the wall's own roof as space, and every
  /// corridor in the level comes out two cells wider than it is.
  ///
  /// So a cell next to a floor it cannot reach — three metres up, or a drop it
  /// would not survive — is seeded as though it were next to nothing at all.
  /// That makes the transform measure *reachable* room, which is the thing a
  /// body has to fit into.
  static Uint8List _clearances(
    Float32List floor,
    Float32List headroom,
    int columns,
    int rows,
    double stepHeight,
    double maxFall,
  ) {
    final count = columns * rows;
    final out = Uint8List(count);
    const cap = 255;

    // Cells with an impassable neighbour. Marked first, because the sweeps
    // below propagate from them and a sweep cannot see its own future.
    final edge = Uint8List(count);
    for (var cz = 0; cz < rows; cz++) {
      for (var cx = 0; cx < columns; cx++) {
        final index = cz * columns + cx;
        if (headroom[index] <= 0.0) continue;
        final here = floor[index];
        for (var dz = -1; dz <= 1 && edge[index] == 0; dz++) {
          final nz = cz + dz;
          if (nz < 0 || nz >= rows) {
            edge[index] = 1;
            break;
          }
          for (var dx = -1; dx <= 1; dx++) {
            if (dx == 0 && dz == 0) continue;
            final nx = cx + dx;
            if (nx < 0 || nx >= columns) {
              edge[index] = 1;
              break;
            }
            final next = nz * columns + nx;
            if (headroom[next] <= 0.0) {
              edge[index] = 1;
              break;
            }
            final rise = floor[next] - here;
            // Impassable in *either* direction: a ledge you can step off but
            // not climb back onto is still an edge to keep away from.
            if (rise > stepHeight ||
                rise < -maxFall ||
                -rise > stepHeight ||
                -rise < -maxFall) {
              edge[index] = 1;
              break;
            }
          }
        }
      }
    }

    for (var cz = 0; cz < rows; cz++) {
      for (var cx = 0; cx < columns; cx++) {
        final index = cz * columns + cx;
        if (headroom[index] <= 0.0) continue;
        if (edge[index] != 0) {
          out[index] = 1;
          continue;
        }
        var best = cap;
        for (var dx = -1; dx <= 1; dx++) {
          best = math.min(best, _read(out, columns, rows, cx + dx, cz - 1));
        }
        best = math.min(best, _read(out, columns, rows, cx - 1, cz));
        out[index] = math.min(cap, best + 1);
      }
    }

    for (var cz = rows - 1; cz >= 0; cz--) {
      for (var cx = columns - 1; cx >= 0; cx--) {
        final index = cz * columns + cx;
        if (headroom[index] <= 0.0 || edge[index] != 0) continue;
        var best = out[index] - 1;
        for (var dx = -1; dx <= 1; dx++) {
          best = math.min(best, _read(out, columns, rows, cx + dx, cz + 1));
        }
        best = math.min(best, _read(out, columns, rows, cx + 1, cz));
        out[index] = math.min(cap, best + 1);
      }
    }

    return out;
  }

  /// Off the grid reads as zero: the level's edge is as solid as a wall, and
  /// an agent whose body hangs over it does not fit.
  static int _read(Uint8List d, int columns, int rows, int cx, int cz) {
    if (cx < 0 || cx >= columns || cz < 0 || cz >= rows) return 0;
    return d[cz * columns + cx];
  }

  static int _clampInt(int value, int low, int high) =>
      value < low ? low : (value > high ? high : value);
}

/// The cells a brush may matter to, columns [x0] to [x1] and rows [z0] to
/// [z1], both ends included.
final class _CellRange {
  const _CellRange({
    required this.x0,
    required this.x1,
    required this.z0,
    required this.z1,
  });

  final int x0;
  final int x1;
  final int z0;
  final int z1;
}

/// A brush, by its index among the solid ones, and the cells under it.
final class _BrushCells {
  const _BrushCells(this.brush, this.cells);

  final int brush;
  final _CellRange cells;
}

/// The extent of a level's solid brushes in plan, in metres.
final class _PlanBounds {
  const _PlanBounds({
    required this.lowX,
    required this.lowZ,
    required this.highX,
    required this.highZ,
  });

  /// The least x, in metres.
  final double lowX;

  /// The least z, in metres.
  final double lowZ;

  /// The greatest x, in metres.
  final double highX;

  /// The greatest z, in metres.
  final double highZ;
}

/// Where a column can be stood on: its floor, in metres, the room above it,
/// in metres, and how many enclosed surfaces it has.
final class _StandingPlace {
  const _StandingPlace({
    required this.floor,
    required this.room,
    required this.enclosed,
  });

  /// The height of the floor, in metres.
  final double floor;

  /// The room above the floor, in metres.
  final double room;
  final int enclosed;
}
