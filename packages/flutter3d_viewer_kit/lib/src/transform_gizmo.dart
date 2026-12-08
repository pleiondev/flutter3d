// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:vector_math/vector_math.dart';

import 'view_scale.dart';

/// What dragging a [TransformGizmo] does to its node.
final class TransformGizmoMode {
  const TransformGizmoMode._(this.name);

  /// Arrows that move it along an axis.
  static const TransformGizmoMode translate = TransformGizmoMode._('translate');

  /// Rings that turn it about an axis.
  static const TransformGizmoMode rotate = TransformGizmoMode._('rotate');

  /// Arms that stretch it along an axis, and a box in the middle that scales
  /// it evenly.
  static const TransformGizmoMode scale = TransformGizmoMode._('scale');

  /// Every mode this version knows, in declaration order; a later version
  /// appends.
  static const List<TransformGizmoMode> values = <TransformGizmoMode>[
    translate,
    rotate,
    scale,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static TransformGizmoMode? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The mode's name, as it is declared.
  final String name;

  @override
  String toString() => 'TransformGizmoMode.$name';
}

/// Which axes a [TransformGizmo] runs along.
///
/// An open set, as [TransformGizmoMode] is: a space a later version adds
/// (the parent's, the view's) does not break a `switch` written today.
final class TransformGizmoSpace {
  const TransformGizmoSpace._(this.name);

  /// The scene's own X, Y and Z, whatever the node is turned to.
  static const TransformGizmoSpace scene = TransformGizmoSpace._('scene');

  /// The node's own axes, turned with it.
  static const TransformGizmoSpace local = TransformGizmoSpace._('local');

  /// Every space this version knows, in declaration order; a later version
  /// appends.
  static const List<TransformGizmoSpace> values = <TransformGizmoSpace>[
    scene,
    local,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static TransformGizmoSpace? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The space's name, as it is declared.
  final String name;

  @override
  String toString() => 'TransformGizmoSpace.$name';
}

/// One handle of a [TransformGizmo].
///
/// An open set, as [TransformGizmoMode] is: a handle a later version adds
/// (a plane handle, a screen-space ring) does not break a `switch` written
/// today.
final class TransformGizmoAxis {
  const TransformGizmoAxis._(this.name);

  /// Along or about X.
  static const TransformGizmoAxis x = TransformGizmoAxis._('x');

  /// Along or about Y.
  static const TransformGizmoAxis y = TransformGizmoAxis._('y');

  /// Along or about Z.
  static const TransformGizmoAxis z = TransformGizmoAxis._('z');

  /// The middle of a scale gizmo: every axis at once.
  static const TransformGizmoAxis uniform = TransformGizmoAxis._('uniform');

  /// Every handle this version knows, in declaration order; a later version
  /// appends.
  static const List<TransformGizmoAxis> values = <TransformGizmoAxis>[
    x,
    y,
    z,
    uniform,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static TransformGizmoAxis? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The handle's name, as it is declared.
  final String name;

  @override
  String toString() => 'TransformGizmoAxis.$name';
}

/// The steps a drag snaps to; a step of zero leaves that kind of drag free.
///
/// **The travel snaps, not the position.** A part placed by its author at no
/// round number moves by whole steps from where it was, so a held modifier
/// never tears it off its neighbour on the first report of the pointer — the
/// reason a configurator snaps an accessory "by 5 cm" rather than "onto a
/// 5 cm grid". A grid is the snapper's job, on the point under the pointer.
final class TransformGizmoSnapping {
  /// Steps of [translate] scene units, [rotate] radians and [scale] of the
  /// factor.
  const TransformGizmoSnapping({
    this.translate = 0.0,
    this.rotate = 0.0,
    this.scale = 0.0,
  });

  /// No snapping.
  static const TransformGizmoSnapping none = TransformGizmoSnapping();

  /// A move snaps to whole multiples of this, in scene units.
  final double translate;

  /// A turn snaps to whole multiples of this, in radians.
  final double rotate;

