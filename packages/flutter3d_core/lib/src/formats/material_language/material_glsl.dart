/// Turns a parsed material into the GLSL this engine's shader build already
/// compiles — `gfx-84n`.
///
/// **It emits into the existing convention rather than beside it.** The result
/// is a `.frag` shaped exactly like `unlit.frag`: it includes
/// `<lib/surface.glsl>`, satisfies the `ShadeLight` and `LightVisibility`
/// prototypes that header declares, reads the surface with `ReadSurface()` and
/// writes it with `WriteSurface()`. That is what "through the existing
/// generators" means in the row's acceptance — `impellerc` compiles it,
/// `glsl_translate.dart` turns it into GLSL ES 3.00 for WebGL2, and
/// `glsl_to_wgsl.dart` prepares it for glslang and naga, all without knowing a
/// material language exists.
///
/// **What it does not emit is as deliberate.** No uniform block of its own
/// but one: the engine's shared blocks are frozen by offset agreement across
/// four backends, and the one block a material may add — `MaterialParams`,
/// filled from `RenderMaterial.parameters` — is written for the program's
/// `uniform`s, and only when it has one (`P8`); a `param` is still a folded
/// constant. No sampler declaration, because `surface.glsl` already declares the ones the
/// engine binds and a second declaration is a duplicate symbol. No `#define`
/// the author chose, because a material that could switch headers on and off
/// could turn off the surface buffer and lie to every screen-space effect.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show
        Expression,
        ExpressionBuiltin,
        ExpressionBinary,
        ExpressionCall,
        ExpressionConstant,
        ExpressionConstruct,
        ExpressionNegate,
        ExpressionSwizzle,
        ExpressionType;

import '../lighting_model.dart';
import 'material_ast.dart';
import 'material_slots.dart';

