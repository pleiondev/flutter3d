import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:vector_math/vector_math.dart';

/// One cut through the model: a plane, and the half of the world it keeps.
///
/// **The normal points into what stays.** A point is kept when it lies on the
/// side the normal faces, or on the plane itself; the other half is cut away.
/// That is the convention a renderer's clip plane uses (`dot(n, p) + d >= 0`
/// survives), so handing a section to the renderer is copying four numbers,
/// not flipping a sign somebody will forget.
///
/// Plain data, with its own copies of the vectors: a section is kept in a
/// bookmark and compared with `==`, and one that shared a vector with a
/// gizmo would move when the gizmo did.
final class SectionPlane {
  /// A plane through [point] whose unit [normal] faces the kept half; the
  /// normal is normalised here.
  SectionPlane({required Vector3 point, required Vector3 normal})
    : point = Vector3.copy(point),
      normal = normal.normalized();

  /// Read back from [toJson]'s map.
  factory SectionPlane.fromJson(Map<String, Object?> json) => SectionPlane(
    point: _vector(json['point']),
    normal: _vector(json['normal']),
  );

  /// A point on the plane, in scene space.
  final Vector3 point;

  /// The unit normal, facing the half that is kept.
  final Vector3 normal;

  /// The plane's constant, in the scene's units: `dot(normal, p) +
  /// distance` is zero on it and positive on the kept side.
  double get distance => -normal.dot(point);

  /// How far [p] is in front of the plane: positive on the kept side.
  double signedDistance(Vector3 p) => normal.dot(p) + distance;

  /// Whether [p] survives this cut.
  bool keeps(Vector3 p) => signedDistance(p) >= -_kOnPlane;

  /// The same plane moved [by] along its normal: positive cuts deeper into
  /// the kept half, which is what a slider dragged forward means.
  SectionPlane offset(double by) =>
      SectionPlane(point: point + normal * by, normal: normal);

  /// The same plane keeping the other half.
  SectionPlane get flipped => SectionPlane(point: point, normal: -normal);

  /// This plane as a map of plain values.
  Map<String, Object?> toJson() => <String, Object?>{
    'point': _list(point),
    'normal': _list(normal),
  };

  @override
  bool operator ==(Object other) =>
      other is SectionPlane && other.point == point && other.normal == normal;

  @override
  int get hashCode =>
      Object.hash(point.x, point.y, point.z, normal.x, normal.y, normal.z);

  @override
  String toString() => 'SectionPlane(point: $point, normal: $normal)';
}

/// A box the model is cut down to: everything outside it is cut away.
final class SectionBox {
  /// The box from [min] to [max], in scene space; the corners are sorted
  /// here, so a box dragged inside out is still a box.
  SectionBox({required Vector3 min, required Vector3 max})
    : min = Vector3(
        math.min(min.x, max.x),
        math.min(min.y, max.y),
        math.min(min.z, max.z),
      ),
      max = Vector3(
        math.max(min.x, max.x),
        math.max(min.y, max.y),
        math.max(min.z, max.z),
      );

  /// Read back from [toJson]'s map.
  factory SectionBox.fromJson(Map<String, Object?> json) =>
      SectionBox(min: _vector(json['min']), max: _vector(json['max']));

  /// The near corner.
  final Vector3 min;

  /// The far corner.
  final Vector3 max;

  /// Whether [p] is inside the box, faces included.
  bool keeps(Vector3 p) =>
      p.x >= min.x - _kOnPlane &&
      p.y >= min.y - _kOnPlane &&
      p.z >= min.z - _kOnPlane &&
      p.x <= max.x + _kOnPlane &&
      p.y <= max.y + _kOnPlane &&
      p.z <= max.z + _kOnPlane;

  /// The six planes the box is, each keeping its inside: what a renderer with
  /// clip planes and no box draws it with.
  List<SectionPlane> get planes => <SectionPlane>[
    SectionPlane(point: min, normal: Vector3(1, 0, 0)),
    SectionPlane(point: min, normal: Vector3(0, 1, 0)),
    SectionPlane(point: min, normal: Vector3(0, 0, 1)),
    SectionPlane(point: max, normal: Vector3(-1, 0, 0)),
    SectionPlane(point: max, normal: Vector3(0, -1, 0)),
    SectionPlane(point: max, normal: Vector3(0, 0, -1)),
  ];

  /// This box as a map of plain values.
  Map<String, Object?> toJson() => <String, Object?>{
    'min': _list(min),
    'max': _list(max),
  };

  @override
  bool operator ==(Object other) =>
      other is SectionBox && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(min.x, min.y, min.z, max.x, max.y, max.z);

  @override
  String toString() => 'SectionBox($min, $max)';
}

/// The cuts a view shows: any number of planes and at most one box.
///
/// **Data, and the renderer's business to draw.** This package decides which
/// cuts a view has, keeps them in bookmarks and honours them where it works
/// on the CPU — a snap or a measurement never lands on a part that is cut
/// away. Drawing the cut is the renderer's clip-plane setting; an
/// application hands it [toClipping] whenever [ViewSections] changes (or
/// [allPlanes], to a renderer of its own that takes planes and no box).
///
/// A point is kept when every plane keeps it and the box, if there is one,
/// holds it: the cuts intersect, as several section planes do in every
/// viewer that has them.
final class ViewSections {
  /// The cuts [planes] and [box]; both may be empty.
  ViewSections({List<SectionPlane> planes = const <SectionPlane>[], this.box})
    : planes = List<SectionPlane>.unmodifiable(planes);

