/// Section cuts: planes and a box that take away part of what is drawn.
///
/// **A setting of the frame, not a property of a material.** A viewer cutting
/// an engine in half wants every part cut by the same plane, and a material
/// shared by two models, or a model with forty materials, would have to be
/// told forty times and in step. So the planes travel in [RenderSettings]
/// beside the rest of the frame, and a node that must stay whole — a label, a
/// marker, the floor under the cut model — says so with `MeshNode.clippable`.
///
/// **What is cut is discarded where the surface is read**, the same place a
/// mask's alpha cut happens, so a cut fragment is gone from the colour, the
/// depth pre-draw and the pick pass alike: a tap through the cut-away half
/// reaches what is behind it, and `Raycaster.clipping` answers the same on
/// the host. A device whose stages do not keep the cut's members draws the
/// whole model; `Renderer.drawsClipping` says which kind it is.
///
/// **Shadows are not cut.** The cut model keeps the shadow it had whole,
/// which is what a section view of a part on a table wants and what a cut
/// through a building does not; a shadow that follows the cut is a later
/// addition, with the caps below.
///
/// **No caps yet.** A cut solid shows its inside, back faces and all; the
/// flat face where the plane meets a closed mesh is `ClipPlane.cap`, a 1.x
/// addition that needs a stencil pass per plane. Until then a viewer that
/// wants the cut to read as solid draws its back faces in a flat colour
/// (`RenderMaterial.doubleSided` with a darker tint does most of it).
library;

import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:vector_math/vector_math.dart';

import '../scene/scene_node.dart';
import 'debug_draw.dart';

/// A plane that keeps what is on the side its [normal] points to and cuts
/// away the rest.
final class ClipPlane {
  /// The plane through [point] facing [normal], which is normalised; a zero
  /// normal is refused.
  ClipPlane({required Vector3 normal, this.point = WorldPosition.origin})
    : normal = _unit(normal);

  /// The plane through [node]'s origin facing along its local +Y — the hook a
  /// transform gizmo drives: drag or turn the node and the cut follows, read
  /// again each frame the settings are built.
  factory ClipPlane.ofNode(SceneNode node) {
    final m = node.sceneMatrix;
    return ClipPlane(
      normal: Vector3(m.entry(0, 1), m.entry(1, 1), m.entry(2, 1)),
      point: node.worldPosition,
    );
  }

  /// Unit length, in the world's axes; the kept side is the one it points to.
  final Vector3 normal;

  /// A point on the plane.
  final WorldPosition point;

  /// How far [p] is in front of the plane, in metres: negative is cut away.
  double distanceTo(WorldPosition p) {
    final d = p.relativeTo(point);
    return normal.x * d.x + normal.y * d.y + normal.z * d.z;
  }

  @override
  bool operator ==(Object other) =>
      other is ClipPlane && other.normal == normal && other.point == point;

  @override
  int get hashCode => Object.hash(normal.x, normal.y, normal.z, point);

  @override
  String toString() => 'ClipPlane($normal through $point)';
}

/// Which part of a [ClipBox] stays.
final class ClipBoxKeep {
  const ClipBoxKeep._(this.name);

  /// The stable name.
  final String name;

  /// What is inside the box stays: a crop round the part being looked at.
  static const ClipBoxKeep inside = ClipBoxKeep._('inside');

  /// What is inside the box is cut away: a notch out of a housing, so the
  /// works inside show and the rest of the case stays.
  static const ClipBoxKeep outside = ClipBoxKeep._('outside');

  /// Both, in declaration order.
  static const List<ClipBoxKeep> values = <ClipBoxKeep>[inside, outside];

  /// The value called [name], or null for a name this version does not
  /// know.
  static ClipBoxKeep? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  @override
  String toString() => 'ClipBoxKeep.$name';
}

/// A box, turned as it likes, that crops what is drawn to its inside or cuts
/// its inside away ([keep]).
final class ClipBox {
  /// A box round [center], [halfExtents] metres to each side along its own
  /// axes, turned by [rotation].
  ClipBox({
    required this.center,
    required Vector3 halfExtents,
    Quaternion? rotation,
    this.keep = ClipBoxKeep.inside,
  }) : halfExtents = halfExtents.clone(),
       rotation = (rotation ?? Quaternion.identity()).normalized() {
    if (halfExtents.x <= 0 || halfExtents.y <= 0 || halfExtents.z <= 0) {
      throw ArgumentError.value(halfExtents, 'halfExtents', 'must be positive');
    }
  }

