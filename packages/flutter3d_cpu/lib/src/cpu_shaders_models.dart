// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The subsurface, cloth and hair models — D49: `lighting/subsurface.frag`,
/// `lighting/cloth.frag` and `lighting/hair.frag`, each answering a light
/// from both sides through `accumulateLightsBothSides`, as
/// `lib/lit_models.glsl` has them; and D50's terrain layers and grass
/// stage, its two vertex stages with it.
///
/// Each model's numbers come in a block of its own, the model's slot table
/// (D21): the renderer binds every member, at its default where the
/// material sets none. The defaults below are those same defaults, for a
/// stage a test binds by hand.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_shaders/flutter3d_shaders.dart' show dielectricF0;
import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_color.dart';
import 'cpu_shaders_layout.dart';
import 'cpu_shaders_lighting.dart';
import 'cpu_shaders_ltc.dart';
import 'cpu_shaders_mesh_vertex.dart';
import 'cpu_shaders_surface.dart';

const double _pi = math.pi;

/// `kLmMinRoughness`.
const double _minRoughness = 0.045;

/// [member] of [block] as three floats, or [fallback].
Vector3 _vec3(ShaderBindings b, String block, String member, Vector3 fallback) {
  final data = b.read(block, member);
  if (data == null || data.length < 3) return fallback;
  return Vector3(data[0], data[1], data[2]);
}

/// [member] of [block] as one float, or [fallback].
double _float(ShaderBindings b, String block, String member, double fallback) {
  final data = b.read(block, member);
  if (data == null || data.isEmpty) return fallback;
  return data[0];
}

/// `LmGgx`.
double _ggx(double nDotH, double alpha) {
  final a = nDotH * alpha;
  final k = alpha / math.max(1.0 - nDotH * nDotH + a * a, 1e-7);
  return k * k / _pi;
}

/// `LmSmith`.
double _smith(double nDotV, double nDotL, double alpha) {
  final a2 = alpha * alpha;
  final lambdaV = nDotL * math.sqrt(nDotV * nDotV * (1.0 - a2) + a2);
  final lambdaL = nDotV * math.sqrt(nDotL * nDotL * (1.0 - a2) + a2);
  return 0.5 / math.max(lambdaV + lambdaL, 1e-5);
}

/// `LmSchlick`.
Vector3 _schlick(Vector3 f0, double vDotH) {
  final f = math.pow(1.0 - vDotH, 5.0).toDouble();
  return Vector3(
    f0.x + (1.0 - f0.x) * f,
    f0.y + (1.0 - f0.y) * f,
    f0.z + (1.0 - f0.z) * f,
  );
}

/// `LmCharlie`.
double _charlie(double roughness, double nDotH) {
  final invAlpha = 1.0 / (roughness * roughness);
  final sin2h = math.max(1.0 - nDotH * nDotH, 0.0078125);
  return (2.0 + invAlpha) *
      math.pow(sin2h, invAlpha * 0.5).toDouble() /
      (2.0 * _pi);
}

/// `LmNeubelt`.
double _neubelt(double nDotV, double nDotL) =>
    1.0 / math.max(4.0 * (nDotL + nDotV - nDotL * nDotV), 1e-4);

/// `reflect(-v, n)`.
Vector3 _reflect(Vector3 view, Vector3 n) => n * (2.0 * n.dot(view)) - view;

/// The environment the models are lit by: `LmLevels`, `LmIrradiance`,
/// `LmPrefiltered` and `LmSpecularAmbient`, read once per fragment.
final class _Environment {
  _Environment(this.b)
    : levels = b.vec4('FragInfo', 'frame_params', Vector4.zero()).w,
      strength = b.vec4('FragInfo', 'material', Vector4.zero()).z,
      cube = b.textures['environment_texture'];

  final ShaderBindings b;

  /// The cube's mip count.
  final double levels;

  /// The environment's share, a factor.
  final double strength;
  final BoundTexture? cube;

  bool get present => levels > 0.0 && cube != null;

  /// `LmIrradiance`.
  Vector3 irradiance(Surface s, Vector3 direction) {
    final cube = this.cube;
    if (!present || cube == null) return s.ambient.clone();
    final texel = cube.sampleCube(
      direction.x,
      direction.y,
      direction.z,
      levels,
    );
    return Vector3(texel.x, texel.y, texel.z)..scale(strength);
  }

