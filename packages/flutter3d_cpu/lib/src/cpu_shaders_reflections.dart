// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// `reflections.frag`: screen-space reflections, marched against the surface
/// buffer. See `cpu_shaders_ssao.dart` for the other ray march over the same
/// buffer.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_shaders/flutter3d_shaders.dart' show dielectricF0;
import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_color.dart';
import 'cpu_shaders_evsm.dart' show shadowStored;

/// `BayerCell` from `reflections.frag` and `light_shafts.frag`: one cell of a
/// 4x4 Bayer matrix at window position ([x], [y]), in [0, 1).
double bayerCell(double x, double y) {
  const table = <int>[0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
  final cx = x.floor() % 4;
  final cy = y.floor() % 4;
  final index = ((cy < 0 ? cy + 4 : cy) * 4) + (cx < 0 ? cx + 4 : cx);
  return table[index] / 16.0;
}

/// `BlueNoise` from `lib/blue_noise.glsl` — `R3`: this frame's slice of the
/// engine's blue noise at the pixel ([x], [y]), in [0, 1).
double blueNoise(ShaderBindings b, double x, double y) {
  final table = b.textures['blue_noise_texture'];
  if (table == null) return bayerCell(x, y);
  final slice = b.vec4('NoiseInfo', 'noise', Vector4.zero()).y;
  final cellX = x.floorToDouble() % 64.0;
  final cellY = y.floorToDouble() % 64.0;
  final cornerX = (slice % 8.0).floorToDouble() * 64.0;
  final cornerY = (slice / 8.0).floorToDouble() * 64.0;
  final texel = table.sample(
    (cornerX + cellX + 0.5) / 512.0,
    (cornerY + cellY + 0.5) / 256.0,
  );
  return texel.x * (255.0 / 256.0);
}

/// `PixelNoise` from `lib/blue_noise.glsl`: the blue noise while a temporal
/// resolve runs, [bayerCell] otherwise.
double pixelNoise(ShaderBindings b, double x, double y) =>
    b.vec4('NoiseInfo', 'noise', Vector4.zero()).x > 0.5
    ? blueNoise(b, x, y)
    : bayerCell(x, y);

/// `reflections.frag`: screen-space reflections, marched against the surface
/// buffer.
///
/// The part that looked wrong was wrong. This file used to carry a note that
/// the ray's screen position was `ndc.xy * 0.5 + 0.5` with **no v flip**, where
/// the shadow lookups flip — transcribed exactly, because a backend does not
/// get to settle a disagreement between conventions by quietly picking one. It
/// was a disagreement, and the shadow lookup had the right end of it: the march
/// read the surface buffer upside down on every backend whose row zero is at
/// the top, which is Impeller and this one. See `UvFromNdc` in reflections.frag.
final class ReflectionsShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `Reflections`.
  const ReflectionsShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final sceneMap = b.textures['scene_texture'];
    final surfaceMap = b.textures['surface_texture'];
    if (sceneMap == null || surfaceMap == null) {
      return Vector4(0.0, 0.0, 0.0, 1.0);
    }
    final u = v[0];
    final w = v[1];

    final environment = b.vec4('ReflectionInfo', 'environment', Vector4.zero());
    // The draw's part, `DrawPart` in the GLSL: whole, delta or apply.
    final part = (environment.w + 0.5).floorToDouble();
    final screen = b.vec4('ReflectionInfo', 'screen', Vector4.zero());
    final debugView = screen.w;
    final debugOnly = debugView > 0.5;

    Vector4 done(Vector3 rgb) => Vector4(rgb.x, rgb.y, rgb.z, 1.0);

    final sampled = sceneMap.sample(u, w);
    final scene = Vector3(sampled.x, sampled.y, sampled.z);
    if (part == _reflectionApply) {
      // The smaller draw's change, filtered up from the surface slot.
      final changed = surfaceMap.sample(u, w);
      final change = Vector3(changed.x, changed.y, changed.z);
      if (debugOnly) return done(change);
      final sum = scene + change;
      return done(
        Vector3(
          math.max(sum.x, 0.0),
          math.max(sum.y, 0.0),
          math.max(sum.z, 0.0),
        ),
      );
    }
    final delta = part == _reflectionDelta;

    final surface = surfaceMap.sample(u, w);
    final background = debugOnly || delta ? Vector3.zero() : scene;

    if (surface.w <= 0.0) return done(background);

    final normal = decodeSurfaceNormal(surface.x, surface.y);
    final roughness = surface.z;
    // Glossy past 0.25 when asked, and faded with depth; see the GLSL.
    final glossyLimit = screen.z;
    final camera = b.vec4('ReflectionInfo', 'camera', Vector4.zero());
    final forward = b.vec4('ReflectionInfo', 'forward', Vector4.zero());
    var polish =
        1.0 -
        smoothstep(0.05, glossyLimit > 0.0 ? glossyLimit : 0.25, roughness);
    final fadeStart = camera.w;
    final fadeEnd = forward.w;
    if (fadeEnd > fadeStart) {
      polish *= 1.0 - smoothstep(fadeStart, fadeEnd, surface.w);
    }
    if (polish <= 0.0) return done(background);

    final inverse = b.mat4('ReflectionInfo', 'inverse_view_projection');
    final eye = Vector3(camera.x, camera.y, camera.z);
    final axis = Vector3(forward.x, forward.y, forward.z);

    // The two halves of the origin convention, kept next to each other so they
    // cannot drift apart: v runs the other way from clip-space y, and the
    // matrices carry whichever backend this is.
    double vFromNdc(double ndcY) => 0.5 - ndcY * 0.5;

    /// `WorldAt`: the pixel's ray crossed with the plane the stored depth
    /// names, because the buffer holds metres along the view axis rather than a
    /// window depth. Shared with the occlusion pass; see [worldAtDepth].
    Vector3 worldFrom(double uu, double vv, double depth) =>
        worldAtDepth(inverse, eye, axis, uu, vv, depth);

    final position = worldFrom(u, w, surface.w);

    // Back along the ray this pixel looks down, not towards the camera
    // position: the two agree under a perspective camera and do not under an
    // orthographic one, whose rays are parallel. See `PixelRay` in the GLSL.
    final toEye = -pixelRay(inverse, u, w).along;
    final facing = normal.dot(toEye);
    if (facing <= 0.05) return done(background);

    // reflect(-toEye, normal)
    final incident = -toEye;
    final ray = incident - normal * (2.0 * incident.dot(normal));

    final params = b.vec4('ReflectionInfo', 'params', Vector4.zero());
    final steps = params.x.toInt();
    final stride = params.y;
    final thickness = params.z;
    final intensity = params.w;

    final viewProjection = b.mat4('ReflectionInfo', 'view_projection');

    /// `UvOf`: where [at] lands in the textures, or null behind the camera.
    _ScreenUv? uvOf(Vector3 at) {
      final Vector4 clip = viewProjection * Vector4(at.x, at.y, at.z, 1.0);
      if (clip.w <= 0.0) return null;
      return _ScreenUv(clip.x / clip.w * 0.5 + 0.5, vFromNdc(clip.y / clip.w));
    }

    double depthOf(Vector3 at) => (at - eye).dot(axis);

    // Jittered start and reach, as the GLSL: half a stride at least, plus a
    // Bayer cell of one.
    final jitter = 0.5 + pixelNoise(b, c.coord.x, c.coord.y);
    var travelled = stride * jitter;
    final march = position + normal * 0.01 + ray * travelled;
    final reach = stride * (steps + 0.5);
    var hitColour = Vector3.zero();
    var hit = 0.0;
    var hitPoint = _ScreenUv(0.0, 0.0);
    var taken = 0;

    // Two hundred and fifty-six is the shader's own ceiling, and it is a real
    // one: GLSL needs a constant bound. Kept so the two loops end in the same
    // place.
    for (var i = 0; i < 256; i++) {
      if (i >= steps) break;
      taken = i + 1;
      final at = uvOf(march);
      if (at == null) break;
      final su = at.u;
      final sv = at.v;
      if (su < 0.0 || su > 1.0 || sv < 0.0 || sv > 1.0) break;

      final seenSurface = surfaceMap.sample(su, sv);
      final sceneDepth = seenSurface.w;
      final marchDepth = depthOf(march);
      // Behind what was drawn here, then how far behind. The second in the
      // world rather than in depths: the two points sit on one ray, and along a
      // ray running away from the camera a depth difference is shorter than the
      // gap it stands for. Thickness is a size in the world.
      if (sceneDepth > 0.0 && marchDepth > sceneDepth) {
        final seen = worldFrom(su, sv, sceneDepth);
        final behind = march.distanceTo(seen);
        final seenNormal = decodeSurfaceNormal(seenSurface.x, seenSurface.y);
        if (behind < thickness && seenNormal.dot(ray) < 0.0) {
          // Five halvings of the last stride, as the GLSL, and no further back
          // than the march has come: the first step travels only the jittered
          // fraction, and a full stride back from it can sit under the floor.
          var lo = march - ray * math.min(stride, travelled);
          var hi = march.clone();
          for (var j = 0; j < 5; j++) {
            final mid = (lo + hi)..scale(0.5);
            final m = uvOf(mid);
            final d = m == null ? 0.0 : surfaceMap.sample(m.u, m.v).w;
            if (d > 0.0 && depthOf(mid) > d) {
              hi = mid;
            } else {
              lo = mid;
            }
          }
          final landed = uvOf(hi) ?? _ScreenUv(su, sv);
          final tex = sceneMap.sample(landed.u, landed.v);
          hitColour = Vector3(tex.x, tex.y, tex.z);
          hitPoint = landed;
          if (glossyLimit > 0.0 && roughness > 0.05) {
            // The lobe's width where the ray lands, eight taps on the golden
            // spiral; see the GLSL.
            var across = axis.cross(ray);
            final acrossLength = across.length;
            across = acrossLength > 1e-4
                ? across / acrossLength
                : Vector3(1.0, 0.0, 0.0);
            final edge = uvOf(
              hi + across * (travelled * roughness * roughness),
            );
            final spread = math.min(
              edge == null
                  ? 0.0
                  : math.sqrt(
                      (edge.u - landed.u) * (edge.u - landed.u) +
                          (edge.v - landed.v) * (edge.v - landed.v),
                    ),
              32.0 * screen.x,
            );
            var blurred = hitColour.clone();
            for (var k = 1; k <= 8; k++) {
              final r = math.sqrt((k - 0.5) / 8.0) * spread;
              final a = k * 2.39996323;
              final tap = sceneMap.sample(
                (landed.u + math.cos(a) * r).clamp(0.0, 1.0),
                (landed.v + math.sin(a) * r).clamp(0.0, 1.0),
              );
              blurred += Vector3(tap.x, tap.y, tap.z);
            }
            hitColour = blurred / 9.0;
          }
          final border =
              1.0 -
              math.max(
                (landed.u * 2.0 - 1.0).abs(),
                (landed.v * 2.0 - 1.0).abs(),
              );
          final along = (1.0 - travelled / reach).clamp(0.0, 1.0);
          hit = smoothstep(0.0, 0.15, border) * along * along;
          break;
        }
      }
      march.add(ray * stride);
      travelled += stride;
    }

    // Schlick, F0 = [dielectricF0], as the GLSL.
    final fresnel =
        dielectricF0 +
        (1.0 - dielectricF0) * math.pow(1.0 - facing, 5.0).toDouble();
    final reflection = hitColour * (hit * intensity * polish * fresnel);
    // The share of the hit that is used, intensity included, as the GLSL.
    final confidence = hit * intensity * polish;
    // A hit takes the place of the environment's reflection the lit pass
    // already added, read along the same ray at the same roughness, in the
    // share the hit is trusted. See the end of the GLSL's `main`.
    final levels = environment.x;
    final cube = b.textures['environment_texture'];
    final Vector3 composed;
    final Vector3 replaced;
    if (levels > 0.0 && cube != null) {
      // Turned back as the lit pass read it — `TurnedBack` in the GLSL.
      final turn = environment.z;
      final cosine = math.cos(turn);
      final sine = math.sin(turn);
      final texel = cube.sampleCube(
        cosine * ray.x - sine * ray.z,
        ray.y,
        sine * ray.x + cosine * ray.z,
        roughness * levels,
      );
      replaced =
          Vector3(texel.x, texel.y, texel.z) *
          (environment.y * confidence * fresnel);
      final sum = scene + reflection - replaced;
      composed = Vector3(
        math.max(sum.x, 0.0),
        math.max(sum.y, 0.0),
        math.max(sum.z, 0.0),
      );
    } else {
      replaced = Vector3.zero();
      composed = scene + reflection;
    }
    if (debugView > 5.5) return done(Vector3.all(polish));
    if (debugView > 4.5) {
      return done(Vector3.all(taken / math.max(steps.toDouble(), 1.0)));
    }
    if (debugView > 3.5) {
      return done(
        hit > 0.0 ? Vector3(hitPoint.u, hitPoint.v, 0.0) : Vector3.zero(),
      );
    }
    if (debugView > 2.5) {
      // How far the ray went before it hit; black where it found nothing.
      return done(Vector3.all(hit > 0.0 ? travelled / reach : 0.0));
    }
    if (debugView > 1.5) return done(Vector3.all(confidence));
    if (debugOnly) return done(reflection);
    // A delta draw's change, unclamped, as the GLSL.
    return done(delta ? reflection - replaced : composed);
  }
}