/// The `.frag` source for [program], which should already be specialised.
///
/// [describeMaterial] answers the other half — what the engine may bind to it.
///
/// A full-screen stage is a fragment stage too, of the shape every post
/// stage of the engine's has — see [_emitFullscreen]. A compute kernel has
/// no fragment, and is refused with an [ArgumentError].
///
/// With [debugViews], the stage the renderer draws while a debug view is on:
/// `F3D_DEBUG_VIEWS` defined before the engine's header, which compiles the
/// views in. Only a material lit by the standard model shows them — it is
/// `lighting/pbr.frag`, views and all — so only it has the twin
/// ([emitMaterialDebugStages]); asked of any other program, it is refused
/// with an [ArgumentError].
String emitMaterialFragment(
  MaterialProgram program, {
  bool debugViews = false,
}) {
  if (debugViews && !program.isStandard) {
    throw ArgumentError.value(
      program.name,
      'program',
      'only a material lit by the standard model shows the debug views; '
          'one that writes its own lighting draws its light under every view',
    );
  }
  if (program.kind == MaterialStageKind.fullscreen) {
    return _emitFullscreen(program);
  }
  if (program.kind == MaterialStageKind.compute) {
    throw ArgumentError.value(
      program.name,
      'program',
      'a compute stage has no fragment stage to emit: it is a kernel, '
          'which lowerMaterialCompute writes in the kernel language',
    );
  }
  if (program.isStandard) {
    return _emitStandard(program, debugViews: debugViews);
  }
  final light = program.light;
  final state = program.state;
  // Version 2's lit path: the hooks, the switches, or both. Without any of
  // them a lit material adds `lit` up exactly as version 1 did, so every
  // stage written before them compiles to the same text.
  // Version 3: a light block that reads the light's row gathers its lights
  // through the material's own loop, which hands it a plugin's light type
  // rather than skipping it as the engine's does.
  final rowAware = light != null && program.readsLightRow;
  final hooked =
      light != null &&
      (program.ambient != null ||
          program.composite != null ||
          !state.environment ||
          !state.directional ||
          rowAware);
  final readsScene = program.readsSceneDepth;
  final readsViewDepth = readsScene || program.inputsUsed.contains('viewDepth');
  final out = StringBuffer()
    ..writeln('#version 460 core')
    ..writeln()
    ..writeln('// Generated from a material written in the material language')
    ..writeln('// — gfx-84n. The source is the thing to edit; this file is')
    ..writeln('// what the shader build compiles and what the three GPU')
    ..writeln('// backends translate. The software backend evaluates the same')
    ..writeln('// tree instead of reading this.');
  if (light == null) {
    // It gathers no lights, so it keeps no light list — see
    // `LightingModel.usesLightList` — and no point-shadow block either, as
    // `unlit.frag` keeps none: a block declared and never bound is a
    // refused draw on WebGL2.
    out
      ..writeln('#define F3D_NO_POINT_SHADOW')
      ..writeln('#define F3D_NO_LIGHT_LIST')
      ..writeln('#include <lib/surface.glsl>')
      ..writeln();
  } else {
    // `P8`: a material with a lighting hook is a lit model, and includes
    // what `lambert.frag` does — the maps, the shadows, the light list.
    out
      ..writeln('#include <lib/material_maps.glsl>')
      ..writeln('#include <lib/shadow.glsl>')
      ..writeln();
  }

  // `P8`: an instance's own numbers, declared after every header's inputs so
  // it takes the location the engine's vertex stages give it, after
  // `v_lightmap_uv` — and only when read, since a varying no stage writes is
  // a link error on a stage that writes it not.
  if (program.inputsUsed.contains('instance')) {
    out
      ..writeln('in vec4 v_instance;')
      ..writeln();
  }

  // Version 2: the scene behind a translucent surface, which the engine
  // lends it after the opaque half — `lib/particle_soft.glsl`'s pair, under
  // names of the material's own.
  if (readsScene) {
    out
      ..writeln('// The opaque scene\'s surface buffer: in a, its depth along')
      ..writeln('// the view axis in metres, nought where nothing was drawn.')
      ..writeln('uniform sampler2D scene_depth_texture;')
      ..writeln()
      ..writeln('uniform SceneDepthInfo {')
      ..writeln('  // xy: one over the target\'s size. z: its rows when row')
      ..writeln('  // zero is the bottom, nought when it is the top.')
      ..writeln('  vec4 target;')
      ..writeln('}')
      ..writeln('scene_depth_info;')
      ..writeln();
  }

  _uniformBlock(out, program, samplers: true);

  if (light == null) {
    // Both prototypes have to be satisfied whether or not anything calls
    // them, which is what `unlit.frag` says about its own pair. A material
    // without a `light` block never accumulates lights — it returns the light
    // the surface emits — so these are the same honest stubs.
    out
      ..writeln('// Never called: this material returns the light its surface')
      ..writeln('// emits rather than gathering any. The prototypes in')
      ..writeln('// surface.glsl still have to be satisfied.')
      ..writeln('vec3 ShadeLight(Surface s, LightSample light) {')
      ..writeln('  return s.albedo;')
      ..writeln('}')
      ..writeln()
      ..writeln('float LightVisibility(Surface s, LightSample light, int i) {')
      ..writeln('  return 1.0;')
      ..writeln('}')
      ..writeln();
  } else {
    // The `light` block is `ShadeLight`, which `AccumulateLights` multiplies
    // by the light's radiance, n·l and visibility; the visibility is the
    // shadow, as every lit model of the engine's has it.
    if (rowAware) {
      out
        ..writeln('// The row of the light being shaded, which the material\'s')
        ..writeln('// loop sets before each call — version 3.')
        ..writeln('float f3d_light_kind = 0.0;')
        ..writeln('vec4 f3d_light_params = vec4(0.0);');
      for (final name in program.lightTypes.keys) {
        out.writeln('float f3d_is_$name = 0.0;');
      }
      out.writeln();
    }
    out
      ..writeln('// The material\'s light block, run once per light.')
      ..writeln('vec3 ShadeLight(Surface s, LightSample light) {');
    _statements(out, light, (value) => '  return ${_glsl(value)};');
    out
      ..writeln('}')
      ..writeln()
      ..writeln('float LightVisibility(Surface s, LightSample light, int i) {')
      ..writeln('  return ShadowFactor(s, light, i);')
      ..writeln('}')
      ..writeln();
  }

  // Version 2's hooks, each a function of its own beside `ShadeLight`.
  if (program.ambient case final ambient?) {
    out
      ..writeln('// The material\'s ambient block: the light the surface takes')
      ..writeln('// from its surroundings, in place of the engine\'s own.')
      ..writeln('vec3 ShadeAmbient(Surface s, vec3 f3d_lightmap) {');
    _statements(out, ambient, (value) => '  return ${_glsl(value)};');
    out
      ..writeln('}')
      ..writeln();
  }
  if (program.composite case final composite?) {
    out
      ..writeln('// The material\'s composite block: how `lit` is added up.')
      ..writeln(
        'vec3 ShadeComposite(Surface s, vec3 f3d_direct, vec3 f3d_indirect) {',
      );
    _statements(out, composite, (value) => '  return ${_glsl(value)};');
    out
      ..writeln('}')
      ..writeln();
  }
  if (rowAware) {
    _materialRowLights(out, program, directional: state.directional);
  } else if (light != null && !state.directional) {
    // `directional off`: `AccumulateLights` with the sun left out. A
    // directional light always takes one of the draw's eight slots —
    // `LightBuffer` ranks only the lights with a position into the list —
    // so its type is read off the slot and nothing in the list is one.
    out
      ..writeln('// `directional off`: every light the draw has but the')
      ..writeln('// directional ones, which always sit in its eight slots.')
      ..writeln('vec3 MaterialLights(Surface s) {')
      ..writeln('  vec3 total = vec3(0.0);')
      ..writeln('  int count = LightCount();')
      ..writeln('  for (int i = 0; i < kTotalLights; i++) {')
      ..writeln('    if (i >= count) break;')
      ..writeln(
        '    if (i < kMaxLights && frag_info.light_position[i].w < 0.5) '
        'continue;',
      )
      ..writeln('    LightSample light = SampleLight(i, s);')
      ..writeln('    if (light.n_dot_l <= 0.0) continue;')
      ..writeln('    light_transmittance = vec3(1.0);')
      ..writeln('    float visibility = LightHasShadow(i)')
      ..writeln('        ? LightVisibility(s, light, i) *')
      ..writeln('              PointShadowFactor(v_world_position, s.n, i)')
      ..writeln('        : 1.0;')
      ..writeln('    if (visibility <= 0.0) continue;')
      ..writeln(
        '    total += ShadeLight(s, light) * light.radiance * light.n_dot_l * '
        'visibility * light_transmittance;',
      )
      ..writeln('  }')
      ..writeln('  return total;')
      ..writeln('}')
      ..writeln();
  }

  out
    ..writeln('void main() {')
    ..writeln('  Surface s = ReadSurface();');
  // `blend premultiplied`: the colour the body returns is already times its
  // alpha, so `WriteSurface` must not weigh it again — `ReadSurface` set
  // the flag for a blended surface, and it is put back here.
  if (state.blend == MaterialBlend.premultiplied) {
    out.writeln('  g_premultiply = false;');
  }
  if (light != null && !hooked) {
    // `lit` as `lambert.frag` adds it up — see `materialLitInput`.
    out
      ..writeln('  ApplyCommonMaps(s);')
      ..writeln(
        '  vec3 lit = AccumulateLights(s) * s.occlusion + '
        's.albedo * (s.ambient + SampleLightmap()) * s.occlusion + '
        's.emissive;',
      );
  } else if (light != null) {
    final direct = state.directional && !rowAware
        ? 'AccumulateLights(s)'
        : 'MaterialLights(s)';
    final indirect = !state.environment
        ? 'vec3(0.0)'
        : program.ambient != null
        ? 'ShadeAmbient(s, f3d_lightmap)'
        : 's.albedo * (s.ambient + f3d_lightmap)';
    final lit = program.composite != null
        ? 'ShadeComposite(s, f3d_direct, f3d_indirect)'
        : '(f3d_direct + f3d_indirect) * s.occlusion + s.emissive';
    out
      ..writeln('  ApplyCommonMaps(s);')
      ..writeln('  vec3 f3d_direct = $direct;')
      ..writeln('  vec3 f3d_lightmap = SampleLightmap();')
      ..writeln('  vec3 f3d_indirect = $indirect;')
      ..writeln('  vec3 lit = $lit;')
      // **Every lit stage keeps what the engine binds to one.** A hook or
      // a switch can leave the lightmap, the irradiance field, the maps or
      // the lights unread, and a compiler drops what nothing reads — which
      // makes the engine's bind of it a native crash on Metal. So they are
      // read here, behind a branch no frame takes: the environment's level
      // count is never below nought. A uniform the compiler cannot see
      // through, so it keeps them; a branch no fragment takes, so the
      // picture is the hooks' alone.
      ..writeln('  // Keeps what the engine binds to every lit stage; no frame')
      ..writeln('  // takes this branch.')
      ..writeln('  if (frag_info.frame_params.w < 0.0) {')
      ..writeln(
        '    lit += f3d_direct + f3d_lightmap + s.ambient + s.emissive + '
        'vec3(s.occlusion);',
      )
      ..writeln('  }');
  }
  if (readsViewDepth) {
    out.writeln('  float f3d_view_depth = ViewDepth();');
  }
  if (readsScene) {
    // `SoftParticleFade`'s read, and the opaque surface's position along
    // the same ray: from the eye through a perspective lens, along the view
    // axis through an orthographic one, where every ray is parallel.
    out
      ..writeln(
        '  vec2 f3d_scene_uv = FragCoordFromTop(scene_depth_info.target.z) * '
        'scene_depth_info.target.xy;',
      )
      ..writeln(
        '  float f3d_stored = textureLod(scene_depth_texture, f3d_scene_uv, '
        '0.0).a;',
      )
      ..writeln(
        '  float f3d_scene_depth = f3d_stored > 0.0 ? f3d_stored : '
        '$materialNothingBehind;',
      )
      ..writeln(
        '  vec3 f3d_scene_position = Orthographic()\n'
        '      ? v_world_position + fog_info.forward.xyz * '
        '(f3d_scene_depth - f3d_view_depth)\n'
        '      : fog_info.eye.xyz + (v_world_position - fog_info.eye.xyz) * '
        '(f3d_scene_depth / max(f3d_view_depth, 1e-6));',
      );
  }
  _statements(
    out,
    program.body,
    (value) =>
        '  vec4 result = ${_glsl(value)};\n'
        '  WriteSurface(result.rgb, result.a);',
  );
  out.writeln('}');
  return out.toString();
}

/// What `sceneDepth` reads where nothing was drawn behind — the sky — in
/// metres: far enough that every soft edge and every fog reads it as
/// nothing there, and well inside a half float.
const String materialNothingBehind = '1000000.0';