  /// `LmPrefiltered`.
  Vector3 prefiltered(Vector3 direction, double roughness) {
    final cube = this.cube;
    if (!present || cube == null) return Vector3.zero();
    final texel = cube.sampleCube(
      direction.x,
      direction.y,
      direction.z,
      roughness.clamp(0.0, 1.0) * levels,
    );
    return Vector3(texel.x, texel.y, texel.z)..scale(strength);
  }

  /// `LmSpecularAmbient`.
  Vector3 specular(Surface s, Vector3 f0, double roughness) {
    final ab = envBrdf(b.textures['ltc_texture'], roughness, s.nDotV);
    final seen = prefiltered(_reflect(s.view, s.normal), roughness);
    return Vector3(
      seen.x * (f0.x * ab.scale + ab.bias),
      seen.y * (f0.y * ab.scale + ab.bias),
      seen.z * (f0.z * ab.scale + ab.bias),
    );
  }
}

/// `writeDebugView`, then `writeLit` with the surface's own roughness: the
/// end of every stage in this file.
Vector4 _finish(
  FragmentContext c,
  Float32List v,
  ShaderBindings b,
  Surface s,
  Vector3 lit,
) =>
    writeDebugView(c, v, b, s, lit) ??
    writeLit(
      c,
      v,
      b,
      color: lit,
      alpha: s.alpha,
      normal: s.normal,
      roughness: s.roughness,
    );

/// `lighting/cloth.frag`: a Charlie sheen over a Lambert base, wrapping
/// round the terminator in the subsurface colour when there is one.
final class ClothShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `Cloth`.
  const ClothShader();

  /// The model's block, as the slot table names it.
  static const String block = 'ClothInfo';

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final s = readSurface(v, b, c);
    if (s == null) return null;
    applyCommonMaps(s, v, b, c);
    applyMetallicRoughnessMap(s, v, b, c);
    final sheenTint = _vec3(b, block, 'sheenColor', Vector3.all(1.0));
    final fromAlbedo = _float(b, block, 'sheenFromAlbedo', 1.0).clamp(0.0, 1.0);
    final subsurface = _vec3(b, block, 'subsurfaceColor', Vector3.zero());
    final wraps = subsurface.x + subsurface.y + subsurface.z > 0.0;
    final sheenRoughness = s.roughness.clamp(0.07, 1.0);
    double follow(double albedo) =>
        1.0 + (math.sqrt(math.max(albedo, 0.0)) - 1.0) * fromAlbedo;
    final sheen = Vector3(
      sheenTint.x * follow(s.albedo.x),
      sheenTint.y * follow(s.albedo.y),
      sheenTint.z * follow(s.albedo.z),
    );
    final specularStrength = b.vec4('FragInfo', 'material', Vector4.zero()).w;

    final direct = accumulateLightsBothSides(
      s,
      b,
      c,
      shade: (s, light) {
        final BothSidesLight(:front, :cosine, :visibility) = light;
        final nDotL = math.max(cosine, 0.0);
        final wrapped = wraps ? math.max((cosine + 0.5) / 2.25, 0.0) : nDotL;
        final diffuse = s.albedo * wrapped;
        if (wraps) {
          diffuse.multiply(
            Vector3(
              (subsurface.x + nDotL).clamp(0.0, 1.0),
              (subsurface.y + nDotL).clamp(0.0, 1.0),
              (subsurface.z + nDotL).clamp(0.0, 1.0),
            ),
          );
        }
        if (front == null) return diffuse..scale(visibility);
        final facing = s.normal.dot(front.direction).clamp(0.0, 1.0);
        final lobe =
            _charlie(sheenRoughness, front.nDotH) *
            _neubelt(s.nDotV, facing) *
            specularStrength *
            front.nDotL *
            _pi;
        return (diffuse + sheen * lobe)..scale(visibility);
      },
    ).scaled(directOcclusionOf(s, b));

    final environment = _Environment(b);
    final indirectOcclusion = indirectOcclusionOf(s, b);
    final ambient =
        (s.albedo.clone()..multiply(environment.irradiance(s, s.normal)))
          ..scale(indirectOcclusion);
    final table = b.textures['ltc_texture'];
    final sheenAlbedoAtView = table == null
        ? 0.0
        : sheenAlbedo(table, sheenRoughness, s.nDotV);
    final incoming = environment.present
        ? environment.prefiltered(_reflect(s.view, s.normal), sheenRoughness)
        : s.ambient.clone();
    ambient
      ..add(
        (sheen.clone()..multiply(incoming))
          ..scale(sheenAlbedoAtView * specularStrength * indirectOcclusion),
      )
      ..add(
        (s.albedo.clone()..multiply(sampleLightmap(v, b, c)))
          ..scale(indirectOcclusion),
      );
    return _finish(c, v, b, s, direct + ambient + s.emissive);
  }
}