  /// A stretch snaps the factor to whole multiples of this.
  final double scale;
}

/// Where a ray takes hold of a [TransformGizmo]: which handle, and how far
/// along the ray.
final class TransformGizmoHit {
  /// [handle], hit [distance] along the ray.
  const TransformGizmoHit({required this.handle, required this.distance});

  /// The handle taken hold of.
  final TransformGizmoHandle handle;

  /// How far along the ray it was met, in the ray's units.
  final double distance;

  @override
  bool operator ==(Object other) =>
      other is TransformGizmoHit &&
      other.handle == handle &&
      other.distance == distance;

  @override
  int get hashCode => Object.hash(handle, distance);
}

/// A handle as drawn and as grabbed: both come from the same numbers, so a
/// handle never lights in one place and drags in another.
final class TransformGizmoHandle {
  TransformGizmoHandle._({
    required this.axis,
    required this.direction,
    required this.from,
    required this.to,
    required this.reach,
    this.ringRadius,
  });

  /// Which handle.
  final TransformGizmoAxis axis;

  /// The unit axis it runs along or turns about, in scene space; zero for
  /// [TransformGizmoAxis.uniform].
  final Vector3 direction;

  /// Where an arm starts, or the centre of a ring or of the middle box.
  final Vector3 from;

  /// Where an arm ends; [from] again for a ring and the middle box.
  final Vector3 to;

  /// How far from the drawn shape a ray may pass and still take hold, in
  /// scene units at the pivot.
  final double reach;

  /// A ring's radius in scene units, or null for an arm or the box.
  final double? ringRadius;
}

/// What one drag did: the node, and its local transform before and after.
///
/// **A whole drag is one change.** A pointer reports sixty times a second;
/// an undo stack fed every report loses its depth before the button comes
/// up. The gizmo moves the node live for the picture and hands this over
/// once, at [TransformGizmo.end], for the application's history.
final class TransformGizmoChange {
  TransformGizmoChange._(this.node, this.before, this.after);

  /// The node that moved.
  final SceneNode node;

  /// Its local matrix when the drag began.
  final Matrix4 before;

  /// Its local matrix when the drag ended.
  final Matrix4 after;

  /// Puts the node back as it was.
  void undo() => node.setLocalMatrix(before);

  /// Puts the drag's result back.
  void redo() => node.setLocalMatrix(after);
}

/// Handles that move, turn and scale any [SceneNode], drawn through a
/// [MeshOverlay].
///
/// **The editor's handles without a level.** A configurator placing a lamp,
/// a room planner turning a sofa and a viewer nudging an exploded part all
/// want the same three gestures, and none of them has an editor document
/// under it. This works on a node and a ray: [hover] lights the handle under
/// the pointer, [begin] takes hold of it, [drag] moves the node live, and
/// [end] hands back one [TransformGizmoChange] for the history; [cancel]
/// puts the node back.
///
/// **Sized in pixels.** The arms are [sizePixels] long on screen however far
/// the node is, through the same [ViewScale] the drawing uses; a manipulator
/// that shrinks under the cursor as the camera backs away is one nobody can
/// grab.
///
/// **Scale is always along the node's own axes.** Stretching a turned node
/// along the world's X would shear it, which a node's position, rotation and
/// scale cannot hold; in [TransformGizmoSpace.scene] the scale handles still
/// follow the node, as every modeller's do.
final class TransformGizmo {
  /// A gizmo over [target] in [mode] along [space]'s axes.
  TransformGizmo({
    this.target,
    this.mode = TransformGizmoMode.translate,
    this.space = TransformGizmoSpace.scene,
    this.snapping = TransformGizmoSnapping.none,
  });

  /// The node the handles move; no handles while it is null.
  SceneNode? target;

  /// What a drag does.
  TransformGizmoMode mode;

  /// Which axes the handles run along.
  TransformGizmoSpace space;

  /// The steps drags snap to.
  TransformGizmoSnapping snapping;

  /// How long an arm is on screen, in logical pixels.
  double sizePixels = 96.0;

