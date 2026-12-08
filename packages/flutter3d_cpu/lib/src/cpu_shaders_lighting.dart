// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// `SampleLight` and `AccumulateLights` from `surface.glsl`: turning a light
/// index into a contribution, and summing every light a fragment sees.
///
/// The seam between this file and `cpu_shaders_surface.dart` is the seam
/// `surface.glsl` itself draws: reading a surface answers "what is here",
/// this file answers "what lights it".
library;

import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_layout.dart';
import 'cpu_shaders_ltc.dart';
import 'cpu_shaders_shadow_directional.dart';
import 'cpu_shaders_shadow_point.dart';
import 'cpu_shaders_surface.dart';

/// `LightCount()`: the count lives in `frame_params.y`, not in a member of its
/// own. Reading a member that does not exist is silent, which is how the first
/// version of this file drew an unlit scene.
int lightCount(ShaderBindings bindings, Vector3 world) {
  final params = bindings.vec4('FragInfo', 'frame_params', Vector4.zero());
  final list = bindings.vec4('LightListInfo', 'list', Vector4.zero());
  // `L6`: the tail is the cell's, when the draw reads one.
  // A draw with no list texture has `list.y` at nought and no cell to read,
  // which keeps the ordinary draw at the one lookup it always made.
  final tail = list.y > 0.0 && clustered(bindings)
      ? clusterAt(bindings, world).count
      : list.x;
  return (params.y + 0.5).floor().clamp(0, kMaxLights) +
      (tail + 0.5).floor().clamp(0, kExtraLights);
}

/// `Clustered` — `L6`.
bool clustered(ShaderBindings bindings) =>
    bindings.vec4('LightListInfo', 'cluster_grid', Vector4.zero()).w > 0.5;

/// Where a cluster cell's entries start in the light list, and how many there
/// are, as [clusterAt] reads them from the cell's header texel.
final class ClusterSpan {
  /// [count] entries from entry [offset].
  const ClusterSpan({required this.offset, required this.count});

  /// The first entry of the cell, in no unit: an entry index held as a texel
  /// value, rounded by its reader.
  final double offset;

  /// How many entries the cell holds, in no unit: a count held as a texel
  /// value, rounded by its reader.
  final double count;

  @override
  bool operator ==(Object other) =>
      other is ClusterSpan && other.offset == offset && other.count == count;

  @override
  int get hashCode => Object.hash(offset, count);

  @override
  String toString() => 'ClusterSpan(offset: $offset, count: $count)';
}

/// `FindCluster`: where the entries of [world]'s cell start, and how many.
ClusterSpan clusterAt(ShaderBindings bindings, Vector3 world) {
  final m = bindings.mat4('LightListInfo', 'cluster_view_projection');
  final grid = bindings.vec4('LightListInfo', 'cluster_grid', Vector4.zero());
  final depth = bindings.vec4('LightListInfo', 'cluster_depth', Vector4.zero());
  final clip = m.transformed(Vector4(world.x, world.y, world.z, 1.0));
  final w = math.max(clip.w, 1e-6);
  double cut(double at, double cells) =>
      math.min(math.max((at * cells).floorToDouble(), 0.0), cells - 1.0);
  final tx = cut(clip.x / w * 0.5 + 0.5, grid.x);
  final ty = cut(clip.y / w * 0.5 + 0.5, grid.y);
  final tz = clip.w <= depth.x
      ? 0.0
      : cut(math.log(clip.w / depth.x) * depth.y / grid.z, grid.z);
  final cell = (tx + ty * grid.x + tz * grid.x * grid.y).round();
  final header = lightListTexel(
    bindings,
    depth.z.round() + cell ~/ 4,
    cell % 4,
  );
  return ClusterSpan(offset: header.x, count: header.y);
}

/// `ClusterRow`: the row entry [slot] of [world]'s cell names.
int clusterRow(ShaderBindings bindings, Vector3 world, int slot) {
  final depth = bindings.vec4('LightListInfo', 'cluster_depth', Vector4.zero());
  final entry = clusterAt(bindings, world).offset.round() + slot;
  final four = lightListTexel(
    bindings,
    depth.w.round() + entry ~/ 16,
    (entry % 16) ~/ 4,
  );
  return switch (entry % 4) {
    0 => four.x,
    1 => four.y,
    2 => four.z,
    _ => four.w,
  }.round();
}