/// `lighting/subsurface.frag`: the metal-rough lobes in front, and the light
/// scattered back and carried through under them.
final class SubsurfaceShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `Subsurface`.
  const SubsurfaceShader();

  /// The model's block, as the slot table names it.
  static const String block = 'SubsurfaceInfo';

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final s = readSurface(v, b, c);
    if (s == null) return null;
    applyCommonMaps(s, v, b, c);
    applyMetallicRoughnessMap(s, v, b, c);
    final colour = _vec3(b, block, 'subsurfaceColor', Vector3.all(1.0));
    final power = math.max(_float(b, block, 'scatterPower', 12.234), 0.0);
    final map = b.textures['material_thickness'];
    final mapped = map == null ? 1.0 : map.sample(v[kVUv], v[kVUv + 1]).x;
    final thickness = (_float(b, block, 'thickness', 0.5) * mapped).clamp(
      0.0,
      1.0,
    );
    final metallic = s.metallic.clamp(0.0, 1.0);
    final diffuseColour = s.albedo * (1.0 - metallic);
    final dielectric = Vector3.all(dielectricF0);
    final f0 = dielectric + (s.albedo - dielectric) * metallic;
    final specularStrength = b.vec4('FragInfo', 'material', Vector4.zero()).w;

    final direct = accumulateLightsBothSides(
      s,
      b,
      c,
      shade: (s, light) {
        final BothSidesLight(:front, :cosine, :toLight, :visibility) = light;
        var colourOut = Vector3.zero();
        if (front != null) {
          final lobe = math.max(s.roughness, _minRoughness);
          final alpha = lobe * lobe;
          final f = _schlick(f0, front.vDotH);
          final specular =
              f *
              (_ggx(front.nDotH, alpha) *
                  _smith(s.nDotV, front.nDotL, alpha) *
                  specularStrength);
          colourOut =
              (Vector3(
                      diffuseColour.x * (1.0 - f.x) / _pi,
                      diffuseColour.y * (1.0 - f.y) / _pi,
                      diffuseColour.z * (1.0 - f.z) / _pi,
                    ) +
                    specular)
                ..scale(_pi * front.nDotL);
        }
        final through = s.view.dot(-toLight).clamp(0.0, 1.0);
        final forward = math.pow(2.0, through * power - power).toDouble();
        final backward =
            (cosine * thickness + (1.0 - thickness)).clamp(0.0, 1.0) * 0.5;
        final scattered =
            (backward + (1.0 - backward) * forward) * (1.0 - thickness);
        // Shadowed only as far as the material is thick — the GLSL's
        // reason.
        return colourOut.scaled(visibility) +
            (colour.clone()..multiply(diffuseColour)).scaled(
              scattered * (visibility + (1.0 - visibility) * (1.0 - thickness)),
            );
      },
    ).scaled(directOcclusionOf(s, b));

    final environment = _Environment(b);
    final indirectOcclusion = indirectOcclusionOf(s, b);
    final ambient =
        ((diffuseColour.clone()
                ..multiply(environment.irradiance(s, s.normal))) +
              environment.specular(s, f0, s.roughness))
          ..scale(indirectOcclusion);
    final behind =
        environment.irradiance(s, -s.normal) +
        (environment.present
            ? environment.prefiltered(-s.view, s.roughness)
            : s.ambient.clone());
    ambient
      ..add(
        (colour.clone()
            ..multiply(diffuseColour)
            ..multiply(behind))
          ..scale(0.5 * (1.0 - thickness) * indirectOcclusion),
      )
      ..add(
        (diffuseColour.clone()..multiply(sampleLightmap(v, b, c)))
          ..scale(indirectOcclusion),
      );
    return _finish(c, v, b, s, direct + ambient + s.emissive);
  }
}