/// A material lit by the engine's standard model (`lighting standard;`,
/// version 4): `lighting/pbr.frag`'s stage, the material's injection points
/// switched on in front of it and defined after it.
///
/// **The standard model is included, not copied.** `lib/pbr.glsl` declares
/// a prototype for each injection point a define switches on and calls it
/// where the point is — the surface after its maps, each light's answer,
/// a plugin's light in the loop — so a material injecting into it is the
/// engine's metal-rough stage, its environment, its maps and its shadows,
/// to the line, and binds what that stage binds ([describeMaterial]).
///
/// What the material's blocks become:
///
/// * `surface` is `ShadeSurfaceHook(inout Surface s)`: its outputs are
///   computed against the surface as read, then written to it; a written
///   normal is made unit length and the view's cosine taken again;
/// * `light` is `ShadeLightHook(Surface s, LightSample light, vec3
///   f3d_standard)`, `standard` being the model's own answer;
/// * a `lighttype`, or a read of the light's row, is `F3dLightTypeHook`,
///   which `SampleLight` asks of every light: it fills the row the light
///   block reads and says whether a plugin's light is one this material
///   lights, which the model then lights as a point at its row.
String _emitStandard(MaterialProgram program, {required bool debugViews}) {
  final surface = program.surface;
  final light = program.light;
  final row = program.readsLightRow;
  final out = StringBuffer()
    ..writeln('#version 460 core')
    ..writeln()
    ..writeln('// Generated from a material written in the material language,')
    ..writeln('// lit by the engine\'s standard model: `lighting/pbr.frag`')
    ..writeln('// with the material\'s injection points switched on before it')
    ..writeln('// and defined after it. The source is the thing to edit.');
  // The debug twin's one difference: the views compiled in, which the
  // stage every frame draws leaves out — see `F3D_DEBUG_VIEWS` in
  // `lib/surface.glsl`.
  if (debugViews) out.writeln('#define F3D_DEBUG_VIEWS');
  if (surface != null) out.writeln('#define F3D_SURFACE_HOOK');
  if (light != null) out.writeln('#define F3D_LIGHT_HOOK');
  if (row) out.writeln('#define F3D_LIGHT_TYPE_HOOK');
  out
    ..writeln('#include <lib/pbr.glsl>')
    ..writeln();
  if (program.inputsUsed.contains('instance')) {
    out
      ..writeln('in vec4 v_instance;')
      ..writeln();
  }
  _uniformBlock(out, program, samplers: true);
  if (row) {
    out
      ..writeln('// The row of the light being sampled, which the light block')
      ..writeln('// reads — version 3.')
      ..writeln('float f3d_light_kind = 0.0;')
      ..writeln('vec4 f3d_light_params = vec4(0.0);');
    for (final name in program.lightTypes.keys) {
      out.writeln('float f3d_is_$name = 0.0;');
    }
    out
      ..writeln()
      ..writeln('// Asked of every light: its row for the light block, and')
      ..writeln('// whether a plugin\'s light is one this material lights.')
      ..writeln('bool F3dLightTypeHook(float code, vec4 params) {')
      ..writeln('  f3d_light_kind = code;')
      ..writeln('  f3d_light_params = params;');
    for (final name in program.lightTypes.keys) {
      out.writeln(
        '  f3d_is_$name = abs(code - material_params.'
        '${materialLightTypeMember(name)}) < 0.5 ? 1.0 : 0.0;',
      );
    }
    final own = <String>[
      for (final name in program.lightTypes.keys) ' || f3d_is_$name > 0.5',
    ].join();
    out
      ..writeln('  return code < 15.5$own;')
      ..writeln('}')
      ..writeln();
  }
  if (surface != null) {
    out
      ..writeln('// The material\'s surface block: the surface as read, then')
      ..writeln('// what the block writes, before any light.')
      ..writeln('void ShadeSurfaceHook(inout Surface s) {');
    for (final statement in surface) {
      out.writeln(switch (statement) {
        MaterialOutput(:final output, :final value) =>
          '  ${output.type.name} f3d_out_${output.name} = ${_glsl(value)};',
        _ => statement.accept(
          const _GlslStatements(_noReturn, _GlslExpressions()),
        ),
      });
    }
    for (final statement in surface) {
      if (statement is! MaterialOutput) continue;
      final output = statement.output;
      out.writeln(
        output.name == 'normal'
            ? '  s.n = normalize(f3d_out_normal);\n'
                  '  s.n_dot_v = max(dot(s.n, s.v), 1e-4);'
            : '  ${output.glsl} = f3d_out_${output.name};',
      );
    }
    out
      ..writeln('}')
      ..writeln();
  }
  if (light != null) {
    out
      ..writeln('// The material\'s light block, once per light, with the')
      ..writeln('// standard model\'s own answer as `standard`.')
      ..writeln(
        'vec3 ShadeLightHook(Surface s, LightSample light, '
        'vec3 ${materialStandardLightInput.glsl}) {',
      );
    _statements(out, light, (value) => '  return ${_glsl(value)};');
    out
      ..writeln('}')
      ..writeln();
  }
  return out.toString();
}

Never _noReturn(Expression value) =>
    throw StateError('a surface block returns nothing');

/// `P8`: the uniforms, as the blocks the engine binds `RenderMaterial.parameters`
/// to — `MaterialParams`, and each block of the material's own (D21) —
/// and, with [samplers], the textures of the material's own. Declaration
/// order, as std140 lays it out, every backend's reflection reports it and
/// the material's `MaterialSlotTable` lists it. Nothing for a program with
/// neither.
void _uniformBlock(
  StringBuffer out,
  MaterialProgram program, {
  bool samplers = false,
}) {
  final table = MaterialSlotTable.of(program);
  for (final block in table.blocks) {
    out.writeln('uniform ${block.name} {');
    for (final member in block.members) {
      // Version 5: an array of any of the four types is declared as one of
      // `vec4`, which std140 lays out exactly as it lays the array, so the
      // translators to GLSL ES and WGSL meet only the `vec4` arrays the
      // engine's own blocks already have; a read takes the element's lanes.
      out.writeln(switch (member.count) {
        final count? => '  vec4 ${member.name}[$count];',
        null => '  ${member.type.name} ${member.name};',
      });
    }
    out
      ..writeln('}')
      ..writeln('${_blockInstance(block.name)};')
      ..writeln();
  }
  if (samplers && table.textures.isNotEmpty) {
    for (final texture in table.textures) {
      out.writeln('uniform sampler2D ${texture.binding};');
    }
    out.writeln();
  }
}

/// The instance name a block is read through in the emitted stage:
/// `material_params` for `MaterialParams`, as it always was, and
/// `f3d_block_<Name>` for a block of the material's own.
String _blockInstance(String block) =>
    block == materialParametersBlock ? 'material_params' : 'f3d_block_$block';