/// `environment.w` of `ReflectionInfo` for the smaller draw under
/// `ReflectionSettings.resolutionScale`: only the change the reflection
/// makes — `kDelta` in reflections.frag.
const double _reflectionDelta = 1.0;

/// `environment.w` for the draw that adds a smaller draw's change to the
/// picture, read from the surface slot — `kApply` in reflections.frag.
const double _reflectionApply = 2.0;

/// `light_shafts.frag`: volumetric shafts marched through the shadow map —
/// `gfx-33n`.
///
/// Mirrors the GLSL operation for operation, the contract every shader in
/// this package keeps.
final class LightShaftsShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `LightShafts`.
  const LightShaftsShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final sceneTexture = b.textures['scene_texture'];
    if (sceneTexture == null) return Vector4(0.0, 0.0, 0.0, 1.0);
    final scene = sceneTexture.sample(v[0], v[1]);

    final forward = b.vec4('ShaftInfo', 'forward', Vector4.zero());
    final steps = (forward.w + 0.5).floor();
    if (steps < 1) return scene;

    final surfaceTexture = b.textures['surface_texture'];
    final shadow = b.textures['shadow_texture'];
    if (surfaceTexture == null || shadow == null) return scene;

    final inverse = b.mat4('ShaftInfo', 'inverse_view_projection');
    final camera = b.vec4('ShaftInfo', 'camera', Vector4.zero());
    final scatter = b.vec4('ShaftInfo', 'scatter', Vector4.zero());
    final cascades = b.vec4('ShaftInfo', 'cascades', Vector4.zero());
    final bias = b.vec4('ShaftInfo', 'bias', Vector4.zero());

    final ndcX = v[0] * 2.0 - 1.0;
    final ndcY = 1.0 - v[1] * 2.0;
    final nearH = inverse.transformed(Vector4(ndcX, ndcY, 0.0, 1.0));
    final farH = inverse.transformed(Vector4(ndcX, ndcY, 1.0, 1.0));
    final nearPoint = Vector3(nearH.x, nearH.y, nearH.z)..scale(1.0 / nearH.w);
    final farPoint = Vector3(farH.x, farH.y, farH.z)..scale(1.0 / farH.w);
    final along = (farPoint - nearPoint)..normalize();

    final axis = Vector3(forward.x, forward.y, forward.z);
    final cosine = math.max(along.dot(axis), 1e-4);
    // From the eye's plane, not the near plane — `P7`, as the GLSL has it.
    final eye = Vector3(camera.x, camera.y, camera.z);
    final origin = nearPoint - along * ((nearPoint - eye).dot(axis) / cosine);
    final surfaceDepth = surfaceTexture.sample(v[0], v[1]).w;
    final toSurface = surfaceDepth > 0.0 ? surfaceDepth / cosine : 1e9;
    final distance = math.min(camera.w, toSurface);
    if (distance <= 0.0) return scene;

    final stride = distance / steps;
    final offset = pixelNoise(b, c.coord.x, c.coord.y) * stride;

    final matrices = <Matrix4>[
      b.mat4('ShaftInfo', 'shadow_matrix'),
      b.mat4('ShaftInfo', 'shadow_matrix_far'),
      b.mat4('ShaftInfo', 'shadow_matrix_farthest'),
    ];
    final cascadeCount = (cascades.z + 0.5).floor();

    double litAt(Vector3 world, double viewDistance) {
      var cascade = 0;
      if (cascadeCount > 1 && viewDistance > cascades.x) cascade = 1;
      if (cascadeCount > 2 && viewDistance > cascades.y) cascade = 2;

      for (var attempt = 0; attempt < 3; attempt++) {
        final which = cascade + attempt;
        if (which >= cascadeCount) break;
        final lightSpace = matrices[which].transformed(
          Vector4(world.x, world.y, world.z, 1.0),
        );
        if (lightSpace.w <= 0.0) continue;
        final candidate = Vector3(lightSpace.x, lightSpace.y, lightSpace.z)
          ..scale(1.0 / lightSpace.w);
        final tileX = candidate.x * 0.5 + 0.5;
        final tileY = 0.5 - candidate.y * 0.5;
        if (tileX < 0.0 || tileX > 1.0 || tileY < 0.0 || tileY > 1.0) continue;
        // Past the far plane is behind every caster: the last cascade clamps.
        if (candidate.z > 1.0) {
          if (which < cascadeCount - 1) continue;
          candidate.z = 1.0;
        }
        final stored = shadowStored(
          shadow.sample((tileX + which) / cascadeCount, tileY).x,
          bias.w,
        );
        return candidate.z - bias[which] > stored ? 0.0 : 1.0;
      }
      // Outside the map is lit: a point with nothing recorded about it is not
      // in shadow, and calling it shadow would put a wall of darkness across
      // the far half of every shaft.
      return 1.0;
    }

    // Single scattering with transmittance, as the GLSL.
    final sigma = math.max(scatter.w, 0.0);
    final stepTransmittance = math.exp(-sigma * stride);
    var transmittance = math.exp(-sigma * offset);
    var inscatter = 0.0;
    for (var i = 0; i < steps && i < 64; i++) {
      final travelled = offset + i * stride;
      final at = origin + along * travelled;
      // By the way along the ray from the eye's plane, as the GLSL picks
      // the cascade: the distance from the eye through a perspective lens,
      // the depth along the axis through an orthographic one — `P7`.
      final lit = litAt(at, travelled);
      inscatter += transmittance * (1.0 - stepTransmittance) * lit;
      transmittance *= stepTransmittance;
    }

    // `HenyeyGreenstein` from the shader.
    final sun = b.vec4('ShaftInfo', 'sun', Vector4.zero());
    final g = sun.w;
    final g2 = g * g;
    final denominator = math.max(
      1.0 + g2 - 2.0 * g * along.dot(Vector3(sun.x, sun.y, sun.z)),
      1e-4,
    );
    final phase =
        (1.0 - g2) / (12.566371 * denominator * math.sqrt(denominator));

    final share = phase * inscatter;
    return Vector4(
      scene.x + scatter.x * share,
      scene.y + scatter.y * share,
      scene.z + scatter.z * share,
      scene.w,
    );
  }
}