/// `LmStrand`: the direction a strand runs in along the surface.
Vector3 strandDirection(Surface s, Float32List v, {required bool bitangent}) {
  final raw = Vector3(v[kVTangent], v[kVTangent + 1], v[kVTangent + 2]);
  var t = raw - s.normal * s.normal.dot(raw);
  if (bitangent && t.length2 > 1e-12) {
    t = s.normal.cross(t.normalized()) * (v[kVTangent + 3] < 0.0 ? -1.0 : 1.0);
  }
  if (t.length2 <= 1e-12) {
    final up = s.normal.y.abs() < 0.999
        ? Vector3(0.0, 1.0, 0.0)
        : Vector3(1.0, 0.0, 0.0);
    t = up.cross(s.normal);
  }
  return t.normalized();
}

/// `lighting/hair.frag`: Kajiya and Kay's strands with Scheuermann's two
/// shifted highlights, a wrapped diffuse and the light shining through.
final class HairShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `Hair`.
  const HairShader();

  /// The model's block, as the slot table names it.
  static const String block = 'HairInfo';

  /// `StrandHighlight`.
  static double highlight(Vector3 t, Vector3 v, Vector3 l, double exponent) {
    final h = (l + v)..normalize();
    final tDotH = t.dot(h);
    final sinTh = math.sqrt(math.max(1.0 - tDotH * tDotH, 0.0));
    final x = (tDotH + 1.0).clamp(0.0, 1.0);
    final ramp = x * x * (3.0 - 2.0 * x);
    return ramp * math.pow(sinTh, exponent).toDouble();
  }

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final s = readSurface(v, b, c);
    if (s == null) return null;
    applyCommonMaps(s, v, b, c);
    applyMetallicRoughnessMap(s, v, b, c);
    final primaryTint = _vec3(b, block, 'primaryTint', Vector3.all(1.0));
    final primaryShift = _float(b, block, 'primaryShift', 0.05);
    final secondaryTint = _vec3(b, block, 'secondaryTint', Vector3.all(1.0));
    final secondaryShift = _float(b, block, 'secondaryShift', -0.1);
    final transmission = _float(b, block, 'transmission', 0.5);
    final strand = strandDirection(
      s,
      v,
      bitangent: _float(b, block, 'alongBitangent', 0.0) > 0.5,
    );
    final alpha = math.max(s.roughness * s.roughness, 1e-3);
    final exponent = (2.0 / (alpha * alpha) - 2.0).clamp(4.0, 512.0);
    final specularStrength = b.vec4('FragInfo', 'material', Vector4.zero()).w;
    final t1 = (strand + s.normal * primaryShift)..normalize();
    final t2 = (strand + s.normal * secondaryShift)..normalize();

    final direct = accumulateLightsBothSides(
      s,
      b,
      c,
      shade: (s, light) {
        final BothSidesLight(:cosine, :toLight, :visibility) = light;
        final wrapped = (cosine * 0.75 + 0.25).clamp(0.0, 1.0);
        final colour = s.albedo * wrapped;
        final highlights =
            primaryTint * highlight(t1, s.view, toLight, exponent) +
            (secondaryTint.clone()..multiply(s.albedo)) *
                highlight(t2, s.view, toLight, exponent * 0.25);
        colour.add(highlights..scale(0.5 * wrapped * specularStrength));
        final through = s.view.dot(-toLight).clamp(0.0, 1.0);
        colour.add(
          s.albedo * (transmission * math.pow(through, 8.0).toDouble()),
        );
        return colour..scale(visibility);
      },
    ).scaled(directOcclusionOf(s, b));

    final environment = _Environment(b);
    final indirectOcclusion = indirectOcclusionOf(s, b);
    final ambient =
        ((s.albedo.clone()..multiply(environment.irradiance(s, s.normal))) +
              (primaryTint.clone()..multiply(
                    environment.specular(s, Vector3.all(0.046), s.roughness),
                  ))
                  .scaled(specularStrength))
          ..scale(indirectOcclusion)
          ..add(
            (s.albedo.clone()..multiply(sampleLightmap(v, b, c)))
              ..scale(indirectOcclusion),
          );
    return _finish(c, v, b, s, direct + ambient + s.emissive);
  }
}