/// `InSlots`: whether one of the draw's slots already holds row [row].
bool inSlots(ShaderBindings bindings, int row) {
  for (var i = 0; i < kMaxLights; i++) {
    if ((lightListLane(bindings, 'slot_rows', i) - row).abs() < 0.5) {
      return true;
    }
  }
  return false;
}

/// `kExtraLights` in `lib/surface.glsl` — `gfx-74n`.
const int kExtraLights = 24;

/// `LightListLane`: one lane of a six-vector table.
double lightListLane(ShaderBindings bindings, String member, int slot) {
  final four = bindings.vec4(
    'LightListInfo',
    member,
    Vector4.zero(),
    at: slot ~/ 4,
  );
  return switch (slot - (slot ~/ 4) * 4) {
    0 => four.x,
    1 => four.y,
    2 => four.z,
    _ => four.w,
  };
}

/// `LightListRow`: which row of the light texture slot [slot] of the tail
/// reads.
double lightListRow(ShaderBindings bindings, int slot) =>
    lightListLane(bindings, 'indices', slot);

/// `LightListScale`: how much of slot [slot] survives the edge fade.
double lightListScale(ShaderBindings bindings, int slot) =>
    lightListLane(bindings, 'scales', slot);

/// One texel of the light list, at row [row] and column [column].
///
/// **Nearest and unfiltered, by the sampler the renderer binds.** These are not
/// colours: a position halfway between two lights is not a light, so anything
/// that interpolated them would invent one. The GLSL samples at texel centres
/// for the same reason, and this indexes the row directly, which is that
/// arithmetic with the rounding taken out.
Vector4 lightListTexel(ShaderBindings bindings, int row, int column) {
  final texture = bindings.textures['light_list_texture'];
  if (texture == null) return Vector4.zero();
  final width = texture.texture.width;
  final height = texture.texture.height;
  if (row < 0 || row >= height || column < 0 || column >= width) {
    return Vector4.zero();
  }
  final at = (row * width + column) * 4;
  final pixels = texture.texture.pixels;
  return Vector4(pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]);
}

/// `PunctualAttenuation`: inverse square with glTF's range window.
double attenuation(double distance, double range) {
  var attenuation = 1.0 / math.max(distance * distance, 1e-4);
  if (range > 0.0) {
    final ratio = distance / range;
    final window = (1.0 - ratio * ratio * ratio * ratio).clamp(0.0, 1.0);
    attenuation *= window * window;
  }
  return attenuation;
}

/// What `SampleLight` produces: one light as a point being shaded sees it.
///
/// **Breaking in 1.0.0-rc.1:** a class with the same fields, where it was
/// a record; a field read is unchanged, a record literal is this
/// constructor.
final class LightSample {
  /// One light's terms at a point.
  const LightSample({
    required this.direction,
    required this.radiance,
    required this.nDotL,
    required this.nDotH,
    required this.vDotH,
    this.ltc,
    this.corners,
    this.spread = 0.0,
  });

  /// The unit direction from the point towards the light.
  final Vector3 direction;

  /// What reaches the point, linear, before n·l.
  final Vector3 radiance;

  /// The cosine between the normal and [direction], or a rectangle's form
  /// factor.
  final double nDotL;

  /// The cosine between the normal and the half vector, nought to one.
  final double nDotH;

  /// The cosine between the view and the half vector, nought to one.
  final double vDotH;

  /// `L7`: the GGX lobe integrated over a rectangle, its norm and Fresnel
  /// term, when the model binds the LTC tables; null otherwise.
  final Vector3? ltc;

  /// The rectangle's corners relative to the shading point, for the clear
  /// coat's own integral — `g_rect_corners`; null for a punctual light.
  final List<Vector3>? corners;

