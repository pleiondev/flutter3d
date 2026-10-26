import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

/// Which way a pane of the editor's picture looks.
///
/// **The perspective one is the fly camera's, and the other three are drawn
/// flat.** A wall's length, a floor's height and whether two brushes meet
/// are read off a plan and two elevations far more surely than off a picture
/// with depth in it, which is why a level editor splits its view at all; a
/// flat view that kept perspective would be a second fly camera pointing
/// down, and the question of whether two edges line up would be the same
/// question it was.
///
/// A class with constants rather than an enum, as every set in this package
/// that may grow: a later release that adds the view from below breaks no
/// `switch` written against this one.
final class ViewAngle {
  const ViewAngle._(this.name, this._forward, this._up);

  /// The fly camera's own view, with depth.
  static const ViewAngle perspective = ViewAngle._(
    'perspective',
    <double>[0.0, 0.0, -1.0],
    <double>[0.0, 1.0, 0.0],
  );

  /// The plan: from above, looking straight down, with −Z (north on a map
  /// of the level) at the top of the pane.
  static const ViewAngle top = ViewAngle._(
    'top',
    <double>[0.0, -1.0, 0.0],
    <double>[0.0, 0.0, -1.0],
  );

  /// The front elevation: from +Z looking along −Z, up the world's up.
  static const ViewAngle front = ViewAngle._(
    'front',
    <double>[0.0, 0.0, -1.0],
    <double>[0.0, 1.0, 0.0],
  );

  /// The side elevation: from +X looking along −X, up the world's up.
  static const ViewAngle side = ViewAngle._(
    'side',
    <double>[-1.0, 0.0, 0.0],
    <double>[0.0, 1.0, 0.0],
  );

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<ViewAngle> values = <ViewAngle>[
    perspective,
    top,
    front,
    side,
  ];

  /// The value called [name], or null for one this version does not know.
  static ViewAngle? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name: what a saved layout writes for this value.
  final String name;

  final List<double> _forward;
  final List<double> _up;

  /// Whether the pane is drawn with an orthographic projection.
  bool get isFlat => !identical(this, perspective);

  /// Which way a flat pane looks, as a new unit vector. For [perspective]
  /// the fly camera says, and this is only its home direction.
  Vector3 get forward => Vector3(_forward[0], _forward[1], _forward[2]);

  /// Which way is up on the pane, as a new unit vector.
  Vector3 get up => Vector3(_up[0], _up[1], _up[2]);

  /// Which way is right on the pane: [forward] crossed with [up], the same
  /// order the fly camera builds its own right in.
  Vector3 get right => forward.cross(up)..normalize();

  /// The next one, wrapping: what a pane's label steps through when clicked.
  ViewAngle get next => values[(values.indexOf(this) + 1) % values.length];

  @override
  String toString() => 'ViewAngle.$name';
}

/// How the editor's picture is cut into panes.
///
/// Each layout is a list of rectangles as fractions of the picture, top-left
/// first, and the angle each pane starts with. A class with constants for
/// [ViewAngle]'s reason.
final class ViewportLayout {
  const ViewportLayout._(this.name, this.rects, this.angles);

  /// One pane, the whole picture: the editor as it has always been.
  static const ViewportLayout single = ViewportLayout._(
    'single',
    <PaneRect>[PaneRect(0.0, 0.0, 1.0, 1.0)],
    <ViewAngle>[ViewAngle.perspective],
  );

  /// Two panes side by side: the picture on the left, the plan on the right.
  static const ViewportLayout sideBySide = ViewportLayout._(
    'sideBySide',
    <PaneRect>[PaneRect(0.0, 0.0, 0.5, 1.0), PaneRect(0.5, 0.0, 0.5, 1.0)],
    <ViewAngle>[ViewAngle.perspective, ViewAngle.top],
  );

  /// Two panes, one over the other: the picture above, the front below.
  static const ViewportLayout stacked = ViewportLayout._(
    'stacked',
    <PaneRect>[PaneRect(0.0, 0.0, 1.0, 0.5), PaneRect(0.0, 0.5, 1.0, 0.5)],
    <ViewAngle>[ViewAngle.perspective, ViewAngle.front],
  );

  /// Four panes: the plan top left, the picture top right, the front and the
  /// side below them — the arrangement a level designer's hands already know.
  static const ViewportLayout quad = ViewportLayout._(
    'quad',
    <PaneRect>[
      PaneRect(0.0, 0.0, 0.5, 0.5),
      PaneRect(0.5, 0.0, 0.5, 0.5),
      PaneRect(0.0, 0.5, 0.5, 0.5),
      PaneRect(0.5, 0.5, 0.5, 0.5),
    ],
    <ViewAngle>[
      ViewAngle.top,
      ViewAngle.perspective,
      ViewAngle.front,
      ViewAngle.side,
    ],
  );