/// `TerrainBand`: one inside [lo] to [hi], nought outside, each edge
/// softened over [soft] either side.
double _band(double x, double lo, double hi, double soft) {
  double smooth(double e0, double e1, double v) {
    final t = ((v - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  final s = math.max(soft, 1e-4);
  return smooth(lo - s, lo + s, x) * (1.0 - smooth(hi - s, hi + s, x));
}

/// `lighting/terrain_layers.frag`, D50: four layers over a two-by-two
/// atlas, laid by height, slope and a painted mask, lit as metal-rough from
/// the front alone.
final class TerrainLayersShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `TerrainLayers`.
  const TerrainLayersShader();

  /// The model's block, as the slot table names it.
  static const String block = 'TerrainLayersInfo';

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final s = readSurface(v, b, c);
    if (s == null) return null;
    final slope = 1.0 - s.normal.y.clamp(0.0, 1.0);
    final height = v[kVWorld + 1] + _float(b, block, 'heightOffset', 0.0);
    final atlasSettings = b.vec4(block, 'atlas', Vector4(4.0, 512.0, 0, 0));
    final tile = math.max(atlasSettings.x, 1e-4);
    final gu = v[kVWorld] / tile;
    final gv = v[kVWorld + 2] / tile;
    final ddx = c.ddx;
    final ddy = c.ddy;
    // How far the ground coordinate moves across a pixel, in tiles: the
    // GLSL's `dFdx` of the same coordinate.
    final footprint = ddx == null || ddy == null
        ? 0.0
        : math.max(
                math.sqrt(
                  ddx[kVWorld] * ddx[kVWorld] +
                      ddx[kVWorld + 2] * ddx[kVWorld + 2],
                ),
                math.sqrt(
                  ddy[kVWorld] * ddy[kVWorld] +
                      ddy[kVWorld + 2] * ddy[kVWorld + 2],
                ),
              ) /
              tile;
    final lod = math.max(
      math.log(math.max(footprint * atlasSettings.y, 1e-6)) / math.ln2,
      0.0,
    );
    final atlas = b.textures['material_layers'];
    final maskTexture = b.textures['material_layer_mask'];
    final mask = maskTexture == null
        ? Vector4.all(1.0)
        : maskTexture.sample(v[kVUv], v[kVUv + 1]);

    Vector3 tileTexel(int index) {
      if (atlas == null) return Vector3.all(1.0);
      final cornerU = (index % 2) * 0.5;
      final cornerV = (index ~/ 2) * 0.5;
      final inset =
          0.5 * math.pow(2.0, lod) / math.max(atlasSettings.y * 2.0, 1.0);
      double inTile(double g) =>
          ((g - g.floorToDouble()) * 0.5).clamp(inset, 0.5 - inset);
      final texel = atlas.sample(
        cornerU + inTile(gu),
        cornerV + inTile(gv),
        du: footprint * 0.5,
        dv: footprint * 0.5,
      );
      return Vector3(texel.x, texel.y, texel.z);
    }

    applyCommonMaps(s, v, b, c);
    applyMetallicRoughnessMap(s, v, b, c);

    final soften = b.vec4(block, 'soften', Vector4(2.0, 0.08, 0.0, 0.0));
    final layer0 = b.vec4(block, 'layer0', Vector4(0.32, 0.45, 0.18, 0.9));
    var albedo = Vector3(layer0.x, layer0.y, layer0.z)..multiply(tileTexel(0));
    var roughness = layer0.w;
    const fallbackTints = <(double, double, double, double)>[
      (0.45, 0.42, 0.38, 0.75),
      (0.95, 0.95, 0.97, 0.5),
      (0.76, 0.7, 0.5, 0.9),
    ];
    const fallbackRules = <(double, double, double, double)>[
      (-1.0e6, 1.0e6, 0.45, 1.0),
      (60.0, 1.0e6, 0.0, 0.5),
      (1.0e6, 1.0e6, 0.0, 1.0),
    ];
    final masks = <double>[mask.x, mask.y, mask.z];
    final strength = soften.z.clamp(0.0, 1.0);
    for (var i = 0; i < 3; i++) {
      final (tr, tg, tb, ta) = fallbackTints[i];
      final (r0, r1, r2, r3) = fallbackRules[i];
      final tint = b.vec4(block, 'layer${i + 1}', Vector4(tr, tg, tb, ta));
      final rule = b.vec4(block, 'rule${i + 1}', Vector4(r0, r1, r2, r3));
      final ruled =
          _band(height, rule.x, rule.y, soften.x) *
          _band(slope, rule.z, rule.w, soften.y);
      final weight = (ruled + (masks[i] - ruled) * strength).clamp(0.0, 1.0);
      final layer = Vector3(tint.x, tint.y, tint.z)..multiply(tileTexel(i + 1));
      albedo = albedo + (layer - albedo) * weight;
      roughness = roughness + (tint.w - roughness) * weight;
    }
    s.albedo.multiply(albedo);
    s.roughness = roughness.clamp(0.0, 1.0);
    final metallic = s.metallic.clamp(0.0, 1.0);
    final dielectric = Vector3.all(dielectricF0);
    final f0 = dielectric + (s.albedo - dielectric) * metallic;
    final diffuseColour = s.albedo * (1.0 - metallic);
    final specularStrength = b.vec4('FragInfo', 'material', Vector4.zero()).w;

    final direct = accumulateLights(
      s,
      b,
      c,
      shadowed: true,
      shade: (s, light) {
        final lobe = math.max(s.roughness, _minRoughness);
        final alpha = lobe * lobe;
        final f = _schlick(f0, light.vDotH);
        final specular =
            f *
            (_ggx(light.nDotH, alpha) *
                _smith(s.nDotV, light.nDotL, alpha) *
                specularStrength);
        return (Vector3(
                diffuseColour.x * (1.0 - f.x) / _pi,
                diffuseColour.y * (1.0 - f.y) / _pi,
                diffuseColour.z * (1.0 - f.z) / _pi,
              ) +
              specular)
          ..scale(_pi);
      },
    ).scaled(directOcclusionOf(s, b));

    final environment = _Environment(b);
    final indirectOcclusion = indirectOcclusionOf(s, b);
    final ambient =
        ((diffuseColour.clone()
                ..multiply(environment.irradiance(s, s.normal))) +
              environment.specular(s, f0, s.roughness))
          ..scale(indirectOcclusion)
          ..add(
            (diffuseColour.clone()..multiply(sampleLightmap(v, b, c)))
              ..scale(indirectOcclusion),
          );
    return _finish(c, v, b, s, direct + ambient + s.emissive);
  }
}

/// `lighting/grass.frag`, D50: a thin blade lit on its side towards the
/// light and through it from behind, coloured from root to tip.
final class GrassShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `Grass`.
  const GrassShader();

  /// The stage's block, as the slot table names it.
  static const String block = 'GrassInfo';

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final s = readSurface(v, b, c);
    if (s == null) return null;
    applyCommonMaps(s, v, b, c);
    applyMetallicRoughnessMap(s, v, b, c);
    final root = _vec3(b, block, 'rootColor', Vector3(0.45, 0.55, 0.35));
    final tip = _vec3(b, block, 'tipColor', Vector3.all(1.0));
    final translucency = _float(b, block, 'translucency', 0.6).clamp(0.0, 1.0);
    final along = v[kVUv + 1].clamp(0.0, 1.0);
    s.albedo.multiply(root + (tip - root) * along);
    final specularStrength = b.vec4('FragInfo', 'material', Vector4.zero()).w;

    final direct = accumulateLightsBothSides(
      s,
      b,
      c,
      shade: (s, light) {
        final BothSidesLight(:front, :cosine, :toLight, :visibility) = light;
        var colour = Vector3.zero();
        if (front != null) {
          final lobe = math.max(s.roughness, _minRoughness);
          final alpha = lobe * lobe;
          final f = _schlick(Vector3.all(dielectricF0), front.vDotH);
          final specular =
              f *
              (_ggx(front.nDotH, alpha) *
                  _smith(s.nDotV, front.nDotL, alpha) *
                  specularStrength);
          colour =
              (Vector3(
                      s.albedo.x * (1.0 - f.x) / _pi,
                      s.albedo.y * (1.0 - f.y) / _pi,
                      s.albedo.z * (1.0 - f.z) / _pi,
                    ) +
                    specular)
                ..scale(_pi * front.nDotL * visibility);
        }
        final through = s.view.dot(-toLight).clamp(0.0, 1.0);
        final behind = math.max(-cosine, 0.0) * (0.5 + 0.5 * through * through);
        return colour +
            (s.albedo.clone()..multiply(s.albedo)).scaled(
              translucency * behind * (visibility + (1.0 - visibility) * 0.5),
            );
      },
    ).scaled(directOcclusionOf(s, b));

    final environment = _Environment(b);
    final indirectOcclusion = indirectOcclusionOf(s, b);
    final ambient =
        (s.albedo.clone()..multiply(
            environment.irradiance(s, s.normal) +
                (s.albedo.clone()
                      ..multiply(environment.irradiance(s, -s.normal)))
                    .scaled(0.5 * translucency),
          ))
          ..scale(indirectOcclusion)
          ..add(
            (s.albedo.clone()..multiply(sampleLightmap(v, b, c)))
              ..scale(indirectOcclusion),
          );
    return _finish(c, v, b, s, direct + ambient + s.emissive);
  }
}