  /// How far either side of a handle a press still takes hold, in logical
  /// pixels: a drawn shaft is two pixels across, and a finger is not.
  double grabPixels = 11.0;

  /// The handle under the pointer, which is drawn highlighted.
  TransformGizmoAxis? get hovered => _hovered;
  TransformGizmoAxis? _hovered;

  _Drag? _drag;

  /// Whether a drag is under way.
  bool get isDragging => _drag != null;

  /// The handle being dragged, or null.
  TransformGizmoAxis? get active => _drag?.handle.axis;

  /// The handles for the current [target], [mode] and [space], seen through
  /// [view]; empty without a target.
  List<TransformGizmoHandle> handles(ViewScale view) {
    final node = target;
    if (node == null) return const <TransformGizmoHandle>[];
    final pivot = node.readScenePosition();
    final length = view.sceneSize(sizePixels, pivot);
    final reach = view.sceneSize(grabPixels, pivot);
    final axes = _axes(node);
    return <TransformGizmoHandle>[
      for (var i = 0; i < 3; i++)
        if (mode == TransformGizmoMode.rotate)
          TransformGizmoHandle._(
            axis: TransformGizmoAxis.values[i],
            direction: axes[i],
            from: pivot,
            to: pivot,
            reach: reach,
            ringRadius: length * 0.85,
          )
        else
          TransformGizmoHandle._(
            axis: TransformGizmoAxis.values[i],
            direction: axes[i],
            from: pivot + axes[i] * (length * 0.15),
            to: pivot + axes[i] * length,
            reach: reach,
          ),
      if (mode == TransformGizmoMode.scale)
        TransformGizmoHandle._(
          axis: TransformGizmoAxis.uniform,
          direction: Vector3.zero(),
          from: pivot,
          to: pivot,
          reach: reach,
        ),
    ];
  }

  /// The handle [ray] takes hold of first, and how far along the ray, or
  /// null when it misses every handle.
  ///
  /// The middle box of a scale gizmo wins whenever the ray reaches it: an
  /// arm pointing at the camera covers the middle on screen, and is nearer
  /// along the ray, so nearest-first would leave the box ungrabbable from
  /// any view straight down an axis.
  TransformGizmoHit? hitTest(LocalRay ray, ViewScale view) {
    TransformGizmoHit? best;
    for (final handle in handles(view)) {
      final distance = _hit(handle, ray);
      if (distance == null) continue;
      if (handle.axis == TransformGizmoAxis.uniform) {
        return TransformGizmoHit(handle: handle, distance: distance);
      }
      if (best == null || distance < best.distance) {
        best = TransformGizmoHit(handle: handle, distance: distance);
      }
    }
    return best;
  }

  /// Lights the handle under [ray]; answers whether that changed.
  bool hover(LocalRay ray, ViewScale view) {
    if (isDragging) return false;
    final axis = hitTest(ray, view)?.handle.axis;
    if (axis == _hovered) return false;
    _hovered = axis;
    return true;
  }

  /// Takes hold of the handle under [ray]; false when there is none, and the
  /// press belongs to the camera.
  bool begin(LocalRay ray, ViewScale view) {
    final node = target;
    if (node == null) return false;
    final hit = hitTest(ray, view);
    if (hit == null) return false;
    final grabbed = ray.pointAt(hit.distance);
    final pivot = node.readScenePosition();
    _drag = _Drag(
      node: node,
      handle: hit.handle,
      grabbed: grabbed,
      pivot: pivot,
      eye: view.eye,
      before: Matrix4.copy(node.localMatrix),
      position: node.readPosition(),
      rotation: node.readRotation(),
      scale: node.readScale(),
      parentInverse: node.parent == null
          ? Matrix4.identity()
          : Matrix4.copy(node.parent!.inverseSceneMatrix),
      parentRotation: _sceneRotation(node.parent),
      planeStart: hit.handle.axis == TransformGizmoAxis.uniform
          ? _planeHit(ray, pivot, (view.eye - pivot).normalized())
          : _planeHit(ray, pivot, hit.handle.direction),
    );
    _hovered = hit.handle.axis;
    return true;
  }