/// The vertex stage of [program]'s `vertex` block — version 2 — or, with
/// [skinned], its skinned half: `mesh.vert` and `mesh_skinned.vert` with
/// the block between the engine's answer and the varyings.
///
/// **The same varyings the engine's mesh stages write**, under the same
/// names, so every fragment stage the engine pairs with them reads it: the
/// material's own, the depth pre-draw's and the shadow passes'. That is what
/// lets the renderer draw a material's depth and its shadow through this
/// stage, and why geometry it moves casts the shadow it draws.
///
/// A block that writes `world` is projected through `MaterialVertexInfo`'s
/// `view_projection`: the engine's `FrameInfo` carries the model-view-
/// projection whole, and taking the model back out of it is an inverse
/// WGSL has not got. The renderer binds the block wherever it binds
/// `FrameInfo` to such a stage — scene, pre-draw, shadow — with the matrix
/// that pass draws through.
///
/// With [instanced] (version 3) it is the instanced half,
/// `mesh_instanced.vert`'s inputs in its order (the layout
/// `MeshVertexLayouts.instanced` draws), the block run on the vertex after
/// the instance's transform; with [lightmapped], `mesh_lightmapped.vert`'s,
/// the vertex colour carrying the lightmap's coordinate.
///
/// Throws an [ArgumentError] for a program without a `vertex` block, or for
/// more than one of [skinned], [instanced] and [lightmapped].
String emitMaterialVertex(
  MaterialProgram program, {
  bool skinned = false,
  bool instanced = false,
  bool lightmapped = false,
}) {
  final vertex =
      program.vertex ??
      (throw ArgumentError.value(
        program.name,
        'program',
        'has no vertex block',
      ));
  if (<bool>[skinned, instanced, lightmapped].where((b) => b).length > 1) {
    throw ArgumentError(
      'a vertex stage is one of skinned, instanced and lightmapped',
    );
  }
  final engineFile = skinned
      ? 'mesh_skinned.vert'
      : instanced
      ? 'mesh_instanced.vert'
      : lightmapped
      ? 'mesh_lightmapped.vert'
      : 'mesh.vert';
  final writes = <String>{
    for (final statement in vertex)
      if (statement is MaterialOutput) statement.output.name,
  };
  final projectsWorld = writes.contains('world');
  final out = StringBuffer()
    ..writeln('#version 460 core')
    ..writeln()
    ..writeln('// Generated from the vertex block of a material written in')
    ..writeln('// the material language, version 2. The source is the thing')
    ..writeln('// to edit. `$engineFile` with the')
    ..writeln('// block between the engine\'s answer and the varyings.')
    ..writeln()
    ..writeln('in vec3 position;')
    ..writeln('in vec3 normal;')
    ..writeln('in vec2 texcoord;')
    ..writeln('in vec4 tangent;')
    ..writeln('in vec4 color;')
    ..writeln();
  if (instanced) {
    // `mesh_instanced.vert`'s inputs in its order: the instance index the
    // morph reads, then the rows, the colour and the four numbers.
    out
      ..writeln('#include <lib/morph_instanced.glsl>')
      ..writeln()
      ..writeln('#include <lib/instance_index.glsl>')
      ..writeln()
      ..writeln('in vec4 i_row0;')
      ..writeln('in vec4 i_row1;')
      ..writeln('in vec4 i_row2;')
      ..writeln('in vec4 i_color;')
      ..writeln('in vec4 i_data;')
      ..writeln();
  } else {
    out
      ..writeln('#include <lib/morph.glsl>')
      ..writeln();
  }
  if (skinned) {
    out
      ..writeln('in vec4 joints;')
      ..writeln('in vec4 weights;')
      ..writeln();
  }
  out
    ..writeln('uniform FrameInfo {')
    ..writeln('  mat4 mvp;')
    ..writeln('  mat4 model;')
    ..writeln('  mat4 normal_matrix;')
    ..writeln('}')
    ..writeln('frame_info;')
    ..writeln();
  if (skinned) {
    out
      ..writeln('#define kMaxJoints 64')
      ..writeln()
      ..writeln('uniform SkinInfo {')
      ..writeln('  mat4 joint_matrices[kMaxJoints];')
      ..writeln('}')
      ..writeln('skin_info;')
      ..writeln()
      ..writeln('int JointIndex(float joint) {')
      ..writeln('  return clamp(int(joint), 0, kMaxJoints - 1);')
      ..writeln('}')
      ..writeln()
      ..writeln('mat4 SkinMatrix() {')
      ..writeln(
        '  float total = weights.x + weights.y + weights.z + weights.w;',
      )
      ..writeln(
        '  vec4 w = total > 1e-5 ? weights / total : vec4(1.0, 0.0, 0.0, 0.0);',
      )
      ..writeln(
        '  return w.x * skin_info.joint_matrices[JointIndex(joints.x)] +',
      )
      ..writeln(
        '         w.y * skin_info.joint_matrices[JointIndex(joints.y)] +',
      )
      ..writeln(
        '         w.z * skin_info.joint_matrices[JointIndex(joints.z)] +',
      )
      ..writeln(
        '         w.w * skin_info.joint_matrices[JointIndex(joints.w)];',
      )
      ..writeln('}')
      ..writeln();
  }
  if (projectsWorld) {
    out
      ..writeln('// The view-projection alone, for a block that says where in')
      ..writeln('// the world the vertex is rather than where in the mesh.')
      ..writeln('uniform MaterialVertexInfo {')
      ..writeln('  mat4 view_projection;')
      ..writeln('}')
      ..writeln('material_vertex_info;')
      ..writeln();
  }
  _uniformBlock(out, program);
  out
    ..writeln('out vec3 v_world_position;')
    ..writeln('out vec3 v_normal;')
    ..writeln('out vec2 v_texcoord;')
    ..writeln('out vec4 v_tangent;')
    ..writeln('out vec4 v_color;')
    ..writeln('out vec2 v_lightmap_uv;')
    ..writeln('out vec4 v_instance;')
    ..writeln()
    ..writeln('void main() {')
    ..writeln('  vec3 morphed_position = position;')
    ..writeln('  vec3 morphed_normal = normal;')
    ..writeln('  vec4 morphed_tangent = tangent;')
    ..writeln(
      instanced
          ? '  ApplyMorphInstanced(F3dInstanceIndex(), morphed_position, '
                'morphed_normal, morphed_tangent);'
          : '  ApplyMorph(morphed_position, morphed_normal, morphed_tangent);',
    );
  // Version 3's `instance`, and white for `color` on a lightmapped draw,
  // whose attribute holds the lightmap's coordinate. An older source's
  // stage is written as it always was.
  final variants = program.languageVersion >= materialLanguageVariantsVersion;
  if (variants) {
    out.writeln('  vec4 f3d_instance = ${instanced ? 'i_data' : 'vec4(0.0)'};');
  }
  if (lightmapped) out.writeln('  vec4 f3d_color = vec4(1.0);');
  if (instanced) {
    out
      ..writeln('  mat4 f3d_instance_matrix = mat4(')
      ..writeln('      vec4(i_row0.x, i_row1.x, i_row2.x, 0.0),')
      ..writeln('      vec4(i_row0.y, i_row1.y, i_row2.y, 0.0),')
      ..writeln('      vec4(i_row0.z, i_row1.z, i_row2.z, 0.0),')
      ..writeln('      vec4(i_row0.w, i_row1.w, i_row2.w, 1.0));')
      ..writeln('  mat3 f3d_instance_rotation = mat3(f3d_instance_matrix);')
      ..writeln(
        '  vec3 f3d_position = (f3d_instance_matrix * '
        'vec4(morphed_position, 1.0)).xyz;',
      )
      ..writeln(
        '  vec3 f3d_object_normal = normalize(f3d_instance_rotation * '
        'morphed_normal);',
      )
      ..writeln(
        '  vec3 f3d_tangent = f3d_instance_rotation * morphed_tangent.xyz;',
      )
      ..writeln(
        '  bool f3d_mirrored = (determinant(mat3(frame_info.model)) < 0.0) !=',
      )
      ..writeln(
        '                      (determinant(f3d_instance_rotation) < 0.0);',
      );
  } else if (skinned) {
    out
      ..writeln('  mat4 skin = SkinMatrix();')
      ..writeln('  mat3 f3d_skin_rotation = mat3(skin);')
      ..writeln(
        '  vec3 f3d_position = (skin * vec4(morphed_position, 1.0)).xyz;',
      )
      ..writeln(
        '  vec3 f3d_object_normal = f3d_skin_rotation * morphed_normal;',
      )
      ..writeln('  vec3 f3d_tangent = f3d_skin_rotation * morphed_tangent.xyz;')
      ..writeln(
        '  bool f3d_mirrored = (determinant(mat3(frame_info.model)) < 0.0) !=',
      )
      ..writeln(
        '                      (determinant(f3d_skin_rotation) < 0.0);',
      );
  } else {
    out
      ..writeln('  vec3 f3d_position = morphed_position;')
      ..writeln('  vec3 f3d_object_normal = morphed_normal;')
      ..writeln('  vec3 f3d_tangent = morphed_tangent.xyz;')
      ..writeln(
        '  bool f3d_mirrored = determinant(mat3(frame_info.model)) < 0.0;',
      );
  }
  out
    ..writeln(
      '  vec3 f3d_world = (frame_info.model * vec4(f3d_position, 1.0)).xyz;',
    )
    ..writeln(
      '  vec3 f3d_normal = mat3(frame_info.normal_matrix) * f3d_object_normal;',
    )
    ..writeln('  vec3 f3d_out_position = f3d_position;')
    ..writeln('  vec3 f3d_out_world = f3d_world;')
    ..writeln('  vec3 f3d_out_normal = f3d_normal;')
    ..writeln()
    ..writeln('  // The material\'s vertex block.');
  final block = StringBuffer();
  _statements(block, vertex, (_) => throw StateError('a vertex block returns'));
  out
    ..write(
      lightmapped
          ? block.toString().replaceAll(RegExp(r'\bcolor\b'), 'f3d_color')
          : block,
    )
    ..writeln();
  if (writes.contains('position')) {
    out.writeln(
      '  f3d_out_world = (frame_info.model * vec4(f3d_out_position, '
      '1.0)).xyz;',
    );
  }
  out
    ..writeln('  v_world_position = f3d_out_world;')
    ..writeln('  v_normal = f3d_out_normal;')
    ..writeln('  v_texcoord = texcoord;')
    ..writeln('  v_tangent = vec4(mat3(frame_info.model) * f3d_tangent,')
    ..writeln(
      '                   f3d_mirrored ? -morphed_tangent.w : '
      'morphed_tangent.w);',
    )
    ..writeln(
      '  v_color = ${instanced
          ? 'color * i_color'
          : lightmapped
          ? 'vec4(1.0)'
          : 'color'};',
    )
    ..writeln('  v_lightmap_uv = ${lightmapped ? 'color.xy' : 'vec2(0.0)'};')
    ..writeln('  v_instance = ${variants ? 'f3d_instance' : 'vec4(0.0)'};')
    ..writeln(
      projectsWorld
          ? '  gl_Position = material_vertex_info.view_projection * '
                'vec4(f3d_out_world, 1.0);'
          : '  gl_Position = frame_info.mvp * vec4(f3d_out_position, 1.0);',
    )
    ..writeln('}');
  return out.toString();
}