/// `GrassHash`.
double _grassHash(Vector3 root) {
  double mod(double x) => x - 1024.0 * (x / 1024.0).floorToDouble();
  final value =
      math.sin(mod(root.x) * 12.9898 + mod(root.z) * 78.233) * 43758.5453;
  return value - value.floorToDouble();
}

/// `GrassMove` from `lib/grass_wind.glsl`: [world] bent by the wind and
/// shrunk with distance, [foot] the point under it at the root, [along]
/// how far up the blade it is, [blade] the blade's root, [thins] whether
/// that root is the blade's alone.
Vector3 grassMove(
  ShaderBindings b,
  Vector3 world,
  Vector3 foot,
  double along,
  Vector3 blade, {
  required bool thins,
}) {
  const block = GrassShader.block;
  final wind = b.vec4(block, 'wind', Vector4(1.0, 0.0, 0.15, 1.5));
  final gust = b.vec4(block, 'gust', Vector4(0.35, 0.5, 12.0, 0.0));
  final lod = b.vec4(block, 'lod', Vector4.zero());
  final time = _float(b, block, 'time', 0.0);
  final eye = _vec3(b, block, 'eye', Vector3.zero());
  final bladeHeight = _float(b, block, 'bladeHeight', 1.0);
  final aimLength = math.sqrt(wind.x * wind.x + wind.y * wind.y);
  final dx = aimLength > 1e-6 ? wind.x / aimLength : 1.0;
  final dz = aimLength > 1e-6 ? wind.y / aimLength : 0.0;
  final travel = blade.x * dx + blade.z * dz;
  final phase = travel * gust.x - time * wind.w;
  final field =
      0.5 +
      0.5 * math.sin(travel / math.max(gust.z, 1e-3) - time * wind.w * 0.25);
  final push = wind.z * (0.5 + 0.5 * math.sin(phase) + gust.y * field);
  final bend = along * along;
  final moved = Vector3(
    world.x + dx * push * bend,
    world.y - 0.5 * push * push * bend / math.max(bladeHeight, 1e-3),
    world.z + dz * push * bend,
  );
  var scale = 1.0;
  if (lod.y > lod.x) {
    double smooth(double e0, double e1, double x) {
      final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
      return t * t * (3.0 - 2.0 * t);
    }

    final left = 1.0 - smooth(lod.x, lod.y, (blade - eye).length);
    final kept = thins ? (_grassHash(blade) < left ? 1.0 : 0.0) : 1.0;
    scale = kept * (left * 2.0).clamp(0.0, 1.0);
  }
  return foot + (moved - foot) * scale;
}