  /// Moves the node to where [ray] now points; answers whether it moved.
  ///
  /// A ray that runs along the axis being dragged, or across the plane of
  /// the ring being turned, has no point worth following — a pixel would be
  /// metres — and is ignored until the pointer is somewhere it can be aimed
  /// from.
  bool drag(LocalRay ray) {
    final drag = _drag;
    if (drag == null) return false;
    final handle = drag.handle;
    final node = drag.node;
    switch ((mode, handle.axis)) {
      case (TransformGizmoMode.translate, _):
        final travel = _along(ray, drag.grabbed, handle.direction);
        if (travel == null) return false;
        final moved = _snapped(travel, snapping.translate);
        final scenePosition = drag.pivot + handle.direction * moved;
        node.setPositionFrom(drag.parentInverse.transformed3(scenePosition));
      case (TransformGizmoMode.rotate, _):
        final start = drag.planeStart;
        final now = _planeHit(ray, drag.pivot, handle.direction);
        if (start == null || now == null) return false;
        final s = start - drag.pivot;
        final c = now - drag.pivot;
        final angle = _snapped(
          math.atan2(s.cross(c).dot(handle.direction), s.dot(c)),
          snapping.rotate,
        );
        final turn = Quaternion.axisAngle(handle.direction, angle);
        // The turn is in the scene; the node's rotation is in its parent's
        // frame, so the turn is carried into that frame first.
        final local =
            drag.parentRotation.conjugated() * turn * drag.parentRotation;
        node.setRotation(local * drag.rotation);
      case (TransformGizmoMode.scale, TransformGizmoAxis.uniform):
        final start = drag.planeStart;
        final normal = (drag.eye - drag.pivot).normalized();
        final now = _planeHit(ray, drag.pivot, normal);
        if (start == null || now == null) return false;
        final from = (start - drag.pivot).length;
        if (from < 1e-9) return false;
        final factor = _factor((now - drag.pivot).length / from);
        node.setScale(
          drag.scale.x * factor,
          drag.scale.y * factor,
          drag.scale.z * factor,
        );
      case (TransformGizmoMode.scale, final axis):
        final travel = _along(ray, drag.grabbed, handle.direction);
        if (travel == null) return false;
        final arm = (drag.grabbed - drag.pivot).dot(handle.direction);
        if (arm.abs() < 1e-9) return false;
        final factor = _factor((arm + travel) / arm);
        final scale = Vector3.copy(drag.scale);
        scale[TransformGizmoAxis.values.indexOf(axis)] *= factor;
        node.setScale(scale.x, scale.y, scale.z);
    }
    return true;
  }

  /// Ends the drag; the change it made, or null when the node ended where it
  /// started (a change that undoes nothing visible is one nobody trusts).
  TransformGizmoChange? end() {
    final drag = _drag;
    if (drag == null) return null;
    _drag = null;
    final after = Matrix4.copy(drag.node.localMatrix);
    if (_same(after, drag.before)) return null;
    return TransformGizmoChange._(drag.node, drag.before, after);
  }

  /// Ends the drag and puts the node back where it was.
  void cancel() {
    final drag = _drag;
    if (drag == null) return;
    _drag = null;
    drag.node
      ..setPositionFrom(drag.position)
      ..setRotation(drag.rotation)
      ..setScale(drag.scale.x, drag.scale.y, drag.scale.z);
  }

  /// Writes the handles into [overlay], through the model, the hovered or
  /// dragged one highlighted.
  void drawInto(MeshOverlay overlay, ViewScale view) {
    final lit = active ?? _hovered;
    final all = handles(view);
    overlay.throughGeometry(() {
      for (final handle in all) {
        final color = handle.axis == lit ? gizmoHighlight : _tint(handle.axis);
        switch (mode) {
          case TransformGizmoMode.translate:
            overlay.ribbon(handle.from, handle.to, color, width: 3);
            _cone(overlay, handle, color);
          case TransformGizmoMode.rotate:
            _ring(overlay, handle, color);
          case TransformGizmoMode.scale:
            if (handle.axis == TransformGizmoAxis.uniform) {
              overlay.point(handle.from, color, size: 13);
            } else {
              overlay
                ..ribbon(handle.from, handle.to, color, width: 3)
                ..point(handle.to, color, size: 10);
            }
        }
      }
    });
  }