/// `depth_of_field.frag`: a thin lens and a gather — `gfx-34n`.
///
/// Mirrors the GLSL operation for operation, the contract every shader in
/// this package keeps. The golden angle and the `sqrt` on the radius are
/// carried across literally: change either and the same picture stops coming
/// out of the two implementations, which is the only thing keeping this one
/// honest.
final class DepthOfFieldShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `DepthOfField`.
  const DepthOfFieldShader();

  /// `kGolden` from the shader.
  static const double _golden = 2.39996323;

  /// `CircleAt` from the shader: the circle of confusion at [depth] metres,
  /// as a radius in texels.
  ///
  /// **Public so a test can hold it against the thin-lens equation rather
  /// than against a recorded picture.** It is not a second implementation —
  /// it is this one, reachable: the arithmetic the CPU backend actually runs,
  /// and the conformance set is what holds it level with the GLSL.
  static double circleOfConfusion(
    double depth, {
    required double focusDistance,
    required double focalLength,
    required double aperture,
    required double maxRadius,
    required double texelsPerMeter,
  }) {
    final focus = math.max(focusDistance, 1e-3);
    final focal = math.max(focalLength, 1e-4);
    final fnumber = math.max(aperture, 1e-3);
    final denominator = math.max(fnumber * (focus - focal), 1e-6);
    // Nothing drawn is infinitely far, where the ratio tends to one.
    final ratio = depth <= 0.0 ? 1.0 : (depth - focus).abs() / depth;
    final diameter = ratio * (focal * focal) / denominator;
    return math.min(diameter * 0.5 * texelsPerMeter, math.max(maxRadius, 0.0));
  }

  /// `ApertureReach` from the shader: how far an iris of [blades] turned by
  /// [rotation] radians and [curvature] round reaches in the direction
  /// [angle], as a share of the circle that holds it. One for fewer than
  /// three blades.
  ///
  /// Public for [circleOfConfusion]'s reason: a test holds the polygon
  /// against its geometry rather than against a picture.
  static double apertureReach(
    double angle, {
    required double blades,
    required double rotation,
    required double curvature,
  }) {
    if (blades < 2.5) return 1.0;
    final sector = 6.2831853 / blades;
    // GLSL's `mod`, which is never negative for a positive divisor.
    final turned = angle - rotation;
    final local =
        turned - sector * (turned / sector).floorToDouble() - 0.5 * sector;
    final polygon = math.cos(0.5 * sector) / math.cos(local);
    return polygon + (1.0 - polygon) * curvature.clamp(0.0, 1.0);
  }

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final sceneTexture = b.textures['scene_texture'];
    if (sceneTexture == null) return Vector4(0.0, 0.0, 0.0, 1.0);
    final center = sceneTexture.sample(v[0], v[1]);

    final lens = b.vec4('DofInfo', 'lens', Vector4.zero());
    final samples = (lens.w + 0.5).floor();
    if (samples < 1) return center;

    final surfaceTexture = b.textures['surface_texture'];
    if (surfaceTexture == null) return center;

    final params = b.vec4('DofInfo', 'params', Vector4.zero());

    double circleAt(double depth) => circleOfConfusion(
      depth,
      focusDistance: lens.x,
      focalLength: lens.y,
      aperture: lens.z,
      maxRadius: params.z,
      texelsPerMeter: params.w,
    );

    final centreDepth = surfaceTexture.sample(v[0], v[1]).w;
    final radius = circleAt(centreDepth);
    // As far as anything nearby could spread — the tile neighbourhood's
    // largest circle — and never less than this pixel's own.
    final tiles = b.textures['coc_tile_texture'];
    final gather = math.max(
      tiles == null ? 0.0 : tiles.sample(v[0], v[1]).x,
      radius,
    );
    if (gather < 0.5) return center;

    // A non-finite centre weighs nothing and a non-finite tap is left out,
    // as `depth_of_field.frag` says.
    final centreBad = !_finiteColour(center.x, center.y, center.z);
    var totalX = centreBad ? 0.0 : center.x;
    var totalY = centreBad ? 0.0 : center.y;
    var totalZ = centreBad ? 0.0 : center.z;
    var weight = centreBad ? 0.0 : 1.0;
    var nearX = 0.0;
    var nearY = 0.0;
    var nearZ = 0.0;
    var nearWeight = 0.0;
    var nearCover = 0.0;

    final centreFar = centreDepth <= 0.0 ? 1e9 : centreDepth;
    final turn = 6.2831853 * bayerCell(c.coord.x, c.coord.y);

    final shape = b.vec4('DofInfo', 'shape', Vector4.zero());

    for (var i = 1; i <= samples && i <= 64; i++) {
      final t = (i - 0.5) / samples;
      final angle = i * _golden + turn;
      // Inside the iris, and the iris around the tap looking back; see the
      // GLSL.
      final backReach = apertureReach(
        angle + 3.14159265,
        blades: shape.x,
        rotation: shape.y,
        curvature: shape.z,
      );
      final r =
          math.sqrt(t) *
          gather *
          apertureReach(
            angle,
            blades: shape.x,
            rotation: shape.y,
            curvature: shape.z,
          );
      final atU = v[0] + math.cos(angle) * r * params.x;
      // `down` from the shader is one here: this backend's rows start at the
      // top.
      final atV = v[1] + math.sin(angle) * r * params.y;

      final tap = sceneTexture.sample(atU, atV);
      final tapDepth = surfaceTexture.sample(atU, atV).w;
      final tapRadius = circleAt(tapDepth);
      if (!_finiteColour(tap.x, tap.y, tap.z) || !(tapRadius.abs() < 3.0e38)) {
        continue;
      }
      final tapFar = tapDepth <= 0.0 ? 1e9 : tapDepth;

      // Would this sample's own disc have reached here? See the GLSL.
      final tapReach = tapFar > centreFar
          ? math.min(tapRadius, radius)
          : tapRadius;
      final reach = (tapReach * backReach - r + 0.5).clamp(0.0, 1.0);

      if (tapFar < centreFar && tapRadius > radius) {
        // In front and more blurred: the share of this pixel its disc
        // covers, 1 / (pi c^2) of it per unit of the gather's area.
        final spread = gather / math.max(tapRadius, 0.5);
        nearX += tap.x * reach;
        nearY += tap.y * reach;
        nearZ += tap.z * reach;
        nearWeight += reach;
        nearCover += reach * spread * spread;
      } else {
        totalX += tap.x * reach;
        totalY += tap.y * reach;
        totalZ += tap.z * reach;
        weight += reach;
      }
    }

    final nearScale = 1.0 / math.max(nearWeight, 1e-5);
    final cover = (nearCover / samples).clamp(0.0, 1.0);
    double mix(double far, double near) => far + (near - far) * cover;
    // Divided, not scaled by a reciprocal, so a finite frame keeps its bits.
    double far(double total) => weight > 0.0 ? total / weight : 0.0;
    return Vector4(
      mix(far(totalX), nearX * nearScale),
      mix(far(totalY), nearY * nearScale),
      mix(far(totalZ), nearZ * nearScale),
      center.w,
    );
  }
}