/// Writes [moved] as the world position and answers the clip position
/// through `MaterialVertexInfo.view_projection`.
Vector4 _grassClip(ShaderBindings b, Vector3 moved, Float32List out) {
  out[kVWorld] = moved.x;
  out[kVWorld + 1] = moved.y;
  out[kVWorld + 2] = moved.z;
  return b.mat4('MaterialVertexInfo', 'view_projection') *
      Vector4(moved.x, moved.y, moved.z, 1.0);
}

/// `grass.vert`, D50: the mesh stage's outputs with each vertex bent by the
/// wind. The height up the blade and the foot are read from the vertex as
/// stored, before any morph, since a blade has no targets.
final class GrassVertexShader extends CpuVertexShaderByIndex {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `GrassVertex`.
  const GrassVertexShader();

  static const MeshVertexShader _plain = MeshVertexShader();

  @override
  int get varyingCount => kMeshVaryings;

  @override
  Vector4 run(Float32List a, ShaderBindings bindings, Float32List out) =>
      runAt(-1, 0, a, bindings, out);

  @override
  Vector4 runAt(
    int vertexIndex,
    int instanceIndex,
    Float32List a,
    ShaderBindings bindings,
    Float32List out,
  ) {
    _plain.runAt(vertexIndex, instanceIndex, a, bindings, out);
    final model = bindings.mat4('FrameInfo', 'model');
    final world = Vector3(out[kVWorld], out[kVWorld + 1], out[kVWorld + 2]);
    final foot = model.transformed3(
      Vector3(a[kPosition], 0.0, a[kPosition + 2]),
    );
    final along =
        (a[kPosition + 1] /
                math.max(
                  _float(bindings, GrassShader.block, 'bladeHeight', 1.0),
                  1e-3,
                ))
            .clamp(0.0, 1.0);
    final moved = grassMove(bindings, world, foot, along, foot, thins: false);
    return _grassClip(bindings, moved, out);
  }
}