  /// `spread` in `surface.glsl`: how far a sphere light (`LightNode.radius`)
  /// widens the specular lobe, a fraction of the GGX alpha from nought to one:
  /// its radius over twice its distance, and nought for every other light.
  final double spread;

  @override
  bool operator ==(Object other) =>
      other is LightSample &&
      other.direction == direction &&
      other.radiance == radiance &&
      other.nDotL == nDotL &&
      other.nDotH == nDotH &&
      other.vDotH == vDotH &&
      other.ltc == ltc &&
      other.spread == spread &&
      _sameCorners(other.corners, corners);

  static bool _sameCorners(List<Vector3>? a, List<Vector3>? b) {
    if (a == null || b == null) return a == null && b == null;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    direction,
    radiance,
    nDotL,
    nDotH,
    vDotH,
    ltc,
    corners == null ? null : Object.hashAll(corners!),
    spread,
  );

  @override
  String toString() =>
      'LightSample(direction: $direction, radiance: $radiance, '
      'nDotL: $nDotL, nDotH: $nDotH, vDotH: $vDotH, ltc: $ltc, '
      'corners: $corners)';
}

/// `LambertEdge`: one edge of Lambert's sum, from [a] to [b], neither of
/// which need be a unit vector.
double _lambertEdge(Vector3 a, Vector3 b, Vector3 n) {
  // A floor rather than `normalized`, for the GLSL's reason: a zero vector
  // subtends nothing, and normalising it is a NaN.
  final ua = a / math.max(a.length, 1e-12);
  final ub = b / math.max(b.length, 1e-12);
  // Clamped before the `acos`: rounding can put a dot a hair past one, and
  // `acos` of that is a NaN that spreads to the whole pixel.
  final angle = math.acos(ua.dot(ub).clamp(-1.0, 1.0));
  final axis = ua.cross(ub);
  final len = axis.length;
  return len > 1e-6 ? angle * axis.dot(n) / len : 0.0;
}

/// `RectangleFormFactor` — `gfx-77n`.
///
/// Lambert's polygon form factor, exact rather than fitted: each edge's
/// subtended angle weighted by how much its plane leans into the normal, summed
/// and halved, over the rectangle clipped to the surface's horizon. See the
/// GLSL of the same name for why no table is shipped, why the clip is four
/// trimmed edges and one along the horizon, and why the sum is negated — the
/// rectangle emits along `cross(halfWidth, halfHeight)` and this winding is
/// clockwise seen from there.
///
/// Any convex polygon wound the same way: four corners for the panel, eight
/// for `OctagonFormFactor`'s disc — `F18`.
double rectangleFormFactor(List<Vector3> corners, Vector3 n) {
  var total = 0.0;
  var exit = Vector3.zero();
  var entry = Vector3.zero();
  final last = corners.length - 1;
  for (var i = 0; i <= last; i++) {
    final a = corners[i];
    final b = corners[i == last ? 0 : i + 1];
    final ha = a.dot(n);
    final hb = b.dot(n);
    final d = ha - hb;
    final q = a + (b - a) * (d.abs() > 1e-12 ? ha / d : 0.0);
    final aAbove = ha > 0.0;
    final bAbove = hb > 0.0;
    if (aAbove || bAbove) {
      total += _lambertEdge(aAbove ? a : q, bAbove ? b : q, n);
    }
    if (aAbove && !bAbove) exit = q;
    if (!aAbove && bAbove) entry = q;
  }
  total += _lambertEdge(exit, entry, n);
  return math.max(-total * 0.5, 0.0);
}

