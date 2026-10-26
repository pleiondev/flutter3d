/// The debug-only stages: line overlays and the world-normal view.
library;

import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'cpu_shaders_clip.dart';
import 'cpu_shaders_color.dart';
import 'cpu_shaders_layout.dart';
import 'cpu_shaders_surface.dart' show uvFootprint;

/// `debug_line.vert`: position and colour, through one matrix.
final class DebugLineVertexShader extends CpuVertexShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `DebugLineVertex`.
  const DebugLineVertexShader();

  @override
  int get varyingCount => 4;

  @override
  Vector4 run(Float32List a, ShaderBindings bindings, Float32List out) {
    for (var i = 0; i < 4; i++) {
      out[i] = a[3 + i];
    }
    return bindings.mat4('LineInfo', 'view_projection') *
        Vector4(a[0], a[1], a[2], 1.0);
  }
}

/// `debug_line.frag`: the colour, unchanged.
final class DebugLineShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `DebugLine`.
  const DebugLineShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) =>
      Vector4(v[0], v[1], v[2], v[3]);
}

/// `object_id.frag`: the id the renderer handed this draw, as three bytes.
///
/// One attachment: the picking target has no surface buffer beside it, so
/// nothing is written to the context's second output, the way the shadow
/// stages leave it.
///
/// A masked material's hole is a hole here too: the alpha is the one
/// [readSurface] computes — texel, tint, vertex colour — held against the
/// cutoff in `IdInfo.mask.x`, and a fragment under it is discarded before the
/// id is written, so a click through the hole answers with what is behind it.
///
/// An instanced batch whose copies are numbered (`IdInfo.mask.z` one) writes
/// its first id plus the instance's index, read from the `v_instance`
/// varying, as the GLSL stage does.
final class ObjectIdShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `ObjectId`.
  const ObjectIdShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    // A tap through a section cut finds what the cut opened.
    if (clippedAway(v, b)) return null;
    final mask = b.vec4('IdInfo', 'mask', Vector4(-1.0, 1.0, 0.0, 0.0));
    if (mask.x >= 0.0) {
      final uv = uvFootprint(c);
      final texture = b.textures['base_color_texture'];
      final texel = texture == null
          ? 1.0
          : texture.sample(v[kVUv], v[kVUv + 1], du: uv.du, dv: uv.dv).w;
      if (texel * mask.y * v[kVColour + 3] < mask.x) return null;
    }
    final id = b.vec4('IdInfo', 'id', Vector4.zero());
    if (mask.z < 0.5) return Vector4(id.x, id.y, id.z, 1.0);
    // A batch whose copies are numbered: the instance's index, which the
    // renderer put in the record's own four numbers for this pass, added to
    // the batch's first id — revision 2 of `f3d.object_ids`.
    final first =
        (id.x * 255.0).round() |
        ((id.y * 255.0).round() << 8) |
        ((id.z * 255.0).round() << 16);
    final numbered = first + v[kVInstance].round();
    return Vector4(
      (numbered & 0xFF) / 255.0,
      ((numbered >> 8) & 0xFF) / 255.0,
      ((numbered >> 16) & 0xFF) / 255.0,
      1.0,
    );
  }
}

/// `object_id_depth.frag`: [ObjectIdShader]'s id, and in the second
/// attachment how far along the view axis the surface is, as the four bytes
/// `EncodePickDepth` in `lib/object_id.glsl` writes — since 1.0.0-rc.3.
///
/// The same fragments are discarded as for the id alone: the depth is
/// written only where the id is.
final class ObjectIdDepthShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `ObjectIdDepth`.
  const ObjectIdDepthShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final id = const ObjectIdShader().run(v, b, c);
    if (id == null) return null;
    final eye = b.vec4('PickDepthInfo', 'eye', Vector4.zero());
    final forward = b.vec4('PickDepthInfo', 'forward', Vector4.zero());
    c.surface = _encodePickDepth(
      (v[kVWorld] - eye.x) * forward.x +
          (v[kVWorld + 1] - eye.y) * forward.y +
          (v[kVWorld + 2] - eye.z) * forward.z,
    );
    return id;
  }
}

/// `EncodePickDepth` from `lib/object_id.glsl`: [depth] as the four bytes
/// of an RGBA8 texel, each as a fraction of 255 — the mantissa's 23 bits low
/// byte first in red, green and blue, the exponent biased by 127 in alpha —
/// or nought in all four for a depth that is not above nought.
///
/// Rounded to float32 first, as the GPU's highp float holds it, so the
/// bytes are the ones a GPU writes for the same number.
Vector4 _encodePickDepth(double depth) {
  if (!(depth > 0.0)) return Vector4.zero();
  final bits = (ByteData(4)..setFloat32(0, depth)).getUint32(0);
  final exponent = ((bits >> 23) & 0xFF).clamp(1, 254);
  final mantissa = bits & 0x7FFFFF;
  return Vector4(
    (mantissa & 0xFF) / 255.0,
    ((mantissa >> 8) & 0xFF) / 255.0,
    (mantissa >> 16) / 255.0,
    exponent / 255.0,
  );
}

/// `normals.frag`: the world normal as colour.
///
/// A debug view, and the fastest way to tell a geometry bug from a lighting
/// one: hard edges show as flat blocks, smooth ones as gradients, and inverted
/// winding as the complement of the expected colour.
///
/// Written through the display-colour path — the value is not a light quantity,
/// so it is converted to linear here and the composite's encode hands the
/// original back, provided tone mapping and exposure are off.
final class NormalsShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `Normals`.
  const NormalsShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final n = Vector3(v[kVNormal], v[kVNormal + 1], v[kVNormal + 2])
      ..normalize();
    final display = Vector3(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5);
    // The surface buffer gets the normal turned to face the eye, as
    // `WriteSurfaceGeometry` writes it; the colour stays the raw attribute.
    writeSurface(c, v, b, c.frontFacing ? n : -n, 1.0);
    return Vector4(
      toLinear(display.x),
      toLinear(display.y),
      toLinear(display.z),
      1.0,
    );
  }
}