/// Whether [r], [g] and [b] are all neither NaN nor infinite, by the stages'
/// own test (`AllFinite` in `depth_of_field.frag`): each below `3.0e38` in
/// size, which a NaN and an infinity both fail.
bool _finiteColour(double r, double g, double b) =>
    r.abs() < 3.0e38 && g.abs() < 3.0e38 && b.abs() < 3.0e38;

/// `dof_tile_max.frag`: the largest circle of confusion along one row of a
/// tile — `gfx-34n`. The columns and the neighbourhood after it are the
/// motion blur's own passes.
final class DofTileMaxShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `DofTileMax`.
  const DofTileMaxShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final surface = b.textures['surface_texture'];
    if (surface == null) return Vector4(0.0, 0.0, 0.0, 1.0);
    final lens = b.vec4('DofTileInfo', 'lens', Vector4.zero());
    final params = b.vec4('DofTileInfo', 'params', Vector4.zero());
    final source = b.vec4('DofTileInfo', 'source', Vector4.zero());
    final target = b.vec4('DofTileInfo', 'target', Vector4.zero());

    final taps = (source.z + 0.5).floor();
    final texelX = (v[0] * target.x).floorToDouble();
    final texelY = (v[1] * target.y).floorToDouble();
    final row = (texelY + 0.5) * source.y;
    final first = texelX * taps;

    var largest = 0.0;
    for (var i = 0; i < 64 && i < taps; i++) {
      final depth = surface.sample((first + i + 0.5) * source.x, row).w;
      largest = math.max(
        largest,
        DepthOfFieldShader.circleOfConfusion(
          depth,
          focusDistance: lens.x,
          focalLength: lens.y,
          aperture: lens.z,
          maxRadius: params.z,
          texelsPerMeter: params.w,
        ),
      );
    }
    return Vector4(largest, 0.0, 0.0, 1.0);
  }
}