/// `RectangleClosestPoint` — the representative point for the specular lobe.
Vector3 rectangleClosestPoint(
  Vector3 center,
  Vector3 halfWidth,
  Vector3 halfHeight,
  Vector3 world,
  Vector3 mirror,
) {
  final n = halfWidth.cross(halfHeight);
  final nLen = n.length;
  if (nLen < 1e-12) return center;
  n.scale(1.0 / nLen);

  final toPlane = center - world;
  final denom = mirror.dot(n);
  final Vector3 onPlane;
  if (denom.abs() < 1e-5) {
    onPlane = toPlane - n * toPlane.dot(n);
  } else {
    final t = toPlane.dot(n) / denom;
    onPlane = t > 0.0 ? mirror * t : toPlane - n * toPlane.dot(n);
  }

  final offset = onPlane - toPlane;
  final wLen2 = math.max(halfWidth.dot(halfWidth), 1e-12);
  final hLen2 = math.max(halfHeight.dot(halfHeight), 1e-12);
  final u = (offset.dot(halfWidth) / wLen2).clamp(-1.0, 1.0);
  final v = (offset.dot(halfHeight) / hLen2).clamp(-1.0, 1.0);
  return center + halfWidth * u + halfHeight * v;
}

/// `DiscClosestPoint` — `F18`: [rectangleClosestPoint] clamped radially, so
/// a disc's highlight is round.
Vector3 discClosestPoint(
  Vector3 center,
  Vector3 halfWidth,
  Vector3 halfHeight,
  Vector3 world,
  Vector3 mirror,
) {
  final n = halfWidth.cross(halfHeight);
  final nLen = n.length;
  if (nLen < 1e-12) return center;
  n.scale(1.0 / nLen);
  final toPlane = center - world;
  final denom = mirror.dot(n);
  final Vector3 onPlane;
  if (denom.abs() < 1e-5) {
    onPlane = toPlane - n * toPlane.dot(n);
  } else {
    final t = toPlane.dot(n) / denom;
    onPlane = t > 0.0 ? mirror * t : toPlane - n * toPlane.dot(n);
  }
  final offset = onPlane - toPlane;
  final wLen2 = math.max(halfWidth.dot(halfWidth), 1e-12);
  final hLen2 = math.max(halfHeight.dot(halfHeight), 1e-12);
  var u = offset.dot(halfWidth) / wLen2;
  var v = offset.dot(halfHeight) / hLen2;
  final r = math.sqrt(u * u + v * v);
  if (r > 1.0) {
    u /= r;
    v /= r;
  }
  return center + halfWidth * u + halfHeight * v;
}

/// `kDiscOctagonScale`: how far out the octagon standing in for a disc puts
/// its corners, in radii, for the disc's own area — `sqrt(π / (2√2))`.
const double discOctagonScale = 1.0539073;