/// A full-screen stage — version 2: the shape of every post stage of the
/// engine's, which `FullscreenEffect` and a plugin's render step draw over
/// the shared `FullscreenVertex`. The picture is `scene_texture`; the
/// scene's depth, when the body reads `sceneDepth`, the surface buffer as
/// `surface_texture`; every other slot under the name the source binds it.
///
/// **`uv` is counted from the top of the picture here as everywhere**, and
/// `v_uv` is not on a backend whose row zero is the bottom: there the
/// full-screen triangle pairs `v = 0` with the bottom row, so that sampling
/// a rendered target, stored the same way up, needs no flip. A stage that
/// reads `uv` as a place, a ring spawned three tenths down, would land
/// mirrored. So the body reads `f3d_uv`, `v_uv` turned over by
/// `FragCoordInfo`'s rows, and a sample of the two targets the frame
/// rendered, `scene` and the surface buffer, turns its coordinate back.
/// A texture of the stage's own is uploaded, row zero at `v = 0` on every
/// backend, and is sampled where the body says.
String _emitFullscreen(MaterialProgram program) {
  final readsDepth = program.inputsUsed.contains('sceneDepth');
  final out = StringBuffer()
    ..writeln('#version 460 core')
    ..writeln()
    ..writeln('// Generated from a full-screen stage written in the material')
    ..writeln('// language, version 2. The source is the thing to edit.')
    ..writeln()
    ..writeln('in vec2 v_uv;')
    ..writeln()
    ..writeln('out vec4 frag_color;')
    ..writeln()
    // The target's rows, which the renderer binds for every full-screen
    // draw; it brings `lib/frag_coord.glsl`, version 5's `fragCoord`, too.
    ..writeln('#include <lib/frag_coord_info.glsl>')
    ..writeln()
    ..writeln('// A coordinate turned between the top of the picture and the')
    ..writeln('// way the target stores it: the same flip both ways.')
    ..writeln('vec2 f3d_from_top(vec2 at) {')
    ..writeln(
      '  return frag_coord_info.origin.x > 0.0 ? vec2(at.x, 1.0 - at.y) : at;',
    )
    ..writeln('}')
    ..writeln();
  for (final slot in program.textures) {
    out.writeln('uniform sampler2D ${slot.bindingName};');
  }
  if (readsDepth) {
    out
      ..writeln('// The surface buffer: in a, the depth along the view axis.')
      ..writeln('uniform sampler2D surface_texture;');
  }
  out.writeln();
  _uniformBlock(out, program);
  out
    ..writeln('void main() {')
    ..writeln('  vec2 f3d_uv = f3d_from_top(v_uv);');
  if (readsDepth) {
    out
      ..writeln(
        '  float f3d_stored = textureLod(surface_texture, v_uv, 0.0).a;',
      )
      ..writeln(
        '  float f3d_scene_depth = f3d_stored > 0.0 ? f3d_stored : '
        '$materialNothingBehind;',
      );
  }
  const expressions = _GlslExpressions(fullscreen: true);
  _statements(
    out,
    program.body,
    (value) => '  frag_color = ${value.accept(expressions)};',
    expressions: expressions,
  );
  out.writeln('}');
  return out.toString();
}

/// Writes [body]'s bindings, and its return as [returns] spells it. A
/// `vertex` block's outputs are assigned to the variables that stand for
/// them.
void _statements(
  StringBuffer out,
  List<MaterialStatement> body,
  String Function(Expression value) returns, {
  _GlslExpressions expressions = const _GlslExpressions(),
}) {
  final writer = _GlslStatements(returns, expressions);
  for (final statement in body) {
    out.writeln(statement.accept(writer));
  }
}

/// One statement as a line of GLSL.
final class _GlslStatements extends MaterialStatementVisitor<String> {
  const _GlslStatements(this.returns, this.expressions);

  final String Function(Expression value) returns;

  final _GlslExpressions expressions;

  @override
  String visitLet(MaterialLet statement) =>
      '  ${statement.value.type.name} ${statement.name} = '
      '${statement.value.accept(expressions)};';

  @override
  String visitReturn(MaterialReturn statement) => returns(statement.value);

  @override
  String visitOutput(MaterialOutput statement) =>
      '  ${statement.output.glsl} = ${statement.value.accept(expressions)};';

  @override
  String visitUnknown(MaterialStatement statement) => throw ArgumentError.value(
    statement,
    'statement',
    'not a statement this build of the material language knows',
  );
}

