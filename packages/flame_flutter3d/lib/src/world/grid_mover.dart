import 'package:flame/components.dart';

import '../host/has_fixed_step.dart';
import 'cell_grid_component.dart';

/// Which way a [GridMover] goes, as the screen sees it: up is towards the
/// top, Flame's `y` falling.
///
/// **An open set: a minor can add a heading.** Today a mover leaves a square
/// cell by one of its four sides, but a grid game moves diagonally too (a
/// king's step, an eight-way maze), and those are four more values of this
/// type, each a step of [dx] and [dy], rather than a different type. So this
/// is a class with constants rather than an enum: [name] is what a file or
/// a snapshot writes, [byName] reads it back, and a `switch` over it ends
/// with a wildcard.
final class GridHeading {
  const GridHeading._(this.name, this.dx, this.dy);

  /// Standing still in the middle of a cell.
  static const GridHeading none = GridHeading._('none', 0, 0);

  /// Towards the row above, Flame's `y` falling.
  static const GridHeading up = GridHeading._('up', 0, -1);

  /// Towards the row below, Flame's `y` rising.
  static const GridHeading down = GridHeading._('down', 0, 1);

  /// Towards the column to the left.
  static const GridHeading left = GridHeading._('left', -1, 0);

  /// Towards the column to the right.
  static const GridHeading right = GridHeading._('right', 1, 0);

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<GridHeading> values = <GridHeading>[
    none,
    up,
    down,
    left,
    right,
  ];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static GridHeading? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name: what a file, a report or a snapshot
  /// writes for this value. Never renamed within a major.
  final String name;

  /// The step across columns, in cells: minus one, nought or one.
  final int dx;

  /// The step across rows, in cells: minus one up, nought or one down.
  final int dy;

  /// The way back: the value whose step is this one's turned round, [none]
  /// for [none]. Read from [values], so a heading a minor adds has its
  /// opposite without a case here.
  GridHeading get opposite {
    for (final value in values) {
      if (value.dx == -dx && value.dy == -dy) return value;
    }
    return none;
  }

  @override
  String toString() => 'GridHeading.$name';
}

/// Moves the component it is added to from the middle of one cell of a
/// [CellGridComponent] to the middle of the next: Pac-Man in his maze, a
/// ghost, a digger, a cycle leaving its trail.
///
/// **The turn waits for the junction.** A maze game is played by asking for
/// a turn before the corner: [wanted] is the way the player asks for, kept
/// until a cell's middle where that way is open, while the mover goes on in
/// [heading]. A turn back the way it came is taken at once, between cells,
/// as the arcade's did. At a wall with no open way asked for, it stops.
///
/// Open is not a cell of the grid, unless [passable] says otherwise: the
/// blocks are the walls. With [wraps], a way off one edge comes in at the
/// other, the tunnel at the sides of the maze.
///
/// **A behaviour, as Flame's are.** Added as a child of what it moves, a
/// `PositionComponent` sharing a parent with [grid]. It moves in the game's
/// fixed steps when the game has `HasFixedStep`, and in frames otherwise;
/// Flame's effects and hitboxes on what it moves go on working, and
/// [onArrive] is told each middle of a cell reached, for a dot to be eaten.
base class GridMover extends Component with FixedStepUpdate {
  /// A mover on [grid] at [speed] metres a second, standing until given a
  /// heading, not wrapping unless [wraps].
  GridMover({
    required this.grid,
    required this.speed,
    this.passable,
    this.wraps = false,
    this.onArrive,
  });

  /// The grid it moves on.
  final CellGridComponent grid;

  /// Metres a second, read every step.
  double speed;

  /// Whether a cell can be entered; a cell of the grid that is not there,
  /// unless given.
  final bool Function(int column, int row)? passable;

  /// Whether a way off one edge comes in at the other.
  final bool wraps;

  /// Told the cell whose middle has just been reached.
  final void Function(GridArrival arrival)? onArrive;

  /// The way it is going; none while it stands.
  GridHeading heading = GridHeading.none;

  /// The way asked for, kept until it can be taken.
  GridHeading wanted = GridHeading.none;

  int _column = 0;
  int _row = 0;
  bool _stepped = false;

  /// The cell it left last, or stands in.
  GridCell get cell => GridCell(column: _column, row: _row);

  PositionComponent get _body => parent! as PositionComponent;

  /// Stood in the middle of the cell its component is in.
  @override
  void onMount() {
    super.onMount();
    _stepped = findGame() is HasFixedStep;
    final GridCell(:column, :row) = grid.cellAt(_body.absolutePosition);
    _column = column;
    _row = row;
    _body.position.setFrom(grid.centerOf(column, row));
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (!_stepped) _advance(dt);
  }

  @override
  void fixedUpdate(double step) => _advance(step);

  (int, int)? _wrapped(int column, int row) {
    final columns = grid.grid.columns;
    final rows = grid.grid.rows;
    if (wraps) return (column % columns, row % rows);
    if (column < 0 || row < 0 || column >= columns || row >= rows) return null;
    return (column, row);
  }

  bool _open(GridHeading way) {
    if (way == GridHeading.none) return false;
    final next = _wrapped(_column + way.dx, _row + way.dy);
    if (next == null) return false;
    final (c, r) = next;
    return passable?.call(c, r) ?? !grid.grid.isAlive(c, r);
  }

  void _advance(double dt) {
    var left = speed * dt;
    final at = _body.position;
    // A turn back is taken where it stands: the cell ahead becomes the one
    // it left.
    if (heading != GridHeading.none && wanted == heading.opposite) {
      _column += heading.dx;
      _row += heading.dy;
      heading = wanted;
    }
    for (var guard = 0; guard < 64 && left > 0.0; guard++) {
      final middle = grid.centerOf(_column, _row);
      if (at.x == middle.x && at.y == middle.y) {
        if (wanted != GridHeading.none && _open(wanted)) {
          heading = wanted;
        } else if (!_open(heading)) {
          heading = GridHeading.none;
        }
        if (heading == GridHeading.none) return;
      }
      final target = grid.centerOf(_column + heading.dx, _row + heading.dy);
      final gap = at.distanceTo(target);
      if (gap > left) {
        at.add((target - at)..scale(left / gap));
        return;
      }
      left -= gap;
      final (c, r) = _wrapped(_column + heading.dx, _row + heading.dy)!;
      _column = c;
      _row = r;
      at.setFrom(grid.centerOf(c, r));
      onArrive?.call(GridArrival(column: c, row: r));
    }
  }
}

/// What [GridMover.onArrive] is told: the cell whose middle was reached.
///
/// **One object, so a minor can say more** (the heading it came in on)
/// without breaking a game written against 1.0.
final class GridArrival {
  /// The cell at [column] and [row].
  const GridArrival({required this.column, required this.row});

  /// The cell's column.
  final int column;

  /// The cell's row.
  final int row;
}