  /// Every value this version names, in the order a toolbar button steps
  /// through them. A later version appends.
  static const List<ViewportLayout> values = <ViewportLayout>[
    single,
    sideBySide,
    stacked,
    quad,
  ];

  /// The value called [name], or null for one this version does not know.
  static ViewportLayout? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name: what a saved layout writes for this value.
  final String name;

  /// Where each pane is, as fractions of the picture from its top left.
  final List<PaneRect> rects;

  /// The angle each pane of [rects] starts with.
  final List<ViewAngle> angles;

  /// How many panes it has.
  int get paneCount => rects.length;

  /// The next one, wrapping.
  ViewportLayout get next => values[(values.indexOf(this) + 1) % values.length];

  @override
  String toString() => 'ViewportLayout.$name';
}

/// A pane's rectangle: fractions of the whole picture, from its top left.
///
/// A class rather than a record, as every result this package hands out, so
/// a later release can give it a member without breaking a pattern over it.
final class PaneRect {
  /// The rectangle [width] by [height] from ([x], [y]), each a fraction.
  const PaneRect(this.x, this.y, this.width, this.height);

  /// The left edge and the top edge, fractions of the picture.
  final double x, y;

  /// How wide and how tall, fractions of the picture.
  final double width, height;

  @override
  bool operator ==(Object other) =>
      other is PaneRect &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() => 'PaneRect($x, $y, $width, $height)';
}

/// A ray through a pane: where it starts, and which way it goes as a unit
/// vector.
final class PaneRay {
  /// A ray from [from] along [along].
  const PaneRay(this.from, this.along);

  /// Where it starts, in the editor's frame.
  final Vector3 from;

  /// Which way it goes, a unit vector.
  final Vector3 along;
}

/// Which shown pane a pointer is over, where in it, and how big it is, in
/// the pane's own pixels.
final class PaneHit {
  /// Pane [pane], at [at] in a pane [size] across.
  const PaneHit(this.pane, this.at, this.size);

  /// Which of [EditorViewports.shown] it is.
  final int pane;

  /// Where in it, from its top left, in pixels.
  final Vector2 at;

  /// How big the pane is, in pixels.
  final Vector2 size;
}

/// One pane of the picture: which way it looks and, for a flat one, what it
/// is centred on and how much of the level it shows.
final class ViewportPane {
  /// A pane looking [angle], centred on [center] (the origin when null),
  /// [span] metres tall, cut at [cut] when given.
  ViewportPane({
    required this.angle,
    Vector3? center,
    this.span = 24.0,
    this.cut,
  }) : center = center?.clone() ?? Vector3.zero();

  /// A pane as [toJson] wrote it. A key it does not know is ignored, one it
  /// cannot read is the default, and an angle this version does not name is
  /// [ViewAngle.top]: a remembered layout is a convenience, never a reason
  /// for the editor not to open.
  factory ViewportPane.fromJson(Object? json) {
    final map = json is Map ? json : const <Object?, Object?>{};
    final center = map['center'];
    final numbers = center is List && center.length == 3
        ? center.whereType<num>().toList()
        : const <num>[];
    final span = map['span'];
    final cut = map['cut'];
    return ViewportPane(
      angle: ViewAngle.byName('${map['angle']}') ?? ViewAngle.top,
      center: numbers.length == 3
          ? Vector3(
              numbers[0].toDouble(),
              numbers[1].toDouble(),
              numbers[2].toDouble(),
            )
          : null,
      span: span is num && span.isFinite
          ? span.toDouble().clamp(minSpan, maxSpan)
          : 24.0,
      cut: cut is num && cut.isFinite ? cut.toDouble() : null,
    );
  }

  /// The pane as plain JSON: its angle by name, centre, span and cut.
  Map<String, Object?> toJson() => <String, Object?>{
    'angle': angle.name,
    'center': <double>[center.x, center.y, center.z],
    'span': span,
    'cut': ?cut,
  };

  /// Which way the pane looks.
  ViewAngle angle;

  /// What a flat pane is centred on, in the editor's frame; moved in place.
  /// Read by nothing for [ViewAngle.perspective].
  final Vector3 center;

  /// How many metres of the level a flat pane shows from its top edge to
  /// its bottom. Zooming in makes it smaller.
  double span;

  /// Where a flat pane is cut, or null for a pane that shows everything:
  /// the coordinate in metres along the axis it looks down — a height for
  /// the plan, Z for the front, X for the side — past which nothing is drawn
  /// or picked.
  ///
  /// **What makes an indoor level's plan a plan.** From a kilometre up the
  /// top pane shows a building's roof, which is the one thing nobody editing
  /// the rooms under it wants to see; an architect's plan is a section a
  /// little above the floor. So the cut moves the pane's camera to [cut]
  /// itself, with its near plane there ([nearPlane]): the roof and every
  /// ceiling over the cut are behind the camera, and a click is traced from
  /// the cut down ([flatRay]), so what can be picked is what can be seen.
  /// Read by nothing for [ViewAngle.perspective].
  double? cut;