  /// Read back from [toJson]'s map; a missing key is no cut of that kind,
  /// and an unknown one is ignored, so a later version may add a cut.
  factory ViewSections.fromJson(Map<String, Object?> json) => ViewSections(
    planes: <SectionPlane>[
      for (final plane in (json['planes'] as List<Object?>?) ?? const [])
        SectionPlane.fromJson((plane! as Map).cast<String, Object?>()),
    ],
    box: switch (json['box']) {
      final Map<Object?, Object?> box => SectionBox.fromJson(
        box.cast<String, Object?>(),
      ),
      _ => null,
    },
  );

  /// No cuts at all.
  static final ViewSections none = ViewSections();

  /// The planes, in the order they were added.
  final List<SectionPlane> planes;

  /// The box, or null when there is none.
  final SectionBox? box;

  /// Whether there is nothing cut.
  bool get isEmpty => planes.isEmpty && box == null;

  /// Whether [p] survives every cut.
  bool keeps(Vector3 p) {
    for (final plane in planes) {
      if (!plane.keeps(p)) return false;
    }
    return box?.keeps(p) ?? true;
  }

  /// Every cut as planes, the box's six after the planes: what a renderer
  /// with N clip planes and no box is handed.
  List<SectionPlane> get allPlanes => <SectionPlane>[
    ...planes,
    ...?box?.planes,
  ];

  /// These cuts as the renderer's `RenderSettings.clipping`, for a scene
  /// whose space starts at [origin] (`Scene.origin`).
  ///
  /// The planes become `ClipPlane`s and the box a `ClipBox` keeping its
  /// inside, so a box costs one box and leaves every plane slot to the
  /// planes. The renderer cuts by the first `ClippingSettings.maxPlanes`
  /// planes; [keeps] counts every one, so an application with more planes
  /// than that should say so rather than show a cut that differs from
  /// what a snap honours. A box flat along an axis keeps a sliver a
  /// micrometre thick, since the renderer's box needs a size.
  ///
  ///     ModelViewer3D(
  ///       source: 'gearbox.glb',
  ///       view: ViewSettings(
  ///         settings: RenderSettings(clipping: sections.toClipping()),
  ///       ),
  ///     )
  ClippingSettings toClipping({WorldPosition origin = WorldPosition.origin}) {
    WorldPosition at(Vector3 p) => origin.translated(p.x, p.y, p.z);
    final b = box;
    return ClippingSettings(
      planes: <ClipPlane>[
        for (final plane in planes)
          ClipPlane(normal: plane.normal, point: at(plane.point)),
      ],
      box: b == null
          ? null
          : ClipBox(
              center: at((b.min + b.max)..scale(0.5)),
              halfExtents: Vector3(
                math.max((b.max.x - b.min.x) * 0.5, _kFlatBox),
                math.max((b.max.y - b.min.y) * 0.5, _kFlatBox),
                math.max((b.max.z - b.min.z) * 0.5, _kFlatBox),
              ),
            ),
    );
  }

  /// These cuts with [plane] added.
  ViewSections withPlane(SectionPlane plane) =>
      ViewSections(planes: <SectionPlane>[...planes, plane], box: box);

  /// These cuts with the plane at [index] replaced by [plane].
  ViewSections replacingPlane(int index, SectionPlane plane) => ViewSections(
    planes: <SectionPlane>[
      for (var i = 0; i < planes.length; i++) i == index ? plane : planes[i],
    ],
    box: box,
  );

  /// These cuts without the plane at [index].
  ViewSections withoutPlane(int index) => ViewSections(
    planes: <SectionPlane>[
      for (var i = 0; i < planes.length; i++)
        if (i != index) planes[i],
    ],
    box: box,
  );

  /// These cuts with the box [box], or none when it is null.
  ViewSections withBox(SectionBox? box) =>
      ViewSections(planes: planes, box: box);

  /// These cuts as a map of plain values.
  Map<String, Object?> toJson() => <String, Object?>{
    'planes': <Object?>[for (final plane in planes) plane.toJson()],
    if (box case final box?) 'box': box.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is ViewSections &&
      other.box == box &&
      _listEquals(other.planes, planes);

  @override
  int get hashCode => Object.hash(Object.hashAll(planes), box);

  @override
  String toString() => 'ViewSections(${planes.length} planes, box: $box)';
}

/// How far behind a plane a point may sit and still count as on it, in
/// scene units: a snap onto the cut face itself has to survive the cut.
const double _kOnPlane = 1e-5;

/// Half the thickness a flat [SectionBox] is given as a renderer's box, in
/// scene units.
const double _kFlatBox = 5e-7;

bool _listEquals(List<SectionPlane> a, List<SectionPlane> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

List<double> _list(Vector3 v) => <double>[v.x, v.y, v.z];

Vector3 _vector(Object? json) {
  final list = (json! as List<Object?>).cast<num>();
  return Vector3(list[0].toDouble(), list[1].toDouble(), list[2].toDouble());
}
