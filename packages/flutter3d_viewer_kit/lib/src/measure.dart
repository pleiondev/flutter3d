// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:vector_math/vector_math.dart';

import 'snapper.dart';

/// The unit a length is read out in.
///
/// The scene is in metres; this is only what the label says. An open set:
/// an application makes a unit of its own with the public constructor, and
/// a `switch` over it has a default.
final class LengthUnit {
  /// A unit written [symbol], [perMeter] of which make a metre.
  const LengthUnit(this.name, this.symbol, this.perMeter);

  /// Metres, `m`.
  static const LengthUnit meters = LengthUnit('meters', 'm', 1.0);

  /// Centimetres, `cm`.
  static const LengthUnit centimeters = LengthUnit('centimeters', 'cm', 100.0);

  /// Millimetres, `mm`.
  static const LengthUnit millimeters = LengthUnit('millimeters', 'mm', 1000.0);

  /// Inches, `in`.
  static const LengthUnit inches = LengthUnit('inches', 'in', 1.0 / 0.0254);

  /// Feet, `ft`.
  static const LengthUnit feet = LengthUnit('feet', 'ft', 1.0 / 0.3048);

  /// The units this version names, in declaration order; a later version
  /// appends.
  static const List<LengthUnit> values = <LengthUnit>[
    meters,
    centimeters,
    millimeters,
    inches,
    feet,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static LengthUnit? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The unit's name.
  final String name;

  /// What follows the number.
  final String symbol;

  /// How many of this unit make a metre.
  final double perMeter;

  /// [distance], in meters, in this unit with [digits] after the point.
  String length(double distance, {int digits = 2}) =>
      '${(distance * perMeter).toStringAsFixed(digits)} $symbol';

  /// [area], in square meters, in this unit squared.
  String area(double area, {int digits = 2}) =>
      '${(area * perMeter * perMeter).toStringAsFixed(digits)} '
      '$symbol²';

  @override
  String toString() => 'LengthUnit.$name';
}

/// A finished measurement: the points it was taken between and what it
/// reads.
///
/// **Values with their points.** Every measurement keeps the scene points it
/// was made from, so it can be drawn again after the camera moves, saved
/// with a bookmark, and checked by anybody with a ruler: [value] is computed
/// from [points] and nothing else.
abstract final class Measurement {
  Measurement._(Iterable<Vector3> points)
    : points = List<Vector3>.unmodifiable(points.map(Vector3.copy));

  /// The points, in the order they were picked, in scene space.
  final List<Vector3> points;

  /// The reading: metres, radians or square metres, by kind.
  double get value;

  /// The reading as a label, lengths in [unit].
  String describe({LengthUnit unit = LengthUnit.meters});

  /// Where a label for this measurement goes, in scene space.
  Vector3 get labelAt;

  /// Writes the measurement's lines and end marks into [overlay].
  ///
  /// Through the model, as a ghost where something covers it: a dimension
  /// hidden behind the part it measures is a dimension nobody can read, the
  /// same reason `MeshOverlay.throughGeometry` exists for a gizmo.
  void drawInto(MeshOverlay overlay, {LinearColor color = measureColor});
}

/// The colour measurements are drawn in: a warm yellow that reads against
/// both the grey of an unlit model and the blue of a selection.
const LinearColor measureColor = LinearColor(1.0, 0.78, 0.1);

/// The straight distance between two points, with its run along each axis.
final class DistanceMeasurement extends Measurement {
  /// The distance from [from] to [to].
  DistanceMeasurement(Vector3 from, Vector3 to) : super._(<Vector3>[from, to]);

  /// The first point.
  Vector3 get from => points[0].clone();

  /// The second point.
  Vector3 get to => points[1].clone();

  /// In metres.
  @override
  double get value => from.distanceTo(to);

  /// The run from [from] to [to] along each axis, signed.
  Vector3 get delta => to - from;

  @override
  Vector3 get labelAt => (from + to)..scale(0.5);

  @override
  String describe({LengthUnit unit = LengthUnit.meters}) => unit.length(value);

  @override
  void drawInto(MeshOverlay overlay, {LinearColor color = measureColor}) {
    overlay.throughGeometry(() {
      overlay
        ..ribbon(from, to, color, width: 2)
        ..point(from, color)
        ..point(to, color);
    });
  }
}

/// The angle at a vertex between two arms.
final class AngleMeasurement extends Measurement {
  /// The angle at [vertex] from [a] to [b].
  AngleMeasurement(Vector3 a, Vector3 vertex, Vector3 b)
    : super._(<Vector3>[a, vertex, b]);

  /// The end of the first arm.
  Vector3 get a => points[0].clone();

  /// Where the arms meet.
  Vector3 get vertex => points[1].clone();