/// What the engine may bind to [program]'s compiled shader.
///
/// **The row asks the toolchain to generate the binding metadata, and this is
/// it.** `LightingModel`'s `uses…` flags are hand-declared today, under a
/// comment saying why reflection cannot answer the question: a compiled shader
/// keeps a uniform block only if something reads it, and binding one it
/// dropped segfaults inside Metal with no Dart stack trace. A material this
/// package parsed is a different case — what it reads is written down, so the
/// flags come from the tree rather than from somebody remembering.
///
/// **And for the vertex stage, since version 2.** A material with a `vertex`
/// block brings `<name>Vertex` and `<name>VertexSkinned`, which the depth
/// pre-draw and the shadow passes draw through as well — see
/// [MaterialBindings.vertexShaderName].
///
/// For a full-screen stage or a compute kernel the answer is the uniforms
/// alone: nothing about them is a lighting model.
MaterialBindings describeMaterial(MaterialProgram program) {
  final samples = <String>{
    for (final slot in program.textures) slot.bindingName,
  };
  final reads = program.inputsUsed;
  // `P8`: a lighting hook makes it a lit model, which applies the normal,
  // occlusion and emissive maps and reads the shadows and the light list —
  // all of it live, because the parser holds the fragment body to reading
  // `lit`, which adds every one of them up. Version 3: the standard model
  // is lit through all of it, its metallic-roughness map and its
  // environment too, as `LightingModel.pbr` is.
  final lit = program.light != null || program.isStandard;
  final standard = program.isStandard;

  // A material that reads nothing off the lit surface still goes through
  // `ReadSurface`, which is what applies the base colour tint and the mask
  // cutoff — so `FragInfo` is always read and always bound, the way it is for
  // every model except `Normals`.
  return MaterialBindings(
    name: program.name,
    // Always: `ReadSurface` samples the base colour map for the albedo every
    // material reads, whether or not the source names the slot. Asked of the
    // source alone, a material that never wrote `texture` was drawn with the
    // map unbound — black on Impeller and a refused draw on WebGL2, found
    // the first time one was drawn on a GPU (`P8`, `material-language`).
    usesAlbedoTexture: true,
    usesMaterialMaps:
        lit ||
        samples.contains('normal_texture') ||
        samples.contains('occlusion_texture') ||
        samples.contains('emissive_texture') ||
        samples.contains('metallic_roughness_texture'),
    usesMetallicRoughnessMap:
        standard || samples.contains('metallic_roughness_texture'),
    usesMetallic: standard || reads.contains('metallic'),
    usesLightList: lit,
    usesEnvironment: standard,
    uniforms: <String, List<double>>{
      for (final parameter in program.parameters)
        if (parameter.uniform) parameter.name: parameter.defaultValue,
    },
    kind: program.kind,
    state: program.state,
    slots: program.kind == MaterialStageKind.surface
        ? MaterialSlotTable.of(program)
        : MaterialSlotTable.none,
    usesSceneDepth:
        program.kind == MaterialStageKind.surface && program.readsSceneDepth,
    readsSurfaceBuffer:
        program.kind == MaterialStageKind.fullscreen &&
        program.inputsUsed.contains('sceneDepth'),
    vertexShaderName: program.vertexStageName,
    textureBindings: <String>[
      for (final slot in program.textures) slot.bindingName,
    ],
    vertexVariants: materialVertexVariants(program),
    lightTypes: program.lightTypes,
  );
}

/// What [describeMaterial] found, in the shape `LightingModel` takes.
///
/// A record of the answer rather than a `LightingModel` itself, because
/// building one needs a label and a vertex stage name that are the
/// application's to choose — and because this package would otherwise decide
/// how a material is shown in a picker.
final class MaterialBindings {
  /// The answer for the material [name]; every flag and table not given is
  /// off or empty, and the stage a surface.
  const MaterialBindings({
    required this.name,
    required this.usesAlbedoTexture,
    required this.usesMaterialMaps,
    required this.usesMetallicRoughnessMap,
    required this.usesMetallic,
    this.usesLightList = false,
    this.usesEnvironment = false,
    this.uniforms = const <String, List<double>>{},
    this.kind = MaterialStageKind.surface,
    this.state = MaterialFileState.none,
    this.usesSceneDepth = false,
    this.readsSurfaceBuffer = false,
    this.vertexShaderName,
    this.slots = MaterialSlotTable.none,
    this.textureBindings = const <String>[],
    this.vertexVariants = const <VertexStageVariant>{},
    this.lightTypes = const <String, String>{},
  });

  /// The source's `lighttype` declarations, version 3: each name its light
  /// block reads to the light type's name. See `LightingModel.lightTypeMembers`.
  final Map<String, String> lightTypes;

  /// The instanced and lightmapped halves of the source's own vertex
  /// stage: both for a version 3 source with a `vertex` block, none for an
  /// older one, whose instanced and lightmapped draws keep the engine's.
  final Set<VertexStageVariant> vertexVariants;

  /// The material's name as its source declares it: `Glow` for
  /// `material Glow { … }`.
  final String name;

  /// The binding name of each texture the source declares, in declaration
  /// order: the engine's slots it reads and its own. For a full-screen stage
  /// the picture is `scene_texture`, and every other name is one a caller
  /// binds (`FullscreenEffect.material` refuses one left unnamed).
  final List<String> textureBindings;

  /// What the stage binds beyond the engine's own: its uniform blocks and
  /// its own textures (D21). The [LightingModel] made here carries it.
  final MaterialSlotTable slots;

  /// What the source was — version 2. Only a surface is a lighting model.
  final MaterialStageKind kind;

  /// The source's `state` block — version 2: what
  /// `BundledMaterials.material` sets on the `RenderMaterial` it makes.
  final MaterialFileState state;

  /// Whether the fragment stage reads the scene behind it — version 2. See
  /// `LightingModel.usesSceneDepth`.
  final bool usesSceneDepth;

  /// Whether a full-screen stage reads the surface buffer, as
  /// `surface_texture` — version 2's `sceneDepth` in one. What
  /// `FullscreenEffect.readsSurface` is set from.
  final bool readsSurfaceBuffer;

  /// The vertex stage the source's `vertex` block becomes, `<name>Vertex`,
  /// or null for a material that keeps the engine's — version 2.
  final String? vertexShaderName;

  /// Whether the stage samples the base colour map; true for every
  /// material, since reading the surface samples it.
  final bool usesAlbedoTexture;

  /// Whether the stage samples the material maps: true for a lit material
  /// and for one that samples the normal, occlusion, emissive or
  /// metallic-roughness map.
  final bool usesMaterialMaps;

  /// Whether the stage samples the metallic-roughness map: true for the
  /// standard model and for a source that samples it.
  final bool usesMetallicRoughnessMap;

  /// Whether metallic changes the picture, so an editor shows its control:
  /// true for the standard model and for a source that reads `metallic`.
  final bool usesMetallic;

  /// Each `uniform` the program declares, with its default, in declaration
  /// order — `P8`: the members of the `MaterialParams` block, and what
  /// `RenderMaterial.parameters` has to hold for the renderer to bind it.
  final Map<String, List<double>> uniforms;

  /// Whether the stage declares `MaterialParams`, which is whether the
  /// program has a uniform.
  bool get usesMaterialParameters => uniforms.isNotEmpty;

  /// Whether the stage gathers lights: true for a material with a `light`
  /// block — `P8` — and false for one that returns the light its surface
  /// emits, whose stage declares no light list.
  final bool usesLightList;

  /// Whether the stage samples the environment and its tables: a material
  /// lit by the standard model — version 4 — as `LightingModel.pbr` does.
  final bool usesEnvironment;