  List<Vector3> _axes(SceneNode node) {
    final local =
        space == TransformGizmoSpace.local || mode == TransformGizmoMode.scale;
    if (!local) {
      return <Vector3>[Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)];
    }
    // The scene matrix's own columns, the axes the node is drawn along;
    // normalised, since a scaled node's columns carry its scale.
    final matrix = node.sceneMatrix;
    return <Vector3>[
      for (var i = 0; i < 3; i++) matrix.getColumn(i).xyz..normalize(),
    ];
  }

  double? _hit(TransformGizmoHandle handle, LocalRay ray) {
    final radius = handle.ringRadius;
    if (radius != null) {
      final at = _planeHitDistance(ray, handle.from, handle.direction);
      if (at == null) return null;
      final off = (ray.pointAt(at) - handle.from).length - radius;
      return off.abs() <= handle.reach ? at : null;
    }
    if (handle.axis == TransformGizmoAxis.uniform) {
      // A sphere round the pivot, a little bigger than the drawn box.
      final toCentre = handle.from - ray.origin;
      final along = toCentre.dot(ray.direction);
      if (along < 0) return null;
      final gap2 = toCentre.length2 - along * along;
      final reach = handle.reach * 1.2;
      return gap2 <= reach * reach ? along : null;
    }
    final near = _rayToSegment(ray, handle.from, handle.to);
    if (near == null || near.gap > handle.reach) return null;
    return near.along;
  }

  double _snapped(double value, double step) =>
      step > 0 ? (value / step).roundToDouble() * step : value;

  /// A scale factor snapped and kept off zero: a node scaled to nothing
  /// cannot be grabbed again, and a negative one is a mirror nobody asked for.
  double _factor(double raw) {
    final step = snapping.scale;
    final snapped = step > 0 ? (raw / step).roundToDouble() * step : raw;
    return math.max(snapped, _kMinFactor);
  }
}

/// The colour a hovered or dragged handle is drawn in.
const LinearColor gizmoHighlight = LinearColor(1.0, 0.85, 0.2);

/// The X handle's colour.
const LinearColor gizmoX = LinearColor(0.93, 0.25, 0.33);

/// The Y handle's colour.
const LinearColor gizmoY = LinearColor(0.35, 0.82, 0.35);

/// The Z handle's colour.
const LinearColor gizmoZ = LinearColor(0.25, 0.5, 1.0);

/// The middle box's colour.
const LinearColor gizmoUniform = LinearColor(0.8, 0.82, 0.84);

const double _kMinFactor = 1e-3;

LinearColor _tint(TransformGizmoAxis axis) => switch (axis) {
  TransformGizmoAxis.x => gizmoX,
  TransformGizmoAxis.y => gizmoY,
  TransformGizmoAxis.z => gizmoZ,
  _ => gizmoUniform,
};

final class _Drag {
  _Drag({
    required this.node,
    required this.handle,
    required this.grabbed,
    required this.pivot,
    required this.eye,
    required this.before,
    required this.position,
    required this.rotation,
    required this.scale,
    required this.parentInverse,
    required this.parentRotation,
    required this.planeStart,
  });