  /// The end of the second arm.
  Vector3 get b => points[2].clone();

  /// In radians, from nought to pi; nought when an arm has no length.
  @override
  double get value {
    final u = a - vertex;
    final v = b - vertex;
    final lengths = u.length * v.length;
    if (lengths < 1e-24) return 0.0;
    return math.acos((u.dot(v) / lengths).clamp(-1.0, 1.0));
  }

  /// [value] in degrees.
  double get degrees => value * 180.0 / math.pi;

  @override
  Vector3 get labelAt => points[1].clone();

  @override
  String describe({LengthUnit unit = LengthUnit.meters}) =>
      '${degrees.toStringAsFixed(1)}°';

  @override
  void drawInto(MeshOverlay overlay, {LinearColor color = measureColor}) {
    overlay.throughGeometry(() {
      overlay
        ..ribbon(vertex, a, color, width: 2)
        ..ribbon(vertex, b, color, width: 2)
        ..point(a, color)
        ..point(vertex, color)
        ..point(b, color);
      // An arc a third of the shorter arm out, so the angle reads as an angle.
      final u = a - vertex;
      final v = b - vertex;
      final radius = math.min(u.length, v.length) / 3.0;
      if (radius <= 0) return;
      u.normalize();
      v.normalize();
      const steps = 16;
      var last = vertex + u * radius;
      for (var i = 1; i <= steps; i++) {
        final t = i / steps;
        final direction = _slerp(u, v, t);
        final next = vertex + direction * radius;
        overlay.edge(last, next, color);
        last = next;
      }
    });
  }
}

/// The area of a flat outline, and its perimeter.
///
/// **Measured on the outline's own plane.** Points picked on a face lie on
/// it to within a snap's rounding; the area is half the length of the sum of
/// the edge cross products (Newell's method), which is exact for a planar
/// polygon and the area of its projection onto its best-fit plane for one a
/// hair off flat. Self-crossing outlines read as the signed sum of their
/// lobes, as every surveyor's formula does.
final class AreaMeasurement extends Measurement {
  /// The area inside [outline], which needs three points or more and closes
  /// back to its first point by itself.
  AreaMeasurement(List<Vector3> outline) : super._(outline) {
    if (outline.length < 3) {
      throw ArgumentError.value(
        outline.length,
        'outline',
        'needs three points',
      );
    }
  }

  /// In square metres.
  @override
  double get value => _newell().length / 2.0;

  /// The unit normal of the outline's plane, by the right-hand rule.
  Vector3 get normal {
    final n = _newell();
    return n.length2 > 0 ? n.normalized() : n;
  }

  /// The length of the closed outline, in metres.
  double get perimeter {
    var sum = 0.0;
    for (var i = 0; i < points.length; i++) {
      sum += points[i].distanceTo(points[(i + 1) % points.length]);
    }
    return sum;
  }

  @override
  Vector3 get labelAt {
    final sum = Vector3.zero();
    points.forEach(sum.add);
    return sum..scale(1.0 / points.length);
  }

  @override
  String describe({LengthUnit unit = LengthUnit.meters}) => unit.area(value);

  @override
  void drawInto(MeshOverlay overlay, {LinearColor color = measureColor}) {
    final centre = labelAt;
    for (var i = 0; i < points.length; i++) {
      overlay.wash(centre, points[i], points[(i + 1) % points.length], color);
    }
    overlay.throughGeometry(() {
      for (var i = 0; i < points.length; i++) {
        overlay
          ..ribbon(points[i], points[(i + 1) % points.length], color, width: 2)
          ..point(points[i], color);
      }
    });
  }

  Vector3 _newell() {
    final n = Vector3.zero();
    for (var i = 0; i < points.length; i++) {
      n.add(points[i].cross(points[(i + 1) % points.length]));
    }
    return n;
  }
}

/// Which measurement [MeasureTool] is taking.
final class MeasureMode {
  const MeasureMode._(this.name);

  /// Two points, a distance.
  static const MeasureMode distance = MeasureMode._('distance');

  /// Three points, the angle at the second.
  static const MeasureMode angle = MeasureMode._('angle');

  /// Three points or more, closed on the first, an area.
  static const MeasureMode area = MeasureMode._('area');

  /// Every mode this version knows, in declaration order; a later version
  /// appends.
  static const List<MeasureMode> values = <MeasureMode>[distance, angle, area];

  /// The value called [name], or null for a name this version does not
  /// know.
  static MeasureMode? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The mode's name, as it is declared.
  final String name;

