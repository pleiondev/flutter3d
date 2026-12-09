/// The engine's own logical-pixel geometry: a point, a size and a rectangle,
/// for the places Flutter's `Offset`, `Size` and `Rect` stood in a package
/// that is not a widget.
///
/// Decision F4 of `tasks/1.0-audits/55-without-flutter-inventory.md`: a
/// program with no Flutter (a window under `dart run`, a server, a test)
/// still taps a point, measures a view and bounds an object on screen, and
/// those values cannot be `dart:ui`'s. They are immutable, as Flutter's are,
/// so a caller can keep one; `vector_math`'s `Vector2` is shared and changed
/// in place, which is what a step wants and a public value does not. The
/// crossings to Flutter's types are in `flutter3d`, the package that knows
/// Flutter.
library;

import 'dart:math' as math;

/// A point or a displacement on a view, in logical pixels: x to the right,
/// y down, from the view's top left corner.
///
/// Where Flutter writes `Offset`: a tap's position, a drag's delta, a
/// pointer's motion while it is captured.
final class LogicalPoint {
  /// The point [x] across and [y] down.
  const LogicalPoint(this.x, this.y);

  /// The view's top left corner, and no movement at all.
  static const LogicalPoint zero = LogicalPoint(0, 0);

  /// Logical pixels to the right.
  final double x;

  /// Logical pixels down.
  final double y;

  /// How far this is from [zero], in logical pixels, for a caller measuring
  /// a displacement.
  double get distance => math.sqrt(x * x + y * y);

  /// This point moved by [other].
  LogicalPoint operator +(LogicalPoint other) =>
      LogicalPoint(x + other.x, y + other.y);

  /// The displacement from [other] to this point.
  LogicalPoint operator -(LogicalPoint other) =>
      LogicalPoint(x - other.x, y - other.y);

  /// This displacement the other way.
  LogicalPoint operator -() => LogicalPoint(-x, -y);

  /// This displacement scaled by [factor], for a caller applying a
  /// sensitivity.
  LogicalPoint operator *(double factor) =>
      LogicalPoint(x * factor, y * factor);

  /// The point a fraction [t] of the way from [from] to [to].
  static LogicalPoint lerp(LogicalPoint from, LogicalPoint to, double t) =>
      LogicalPoint(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t);

  @override
  bool operator ==(Object other) =>
      other is LogicalPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'LogicalPoint($x, $y)';
}

/// The extent of a view or of something on it, in logical pixels.
///
/// Where Flutter writes `Size`. Not `PixelExtent`, which counts the device
/// pixels of a target in whole numbers: a view of 400 by 300 logical pixels
/// at a pixel ratio of 2 is a `PixelExtent` of 800 by 600.
final class LogicalSize {
  /// [width] across and [height] down; neither is checked, as `Size` checks
  /// neither, so a caller can carry a size a layout has not settled yet.
  const LogicalSize(this.width, this.height);

  /// Nothing across and nothing down.
  static const LogicalSize zero = LogicalSize(0, 0);

  /// Logical pixels across.
  final double width;

  /// Logical pixels down.
  final double height;

  /// Whether the size covers no area: either side zero or less.
  bool get isEmpty => width <= 0 || height <= 0;

  /// The ratio of width to height, for a caller fitting a camera to the
  /// view; 0 when the height is 0.
  double get aspectRatio => height == 0 ? 0 : width / height;

  /// The point at the middle of a rectangle of this size at [LogicalPoint.zero].
  LogicalPoint get center => LogicalPoint(width / 2, height / 2);

  /// Whether [point], measured from the top left corner, is inside.
  bool contains(LogicalPoint point) =>
      point.x >= 0 && point.y >= 0 && point.x < width && point.y < height;

  @override
  bool operator ==(Object other) =>
      other is LogicalSize && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => 'LogicalSize($width, $height)';
}

/// A rectangle on a view, in logical pixels, its sides parallel to the
/// view's.
///
/// Where Flutter writes `Rect`: an object's bounds on screen, the area a
/// control takes. Not `ViewportRect`, which is a viewport of a render
/// target, nor `ScreenRect`, which is whole device pixels.
final class LogicalRect {
  /// The rectangle from [left], [top] to [right], [bottom], as
  /// `Rect.fromLTRB` makes one.
  const LogicalRect.fromLTRB(this.left, this.top, this.right, this.bottom);

  /// The rectangle with its top left corner at [left], [top] and [width] by
  /// [height].
  const LogicalRect.fromLTWH(
    double left,
    double top,
    double width,
    double height,
  ) : this.fromLTRB(left, top, left + width, top + height);

  /// The rectangle with its top left corner at [origin] and [size].
  factory LogicalRect.fromOriginSize(LogicalPoint origin, LogicalSize size) =>
      LogicalRect.fromLTWH(origin.x, origin.y, size.width, size.height);

  /// The empty rectangle at the view's top left corner.
  static const LogicalRect zero = LogicalRect.fromLTRB(0, 0, 0, 0);

  /// The left side's x, in logical pixels.
  final double left;

  /// The top side's y, in logical pixels.
  final double top;

  /// The right side's x, in logical pixels.
  final double right;

  /// The bottom side's y, in logical pixels.
  final double bottom;

  /// Right less left, in logical pixels.
  double get width => right - left;

  /// Bottom less top, in logical pixels.
  double get height => bottom - top;

  /// The top left corner.
  LogicalPoint get topLeft => LogicalPoint(left, top);

  /// The bottom right corner.
  LogicalPoint get bottomRight => LogicalPoint(right, bottom);

  /// The middle.
  LogicalPoint get center =>
      LogicalPoint((left + right) / 2, (top + bottom) / 2);

  /// Its width and height.
  LogicalSize get size => LogicalSize(width, height);

  /// Whether it covers no area.
  bool get isEmpty => left >= right || top >= bottom;

  /// Whether [point] is inside: the left and top sides in, the right and
  /// bottom out, as `Rect.contains` has it, so two rectangles that share a
  /// side do not both hold a point on it.
  bool contains(LogicalPoint point) =>
      point.x >= left && point.x < right && point.y >= top && point.y < bottom;

  /// Whether this and [other] share any area.
  bool overlaps(LogicalRect other) =>
      left < other.right &&
      other.left < right &&
      top < other.bottom &&
      other.top < bottom;

  /// This rectangle moved by [delta].
  LogicalRect shift(LogicalPoint delta) => LogicalRect.fromLTRB(
    left + delta.x,
    top + delta.y,
    right + delta.x,
    bottom + delta.y,
  );

  /// The area both share, or an empty rectangle where they share none.
  LogicalRect intersect(LogicalRect other) => LogicalRect.fromLTRB(
    math.max(left, other.left),
    math.max(top, other.top),
    math.min(right, other.right),
    math.min(bottom, other.bottom),
  );

  /// The smallest rectangle holding both.
  LogicalRect expandToInclude(LogicalRect other) => LogicalRect.fromLTRB(
    math.min(left, other.left),
    math.min(top, other.top),
    math.max(right, other.right),
    math.max(bottom, other.bottom),
  );

  @override
  bool operator ==(Object other) =>
      other is LogicalRect &&
      other.left == left &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  @override
  String toString() => 'LogicalRect.fromLTRB($left, $top, $right, $bottom)';
}