/// `grass_instanced.vert`, D50: the instanced mesh stage's outputs with each
/// vertex bent by the wind, and each blade — its instance — thinned out and
/// shrunk with distance.
final class GrassInstancedVertexShader extends CpuVertexShaderByIndex {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `GrassVertexInstanced`.
  const GrassInstancedVertexShader();

  static const MeshInstancedVertexShader _plain = MeshInstancedVertexShader();

  // Slot 1's rows, after slot 0's sixteen floats — `MeshInstancedVertexShader`.
  static const int _row0 = 16;
  static const int _row1 = 20;
  static const int _row2 = 24;

  @override
  int get varyingCount => kMeshVaryings;

  @override
  Vector4 run(Float32List a, ShaderBindings bindings, Float32List out) =>
      runAt(-1, 0, a, bindings, out);

  @override
  Vector4 runAt(
    int vertexIndex,
    int instanceIndex,
    Float32List a,
    ShaderBindings bindings,
    Float32List out,
  ) {
    _plain.runAt(vertexIndex, instanceIndex, a, bindings, out);
    final model = bindings.mat4('FrameInfo', 'model');
    final instance = Matrix4(
      a[_row0],
      a[_row1],
      a[_row2],
      0.0,
      a[_row0 + 1],
      a[_row1 + 1],
      a[_row2 + 1],
      0.0,
      a[_row0 + 2],
      a[_row1 + 2],
      a[_row2 + 2],
      0.0,
      a[_row0 + 3],
      a[_row1 + 3],
      a[_row2 + 3],
      1.0,
    );
    final placed = model.multiplied(instance);
    final world = Vector3(out[kVWorld], out[kVWorld + 1], out[kVWorld + 2]);
    final foot = placed.transformed3(
      Vector3(a[kPosition], 0.0, a[kPosition + 2]),
    );
    final blade = placed.transformed3(Vector3.zero());
    final along =
        (a[kPosition + 1] /
                math.max(
                  _float(bindings, GrassShader.block, 'bladeHeight', 1.0),
                  1e-3,
                ))
            .clamp(0.0, 1.0);
    final moved = grassMove(bindings, world, foot, along, blade, thins: true);
    return _grassClip(bindings, moved, out);
  }
}