  final SceneNode node;
  final TransformGizmoHandle handle;
  final Vector3 grabbed;
  final Vector3 pivot;
  final Vector3 eye;
  final Matrix4 before;
  final Vector3 position;
  final Quaternion rotation;
  final Vector3 scale;
  final Matrix4 parentInverse;
  final Quaternion parentRotation;
  final Vector3? planeStart;
}

Quaternion _sceneRotation(SceneNode? node) {
  if (node == null) return Quaternion.identity();
  final translation = Vector3.zero();
  final rotation = Quaternion.identity();
  final scale = Vector3.zero();
  node.sceneMatrix.decompose(translation, rotation, scale);
  return rotation..normalize();
}

bool _same(Matrix4 a, Matrix4 b) {
  for (var i = 0; i < 16; i++) {
    if ((a.storage[i] - b.storage[i]).abs() > 1e-7) return false;
  }
  return true;
}

/// How far along [axis] from [through] the ray comes closest, or null when
/// the ray runs nearly along the axis.
double? _along(LocalRay ray, Vector3 through, Vector3 axis) {
  final facing = axis.dot(ray.direction);
  final spread = 1.0 - facing * facing;
  if (spread < 1e-3) return null;
  final between = through - ray.origin;
  return (facing * ray.direction.dot(between) - axis.dot(between)) / spread;
}

double? _planeHitDistance(LocalRay ray, Vector3 point, Vector3 normal) {
  final facing = normal.dot(ray.direction);
  if (facing.abs() < 1e-4) return null;
  final at = normal.dot(point - ray.origin) / facing;
  return at < 0 ? null : at;
}

Vector3? _planeHit(LocalRay ray, Vector3 point, Vector3 normal) {
  final at = _planeHitDistance(ray, point, normal);
  return at == null ? null : ray.pointAt(at);
}

/// Where along [ray] it passes closest to segment [a]–[b], and how close.
({double along, double gap})? _rayToSegment(
  LocalRay ray,
  Vector3 a,
  Vector3 b,
) {
  final u = b - a;
  final v = ray.direction;
  final w = a - ray.origin;
  final uu = u.dot(u);
  final uv = u.dot(v);
  final vv = v.dot(v);
  final uw = u.dot(w);
  final vw = v.dot(w);
  final denominator = uu * vv - uv * uv;
  final s = denominator.abs() < 1e-18
      ? 0.0
      : ((uv * vw - vv * uw) / denominator).clamp(0.0, 1.0);
  final onSegment = a + u * s;
  final along = (onSegment - ray.origin).dot(v) / vv;
  if (along < 0) return null;
  final gap = (ray.origin + v * along - onSegment).length;
  return (along: along, gap: gap);
}

void _cone(
  MeshOverlay overlay,
  TransformGizmoHandle handle,
  LinearColor color,
) {
  final length = (handle.to - handle.from).length / 0.85;
  final base = handle.to - handle.direction * (length * 0.22);
  final radius = length * 0.07;
  final side = _perpendicular(handle.direction);
  final other = handle.direction.cross(side);
  const segments = 12;
  final batch = overlay.handlesThrough;
  for (var i = 0; i < segments; i++) {
    final a = i / segments * 2 * math.pi;
    final b = (i + 1) / segments * 2 * math.pi;
    final pa = base + (side * math.cos(a) + other * math.sin(a)) * radius;
    final pb = base + (side * math.cos(b) + other * math.sin(b)) * radius;
    batch
      ..vertex(handle.to, color)
      ..vertex(pa, color)
      ..vertex(pb, color)
      ..vertex(base, color)
      ..vertex(pb, color)
      ..vertex(pa, color);
  }
}

void _ring(
  MeshOverlay overlay,
  TransformGizmoHandle handle,
  LinearColor color,
) {
  final radius = handle.ringRadius!;
  final side = _perpendicular(handle.direction);
  final other = handle.direction.cross(side);
  const segments = 48;
  var last = handle.from + side * radius;
  for (var i = 1; i <= segments; i++) {
    final a = i / segments * 2 * math.pi;
    final next =
        handle.from + (side * math.cos(a) + other * math.sin(a)) * radius;
    overlay.ribbon(last, next, color, width: 3);
    last = next;
  }
}

Vector3 _perpendicular(Vector3 v) {
  final helper = v.x.abs() < 0.9 ? Vector3(1, 0, 0) : Vector3(0, 1, 0);
  return v.cross(helper)..normalize();
}
