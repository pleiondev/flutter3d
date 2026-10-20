/// What a vertex stage and a fragment stage are on this backend, and the pair
/// that names one or the other.
library;

import 'dart:typed_data';

import 'package:flutter3d_shaders/kernel.dart' show WorkgroupId, WorkgroupSize;
import 'package:vector_math/vector_math.dart';

import 'cpu_shader_bindings.dart';
import 'cpu_storage_texture.dart';
import 'cpu_texture.dart';

/// Turns one vertex into a clip position and some varyings.
///
/// **Implementable outside this package, and stays so through 1.x**: a
/// Dart stage is something an application writes, the way it writes a
/// shader. It does not grow within a major: a capability added later arrives
/// beside it, as [CpuVertexShaderByIndex] did.
abstract base class CpuVertexShader {
  /// A stage with nothing to set up; a subclass adds its own fields.
  const CpuVertexShader();

  /// How many floats of varying this stage writes, so the rasteriser knows how
  /// much to interpolate.
  int get varyingCount;

  /// Reads [attributes] — the vertex, as the engine laid it out — and writes a
  /// clip-space position plus [varyings].
  Vector4 run(
    Float32List attributes,
    ShaderBindings bindings,
    Float32List varyings,
  );
}

/// A vertex stage that also wants to know *which* vertex it is running on.
///
/// **A second interface rather than a parameter on [CpuVertexShader]**, which
/// is an `abstract interface class` in a published package: adding to it breaks
/// every implementer, and the thirteen stages in this backend are not the only
/// ones that could exist. The rasteriser asks with `is` and calls this when the
/// answer is yes, so a stage that does not care is not rewritten and a stage
/// outside this repository goes on compiling.
///
/// It exists for morph targets, and for now they are its only caller. The two
/// indices are `gl_VertexIndex` and `gl_InstanceIndex`: the number the draw
/// addressed this vertex with, which is the column of the delta texture
/// `lib/morph.glsl` reads, and the copy being drawn, which is the row of the
/// weights texture `lib/morph_instanced.glsl` reads. Every backend needed both
/// and this one had no way to say either.
///
/// **Implementable outside this package, and stays so through 1.x**: a
/// Dart stage is something an application writes, the way it writes a
/// shader. It does not grow within a major: a capability added later arrives
/// beside it, as this one did.
abstract base class CpuVertexShaderByIndex extends CpuVertexShader {
  /// A stage with nothing to set up; a subclass adds its own fields.
  const CpuVertexShaderByIndex();

  /// The same as [CpuVertexShader.run], plus the vertex's and the instance's
  /// own indices.
  ///
  /// [run] must still work — a caller that has no indices, or a rasteriser that
  /// has not been taught to pass them, falls back to it — so an implementation
  /// answers both and shares whatever it can.
  Vector4 runAt(
    int vertexIndex,
    int instanceIndex,
    Float32List attributes,
    ShaderBindings bindings,
    Float32List varyings,
  );
}

/// Everything a fragment stage gets that is not a varying or a binding.
///
/// One object rather than more parameters, because both of the things on it are
/// per-fragment state that GLSL provides as globals — and because a stage that
/// grows a third one should not change the signature of the twenty-three that
/// did not.
final class FragmentContext {
  /// A context with the coordinate at nought and no derivatives, surface or
  /// albedo; the rasteriser fills it per fragment.
  FragmentContext();

  /// `gl_FragCoord`: window x and y, window depth in z, and `1/w` in w.
  ///
  /// The depth is what the shadow pass stores, so this is not a diagnostic —
  /// leaving it out means `ShadowDepth` cannot be written at all.
  final Vector4 coord = Vector4.zero();

  /// `gl_FrontFacing`: whether the triangle being shaded faces the camera by
  /// the pass's winding. True for a line, which has no facing and takes the
  /// front state, as GL does.
  bool frontFacing = true;