  /// The unit cube of [node] — corners at ±0.5 in its own space — as a box:
  /// the gizmo hook again, so moving, turning or scaling a marker cube moves,
  /// turns or resizes the crop.
  factory ClipBox.ofNode(
    SceneNode node, {
    ClipBoxKeep keep = ClipBoxKeep.inside,
  }) {
    final translation = Vector3.zero();
    final rotation = Quaternion.identity();
    final scale = Vector3.zero();
    node.sceneMatrix.decompose(translation, rotation, scale);
    return ClipBox(
      center: node.worldPosition,
      halfExtents: scale.clone()..scale(0.5),
      rotation: rotation,
      keep: keep,
    );
  }

  /// The middle of the box.
  final WorldPosition center;

  /// Half the box's size along each of its own axes, in metres.
  final Vector3 halfExtents;

  /// How the box is turned from the world's axes; unit length.
  final Quaternion rotation;

  /// Which part stays.
  final ClipBoxKeep keep;

  /// Whether [p] is inside the box, edges included.
  bool contains(WorldPosition p) {
    final d = p.relativeTo(center);
    final local = rotation.conjugated().rotated(Vector3(d.x, d.y, d.z));
    return local.x.abs() <= halfExtents.x &&
        local.y.abs() <= halfExtents.y &&
        local.z.abs() <= halfExtents.z;
  }

  @override
  bool operator ==(Object other) =>
      other is ClipBox &&
      other.center == center &&
      other.halfExtents == halfExtents &&
      other.rotation.x == rotation.x &&
      other.rotation.y == rotation.y &&
      other.rotation.z == rotation.z &&
      other.rotation.w == rotation.w &&
      other.keep == keep;

  @override
  int get hashCode => Object.hash(
    center,
    halfExtents.x,
    halfExtents.y,
    halfExtents.z,
    rotation.x,
    rotation.y,
    rotation.z,
    rotation.w,
    keep,
  );
}

/// The frame's section cuts: up to [maxPlanes] planes and one box.
///
/// A point is drawn when it is in front of every plane and on the kept side
/// of the box. Off — nothing cut, no block bound, every picture as it was —
/// while [planes] is empty and [box] is null, which is the default.
final class ClippingSettings {
  /// Cuts by [planes] and [box].
  const ClippingSettings({this.planes = const <ClipPlane>[], this.box});

  /// How many planes one frame can cut by: six, a box's worth, which is what
  /// one uniform block holds without growing past what every backend binds.
  ///
  /// A floor, not a promise of the number: a later minor may raise it, and
  /// so it is a getter rather than a constant whose value would change.
  static int get maxPlanes => 6;

  /// The planes, each keeping its front. Only the first [maxPlanes] cut,
  /// on the device and on the host alike.
  final List<ClipPlane> planes;

  int get _planeCount => planes.length < maxPlanes ? planes.length : maxPlanes;

  /// The box, or null for none.
  final ClipBox? box;

  /// Whether anything is cut.
  bool get enabled => planes.isNotEmpty || box != null;

  /// Whether [p] is cut away.
  bool clips(WorldPosition p) {
    for (var i = 0; i < _planeCount; i++) {
      if (planes[i].distanceTo(p) < 0.0) return true;
    }
    final b = box;
    if (b == null) return false;
    return b.contains(p) != (b.keep == ClipBoxKeep.inside);
  }