  @override
  String toString() => 'MeasureMode.$name';
}

/// Picks points one at a time and turns them into measurements.
///
/// **The state of the tool, not of a gesture.** A viewer calls [add] with
/// each snapped point a person taps; the tool answers with a finished
/// [Measurement] when it has enough, and keeps the points so far in
/// [pending] for the overlay to draw. A distance finishes on its second
/// point and an angle on its third; an area finishes when a point lands on
/// its first point again (within the snapper's reach, which is why [add]
/// takes the radius) or when [finishArea] is called.
final class MeasureTool {
  /// A tool taking [mode] measurements.
  MeasureTool({this._mode = MeasureMode.distance});

  /// What the next measurement will be. Changing it drops the points so far.
  MeasureMode get mode => _mode;
  MeasureMode _mode;

  set mode(MeasureMode value) {
    _mode = value;
    _pending.clear();
  }

  final List<Vector3> _pending = <Vector3>[];
  final List<Measurement> _done = <Measurement>[];

  /// The points of the measurement being taken.
  List<Vector3> get pending =>
      List<Vector3>.unmodifiable(_pending.map(Vector3.copy));

  /// The finished measurements, oldest first.
  List<Measurement> get measurements => List<Measurement>.unmodifiable(_done);

  /// Takes [point]; answers the measurement it finished, or null.
  ///
  /// [closeRadius] is how near an area's first point a new point has to be
  /// to close the outline, in scene units; a snapped point on the same
  /// vertex is exactly on it.
  Measurement? add(SnapResult point, {double closeRadius = 1e-6}) =>
      addPoint(point.point, closeRadius: closeRadius);

  /// [add] for a point that did not come through a [Snapper].
  Measurement? addPoint(Vector3 point, {double closeRadius = 1e-6}) {
    switch (_mode) {
      case MeasureMode.distance:
        _pending.add(Vector3.copy(point));
        if (_pending.length < 2) return null;
        return _finish(DistanceMeasurement(_pending[0], _pending[1]));
      case MeasureMode.angle:
        _pending.add(Vector3.copy(point));
        if (_pending.length < 3) return null;
        return _finish(AngleMeasurement(_pending[0], _pending[1], _pending[2]));
      case MeasureMode.area:
        if (_pending.length >= 3 &&
            _pending.first.distanceTo(point) <= closeRadius) {
          return finishArea();
        }
        _pending.add(Vector3.copy(point));
        return null;
    }
    // The three are every mode there is; the set is open for a later one.
    throw StateError('a MeasureTool cannot take ${_mode.name} measurements');
  }

  /// Closes the area being taken; null when it has fewer than three points.
  Measurement? finishArea() {
    if (_mode != MeasureMode.area || _pending.length < 3) return null;
    return _finish(AreaMeasurement(List<Vector3>.of(_pending)));
  }

  /// Drops the last point picked; answers whether there was one.
  bool undoPoint() {
    if (_pending.isEmpty) return false;
    _pending.removeLast();
    return true;
  }

  /// Removes [measurement]; answers whether it was there.
  bool remove(Measurement measurement) => _done.remove(measurement);

  /// Drops every measurement and the points so far.
  void clear() {
    _done.clear();
    _pending.clear();
  }

  /// Writes every measurement, the points so far and [hover] (the snapped
  /// point under the pointer, with a line to it from the last point) into
  /// [overlay].
  void drawInto(
    MeshOverlay overlay, {
    SnapResult? hover,
    LinearColor color = measureColor,
  }) {
    for (final measurement in _done) {
      measurement.drawInto(overlay, color: color);
    }
    overlay.throughGeometry(() {
      for (var i = 0; i < _pending.length; i++) {
        overlay.point(_pending[i], color);
        if (i > 0) {
          overlay.ribbon(_pending[i - 1], _pending[i], color, width: 2);
        }
      }
      if (hover == null) return;
      overlay.point(hover.point, color, size: _hoverSize(hover.kind));
      if (_pending.isNotEmpty) {
        overlay.edge(_pending.last, hover.point, color);
      }
      if (hover case SnapResult(:final edgeFrom?, :final edgeTo?)) {
        overlay.ribbon(edgeFrom, edgeTo, color.withAlpha(0.6), width: 3);
      }
    });
  }

  Measurement _finish(Measurement measurement) {
    _done.add(measurement);
    _pending.clear();
    return measurement;
  }
}

/// A corner snap is drawn bigger than a face one, so a person sees they have
/// caught it before they tap.
double _hoverSize(SnapKind kind) => switch (kind) {
  SnapKind.vertex => 11,
  SnapKind.edgeMidpoint => 9,
  _ => 7,
};

Vector3 _slerp(Vector3 u, Vector3 v, double t) {
  final cosine = u.dot(v).clamp(-1.0, 1.0);
  final angle = math.acos(cosine);
  if (angle < 1e-6) return Vector3.copy(u);
  final s = math.sin(angle);
  return u * (math.sin((1 - t) * angle) / s) + v * (math.sin(t * angle) / s);
}