  /// How fast each varying moves across the screen, per pixel.
  ///
  /// Filled once per triangle, and only when something bound to the pass has a
  /// mip chain — the arithmetic is cheap but it is not free, and almost no draw
  /// in this engine needs it.
  ///
  /// **Constant across the triangle, where hardware computes it per fragment.**
  /// A GPU differences a quad of neighbouring fragments, so its answer follows
  /// the perspective; this is the affine gradient of the varying in window
  /// space, which is the same thing only for a triangle facing the camera. The
  /// difference is a fraction of a level of detail, and a level is a power of
  /// two — so it changes which mip is picked only for a surface seen at a sharp
  /// angle, and by one level when it does.
  Float32List? ddx;

  /// How fast each varying moves down the screen, per pixel; filled and
  /// approximated as [ddx] is, and null when [ddx] is.
  Float32List? ddy;

  /// What the stage wrote to attachment one, or null if it wrote nothing.
  ///
  /// The engine's lit models write the surface buffer from the same call that
  /// writes colour, so a surface cannot be lit into the frame without also
  /// describing itself. A stage that declares `F3D_NO_SURFACE_BUFFER` — the
  /// shadow passes — leaves this alone, and the device then writes nothing,
  /// which is the same thing a pass with one attachment does.
  Vector4? surface;

  /// What the stage wrote to attachment two, the albedo buffer — `L5`: the
  /// surface's colour, sRGB-encoded. Set by `readSurface` in the lit models;
  /// a stage that writes [surface] and not this leaves black there, which is
  /// what `g_albedo` holds in the GLSL for a stage that reflects nothing.
  Vector4? albedo;

  /// `gl_FragDepth`, when the stage wrote one — `S1`: the depth the device
  /// stores in place of the interpolated one. Null for every stage but the
  /// shadow copy.
  ///
  /// **Written after the test, not tested.** The rasteriser tests depth
  /// before running the stage, so a stage that moves its depth is tested at
  /// the depth it had. The one stage that writes this draws with the test
  /// off, where the order does not matter.
  double? fragDepth;

  /// The fragment's second colour output, for dual-source blending — what
  /// GLSL declares as `layout(location = 0, index = 1) out vec4`. The four
  /// `BlendFactor.source1…` factors read it on attachment zero; null reads
  /// as transparent black. Cleared per fragment.
  Vector4? source1;

  /// A picture a debug pass wants shown instead of the geometry.
  ///
  /// The stand-in for `g_debug_surface` and `g_debug_surface_on` in
  /// `lib/color.glsl`, which are two file-scope globals there and cannot be
  /// two here: a Dart shader is one object shared by every fragment, so the
  /// thing that is per-fragment is this context. Set deep inside the lighting —
  /// the point-shadow penumbra estimate is what fills it — and read at the
  /// moment [surface] is written, which happens after, so the value is there by
  /// then.
  ///
  /// A debug pass takes the surface buffer over rather than getting one of its
  /// own: that buffer already has an attachment, a viewer and a golden, and a
  /// second one would need all three built before it could answer anything.
  /// `g_debug_surface` and `g_debug_surface_on`, as one nullable.
  ///
  /// Where a debug pass leaves the picture it wants shown instead of the
  /// normal. The GLSL declares a pair of globals in `color.glsl` and writes
  /// them from `surface.glsl`, which is included afterwards; a field here is
  /// the same reach, since the two functions share nothing else. Null is the
  /// GLSL's `g_debug_surface_on == false`.
  ///
  /// Read at the moment the surface buffer is written, which happens after the
  /// lighting loop has run — so the value is there by then, exactly as it is
  /// on a device.
  Vector3? debugSurface;
}

/// Turns interpolated varyings into a colour.
///
/// **Implementable outside this package, and stays so through 1.x**: a
/// Dart stage is something an application writes, the way it writes a
/// shader. It does not grow within a major: a capability added later arrives
/// beside it, as [CpuVertexShaderByIndex] did.
abstract base class CpuFragmentShader {
  /// A stage with nothing to set up; a subclass adds its own fields.
  const CpuFragmentShader();

  /// Returns linear RGBA for attachment zero. Null discards the fragment.
  Vector4? run(
    Float32List varyings,
    ShaderBindings bindings,
    FragmentContext context,
  );
}