/// `SampleLight`.
///
/// Returns null for a light that contributes nothing, which is the `n_dot_l <=
/// 0` early-out in `AccumulateLights`.
///
/// [lightType] is `F3dLightTypeHook` (version 3 of the material language): told
/// every light's type code and its row's last `vec4` before it is sampled,
/// it answers whether a plugin's light (a code from 16 up) is one the stage
/// lights, which is then sampled as a point at its row.
LightSample? sampleLight(
  ShaderBindings bindings,
  int index,
  Surface s, {
  bool Function(double code, Vector4 params)? lightType,
}) {
  // A light past the eighth comes from the frame's light list — `gfx-74n`. The
  // row holds the same four vectors the slot arrays do, in the same order, so
  // everything below this reads one shape.
  final fromList = index >= kMaxLights;
  final slot = index - kMaxLights;
  // `L6`: from the cell, when the draw reads one; a light the slots already
  // hold is skipped by its intensity.
  final fromCell = fromList && clustered(bindings);
  final row = !fromList
      ? -1
      : fromCell
      ? clusterRow(bindings, s.scenePosition, slot)
      : lightListRow(bindings, slot).round();

  final position = fromList
      ? lightListTexel(bindings, row, 0)
      : bindings.vec4('FragInfo', 'light_position', Vector4.zero(), at: index);
  final color = fromList
      ? (lightListTexel(bindings, row, 1)
          // The intensity and not the colour, for `_pack`'s own reason: the
          // same multiply, and only one of them is a number nobody authored.
          ..w *= fromCell
              ? (inSlots(bindings, row) ? 0.0 : 1.0)
              : lightListScale(bindings, slot))
      : bindings.vec4('FragInfo', 'light_color', Vector4.zero(), at: index);
  final direction = fromList
      ? lightListTexel(bindings, row, 2)
      : bindings.vec4('FragInfo', 'light_direction', Vector4.zero(), at: index);

  Vector4 coneOf() => fromList
      ? lightListTexel(bindings, row, 3)
      : bindings.vec4('FragInfo', 'light_cone', Vector4.zero(), at: index);

  // `F3D_LIGHT_TYPE_HOOK`: a plugin's light the stage declares is lit as a
  // point at its row.
  final hooked = lightType != null && lightType(position.w, coneOf());
  final type = hooked && position.w > 15.5 ? 1.0 : position.w;
  // `LightNode.radius`, carried in the cone a point light has no use for;
  // read off the row's own code, so a plugin's light lit as a point keeps its
  // numbers.
  final sphere = position.w > 0.5 && position.w < 1.5
      ? math.max(coneOf().x, 0.0)
      : 0.0;

  // A plugin's light type (codes from 16 up) leaves first: its own hook
  // packed the row and its own lighting model reads it — `SampleLight`'s
  // branch of the same name.
  if (type > 15.5) return null;

  // **A rectangle leaves before the aim is normalised — `gfx-77n`.** For every
  // other kind `direction.xyz` points somewhere and its length means nothing;
  // for this one the length *is* half the panel's width, and normalising would
  // throw the size away. Transcribed from the branch of the same name in
  // `SampleLight`.
  if (type > 2.5) {
    final cone = coneOf();
    final halfWidth = Vector3(direction.x, direction.y, direction.z);
    var halfHeight = Vector3(cone.x, cone.y, cone.z);
    final toCentre =
        Vector3(position.x, position.y, position.z) - s.scenePosition;
    // `F18`: a tube turned about its axis to face the point, `cone.x` its
    // radius — the branch of the same name in `SampleLight`.
    final tube = type > 3.5 && type < 4.5;
    final disc = type > 4.5;
    if (tube) {
      final across = halfWidth.cross(toCentre);
      final acrossLength = across.length;
      halfHeight = acrossLength > 1e-9
          ? (across..scale(cone.x / acrossLength))
          : Vector3.zero();
    }

    final corners = disc
        ? <Vector3>[
            for (var k = 0; k < 8; k++)
              toCentre +
                  (halfWidth * math.cos(k * 0.78539816) +
                          halfHeight * math.sin(k * 0.78539816))
                      .scaled(discOctagonScale),
          ]
        : <Vector3>[
            toCentre - halfWidth - halfHeight,
            toCentre + halfWidth - halfHeight,
            toCentre + halfWidth + halfHeight,
            toCentre - halfWidth + halfHeight,
          ];
    // One face emits: a point on the other side gets nothing, the test
    // `SampleLight` makes before the form factor.
    if (!tube && toCentre.dot(halfWidth.cross(halfHeight)) >= 0.0) {
      return null;
    }
    final formFactor = rectangleFormFactor(corners, s.normal);
    if (formFactor <= 0.0) return null;

    final area = halfWidth.cross(halfHeight).length * (disc ? math.pi : 4.0);
    var radiance = area > 1e-9 ? 1.0 / area : 0.0;

    // The range window only: a panel twice as far away subtends a quarter of
    // the sky, so the inverse square is already inside the form factor.
    if (direction.w > 0.0) {
      final ratio = toCentre.length / direction.w;
      final window = (1.0 - ratio * ratio * ratio * ratio).clamp(0.0, 1.0);
      radiance *= window * window;
    }

    final mirror = s.normal * (2.0 * s.normal.dot(s.view)) - s.view;
    final representative = (disc ? discClosestPoint : rectangleClosestPoint)(
      Vector3(position.x, position.y, position.z),
      halfWidth,
      halfHeight,
      s.scenePosition,
      mirror,
    );
    final toPoint = representative - s.scenePosition;
    final pointDistance = toPoint.length;
    final l = pointDistance > 1e-6
        ? (toPoint..scale(1.0 / pointDistance))
        : s.normal.clone();

    final h = (l + s.view)..normalize();
    return LightSample(
      direction: l,
      radiance: Vector3(color.x, color.y, color.z) * (color.w * radiance),
      nDotL: formFactor,
      nDotH: math.max(s.normal.dot(h), 0.0),
      vDotH: math.max(s.view.dot(h), 0.0),
      ltc: switch (bindings.textures['ltc_texture']) {
        final table? => ltcRectangle(
          table,
          s.normal,
          s.view,
          s.roughness,
          corners,
        ),
        null => null,
      },
      corners: corners,
    );
  }

  final aim = Vector3(direction.x, direction.y, direction.z);
  final aimLength = aim.length;
  if (aimLength > 1e-6) aim.scale(1.0 / aimLength);

  Vector3 toLight;
  var lightAttenuation = 1.0;
  Vector3? glint;
  var spread = 0.0;
  if (type < 0.5) {
    // Directional: the direction to the light is the reverse of the one it
    // points.
    toLight = -aim;
  } else {
    toLight = Vector3(position.x, position.y, position.z) - s.scenePosition;
    final distance = toLight.length;
    if (distance < 1e-6) return null;
    if (sphere > 0.0) {
      // A sphere's highlight is where it comes nearest the mirror direction,
      // and its lobe widens by the angle it subtends: the branch of the same
      // name in `SampleLight`, before [toLight] is made a unit vector.
      final mirror = s.normal * (2.0 * s.normal.dot(s.view)) - s.view;
      final toRay = mirror * toLight.dot(mirror) - toLight;
      final nearest =
          toLight +
          toRay * (sphere / math.max(toRay.length, 1e-6)).clamp(0.0, 1.0);
      glint = nearest..normalize();
      spread = (sphere / (2.0 * distance)).clamp(0.0, 1.0);
    }
    toLight.scale(1.0 / distance);
    lightAttenuation = attenuation(distance, direction.w);
  }

  // The spot cone: a smooth ramp between the two cosines, transcribed from
  // `SampleLight` in surface.glsl. The Dart side guarantees the denominator is
  // non-zero.
  //
  // Three lines above this there used to be a comment saying spot cones were
  // not transcribed, left behind when they were. This file's header promises
  // that where it departs from the GLSL it says so, which is only worth
  // anything if a departure it names is one it has.
  if (type > 1.5) {
    final cone = fromList
        ? lightListTexel(bindings, row, 3)
        : bindings.vec4('FragInfo', 'light_cone', Vector4.zero(), at: index);
    final cosAngle = aim.dot(-toLight);
    final ramp = ((cosAngle - cone.y) / (cone.x - cone.y)).clamp(0.0, 1.0);
    // Squared, as `surface.glsl`'s and KHR_lights_punctual's falloff is.
    lightAttenuation *= ramp * ramp;
  }

  final nDotL = math.max(s.normal.dot(toLight), 0.0);
  if (nDotL <= 0.0) return null;
  // A sphere's direction is the point the specular reads, and its `nDotL`
  // the centre's, as `SampleLight` has it.
  final seen = glint ?? toLight;
  final half = (seen + s.view)..normalize();
  return LightSample(
    direction: seen,
    radiance: Vector3(color.x, color.y, color.z) * (color.w * lightAttenuation),
    nDotL: nDotL,
    nDotH: math.max(s.normal.dot(half), 0.0),
    vDotH: math.max(s.view.dot(half), 0.0),
    spread: spread,
  );
}