  /// The [LightingModel] these bindings describe, with the label and entry
  /// point the application chose.
  ///
  /// **Build the model here, not by hand.** Every flag comes off the program,
  /// [usesLightList] included, which a hand-built model gets wrong the moment
  /// the material samples a map: `LightingModel` defaults the list to its maps,
  /// the emitted stage never declares it, and the bind is a thrown "Failed to
  /// bind texture" on Impeller and a dropped draw on WebGL.
  ///
  /// [vertexShaderName] defaults to the source's own vertex stage, and a
  /// stage the language made is drawn in the depth and shadow passes too —
  /// `LightingModel.vertexStageInDepthPasses`. Naming another stage keeps
  /// those passes on the engine's, as a stage written by hand always was.
  ///
  /// [vertexVariants] are the instanced and lightmapped halves the bundle
  /// carries; null says every half a version 3 source's own vertex stage
  /// has (`<name>VertexInstanced`, `<name>VertexLightmapped`), which is what
  /// the build and `RuntimeShaders` make.
  LightingModel lightingModel({
    required String label,
    required String shaderName,
    String? vertexShaderName,
    bool vertexStageMorphs = true,
    Set<VertexStageVariant>? vertexVariants,
  }) {
    if (kind != MaterialStageKind.surface) {
      throw StateError(
        '"$name" is a $kind stage, and only a material is a lighting model',
      );
    }
    final vertex = vertexShaderName ?? this.vertexShaderName;
    return LightingModel(
      label,
      shaderName,
      vertexShaderName: vertex,
      usesAlbedoTexture: usesAlbedoTexture,
      usesMaterialMaps: usesMaterialMaps,
      usesMetallicRoughnessMap: usesMetallicRoughnessMap,
      usesMetallic: usesMetallic,
      usesLightList: usesLightList,
      usesEnvironment: usesEnvironment,
      usesMaterialParameters: usesMaterialParameters,
      vertexStageMorphs: vertexStageMorphs,
      usesSceneDepth: usesSceneDepth,
      vertexStageInDepthPasses:
          vertex != null && vertex == this.vertexShaderName,
      vertexVariants: vertex != null && vertex == this.vertexShaderName
          ? vertexVariants ?? this.vertexVariants
          : const <VertexStageVariant>{},
      lightTypeMembers: <String, String>{
        for (final MapEntry(key: name, value: type) in lightTypes.entries)
          materialLightTypeMember(name): type,
      },
      slots: slots,
    );
  }
}

String _glsl(Expression expression) =>
    expression.accept(const _GlslExpressions());

/// One expression as GLSL text.
///
/// [fullscreen] for a full-screen stage's body: `uv` is `f3d_uv`, counted
/// from the top, and a sample of a target the frame rendered is turned back
/// to the way it is stored — see [_emitFullscreen].
final class _GlslExpressions extends MaterialExpressionVisitor<String> {
  const _GlslExpressions({this.fullscreen = false});

  final bool fullscreen;

  /// The slots a full-screen stage reads that the frame rendered.
  static const Set<String> _rendered = <String>{
    'scene_texture',
    'surface_texture',
  };

  String _glsl(Expression expression) => expression.accept(this);

  @override
  String visitConstant(ExpressionConstant expression) {
    final ExpressionConstant(:value, :type) = expression;
    if (type == ExpressionType.float) return _number(value.single);
    return '${type.name}(${value.map(_number).join(', ')})';
  }

  @override
  String visitInputRef(MaterialInputRef expression) {
    final glsl = expression.input.glsl;
    return fullscreen && glsl == 'v_uv' ? 'f3d_uv' : glsl;
  }

  @override
  String visitLocalRef(MaterialLocalRef expression) => expression.name;

  @override
  String visitParamRef(MaterialParamRef expression) {
    final parameter = expression.parameter;
    if (parameter.uniform) {
      return '${_blockInstance(parameter.block!)}.${parameter.name}';
    }
    // Reachable only for a program nothing specialised, which is a caller
    // skipping a step rather than a shape this emitter supports: a
    // parameter has no GLSL, because it is not a uniform.
    throw StateError(
      'The parameter "${parameter.name}" has no value. Call '
      'specialiseMaterial before emitting.',
    );
  }

  @override
  String visitConstruct(ExpressionConstruct expression) =>
      '${expression.type.name}(${expression.arguments.map(_glsl).join(', ')})';

  @override
  String visitSwizzle(ExpressionSwizzle expression) {
    const letters = 'xyzw';
    final field = expression.components.map((i) => letters[i]).join();
    return '${_glsl(expression.target)}.$field';
  }

  @override
  String visitNegate(ExpressionNegate expression) =>
      '-(${_glsl(expression.operand)})';

  // Fully parenthesised rather than tracking precedence a second time: the
  // parser already decided the shape, and an emitter that re-derived it
  // could put the brackets somewhere the tree does not mean.
  @override
  String visitBinary(ExpressionBinary expression) =>
      '(${_glsl(expression.left)} ${expression.op} '
      '${_glsl(expression.right)})';

  @override
  String visitCall(ExpressionCall expression) {
    final ExpressionCall(:builtin, :arguments) = expression;
    // The language spreads a float beside a vector for every component-wise
    // builtin, and `broadcastArguments` evaluates it that way; GLSL does only
    // for some positions of some of them — `pow(vec3, float)`,
    // `mix(float, vec3, float)` and `min(float, vec3)` do not compile. So the
    // spread is written out, which every overload accepts and which says
    // what the software backend computes.
    final width = arguments.fold(
      1,
      (int widest, argument) =>
          argument.type.components > widest ? argument.type.components : widest,
    );
    // `refract`'s ratio is a float in every overload, and stays one.
    final spreads =
        builtin.componentWise && !identical(builtin, materialRefract);
    String spread(Expression argument) {
      final text = _glsl(argument);
      return spreads && width > 1 && argument.type.components == 1
          ? '${ExpressionType.numeric[width]!.name}($text)'
          : text;
    }

    return '${_glslName(builtin)}'
        '(${arguments.map(spread).join(', ')})';
  }

  @override
  String visitSample(MaterialSample expression) {
    final binding = expression.slot.bindingName;
    final at = _glsl(expression.uv);
    return fullscreen && _rendered.contains(binding)
        ? 'texture($binding, f3d_from_top($at))'
        : 'texture($binding, $at)';
  }

  // Version 5: the element at the index's whole part, clamped to the array
  // first so a truncation toward nought is the floor, and narrowed to the
  // element's lanes of the `vec4` the block declares.
  @override
  String visitArrayRead(MaterialArrayRead expression) {
    final array = expression.array;
    final last = _number(array.count! - 1.0);
    final element =
        '${_blockInstance(array.block!)}.${array.name}'
        '[int(clamp(${_glsl(expression.index)}, 0.0, $last))]';
    return switch (array.type.components) {
      4 => element,
      final lanes => '$element.${'xyzw'.substring(0, lanes)}',
    };
  }

  @override
  String visitUnknown(Expression expression) => throw ArgumentError.value(
    expression,
    'expression',
    'not an expression this build of the material language knows',
  );
}

/// A GLSL float literal, which always has a decimal point.
///
/// `2` is an `int` in GLSL, and `pow(x, 2)` fails to compile against a
/// `pow(float, float)` overload — a whole number reaching the shader without
/// its point is the classic way a generated shader stops building.
String _number(double value) {
  if (!value.isFinite) {
    throw ArgumentError('$value cannot be written as a GLSL literal.');
  }
  final text = value.toString();
  return text.contains('.') || text.contains('e') ? text : '$text.0';
}

/// The halves of [program]'s own vertex stage besides the plain and the
/// skinned one: the instanced and the lightmapped, for a version 3 source
/// with a `vertex` block, by the name each is built under.
Map<VertexStageVariant, String> materialVertexVariantStages(
  MaterialProgram program,
) => switch (program.vertexStageName) {
  final vertex?
      when program.languageVersion >= materialLanguageVariantsVersion =>
    <VertexStageVariant, String>{
      for (final variant in <VertexStageVariant>[
        VertexStageVariant.instanced,
        VertexStageVariant.lightmapped,
      ])
        variant: '$vertex${variant.suffix}',
    },
  _ => const <VertexStageVariant, String>{},
};