/// `viewport_shade.frag`: shading read out of the surface buffer —
/// `gfx-43n`, `gfx-44n` and `gfx-45n`.
///
/// Mirrors the GLSL branch for branch, the contract every shader in this
/// package keeps. Four modes and a no-op, decided by `params.x` — a number
/// rather than an enum for the same reason the GLSL has one: it is part of a
/// uniform layout four backends read.
final class ViewportShadeShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `ViewportShade`.
  const ViewportShadeShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final sceneTexture = b.textures['scene_texture'];
    if (sceneTexture == null) return Vector4(0.0, 0.0, 0.0, 1.0);
    final scene = sceneTexture.sample(v[0], v[1]);

    final params = b.vec4('ShadeInfo', 'params', Vector4.zero());
    final mode = (params.x + 0.5).floor();
    final amount = params.y.clamp(0.0, 1.0);
    if (mode < 1 || amount <= 0.0) return scene;

    final surfaceTexture = b.textures['surface_texture'];
    if (surfaceTexture == null) return scene;

    final surface = surfaceTexture.sample(v[0], v[1]);
    final depth = surface.w;
    // Nothing was drawn here, so there is no surface to shade: the background
    // keeps what the scene left. Every mode is a shading of the subject.
    if (depth <= 0.0) return scene;

    final screen = b.vec4('ShadeInfo', 'screen', Vector4.zero());
    final normal = decodeSurfaceNormal(surface.x, surface.y);
    var shaded = Vector3(scene.x, scene.y, scene.z);

    if (mode == 1) {
      shaded = Vector3(
        normal.x * 0.5 + 0.5,
        normal.y * 0.5 + 0.5,
        normal.z * 0.5 + 0.5,
      );
    } else if (mode == 2) {
      final ambient = params.z.clamp(0.0, 1.0);
      final light = b.vec4('ShadeInfo', 'light', Vector4.zero());
      final aim = Vector3(light.x, light.y, light.z);
      if (aim.length2 > 0.0) aim.normalize();
      final lambert = math.max(normal.dot(aim), 0.0);
      final value = ambient + (1.0 - ambient) * lambert;
      shaded = Vector3(value, value, value);
    } else if (mode == 3) {
      final width = math.max(screen.z, 1.0);
      final tx = screen.x * width;
      final ty = screen.y * width;
      var depthEdge = 0.0;
      var normalEdge = 0.0;
      const count = 4;
      for (var i = 0; i < count; i++) {
        final ou = switch (i) {
          0 => tx,
          1 => -tx,
          _ => 0.0,
        };
        final ov = switch (i) {
          2 => ty,
          3 => -ty,
          _ => 0.0,
        };
        final tap = surfaceTexture.sample(v[0] + ou, v[1] + ov);
        if (tap.w <= 0.0) {
          // Against the background: a silhouette, the strongest edge there is.
          depthEdge = 1.0;
          continue;
        }
        depthEdge = math.max(depthEdge, (tap.w - depth).abs());
        normalEdge = math.max(
          normalEdge,
          1.0 - decodeSurfaceNormal(tap.x, tap.y).dot(normal),
        );
      }
      final depthHit = depthEdge >= math.max(params.z, 1e-4) ? 1.0 : 0.0;
      final normalHit = normalEdge >= math.max(params.w, 1e-4) ? 1.0 : 0.0;
      final edge = math.max(depthHit, normalHit);
      shaded = Vector3(
        scene.x * (1.0 - edge),
        scene.y * (1.0 - edge),
        scene.z * (1.0 - edge),
      );
    } else if (mode == 4) {
      Vector3 at(double du, double dv) {
        final tap = surfaceTexture.sample(v[0] + du, v[1] + dv);
        return decodeSurfaceNormal(tap.x, tap.y);
      }

      final right = at(screen.x, 0.0);
      final left = at(-screen.x, 0.0);
      final down = at(0.0, screen.y);
      final up = at(0.0, -screen.y);
      final curvature =
          ((right.x - left.x) + (down.y - up.y)) * math.max(params.z, 0.0);
      final cavity = (-curvature).clamp(0.0, 1.0) * params.w.clamp(0.0, 1.0);
      final ridge = curvature.clamp(0.0, 1.0);
      final value = (0.5 + ridge * 0.5 - cavity).clamp(0.0, 1.0);
      shaded = Vector3(value, value, value);
    }

    return Vector4(
      scene.x + (shaded.x - scene.x) * amount,
      scene.y + (shaded.y - scene.y) * amount,
      scene.z + (shaded.z - scene.z) * amount,
      scene.w,
    );
  }
}

/// Where a point lands in the screen's textures.
final class _ScreenUv {
  const _ScreenUv(this.u, this.v);

  /// Across, in UV, 0 to 1.
  final double u;

  /// Down, in UV, 0 to 1.
  final double v;
}