  /// How far back from [center] a flat pane's camera stands, in metres: far
  /// enough that nothing in a level is behind it, and the reason its far
  /// plane is twice this.
  static const double standOff = 1000.0;

  /// The smallest and largest [span] a zoom reaches, in metres: a hand's
  /// width, and more than any level this repository ships.
  static const double minSpan = 0.5, maxSpan = 4000.0;

  /// A flat pane's near and far planes, in metres from its [eye].
  static const double near = 0.1, far = standOff * 2.0;

  /// Where a flat pane's camera stands: [standOff] back from [center], or,
  /// for a pane with a [cut], on the cut itself.
  Vector3 get eye {
    final at = center - angle.forward * standOff;
    final cut = this.cut;
    if (cut == null) return at;
    // The axis the pane looks down, toward its camera; each flat angle's is
    // a world axis, so its coordinate is the cut.
    final back = -angle.forward;
    return at..addScaled(back, cut - at.dot(back));
  }

  /// A flat pane's near plane, in metres from its [eye]: [near], or nought
  /// for a cut pane, so the cut is exactly where [cut] says.
  double get nearPlane => cut == null ? near : 0.0;

  /// A flat pane's far plane, in metres from its [eye]: deep enough to reach
  /// [standOff] past [center] however high the cut is.
  double get farPlane {
    final cut = this.cut;
    if (cut == null) return far;
    final back = -angle.forward;
    return math.max(far, cut - center.dot(back) + standOff);
  }

  /// Metres per pixel on a flat pane [heightPixels] tall.
  double metersPerPixel(double heightPixels) =>
      heightPixels <= 0.0 ? 0.0 : span / heightPixels;

  /// The ray a press at [at] (pixels from the pane's own top left) is traced
  /// along, on a flat pane [size] pixels across: parallel to [ViewAngle.forward],
  /// starting on the camera's plane where the pixel is.
  ///
  /// **The origin moves and the direction does not**, which is the whole
  /// difference from the fly camera's ray: a picker handed the eye and a
  /// direction through the pixel would trace every click of a plan from one
  /// point a kilometre up, and hit what is under the middle of the pane.
  PaneRay flatRay(Vector2 at, Vector2 size) {
    final forward = angle.forward;
    final metres = metersPerPixel(size.y);
    final dx = (at.x - size.x / 2.0) * metres;
    final dy = (size.y / 2.0 - at.y) * metres;
    final from = eye
      ..addScaled(angle.right, dx)
      ..addScaled(angle.up, dy);
    return PaneRay(from, forward);
  }

  /// Slides a flat pane by a drag of [by] pixels on a pane [heightPixels]
  /// tall, so what was under the pointer stays under it.
  void pan(Vector2 by, double heightPixels) {
    final metres = metersPerPixel(heightPixels);
    center
      ..addScaled(angle.right, -by.x * metres)
      ..addScaled(angle.up, by.y * metres);
  }

  /// Zooms a flat pane by [factor] (above one shows more), holding the point
  /// under [at] where it is on a pane [size] pixels across.
  void zoom(double factor, {Vector2? at, required Vector2 size}) {
    if (factor <= 0.0 || !factor.isFinite) return;
    final before = at == null ? null : flatRay(at, size).from;
    span = (span * factor).clamp(minSpan, maxSpan);
    if (before == null) return;
    final after = flatRay(at!, size).from;
    center.add(before - after);
  }

  /// Centres a flat pane on [target], showing [span] metres when given.
  void frame(Vector3 target, {double? span}) {
    center.setFrom(target);
    if (span != null) this.span = span.clamp(minSpan, maxSpan);
  }
}

/// The editor's picture, cut into panes, and which one the pointer last
/// worked in.
///
/// **Plain numbers, no camera.** What a pane draws with is the application's
/// (a `CameraView` each, into its rectangle of one frame); this holds what a
/// layout is, which pane a pointer is over and where in it, and the ray a
/// flat pane's click is traced along — every part of splitting a view that
/// can be wrong without a GPU in the room.
///
/// Four panes are kept whatever the layout, so stepping from four panes to
/// one and back finds the plan where it was left.
final class EditorViewports {
  /// The picture cut as [layout], with each pane looking the way the layout
  /// starts it.
  EditorViewports({ViewportLayout layout = ViewportLayout.single})
    : _layout = layout,
      panes = List<ViewportPane>.generate(
        _kept,
        (int i) => ViewportPane(
          angle: i < layout.paneCount ? layout.angles[i] : ViewAngle.top,
        ),
        growable: false,
      );