/// A Dart stage that reads storage buffers or storage textures, saying which
/// by name.
///
/// **The one binding a Dart stage declares.** Blocks and samplers are read
/// by name and checked against the compiled stage's table where there is
/// one; storage arrived with 1.0 and has no such table, so a stage that wants
/// some names it here, and a bind of anything else answers false, as a
/// reflecting backend answers for a binding the stage never declared. A
/// render stage that does not implement this declares none. A compute stage
/// that does not is bound whatever it is handed, as every compute stage was
/// before 1.0.
///
/// **Implementable outside this package, and stays so through 1.x**: a
/// Dart stage is something an application writes, the way it writes a
/// shader. It does not grow within a major: a capability added later arrives
/// beside it, as [CpuVertexShaderByIndex] did.
abstract base mixin class CpuStorageReader {
  /// The storage buffers and storage textures the stage reads, by name.
  Set<String> get storageBindings;
}

/// A stage, which is one or the other.
final class CpuStage {
  /// A vertex stage; [fragment] and [compute] are null.
  const CpuStage.vertex(this.vertex) : fragment = null, compute = null;

  /// A fragment stage; [vertex] and [compute] are null.
  const CpuStage.fragment(this.fragment) : vertex = null, compute = null;

  /// A compute stage — `H6`.
  const CpuStage.compute(this.compute) : vertex = null, fragment = null;

  /// The vertex shader, or null when this is a fragment or compute stage.
  final CpuVertexShader? vertex;

  /// The fragment shader, or null when this is a vertex or compute stage.
  final CpuFragmentShader? fragment;

  /// The compute shader, or null when this is a vertex or fragment stage.
  final CpuComputeShader? compute;
}

/// What a compute stage is handed: its storage buffers and uniform blocks,
/// by the names the GLSL gives them.
final class CpuComputeBindings {
  /// Bindings for one dispatch: the [storage] buffers and uniform [blocks], and
  /// any sampled [textures] and [storageTextures].
  CpuComputeBindings(
    this.storage,
    this.blocks, {
    this.textures = const <String, BoundTexture>{},
    this.storageTextures = const <String, CpuStorageTexture>{},
  });

  /// The buffers themselves, not copies: a stage writes into them. A buffer
  /// bound with a range is that range.
  final Map<String, ByteData> storage;

  /// Block name to member name to floats, exactly as the engine wrote them.
  final Map<String, Map<String, Float32List>> blocks;

  /// Sampled textures with their samplers — `ComputeEncoder.bindTexture`.
  final Map<String, BoundTexture> textures;

  /// Storage textures — `ComputeEncoder.bindStorageTexture`.
  final Map<String, CpuStorageTexture> storageTextures;
}

/// A compute stage in Dart, standing in for a `.comp` shader — `H6`.
///
/// **Run a workgroup at a time, not an invocation at a time.** A compute
/// shader that shares memory between its invocations synchronises them with
/// `barrier()`, and every invocation has to reach one before any passes it.
/// Run one invocation to the end and then the next, and the second reads
/// what the first wrote after the barrier as if it had been there before. So
/// the mirror is handed the whole group and runs the phases between barriers
/// across all of its invocations in turn, which is what a barrier means.
///
/// **Implementable outside this package, and stays so through 1.x**: a
/// Dart stage is something an application writes, the way it writes a
/// shader. It does not grow within a major: a capability added later arrives
/// beside it, as [CpuVertexShaderByIndex] did.
abstract base class CpuComputeShader {
  /// A stage with nothing to set up; a subclass adds its own fields.
  const CpuComputeShader();

  /// `local_size_x`, `local_size_y`, `local_size_z`.
  WorkgroupSize get workgroupSize;

  /// Runs every invocation of the workgroup at [group].
  void runWorkgroup(WorkgroupId group, CpuComputeBindings bindings);
}