/// [materialVertexVariantStages]'s variants.
Set<VertexStageVariant> materialVertexVariants(MaterialProgram program) =>
    materialVertexVariantStages(program).keys.toSet();

/// Every vertex stage [program]'s `vertex` block becomes, by the name each
/// is built and looked up under, with its GLSL: `<name>Vertex`, its
/// skinned half and, from version 3, its instanced and lightmapped halves
/// ([materialVertexVariantStages]). Empty for a program without the block.
/// [program] is specialised already, as the build hands it over.
Map<String, String> emitMaterialVertexStages(MaterialProgram program) =>
    switch (program.vertexStageName) {
      null => const <String, String>{},
      final vertex => <String, String>{
        vertex: emitMaterialVertex(program),
        '${vertex}Skinned': emitMaterialVertex(program, skinned: true),
        for (final MapEntry(key: variant, value: stage)
            in materialVertexVariantStages(program).entries)
          stage: emitMaterialVertex(
            program,
            instanced: variant == VertexStageVariant.instanced,
            lightmapped: variant == VertexStageVariant.lightmapped,
          ),
      },
    };

/// The debug twin of [program]'s fragment stage, by the name the renderer
/// looks it up under — `<name>Debug` — with its GLSL: the stage with the
/// debug views compiled in, drawn in place of the plain one only while a
/// view is on. Empty for a program that shows no views, which is every one
/// not lit by the standard model. [program] is specialised already, as the
/// build hands it over.
Map<String, String> emitMaterialDebugStages(MaterialProgram program) =>
    switch (materialDebugStageName(program)) {
      null => const <String, String>{},
      final name => <String, String>{
        name: emitMaterialFragment(program, debugViews: true),
      },
    };

/// The name of [program]'s debug twin, `<name>Debug` — see
/// [emitMaterialDebugStages] — or null for a program that has none.
String? materialDebugStageName(MaterialProgram program) =>
    program.isStandard && program.kind == MaterialStageKind.surface
    ? '${program.name}Debug'
    : null;

/// `MaterialLights` for a `light` block that reads the light's row —
/// version 3: every light the draw has (the directional ones left out
/// unless [directional]), each row read whole into `f3d_light_kind` and
/// `f3d_light_params` before the block runs, and a plugin's light type
/// (code 16 and up), which `SampleLight` skips, handed to the block with
/// its direction, n·l and its colour times its intensity: the block brings
/// the falloff, from `lightParams`. No shadow is read for one; the engine's
/// shadow rows are for its own types.
void _materialRowLights(
  StringBuffer out,
  MaterialProgram program, {
  required bool directional,
}) {
  out
    ..writeln(
      '// A light\'s row, as `SampleLight` reads it: the slots, then the',
    )
    ..writeln('// list, its cell\'s when the draw is clustered.')
    ..writeln('void F3dLightRow(int index, out vec4 position, out vec4 color,')
    ..writeln('                 out vec4 direction, out vec4 cone) {')
    ..writeln('  if (index < kMaxLights) {')
    ..writeln('    position = frag_info.light_position[index];')
    ..writeln('    color = frag_info.light_color[index];')
    ..writeln('    direction = frag_info.light_direction[index];')
    ..writeln('    cone = frag_info.light_cone[index];')
    ..writeln('    return;')
    ..writeln('  }')
    ..writeln('  int slot = index - kMaxLights;')
    ..writeln('  bool clustered = Clustered();')
    ..writeln(
      '  float listRow = clustered ? ClusterRow(slot) : LightListRow(slot);',
    )
    ..writeln('  float v = (listRow + 0.5) * light_list_info.list.z;')
    ..writeln('  float u = light_list_info.list.y;')
    ..writeln(
      '  position = textureLod(light_list_texture, vec2(0.5 * u, v), 0.0);',
    )
    ..writeln(
      '  color = textureLod(light_list_texture, vec2(1.5 * u, v), 0.0);',
    )
    ..writeln(
      '  direction = textureLod(light_list_texture, vec2(2.5 * u, v), 0.0);',
    )
    ..writeln('  cone = textureLod(light_list_texture, vec2(3.5 * u, v), 0.0);')
    ..writeln(
      '  color.w *= clustered ? (InSlots(listRow) ? 0.0 : 1.0) : '
      'LightListScale(slot);',
    )
    ..writeln('}')
    ..writeln()
    ..writeln('vec3 MaterialLights(Surface s) {')
    ..writeln('  vec3 total = vec3(0.0);')
    ..writeln('  int count = LightCount();')
    ..writeln('  for (int i = 0; i < kTotalLights; i++) {')
    ..writeln('    if (i >= count) break;');
  if (!directional) {
    out.writeln(
      '    if (i < kMaxLights && frag_info.light_position[i].w < 0.5) '
      'continue;',
    );
  }
  out
    ..writeln('    vec4 row_position;')
    ..writeln('    vec4 row_color;')
    ..writeln('    vec4 row_direction;')
    ..writeln('    vec4 row_cone;')
    ..writeln(
      '    F3dLightRow(i, row_position, row_color, row_direction, row_cone);',
    )
    ..writeln('    f3d_light_kind = row_position.w;')
    ..writeln('    f3d_light_params = row_cone;');
  for (final name in program.lightTypes.keys) {
    out.writeln(
      '    f3d_is_$name = abs(f3d_light_kind - '
      '${_blockInstance(materialParametersBlock)}.'
      '${materialLightTypeMember(name)}) < 0.5 ? 1.0 : 0.0;',
    );
  }
  out
    ..writeln('    if (f3d_light_kind > 15.5) {')
    ..writeln('      LightSample own;')
    ..writeln('      own.integrated = 0.0;')
    ..writeln('      own.ltc = vec3(0.0);')
    ..writeln('      own.l = normalize(row_position.xyz - v_world_position);')
    ..writeln('      own.h = normalize(own.l + s.v);')
    ..writeln('      own.n_dot_l = max(dot(s.n, own.l), 0.0);')
    ..writeln('      own.n_dot_h = max(dot(s.n, own.h), 0.0);')
    ..writeln('      own.v_dot_h = max(dot(s.v, own.h), 0.0);')
    ..writeln('      own.radiance = row_color.rgb * row_color.w;')
    ..writeln('      if (own.n_dot_l <= 0.0) continue;')
    ..writeln('      total += ShadeLight(s, own) * own.radiance * own.n_dot_l;')
    ..writeln('      continue;')
    ..writeln('    }')
    ..writeln('    LightSample light = SampleLight(i, s);')
    ..writeln('    if (light.n_dot_l <= 0.0) continue;')
    ..writeln('    light_transmittance = vec3(1.0);')
    ..writeln('    float visibility = LightHasShadow(i)')
    ..writeln('        ? LightVisibility(s, light, i) *')
    ..writeln('              PointShadowFactor(v_world_position, s.n, i)')
    ..writeln('        : 1.0;')
    ..writeln('    if (visibility <= 0.0) continue;')
    ..writeln(
      '    total += ShadeLight(s, light) * light.radiance * light.n_dot_l * '
      'visibility * light_transmittance;',
    )
    ..writeln('  }')
    ..writeln('  return total;')
    ..writeln('}')
    ..writeln();
}

/// What GLSL calls [builtin]: its own name, but for `atan2`, which GLSL
/// spells as the two-argument `atan` — version 5.
String _glslName(ExpressionBuiltin builtin) =>
    identical(builtin, ExpressionBuiltin.atan2) ? 'atan' : builtin.name;