  /// A copy with the given fields replaced; [clearBox] removes the box.
  ClippingSettings copyWith({
    List<ClipPlane>? planes,
    ClipBox? box,
    bool clearBox = false,
  }) => ClippingSettings(
    planes: planes ?? this.planes,
    box: clearBox ? null : (box ?? this.box),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClippingSettings &&
          other.box == box &&
          _samePlanes(other.planes, planes);

  @override
  int get hashCode => Object.hash(Object.hashAll(planes), box);

  static bool _samePlanes(List<ClipPlane> a, List<ClipPlane> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// The cut a stage reads, written for a scene whose space starts at a given
/// origin: the members a lit stage keeps at the end of FragInfo, and the
/// `ClipInfo` block the depth pre-draw and the pick pass keep.
///
/// `clip_params.x` is the plane count, `clip_params.y` the box: nought for
/// none, one to keep its inside, minus one to cut it away. Each of
/// `clip_planes` is a normal and an offset in scene space, a point kept where
/// `dot(n, p) + w >= 0`; `clip_box` takes a scene point into the box's own
/// space, where the box is the cube from −1 to 1. Narrowed to float32 once,
/// relative to the origin, so a cut kilometres out is as sharp as one at
/// home.
final class ClipUniforms {
  /// The block's members, written in place by [write].
  final Float32List params = Float32List(4);

  /// Six planes of four floats.
  final Float32List planes = Float32List(4 * ClippingSettings.maxPlanes);

  /// Column-major, as every matrix the engine binds.
  final Float32List box = Float32List(16);

  /// The members by name, the map `bindUniformBlock` takes; the same lists
  /// every frame.
  late final Map<String, Float32List> members = <String, Float32List>{
    'clip_params': params,
    'clip_planes': planes,
    'clip_box': box,
  };

  /// Fills the block from [settings] for a scene whose space starts at
  /// [origin].
  void write(ClippingSettings settings, WorldPosition origin) {
    params.fillRange(0, 4, 0.0);
    planes.fillRange(0, planes.length, 0.0);
    final count = settings._planeCount;
    params[0] = count.toDouble();
    for (var i = 0; i < count; i++) {
      final plane = settings.planes[i];
      final p = plane.point.relativeTo(origin);
      final n = plane.normal;
      planes[i * 4] = n.x;
      planes[i * 4 + 1] = n.y;
      planes[i * 4 + 2] = n.z;
      planes[i * 4 + 3] = -(n.x * p.x + n.y * p.y + n.z * p.z);
    }
    final b = settings.box;
    if (b == null) {
      Matrix4.identity().copyIntoArray(box);
      return;
    }
    params[1] = b.keep == ClipBoxKeep.inside ? 1.0 : -1.0;
    final c = b.center.relativeTo(origin);
    final toScene = Matrix4.compose(
      Vector3(c.x, c.y, c.z),
      b.rotation,
      b.halfExtents,
    );
    Matrix4.inverted(toScene).copyIntoArray(box);
  }
}

/// Draws the cuts of a [ClippingSettings] as lines: each plane as a square
/// [size] metres across round its point, the box as its twelve edges — what
/// a viewer shows while the user drags a cut, and what a test looks at.
extension ClippingDebugDraw on DebugDraw {
  /// Adds [settings]' planes and box, in the space of a scene whose origin is
  /// [origin].
  void addClipping(
    ClippingSettings settings, {
    WorldPosition origin = WorldPosition.origin,
    double size = 1.0,
    LinearColor color = const LinearColor(1.0, 0.5, 0.1),
  }) {
    for (final plane in settings.planes) {
      final p = plane.point.relativeTo(origin);
      final centre = Vector3(p.x, p.y, p.z);
      final n = plane.normal;
      final helper = n.y.abs() < 0.9 ? Vector3(0, 1, 0) : Vector3(1, 0, 0);
      final u = n.cross(helper)
        ..normalize()
        ..scale(size * 0.5);
      final v = n.cross(u);
      final corners = <Vector3>[
        centre + u + v,
        centre - u + v,
        centre - u - v,
        centre + u - v,
      ];
      for (var i = 0; i < 4; i++) {
        addLine(corners[i], corners[(i + 1) % 4], color);
      }
      addLine(centre, centre + n * (size * 0.25), color);
    }
    final b = settings.box;
    if (b == null) return;
    final c = b.center.relativeTo(origin);
    final toScene = Matrix4.compose(
      Vector3(c.x, c.y, c.z),
      b.rotation,
      b.halfExtents,
    );
    Vector3 corner(int i) => toScene.transformed3(
      Vector3(
        i & 1 == 0 ? -1.0 : 1.0,
        i & 2 == 0 ? -1.0 : 1.0,
        i & 4 == 0 ? -1.0 : 1.0,
      ),
    );
    for (var i = 0; i < 8; i++) {
      for (final bit in const <int>[1, 2, 4]) {
        if (i & bit == 0) addLine(corner(i), corner(i | bit), color);
      }
    }
  }
}

Vector3 _unit(Vector3 v) {
  if (v.length2 == 0.0) {
    throw ArgumentError.value(v, 'normal', 'a clip plane needs a direction');
  }
  return v.normalized();
}