/// `AccumulateLights`, with the model's own response passed in.
///
/// The GLSL achieves this with two function prototypes each shader defines;
/// here it is a callback, which is the same shape and one fewer file.
///
/// [pointShadows] false is `F3D_NO_POINT_SHADOW`: the point lights' shadow
/// atlases are not read, and such a light lights the surface unshadowed.
Vector3 accumulateLights(
  Surface s,
  ShaderBindings b,
  FragmentContext c, {
  required Vector3 Function(Surface s, LightSample light) shade,
  required bool shadowed,
  bool Function(double code, Vector4 params)? lightType,
  bool pointShadows = true,
}) {
  var total = Vector3.zero();
  final count = lightCount(b, s.scenePosition);
  for (var i = 0; i < count; i++) {
    final light = sampleLight(b, i, s, lightType: lightType);
    if (light == null) continue;
    // `LightHasShadow` — `gfx-74n`. Only the first eight carry one: the atlas
    // has six rows and the slot table eight entries, so a light from the list
    // has no row to read and asking would index past the table.
    var visibility = 1.0;
    shadowTransmittance.setValues(1.0, 1.0, 1.0);
    if (i < kMaxLights) {
      visibility = shadowed ? shadowFactor(s, b, i, light.nDotL, c) : 1.0;
      if (pointShadows) {
        visibility *= pointShadowFactor(b, s.scenePosition, s.normal, i, c);
      }
    }
    if (visibility <= 0.0) continue;
    final response = shade(s, light);
    total += Vector3(
      response.x * light.radiance.x * shadowTransmittance.x,
      response.y * light.radiance.y * shadowTransmittance.y,
      response.z * light.radiance.z * shadowTransmittance.z,
    )..scale(light.nDotL * visibility);
  }
  return total;
}