  /// The picture as [toJson] wrote it: its layout, every pane kept with its
  /// angle, centre, span and cut, and the active pane — what the editor
  /// remembers between sessions.
  ///
  /// **Forgiving, as a remembered layout should be.** A layout this version
  /// does not name is [ViewportLayout.single], a pane missing or unreadable
  /// is the one a fresh picture starts with, and an active pane past the
  /// layout's is the first; nothing here throws.
  factory EditorViewports.fromJson(Object? json) {
    final map = json is Map ? json : const <Object?, Object?>{};
    final layout =
        ViewportLayout.byName('${map['layout']}') ?? ViewportLayout.single;
    final viewports = EditorViewports(layout: layout);
    final panes = map['panes'];
    if (panes is List) {
      for (var i = 0; i < _kept && i < panes.length; i++) {
        if (panes[i] is! Map) continue;
        final read = ViewportPane.fromJson(panes[i]);
        viewports.panes[i]
          ..angle = read.angle
          ..center.setFrom(read.center)
          ..span = read.span
          ..cut = read.cut;
      }
    }
    final active = map['active'];
    if (active is int && active >= 0 && active < layout.paneCount) {
      viewports._active = active;
    }
    return viewports;
  }

  /// The picture as plain JSON, for [EditorViewports.fromJson]: the layout
  /// by name, all four panes kept — so a plan hidden by a single pane comes
  /// back where it was — and the active pane.
  Map<String, Object?> toJson() => <String, Object?>{
    'layout': _layout.name,
    'panes': <Object?>[for (final pane in panes) pane.toJson()],
    'active': _active,
  };

  static const int _kept = 4;

  ViewportLayout _layout;

  /// Every pane kept, the first [layout]'s `paneCount` of them shown.
  final List<ViewportPane> panes;

  /// The pane last pressed in: what the keyboard's flat-pane keys and a
  /// toolbar's angle button act on.
  int get active => _active;
  int _active = 0;

  /// How the picture is cut.
  ViewportLayout get layout => _layout;

  /// Cuts the picture as [next]. Each shown pane takes the angle [next]
  /// starts it with; its centre and span are kept. The active pane falls back
  /// to the first if [next] has fewer panes.
  set layout(ViewportLayout next) {
    _layout = next;
    for (var i = 0; i < next.paneCount; i++) {
      panes[i].angle = next.angles[i];
    }
    if (_active >= next.paneCount) _active = 0;
  }

  /// Steps to the next layout, wrapping, and answers it.
  ViewportLayout stepLayout() => layout = _layout.next;

  /// The panes shown, in [layout]'s order.
  List<ViewportPane> get shown => panes.sublist(0, _layout.paneCount);

  /// Whether any shown pane draws the fly camera's view.
  bool get showsPerspective =>
      shown.any((ViewportPane pane) => !pane.angle.isFlat);

  /// Which shown pane is under a point at fractions [u], [v] of the
  /// picture; null off the picture.
  ///
  /// The right and bottom edges of a pane belong to the next one, so a point
  /// on a divide is in exactly one pane.
  int? paneAt(double u, double v) {
    if (u < 0.0 || v < 0.0 || u > 1.0 || v > 1.0) return null;
    final rects = _layout.rects;
    for (var i = 0; i < rects.length; i++) {
      final r = rects[i];
      final right = r.x + r.width, bottom = r.y + r.height;
      final insideX = u >= r.x && (u < right || (right >= 1.0 && u <= 1.0));
      final insideY = v >= r.y && (v < bottom || (bottom >= 1.0 && v <= 1.0));
      if (insideX && insideY) return i;
    }
    return null;
  }

  /// [local], and makes the pane pressed in [active].
  PaneHit? press(Vector2 at, Vector2 size) {
    final hit = local(at, size);
    if (hit != null) _active = hit.pane;
    return hit;
  }

  /// The shown pane under a pointer at [at] pixels on a picture [size]
  /// pixels across, answered in the pane's own pixels; null off the picture.
  /// For a pointer that is moving rather than going down: [active] stays.
  PaneHit? local(Vector2 at, Vector2 size) {
    if (size.x <= 0.0 || size.y <= 0.0) return null;
    final pane = paneAt(at.x / size.x, at.y / size.y);
    if (pane == null) return null;
    final r = _layout.rects[pane];
    return PaneHit(
      pane,
      Vector2(at.x - r.x * size.x, at.y - r.y * size.y),
      Vector2(size.x * r.width, size.y * r.height),
    );
  }

  /// Centres every shown flat pane on [target], as framing a selection does
  /// with the fly camera.
  void frameAll(Vector3 target, {double? span}) {
    for (final pane in shown) {
      if (pane.angle.isFlat) pane.frame(target, span: span);
    }
  }
}