/// `ShadeBothSides` in `lib/lit_models.glsl`, as a callback: one light as
/// the subsurface, cloth, hair, terrain and grass models answer it — D49,
/// D50. [BothSidesLight] says how the light falls on [s]. What it returns
/// [accumulateLightsBothSides] multiplies by the light's radiance alone.
///
/// **One object for the light, so a minor can say more** (which light it
/// is, the shadow behind) without breaking a model written against 1.0.
typedef BothSidesShade = Vector3 Function(Surface s, BothSidesLight light);

/// One light as a [BothSidesShade] is handed it — since 1.0.0-rc.3.
final class BothSidesLight {
  /// The light seen from [front] and [back], at the signed [cosine], from
  /// [toLight], under [visibility].
  const BothSidesLight({
    required this.front,
    required this.back,
    required this.cosine,
    required this.toLight,
    required this.visibility,
  });

  /// The light sampled on the surface's normal; null where it gives that
  /// side nothing.
  final LightSample? front;

  /// The light sampled on the normal turned round; null where it gives that
  /// side nothing.
  final LightSample? back;

  /// The signed cosine to the light, a fraction from -1 to 1: below nought
  /// for a light behind.
  final double cosine;

  /// The direction to the light.
  final Vector3 toLight;

  /// The shadow the light in front would cast, a fraction from 0 (fully
  /// shadowed) to 1 (fully lit), which the model applies itself.
  final double visibility;
}

/// `AccumulateLightsBothSides` from `lib/lit_models.glsl`: every light in
/// front of the surface and behind it, through [shade], which is handed the
/// shadow rather than multiplied by it.
Vector3 accumulateLightsBothSides(
  Surface s,
  ShaderBindings b,
  FragmentContext c, {
  required BothSidesShade shade,
}) {
  var total = Vector3.zero();
  final count = lightCount(b, s.scenePosition);
  final turned = Surface(
    s.albedo,
    s.alpha,
    -s.normal,
    s.scenePosition,
    s.ambient,
    s.metallic,
    s.roughness,
    s.view,
    s.nDotV,
    s.tangent,
  );
  for (var i = 0; i < count; i++) {
    final front = sampleLight(b, i, s);
    final back = sampleLight(b, i, turned);
    final light = front ?? back;
    if (light == null) continue;
    var visibility = 1.0;
    shadowTransmittance.setValues(1.0, 1.0, 1.0);
    if (i < kMaxLights) {
      visibility = shadowFactor(s, b, i, front?.nDotL ?? 0.0, c);
      visibility *= pointShadowFactor(b, s.scenePosition, s.normal, i, c);
    }
    final cosine = front != null ? front.nDotL : -back!.nDotL;
    final response = shade(
      s,
      BothSidesLight(
        front: front,
        back: back,
        cosine: cosine,
        toLight: light.direction,
        visibility: visibility,
      ),
    );
    total += Vector3(
      response.x * light.radiance.x * shadowTransmittance.x,
      response.y * light.radiance.y * shadowTransmittance.y,
      response.z * light.radiance.z * shadowTransmittance.z,
    );
  }
  return total;
}

/// `ContributorLightCount` from `lib/contributor_lights.glsl` — `N6`: the
/// slots a contributor's draw holds, and the list's tail or the cell's.
int contributorLightCount(ShaderBindings bindings, Vector3 world) {
  final slots = bindings.vec4('ContributorLightInfo', 'slots', Vector4.zero());
  final list = bindings.vec4('LightListInfo', 'list', Vector4.zero());
  final tail = list.y > 0.0 && clustered(bindings)
      ? clusterAt(bindings, world).count
      : list.x;
  return (slots.x + 0.5).floor().clamp(0, kMaxLights) +
      (tail + 0.5).floor().clamp(0, kExtraLights);
}

/// `ContributorLight` — `N6`: light [index] as [world] receives it, with no
/// surface to face. A rectangle is read as a point at its centre, as the GLSL
/// reads it.
ContributorLightSample contributorLight(
  ShaderBindings bindings,
  int index,
  Vector3 world,
) {
  const block = 'ContributorLightInfo';
  final fromList = index >= kMaxLights;
  final slot = index - kMaxLights;
  final fromCell = fromList && clustered(bindings);
  final row = !fromList
      ? -1
      : fromCell
      ? clusterRow(bindings, world, slot)
      : lightListRow(bindings, slot).round();

  Vector4 read(String member, int column) => fromList
      ? lightListTexel(bindings, row, column)
      : bindings.vec4(block, member, Vector4.zero(), at: index);
  final position = read('light_position', 0);
  final color = read('light_color', 1);
  if (fromList) {
    color.w *= fromCell
        ? (inSlots(bindings, row) ? 0.0 : 1.0)
        : lightListScale(bindings, slot);
  }
  final direction = read('light_direction', 2);
  final cone = read('light_cone', 3);

  final type = position.w;
  final directional = type < 0.5;
  final offset = Vector3(position.x, position.y, position.z) - world;
  final distance = offset.length;
  final aim = Vector3(direction.x, direction.y, direction.z);
  final aimLength = aim.length;
  if (aimLength > 0.0) aim.scale(1.0 / aimLength);

  final degenerate = !directional && distance < 1e-6;
  final toLight = directional
      ? -aim
      : (offset..scale(1.0 / math.max(distance, 1e-6)));

  final ratio = direction.w > 0.0 ? distance / direction.w : 0.0;
  final window = (1.0 - ratio * ratio * ratio * ratio).clamp(0.0, 1.0);
  final falloff = window * window / math.max(distance * distance, 1e-4);

  final spot = type > 1.5 && type < 2.5;
  final linearRamp = spot
      ? ((aim.dot(-toLight) - cone.y) / math.max(cone.x - cone.y, 1e-4)).clamp(
          0.0,
          1.0,
        )
      : 1.0;
  final ramp = linearRamp * linearRamp;

  // A plugin's light type (codes from 16 up) gives nothing here.
  final attenuation = type > 15.5
      ? 0.0
      : (directional ? 1.0 : (degenerate ? 0.0 : falloff * ramp));
  return ContributorLightSample(
    toLight: toLight,
    radiance: Vector3(color.x, color.y, color.z) * (color.w * attenuation),
  );
}

/// One light as a point with no surface receives it, as [contributorLight]
/// answers it.
final class ContributorLightSample {
  /// Light arriving along [toLight] with [radiance].
  const ContributorLightSample({required this.toLight, required this.radiance});

  /// The unit direction from the point towards the light, in world space.
  final Vector3 toLight;

  /// The light's colour times its intensity and its attenuation at the
  /// point, linear; zero for a light that gives this point nothing.
  final Vector3 radiance;

  @override
  bool operator ==(Object other) =>
      other is ContributorLightSample &&
      other.toLight == toLight &&
      other.radiance == radiance;

  @override
  int get hashCode => Object.hash(toLight, radiance);

  @override
  String toString() =>
      'ContributorLightSample(toLight: $toLight, radiance: $radiance)';
}
