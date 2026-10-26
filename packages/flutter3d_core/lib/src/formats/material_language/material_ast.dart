/// What a material written as source *is*, once it has been read — `gfx-84n`.
///
/// **The thing both backends read, rather than two transcriptions of it.** A
/// lighting model reaches four backends today as four separate texts: GLSL
/// that `impellerc` compiles, the same GLSL through `glsl_translate.dart` and
/// through `glsl_to_wgsl.dart`, and a hand-written Dart transcription for the
/// software rasteriser. The first three are one source translated, which is
/// why they cannot drift; the fourth is a person reading GLSL and writing
/// Dart, which is why it can. A material written in this language has neither
/// problem: the emitter turns this tree into GLSL and the software backend
/// evaluates the same tree, so there is nothing for two people to disagree
/// about.
///
/// **Read through a visitor, so a node no reader knows is refused by name.**
/// An emitter that quietly skipped a node it did not know would produce a
/// shader that is missing a term — visible as a slightly wrong colour, in
/// one backend, with nothing red; each translator's `visitUnknown` refuses
/// it instead (D24).
library;

import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show
        Dimension,
        ExpressionBuiltin,
        ExpressionCall,
        ExpressionConditional,
        ExpressionConstant,
        ExpressionConstruct,
        ExpressionBinary,
        ExpressionNegate,
        ExpressionNot,
        ExpressionSwizzle,
        ExpressionType,
        ExpressionVariable,
        ExpressionVisitor,
        Expression,
        Flutter3dFormatException,
        MaterialParameterSchema,
        ParameterDeclaration;
import 'package:flutter3d_foundation/internal.dart'
    show applyExpressionOperator, broadcastExpressionArguments;
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show CompareFunction;
import 'package:flutter3d_shaders/kernel.dart' show WorkgroupSize;

/// One declared parameter: a name, a type and the value a variant that says
/// nothing about it gets.
///
/// **A compile-time constant.** What `gfx-84n` asks the toolchain to generate
/// is "the entry points, the variants and the binding metadata", and a variant
/// *is* a set of parameter values compiled into its own entry point.
///
/// **What this is not is the only way a value could reach the shader**, and an
/// earlier version of this comment said it was. It claimed a parameter that
/// changed per frame would need a new uniform block per material, which the
/// engine could not have. The engine already has one: `RenderMaterial.parameters`
/// is bound as `MaterialParams` to the fragment stage, and since `gfx-86n` to
/// a vertex stage the material brought as well. A runtime parameter in this
/// language would be a member of that block; it is not written, and the reason
/// is scope rather than impossibility.
final class MaterialParameter {
  /// A parameter [name] of [type] defaulting to [defaultValue]; a `param`
  /// unless [uniform].
  const MaterialParameter(
    this.name,
    this.type,
    this.defaultValue, {
    this.uniform = false,
    this._block,
    this.count,
  });

  /// The parameter's name as the source declares it, and what a variant
  /// sets it by.
  final String name;

  /// The parameter's type: a `float` or a vector of up to four. For an
  /// array, the type of each element.
  final ExpressionType type;

  /// [width] numbers: as many as [type] has components, or for an array
  /// every element in a lane of four.
  final List<double> defaultValue;

  /// How many elements the parameter has when it is a fixed-length array —
  /// `uniform vec3 palette[4] = …;`, version 5 — or null for one value.
  ///
  /// **Laid out as std140 lays an array out**: every element in a lane of
  /// four floats, whatever its type, so `float weights[8]` is 32 numbers
  /// with each weight first in its lane. That is the value a draw sets, the
  /// list a block is filled from, on every backend alike.
  final int? count;

  /// How many floats a value of this parameter takes: [type]'s components,
  /// or four for each element of an array.
  int get width => switch (count) {
    final elements? => elements * 4,
    null => type.components,
  };

  /// Declared with `uniform` rather than `param` — `P8`: not folded, but a
  /// member of the `MaterialParams` block, read from `RenderMaterial.parameters`
  /// on every draw, so a game sets it without a second entry point. A
  /// variant cannot set one; [defaultValue] is what a material that names
  /// no value is given.
  final bool uniform;

  /// The uniform block a [uniform] is a member of: [materialParametersBlock]
  /// unless the source names one of the material's own — `uniform(Hair)
  /// vec3 tint = …;`, version 2 (D21). Null for a `param`, which is in no
  /// block.
  String? get block => uniform ? _block ?? materialParametersBlock : null;
  final String? _block;
}

/// The block every `uniform` is a member of unless it names another, and
/// the one `RenderMaterial.parameterBlock` names by default.
const String materialParametersBlock = 'MaterialParams';

/// One texture slot the material samples, by the name the engine binds it
/// under.
final class MaterialTextureSlot {
  /// The slot the source calls [name], bound under [bindingName].
  const MaterialTextureSlot(this.name, this.bindingName);

  /// What the source calls it.
  final String name;

  /// What the engine binds — `base_color_texture` and the rest — or, for a
  /// texture of the material's own ([isOwn], version 2), `material_<name>`,
  /// the name `RenderMaterial.extraTextures` hands it under.
  final String bindingName;

  /// Whether this is a texture of the material's own rather than one of the
  /// engine's five — `texture fur;` in a surface, version 2 (D21): a slot in
  /// the material's [MaterialSlotTable], which the emitted stage declares
  /// and each backend's binding plan binds.
  bool get isOwn => bindingName.startsWith(materialOwnTexturePrefix);
}

/// The surface buffer as a full-screen stage's `sampleDepth` reads it —
/// version 5: its depth along the view axis in `a`, bound under the name the
/// stage binds it under for `sceneDepth`.
const MaterialTextureSlot materialSurfaceDepthSlot = MaterialTextureSlot(
  'surface',
  'surface_texture',
);

/// What the binding of a texture of a material's own starts with:
/// `texture fur;` is bound as `material_fur`.
const String materialOwnTexturePrefix = 'material_';

/// One value the fragment body can read.
///
/// The set is the intersection of what `surface.glsl`'s `Surface` carries and
/// what `cpu_shaders_surface.dart`'s `Surface` carries, which is the same
/// struct written twice — so an input here is a field both already have, never
/// something one side would have to compute.
final class MaterialInput {
  /// An input [name] of [type], read in GLSL by [glsl], present from
  /// language version [since].
  const MaterialInput(this.name, this.type, this.glsl, {required this.since});

  /// The name a material body reads it by: `uv`, `normal`.
  final String name;

  /// The value's type: a `float` or a vector of up to four.
  final ExpressionType type;

  /// The GLSL that reads it, given a `Surface s` in scope.
  final String glsl;

  /// The language version it arrived in: a source of an older `f3dmat N`
  /// neither reads it nor has the name taken from it.
  ///
  /// **How a minor adds an input without refusing a source that parsed
  /// before.** A name is refused for a declaration or a `let` only where the
  /// source's version has the input, so `let tangent = …` in an `f3dmat 3`
  /// file stays legal when a later version adds a `tangent` input. Required,
  /// so no entry of any list can be added without saying it.
  final int since;
}

/// Every input, and the single list of them.
///
/// The software backend's evaluator has to know each one by name, and a test
/// walks this list to check that it does — a backend that silently returned
/// zero for an input it had not heard of would draw a material that is subtly
/// wrong on one backend only.
const List<MaterialInput> materialInputs = <MaterialInput>[
  MaterialInput('albedo', ExpressionType.vec3, 's.albedo', since: 1),
  MaterialInput('alpha', ExpressionType.float, 's.alpha', since: 1),
  MaterialInput('normal', ExpressionType.vec3, 's.n', since: 1),
  MaterialInput('view', ExpressionType.vec3, 's.v', since: 1),
  MaterialInput('nDotV', ExpressionType.float, 's.n_dot_v', since: 1),
  MaterialInput('metallic', ExpressionType.float, 's.metallic', since: 1),
  MaterialInput('roughness', ExpressionType.float, 's.roughness', since: 1),
  MaterialInput('occlusion', ExpressionType.float, 's.occlusion', since: 1),
  MaterialInput('emissive', ExpressionType.vec3, 's.emissive', since: 1),
  MaterialInput('ambient', ExpressionType.vec3, 's.ambient', since: 1),
  MaterialInput('uv', ExpressionType.vec2, 'v_texcoord', since: 1),
  MaterialInput('world', ExpressionType.vec3, 'v_world_position', since: 1),
  // `P8`: an instance's own four numbers, `InstancedMeshNode.setInstanceData`
  // — nought for a draw that is not instanced. The emitted stage declares
  // the varying only when the source reads it.
  MaterialInput('instance', ExpressionType.vec4, 'v_instance', since: 1),
];

/// What the `light` block reads about the one light it is shading for, on
/// top of [materialInputs] — `P8`, the lighting hook.
///
/// `surface.glsl`'s `LightSample` and `cpu_shaders_lighting.dart`'s, the same
/// struct written twice, as the surface inputs are. Read only inside the
/// block: outside it there is no one light to read them of.
const List<MaterialInput> materialLightInputs = <MaterialInput>[
  MaterialInput('lightDir', ExpressionType.vec3, 'light.l', since: 1),
  MaterialInput('halfDir', ExpressionType.vec3, 'light.h', since: 1),
  MaterialInput('nDotL', ExpressionType.float, 'light.n_dot_l', since: 1),
  MaterialInput('nDotH', ExpressionType.float, 'light.n_dot_h', since: 1),
  MaterialInput('vDotH', ExpressionType.float, 'light.v_dot_h', since: 1),
  // Version 3: the light's type code, the first `vec4`'s `w` of its row
  // (directional 0, point 1, spot 2, area 3, a plugin's own from 16), and
  // the row's last `vec4`, which a plugin's `LightTypeHook` packs.
  MaterialInput('lightKind', ExpressionType.float, 'f3d_light_kind', since: 3),
  MaterialInput(
    'lightParams',
    ExpressionType.vec4,
    'f3d_light_params',
    since: 3,
  ),
];

/// What a `light` block reads beside [materialInputs] and
/// [materialLightInputs] in a material lit by the engine's standard model
/// (`lighting standard;`) — version 4: `standard`, the standard model's own
/// answer to this light, which the block returns as it is or changes. The
/// engine multiplies what it returns by the light's radiance, `n·l` and
/// shadow, as it does the standard model's.
const MaterialInput materialStandardLightInput = MaterialInput(
  'standard',
  ExpressionType.vec3,
  'f3d_standard',
  since: 4,
);

/// What a `surface` block may write in a material lit by the standard model
/// — version 4, with `out name = value;`: the surface the model lights,
/// after the engine has read it and applied its maps, before any light. A
/// field the block does not write keeps the engine's value; a written
/// `normal` is made unit length and the view's cosine taken again.
const List<MaterialInput> materialSurfaceOutputs = <MaterialInput>[
  MaterialInput('albedo', ExpressionType.vec3, 's.albedo', since: 4),
  MaterialInput('alpha', ExpressionType.float, 's.alpha', since: 4),
  MaterialInput('normal', ExpressionType.vec3, 's.n', since: 4),
  MaterialInput('metallic', ExpressionType.float, 's.metallic', since: 4),
  MaterialInput('roughness', ExpressionType.float, 's.roughness', since: 4),
  MaterialInput('occlusion', ExpressionType.float, 's.occlusion', since: 4),
  MaterialInput('emissive', ExpressionType.vec3, 's.emissive', since: 4),
];

/// The lighting a material can name with `lighting <name>;` — version 4:
/// `standard`, the engine's metal-rough model, into which the material's
/// `surface`, `light` and `lighttype` declarations inject. A material that
/// names none lights itself, as every material before version 4 did.
const String materialStandardLighting = 'standard';

/// What a `light` block's `lighttype tube = acme.tube;` declaration reads
/// as `tube`: one while the block shades a light of that type, nought
/// otherwise — version 3. The code is the renderer's, handed out in
/// registration order, so the material binds it by the type's name
/// ([materialLightTypeMember]) and the renderer fills the member.
MaterialInput materialLightTypeInput(String name) =>
    MaterialInput(name, ExpressionType.float, 'f3d_is_$name', since: 3);

/// The `MaterialParams` member a `lighttype` declaration named [name]
/// holds its type's code in: what `LightingModel.lightTypeMembers` maps to
/// the type's name, and the renderer fills from `LightTypes.codeNamed`.
String materialLightTypeMember(String name) => 'f3d_lighttype_$name';

/// What a fragment body of version 2 reads of the scene behind it — item 9
/// of `tasks/1.0-scope-additions.md`, for soft edges, fog and water.
///
/// **Only a translucent material reads them**, and the parser holds it to
/// that: the scene behind a surface is the opaque half's depth, which the
/// engine lends a translucent draw after that half is done. `sceneDepth` is
/// how far the opaque surface behind this fragment lies along the view axis,
/// in metres, and a million where nothing was drawn behind — the sky is far;
/// `viewDepth` is this fragment's own depth along the same axis, so
/// `sceneDepth - viewDepth` is the thickness of what lies between;
/// `scenePosition` is where, in the world, that opaque surface is.
const List<MaterialInput> materialSceneInputs = <MaterialInput>[
  MaterialInput(
    'sceneDepth',
    ExpressionType.float,
    'f3d_scene_depth',
    since: 2,
  ),
  MaterialInput('viewDepth', ExpressionType.float, 'f3d_view_depth', since: 2),
  MaterialInput(
    'scenePosition',
    ExpressionType.vec3,
    'f3d_scene_position',
    since: 2,
  ),
];

/// What a `vertex` block reads — version 2.
///
/// The vertex as the engine has it once morphed, and skinned on a skinned
/// draw: `position` and `objectNormal` in the mesh's own space (the pose's,
/// for a skinned mesh), `world` and `normal` after the model transform, the
/// first texture coordinate, the vertex colour, and `origin`, the model
/// transform's translation — where the object stands, so a field of grass
/// sways out of step blade by blade.
///
/// **On an instanced draw** (version 3) `position` and `objectNormal` are in
/// the node's space after the instance's transform, `world` after both,
/// `color` is the vertex's own (the instance's colour multiplies it after
/// the block), and `instance` is the instance's four numbers. On a
/// lightmapped draw `color` is white: the attribute holds the lightmap's
/// coordinate there.
const List<MaterialInput> materialVertexInputs = <MaterialInput>[
  MaterialInput('position', ExpressionType.vec3, 'f3d_position', since: 2),
  MaterialInput(
    'objectNormal',
    ExpressionType.vec3,
    'f3d_object_normal',
    since: 2,
  ),
  MaterialInput('world', ExpressionType.vec3, 'f3d_world', since: 2),
  MaterialInput('normal', ExpressionType.vec3, 'f3d_normal', since: 2),
  MaterialInput('uv', ExpressionType.vec2, 'texcoord', since: 2),
  MaterialInput('color', ExpressionType.vec4, 'color', since: 2),
  // Version 3: an instance's own four numbers on an instanced draw
  // (`InstancedMeshNode.setInstanceData`), nought on every other.
  MaterialInput('instance', ExpressionType.vec4, 'f3d_instance', since: 3),
  MaterialInput(
    'origin',
    ExpressionType.vec3,
    'frame_info.model[3].xyz',
    since: 2,
  ),
];

/// What a `vertex` block may write, with `out name = value;` — version 2.
///
/// `position` is the vertex in the mesh's own space, which the model
/// transform then carries into the world; `world` is where it ends up, the
/// transform already applied; one or the other, not both. `normal` is the
/// world-space normal the surface is lit by. What the block does not write
/// keeps the engine's own answer.
const List<MaterialInput> materialVertexOutputs = <MaterialInput>[
  MaterialInput('position', ExpressionType.vec3, 'f3d_out_position', since: 2),
  MaterialInput('world', ExpressionType.vec3, 'f3d_out_world', since: 2),
  MaterialInput('normal', ExpressionType.vec3, 'f3d_out_normal', since: 2),
];

/// What an `ambient` block reads on top of [materialInputs] — version 2:
/// the level's baked light at this fragment, which the engine's own ambient
/// adds to the hemisphere.
const List<MaterialInput> materialAmbientInputs = <MaterialInput>[
  MaterialInput('lightmap', ExpressionType.vec3, 'f3d_lightmap', since: 2),
];

/// What a `composite` block reads on top of [materialInputs] — version 2:
/// the lights gathered through the `light` block, and the light the
/// `ambient` block (or the engine's own ambient) gave, neither yet under the
/// occlusion.
const List<MaterialInput> materialCompositeInputs = <MaterialInput>[
  MaterialInput('direct', ExpressionType.vec3, 'f3d_direct', since: 2),
  MaterialInput('indirect', ExpressionType.vec3, 'f3d_indirect', since: 2),
];

/// What a `fullscreen` stage's fragment body reads — version 2: where on the
/// screen it is, nought to one from the top left, and the depth the scene
/// left there along the view axis, in metres, a million where nothing was
/// drawn. The picture itself is the texture `scene`, read with
/// `sample(scene, uv)`.
const List<MaterialInput> materialFullscreenInputs = <MaterialInput>[
  MaterialInput('uv', ExpressionType.vec2, 'v_uv', since: 2),
  MaterialInput(
    'sceneDepth',
    ExpressionType.float,
    'f3d_scene_depth',
    since: 2,
  ),
];

/// What a `compute` stage's kernel reads — version 2: the texel of its
/// target this invocation writes, the target's size in texels, and the
/// texel's centre as nought to one.
const List<MaterialInput> materialComputeInputs = <MaterialInput>[
  MaterialInput('cell', ExpressionType.vec2, 'f3d_cell', since: 2),
  MaterialInput('size', ExpressionType.vec2, 'f3d_size', since: 2),
  MaterialInput('uv', ExpressionType.vec2, 'f3d_uv', since: 2),
];

/// The `MaterialParams` member a version 5 stage reads the frame from: x
/// the frame's time in seconds, y the seconds since the frame before, z the
/// frame's number, and w the target's rows where its row zero is the
/// bottom (nought where it is the top), which turns `gl_FragCoord` into
/// [materialFragCoordInput].
///
/// **A member the renderer fills, as a `lighttype`'s code is.** The parser
/// declares it, a `vec4` at nought, in a source that reads [materialFrameInputs]
/// or `fragCoord`, so every backend binds it as it binds the material's own
/// uniforms; the renderer writes it on every draw over whatever the
/// material holds, from `MaterialTime` in the frame's settings or its own
/// clock. A typed accessor leaves it out, as it leaves every `f3d_` member.
const String materialFrameMember = 'f3d_frame';

/// What the `MaterialParams` member of a `globals` declaration starts with
/// — version 5: `globals { float wind = 0.0; }` is the member
/// `f3d_global_wind`, at the default the declaration gives, which the
/// renderer writes over with the frame's `MaterialGlobals` value for `wind`
/// where it has one.
const String materialGlobalPrefix = 'f3d_global_';

/// The `MaterialParams` members a version 5 `vertex` block reads the camera
/// from, by the input each answers: `cameraPosition`, `cameraRight` and
/// `cameraUp` in scene space, and `viewport` in pixels. Declared by the
/// parser in a source that reads them and filled by the renderer, as
/// [materialFrameMember] is.
const Map<String, String> materialCameraMembers = <String, String>{
  'cameraPosition': 'f3d_camera_position',
  'cameraRight': 'f3d_camera_right',
  'cameraUp': 'f3d_camera_up',
  'viewport': 'f3d_viewport',
};

/// What every block of a surface and a full-screen stage reads of the frame
/// it is drawn in — version 5: `time`, the frame's time in seconds, which a
/// view takes from its `TimeSource`, so a replay draws what it drew;
/// `deltaTime`, the seconds since the frame before; and `frame`, the
/// frame's number, a whole number held as a float. Each is a component of
/// [materialFrameMember]. A kernel reads none: it computes a texture, not a
/// frame.
const List<MaterialInput> materialFrameInputs = <MaterialInput>[
  MaterialInput(
    'time',
    ExpressionType.float,
    'material_params.f3d_frame.x',
    since: 5,
  ),
  MaterialInput(
    'deltaTime',
    ExpressionType.float,
    'material_params.f3d_frame.y',
    since: 5,
  ),
  MaterialInput(
    'frame',
    ExpressionType.float,
    'material_params.f3d_frame.z',
    since: 5,
  ),
];

/// Where on its target the fragment being shaded is, in pixels from the top
/// left, at the pixel's centre — version 5: the fragment body, the light,
/// ambient, composite and surface blocks, and a full-screen stage. Counted
/// from the top on every backend, so a screen-space pattern (a dither, a
/// hatch, scan lines) lands on the same rows on WebGL2 as on Metal.
const MaterialInput materialFragCoordInput = MaterialInput(
  'fragCoord',
  ExpressionType.vec2,
  'FragCoordFromTop(material_params.f3d_frame.w)',
  since: 5,
);

/// What a `vertex` block reads of the camera it is drawn for — version 5,
/// for what faces the eye: a billboard, a glyph, a halo. `cameraPosition`
/// is where the camera is, `cameraRight` and `cameraUp` its unit axes, all
/// in scene space as `world` is; `viewport` the view's size in pixels. In
/// the shadow passes and the depth pre-draw they stay the first view's, so a
/// billboard casts the shadow of what is drawn rather than of a card turned
/// to the light. Each is [materialCameraMembers]' member.
const List<MaterialInput> materialCameraInputs = <MaterialInput>[
  MaterialInput(
    'cameraPosition',
    ExpressionType.vec3,
    'material_params.f3d_camera_position',
    since: 5,
  ),
  MaterialInput(
    'cameraRight',
    ExpressionType.vec3,
    'material_params.f3d_camera_right',
    since: 5,
  ),
  MaterialInput(
    'cameraUp',
    ExpressionType.vec3,
    'material_params.f3d_camera_up',
    since: 5,
  ),
  MaterialInput(
    'viewport',
    ExpressionType.vec2,
    'material_params.f3d_viewport',
    since: 5,
  ),
];

/// What a source is — version 2 adds the two kinds after `material`.
///
/// * [surface], `material`: a surface the engine draws a mesh with.
/// * [fullscreen]: one full-screen fragment stage over the picture — what a
///   `FullscreenEffect` and a plugin's render step draw.
/// * [compute]: a kernel run once per texel of a storage texture it writes.
///
/// A `final class` with const instances, for [ExpressionType]'s reason.
final class MaterialStageKind {
  const MaterialStageKind._(this.name);

  /// A surface the engine draws a mesh with, opened by `material`.
  static const MaterialStageKind surface = MaterialStageKind._('material');

  /// One full-screen fragment stage over the picture.
  static const MaterialStageKind fullscreen = MaterialStageKind._('fullscreen');

  /// A kernel run once per texel of a storage texture it writes.
  static const MaterialStageKind compute = MaterialStageKind._('compute');

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<MaterialStageKind> values = <MaterialStageKind>[
    surface,
    fullscreen,
    compute,
  ];

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static MaterialStageKind? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// Every kind this version knows, in declaration order.
  static const List<MaterialStageKind> all = <MaterialStageKind>[
    surface,
    fullscreen,
    compute,
  ];

  /// The word the source opens with.
  final String name;

  @override
  String toString() => name;
}

/// How a surface is combined with what is behind it — a `state` block's
/// `blend` — version 2.
///
/// [opaque], [mask] and [hashed] are `MaterialAlphaMode`'s three that write
/// depth; [alpha] is its blend, over straight colour; [additive] adds the
/// colour, times its alpha, to what is there; [premultiplied] is over on a
/// colour the material already multiplied by its alpha.
final class MaterialBlend {
  const MaterialBlend._(this.name, {required this.translucent});

  /// Covers what is behind it and writes depth; alpha is ignored.
  static const MaterialBlend opaque = MaterialBlend._(
    'opaque',
    translucent: false,
  );

  /// Cut away where alpha is below the cutoff, opaque elsewhere.
  static const MaterialBlend mask = MaterialBlend._('mask', translucent: false);

  /// Cut away by alpha against a noise threshold anchored to world
  /// position, so coverage dithers rather than blends; writes depth.
  static const MaterialBlend hashed = MaterialBlend._(
    'hashed',
    translucent: false,
  );

  /// Over what is behind it by alpha, on straight colour.
  static const MaterialBlend alpha = MaterialBlend._(
    'alpha',
    translucent: true,
  );

  /// Adds the colour, times its alpha, to what is behind it.
  static const MaterialBlend additive = MaterialBlend._(
    'additive',
    translucent: true,
  );

  /// Over what is behind it, on a colour already multiplied by its alpha.
  static const MaterialBlend premultiplied = MaterialBlend._(
    'premultiplied',
    translucent: true,
  );

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<MaterialBlend> values = <MaterialBlend>[
    opaque,
    mask,
    hashed,
    alpha,
    additive,
    premultiplied,
  ];

  /// Every blend this version knows, in declaration order.
  static const List<MaterialBlend> all = <MaterialBlend>[
    opaque,
    mask,
    hashed,
    alpha,
    additive,
    premultiplied,
  ];

  /// Returns the blend a `state` block calls [name], or null for a word
  /// this version does not know.
  static MaterialBlend? byName(String name) {
    for (final blend in all) {
      if (blend.name == name) return blend;
    }
    return null;
  }

  /// What the `state` block calls it.
  final String name;

  /// Whether it is drawn in the transparent half, over what is behind it.
  final bool translucent;

  @override
  String toString() => name;
}

/// The depth tests a `state` block's `depthCompare` names, and the
/// [CompareFunction] each becomes.
///
/// **An explicit table, not `CompareFunction.values.byName`.** The words are
/// the file's, and they were the Dart names of the values on the day the
/// language was written; a rename of a value in a later release must not
/// change which word a `.f3dmat` file has to say. A new compare function gets
/// a new word here, and an old word never changes meaning.
const Map<String, CompareFunction> materialDepthCompareWire =
    <String, CompareFunction>{
      'never': CompareFunction.never,
      'less': CompareFunction.less,
      'equal': CompareFunction.equal,
      'lessEqual': CompareFunction.lessEqual,
      'greater': CompareFunction.greater,
      'notEqual': CompareFunction.notEqual,
      'greaterEqual': CompareFunction.greaterEqual,
      'always': CompareFunction.always,
    };

/// The words of [materialDepthCompareWire], in its order.
const List<String> materialDepthCompares = <String>[
  'never',
  'less',
  'equal',
  'lessEqual',
  'greater',
  'notEqual',
  'greaterEqual',
  'always',
];

/// The furthest a `state` block's `depthLayer` reaches either way.
const int materialDepthLayerLimit = 16;

/// What a material's `state` block says — version 2: how it is drawn, and
/// which light its stage leaves out.
///
/// **Two kinds of setting in one block.** Everything but the last two is
/// draw state, which `BundledMaterials.material` copies onto the `RenderMaterial`
/// it makes — a game can still change it there. [environment] and
/// [directional] are compile-time switches: they change the stage itself, so
/// they are answered once, here, and nothing at run time turns them back on.
///
/// Null is "the file says nothing", which leaves `RenderMaterial`'s own default.
final class MaterialFileState {
  /// A `state` block saying only the settings given; the two switches
  /// default to on.
  const MaterialFileState({
    this.blend,
    this.cutoff,
    this.depthWrite,
    this.depthTest,
    this.depthCompare,
    this.alphaToCoverage,
    this.doubleSided,
    this.depthLayer,
    this.effectsDepth,
    this.environment = true,
    this.directional = true,
  });

  /// A file with no `state` block.
  static const MaterialFileState none = MaterialFileState();

  /// How the surface combines with what is behind it.
  final MaterialBlend? blend;

  /// The alpha a [MaterialBlend.mask] surface is cut at, nought to one.
  final double? cutoff;

  /// Whether the surface writes depth.
  final bool? depthWrite;

  /// `off` is a depth test that always passes — `depthCompare always`.
  final bool? depthTest;

  /// One of [materialDepthCompares].
  final String? depthCompare;

  /// A masked edge as multisample coverage — `RenderMaterial.alphaToCoverage`.
  final bool? alphaToCoverage;

  /// Whether back faces are drawn too.
  final bool? doubleSided;

  /// Which of two coplanar surfaces wins — `RenderMaterial.depthLayer`.
  final int? depthLayer;

  /// Whether a translucent surface puts its depth and normal into the
  /// surface buffer the screen-space effects read — `RenderMaterial.effectsDepth`.
  final bool? effectsDepth;

  /// False compiles the environment's light out of `lit`: the hemisphere,
  /// the irradiance field and the lightmap. A switch, not draw state.
  final bool environment;

  /// False compiles the directional lights — the sun — out of `lit`. A
  /// switch, not draw state.
  final bool directional;

  /// Whether the blend draws the surface in the transparent half.
  bool get isTranslucent => blend?.translucent ?? false;
}

/// The surface lit as the engine lights it, through the material's own
/// `light` block — `P8`. Read in the fragment body of a material that has
/// one.
///
/// **Everything a lit model of the engine's adds up, not the lights alone**:
/// every light through the block, by its radiance, `n·l` and shadow, then the
/// ambient and the lightmap, then the emissive, with the occlusion over the
/// first two — what `lambert.frag` writes. Whole, because a compiled shader
/// keeps a sampler only if something reads it, and the engine binds the maps
/// and the shadow atlases to a lit model: a material whose output skipped
/// the emissive would leave its map unread and the bind refused. A material
/// adds to it what is not lighting — a rim, a glow.
const MaterialInput materialLitInput = MaterialInput(
  'lit',
  ExpressionType.vec3,
  'lit',
  since: 1,
);

/// The builtins a material may call: the sixteen of version 1 (`dot`,
/// `length`, `normalize`, `mix`, `clamp`, `smoothstep`, `step`, `pow`,
/// `min`, `max`, `abs`, `sqrt`, `floor`, `fract`, `sin` and `cos`), and the
/// five version 5 adds: `exp`, `atan2`, [materialReflect],
/// [materialRefract] and [materialCross].
///
/// **Fewer than the expression language has**, because each one is also a
/// word every backend's shading language must have, under its name or one
/// the emitter writes (`atan2` is GLSL's two-argument `atan`). A name
/// outside this list, or of a version after the source's, stays free for a
/// `let`, as it always was.
const List<ExpressionBuiltin> materialBuiltins = <ExpressionBuiltin>[
  ExpressionBuiltin.dot,
  ExpressionBuiltin.length,
  ExpressionBuiltin.normalize,
  ExpressionBuiltin.mix,
  ExpressionBuiltin.clamp,
  ExpressionBuiltin.smoothstep,
  ExpressionBuiltin.step,
  ExpressionBuiltin.pow,
  ExpressionBuiltin.min,
  ExpressionBuiltin.max,
  ExpressionBuiltin.abs,
  ExpressionBuiltin.sqrt,
  ExpressionBuiltin.floor,
  ExpressionBuiltin.fract,
  ExpressionBuiltin.sin,
  ExpressionBuiltin.cos,
  ExpressionBuiltin.exp,
  ExpressionBuiltin.atan2,
  materialReflect,
  materialRefract,
  materialCross,
];

/// `reflect(i, n)`: the direction `i` leaves a surface of unit normal `n`
/// in, `i - 2·dot(n, i)·n`, as GLSL and WGSL compute it — version 5. Two
/// vectors of one width.
const ExpressionBuiltin materialReflect = ExpressionBuiltin(
  'reflect',
  arity: 2,
  apply: _reflect,
  dimension: _pureVectors,
  units: 'takes two vectors of one width',
  componentWise: false,
);

/// `refract(i, n, eta)`: the direction `i` goes on in through a surface of
/// unit normal `n`, by the ratio `eta` of the two indices of refraction,
/// and nought past the critical angle — GLSL's and WGSL's — version 5. Two
/// vectors of one width and a float.
const ExpressionBuiltin materialRefract = ExpressionBuiltin(
  'refract',
  arity: 3,
  apply: _refract,
  dimension: _refractArguments,
  units: 'takes two vectors of one width and a float',
);

/// `cross(a, b)`: the cross product of two `vec3`s — version 5.
const ExpressionBuiltin materialCross = ExpressionBuiltin(
  'cross',
  arity: 2,
  apply: _cross,
  dimension: _threes,
  units: 'takes two vec3s',
  componentWise: false,
);

Dimension? _pureVectors(List<Expression> a) =>
    a[0].type.components > 1 ? Dimension.none : null;

// The parser spreads a float beside a vector for a component-wise builtin,
// which is what lets `eta` be a float at all; this holds `i` and `n` to one
// width and `eta` to a float, the one shape GLSL and WGSL compile. The
// emitters write `eta` as it is, unspread.
Dimension? _refractArguments(List<Expression> a) =>
    a[0].type.components > 1 &&
        a[1].type.components == a[0].type.components &&
        a[2].type.components == 1
    ? Dimension.none
    : null;

Dimension? _threes(List<Expression> a) =>
    a[0].type.components == 3 ? Dimension.none : null;

double _dotOf(List<double> a, List<double> b) {
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    sum += a[i] * b[i];
  }
  return sum;
}

List<double> _reflect(List<List<double>> a) {
  final [i, n] = a;
  final d = 2.0 * _dotOf(n, i);
  return <double>[for (var c = 0; c < i.length; c++) i[c] - d * n[c]];
}

List<double> _refract(List<List<double>> a) {
  // `eta` arrives spread across the width; every component is the float.
  final [i, n, spread] = a;
  final eta = spread[0];
  final d = _dotOf(n, i);
  final k = 1.0 - eta * eta * (1.0 - d * d);
  if (k < 0.0) return List<double>.filled(i.length, 0);
  final along = eta * d + math.sqrt(k);
  return <double>[for (var c = 0; c < i.length; c++) eta * i[c] - along * n[c]];
}

List<double> _cross(List<List<double>> a) {
  final [x, y] = a;
  return <double>[
    x[1] * y[2] - x[2] * y[1],
    x[2] * y[0] - x[0] * y[2],
    x[0] * y[1] - x[1] * y[0],
  ];
}

/// The language version each of [materialBuiltins] arrived in, by name:
/// sixteen are version 1's and five version 5's. A builtin a later version
/// adds is written here with that version, and a source of an older one
/// neither calls it nor has the name taken from a `let` or a parameter of
/// its own.
const Map<String, int> materialBuiltinVersions = <String, int>{
  'dot': 1,
  'length': 1,
  'normalize': 1,
  'mix': 1,
  'clamp': 1,
  'smoothstep': 1,
  'step': 1,
  'pow': 1,
  'min': 1,
  'max': 1,
  'abs': 1,
  'sqrt': 1,
  'floor': 1,
  'fract': 1,
  'sin': 1,
  'cos': 1,
  'exp': 5,
  'atan2': 5,
  'reflect': 5,
  'refract': 5,
  'cross': 5,
};

/// The expression language's [ExpressionVisitor], with a method for each
/// kind a material adds: its inputs, parameters and `let`s, and `sample`.
///
/// **One tree, two languages.** A material's expressions are read by the
/// expression language's parser, so the arithmetic nodes are that
/// language's own ([ExpressionConstant], [ExpressionBinary] and the rest,
/// with [ExpressionType] for their types), and only what a material adds is
/// a kind of its own: [MaterialInputRef], [MaterialParamRef] and
/// [MaterialLocalRef], which are variables to a reader that knows only the
/// expression language, and [MaterialSample]. A kind a later minor adds (or
/// a plugin's own) arrives at [ExpressionVisitor.visitUnknown], so a
/// translator written against 1.0 keeps compiling and refuses the node by
/// name instead of breaking.
///
/// **This is the visitor of the expression language**, so a translator of
/// materials is a translator of that language with four methods more; the
/// three kinds a material never contains (a bare variable, `!` and `? :`)
/// answer [visitUnknown] unless a translator says otherwise.
///
/// Extendable outside this package, and stays so through 1.x.
abstract base class MaterialExpressionVisitor<R> extends ExpressionVisitor<R> {
  /// A const constructor for the visitors that extend this one.
  const MaterialExpressionVisitor();

  /// Answers a read of one of [materialInputs].
  R visitInputRef(MaterialInputRef expression);

  /// Answers a read of a declared parameter not yet folded.
  R visitParamRef(MaterialParamRef expression);

  /// Answers a read of a `let` bound earlier.
  R visitLocalRef(MaterialLocalRef expression);

  /// Answers a `sample(slot, uv)`.
  R visitSample(MaterialSample expression);

  /// Answers one element of a uniform array, `palette[i]` — version 5.
  /// [visitUnknown] unless a translator says otherwise, so a visitor
  /// written before arrays refuses the node by name.
  R visitArrayRead(MaterialArrayRead expression) => visitUnknown(expression);

  /// A variable a material did not bind: none the parser makes.
  @override
  R visitVariable(ExpressionVariable expression) => visitUnknown(expression);

  /// `!`, which a material does not have.
  @override
  R visitNot(ExpressionNot expression) => visitUnknown(expression);

  /// `? :`, which a material does not have.
  @override
  R visitConditional(ExpressionConditional expression) =>
      visitUnknown(expression);
}

/// One of [materialInputs].
final class MaterialInputRef extends ExpressionVariable {
  /// A read of [input], named and typed as it is.
  MaterialInputRef(this.input) : super(input.name, input.type);

  /// The input read.
  final MaterialInput input;

  @override
  R accept<R>(ExpressionVisitor<R> visitor) =>
      visitor is MaterialExpressionVisitor<R>
      ? visitor.visitInputRef(this)
      : visitor.visitVariable(this);
}

/// A declared parameter, before a variant has said what it is.
///
/// Kept as a reference through parsing and folded to a [ExpressionConstant] by
/// [specializeMaterial] — the source is parsed once and every variant is a
/// fold of the same tree, rather than a parse per variant that could differ in
/// some other way than the numbers.
final class MaterialParamRef extends ExpressionVariable {
  /// A read of [parameter], named and typed as it is.
  MaterialParamRef(this.parameter) : super(parameter.name, parameter.type);

  /// The parameter read.
  final MaterialParameter parameter;

  @override
  R accept<R>(ExpressionVisitor<R> visitor) =>
      visitor is MaterialExpressionVisitor<R>
      ? visitor.visitParamRef(this)
      : visitor.visitVariable(this);
}

/// A `let` bound earlier in the body.
final class MaterialLocalRef extends ExpressionVariable {
  /// A read of the `let` called `name`, of type `type`.
  const MaterialLocalRef(super.name, super.type);

  @override
  R accept<R>(ExpressionVisitor<R> visitor) =>
      visitor is MaterialExpressionVisitor<R>
      ? visitor.visitLocalRef(this)
      : visitor.visitVariable(this);
}

/// `sample(slot, uv)`.
///
/// Its own node rather than a [ExpressionBuiltin] because it is the one
/// expression that reads something outside the material: a builtin's
/// [ExpressionBuiltin.apply] takes numbers and returns numbers, and this one
/// needs whatever the backend binds textures with. A reader that knows only
/// the expression language meets it at [ExpressionVisitor.visitUnknown].
final class MaterialSample extends Expression {
  /// A sample of [slot] at [uv], a `vec4`.
  const MaterialSample(this.slot, this.uv) : super(ExpressionType.vec4);

  /// The texture sampled.
  final MaterialTextureSlot slot;

  /// Where it is sampled, a `vec2` texture coordinate.
  final Expression uv;

  @override
  R accept<R>(ExpressionVisitor<R> visitor) =>
      visitor is MaterialExpressionVisitor<R>
      ? visitor.visitSample(this)
      : visitor.visitUnknown(this);
}

/// `palette[i]` — version 5: one element of a uniform array, of the
/// array's element type.
///
/// **The element at the whole part of [index], clamped to the array**, on
/// every backend: an index below nought reads the first element and one
/// past the end the last, as `clamp` and a truncation write it in GLSL,
/// WGSL and the kernel language and as the software evaluator computes it.
/// An index out of range is undefined in GLSL; here it is a colour a
/// reader can predict.
final class MaterialArrayRead extends Expression {
  /// The element of [array] at [index].
  MaterialArrayRead(this.array, this.index) : super(array.type);

  /// The array read: a `uniform` whose [MaterialParameter.count] is set.
  final MaterialParameter array;

  /// Which element, a `float` whose whole part counts from nought.
  final Expression index;

  /// The element [index] picks out of [count] when it is [value]: its
  /// whole part, clamped to `0 … count - 1`.
  static int elementAt(double value, int count) {
    if (value.isNaN || value <= 0) return 0;
    if (value >= count - 1) return count - 1;
    return value.floor();
  }

  @override
  R accept<R>(ExpressionVisitor<R> visitor) =>
      visitor is MaterialExpressionVisitor<R>
      ? visitor.visitArrayRead(this)
      : visitor.visitUnknown(this);
}

/// One statement of a block: a `let`, a `return`, an `out`.
///
/// **An open set, read through a visitor**, for [Expression]'s
/// reason: a statement kind a later minor adds (or a plugin's own) arrives
/// at [MaterialStatementVisitor.visitUnknown], and a translator written
/// against 1.0 refuses it by name rather than breaking.
abstract base class MaterialStatement {
  /// A const constructor for the statements that extend this one.
  const MaterialStatement();

  /// Hands this statement to the [visitor]'s method for its kind;
  /// [MaterialStatementVisitor.visitUnknown] by default.
  R accept<R>(MaterialStatementVisitor<R> visitor) =>
      visitor.visitUnknown(this);
}

/// Something that reads every kind of [MaterialStatement]. One abstract
/// method per kind 1.0 knows; a kind added later defaults to
/// [visitUnknown], as [MaterialExpressionVisitor] explains.
///
/// Extendable outside this package, and stays so through 1.x.
abstract base class MaterialStatementVisitor<R> {
  /// A const constructor for the visitors that extend this one.
  const MaterialStatementVisitor();

  /// Answers a `let`.
  R visitLet(MaterialLet statement);

  /// Answers a `return`.
  R visitReturn(MaterialReturn statement);

  /// Answers an `out`.
  R visitOutput(MaterialOutput statement);

  /// What a kind this visitor has no method for answers.
  R visitUnknown(MaterialStatement statement);
}

/// `let name = expr;` — single assignment, so nothing here is a variable.
final class MaterialLet extends MaterialStatement {
  /// `let` [name] `=` [value].
  const MaterialLet(this.name, this.value);

  /// The name bound, read later as a [MaterialLocalRef].
  final String name;

  /// What it is bound to; its type is the binding's.
  final Expression value;

  @override
  R accept<R>(MaterialStatementVisitor<R> visitor) => visitor.visitLet(this);
}

/// `return expr;` — a `vec4`, rgb being the light the surface emits and a its
/// opacity, which is what `WriteSurface` takes.
final class MaterialReturn extends MaterialStatement {
  /// `return` [value].
  const MaterialReturn(this.value);

  /// What the block answers: a `vec4` for a fragment body, a `vec3` for a
  /// `light`, `ambient` or `composite` block.
  final Expression value;

  @override
  R accept<R>(MaterialStatementVisitor<R> visitor) => visitor.visitReturn(this);
}

/// `out name = expr;` — one of [materialVertexOutputs], written by a
/// `vertex` block — version 2. Each at most once, and the block's only way
/// to say anything: it has no `return`.
final class MaterialOutput extends MaterialStatement {
  /// `out` [output] `=` [value].
  const MaterialOutput(this.output, this.value);

  /// The output written, one of the block's outputs.
  final MaterialInput output;

  /// What is written to it, of the output's type.
  final Expression value;

  @override
  R accept<R>(MaterialStatementVisitor<R> visitor) => visitor.visitOutput(this);
}

/// One step of a material's `updates` block — language version 3: how a
/// parameter value written for a version before [version] changes on the
/// way to it.
///
/// **An open set**: an `abstract base class` whose kinds each say what they
/// do in [apply], so a kind a later minor adds (a unit change, a split of
/// one parameter into two) needs nothing of a reader but to call it.
abstract base class MaterialUpdate {
  /// A step leading to [version].
  const MaterialUpdate(this.version);

  /// The material version this step leads to: it applies to a value
  /// written for any version before it.
  final int version;

  /// [values], keyed by parameter name, after this step. May return
  /// [values] itself, changed.
  Map<String, List<double>> apply(Map<String, List<double>> values);
}

/// `2: rename ink -> inkColor;` — the value of [from] is [to]'s from
/// [version] on.
final class MaterialRenameUpdate extends MaterialUpdate {
  /// A rename of [from] to [to] at `version`.
  const MaterialRenameUpdate(super.version, this.from, this.to);

  /// The parameter's name before `version`.
  final String from;

  /// The parameter's name from `version` on.
  final String to;

  @override
  Map<String, List<double>> apply(Map<String, List<double>> values) {
    final value = values.remove(from);
    if (value != null) values[to] = value;
    return values;
  }

  @override
  String toString() => '$version: rename $from -> $to';
}

/// `3: scale roughness 0.5;` — every component of [name]'s value is
/// multiplied by [factor] from [version] on: a parameter whose meaning
/// changed scale (a roughness that became perceptual, a size in another
/// unit).
final class MaterialScaleUpdate extends MaterialUpdate {
  /// A scale of [name] by [factor] at `version`.
  const MaterialScaleUpdate(super.version, this.name, this.factor);

  /// The parameter whose value is scaled.
  final String name;

  /// What the value is multiplied by: a pure number, a fraction or a
  /// multiple.
  final double factor;

  @override
  Map<String, List<double>> apply(Map<String, List<double>> values) {
    final value = values[name];
    if (value != null) {
      values[name] = <double>[for (final v in value) v * factor];
    }
    return values;
  }

  @override
  String toString() => '$version: scale $name $factor';
}

/// `4: remove sheen;` — [name] has no meaning from [version] on, and an
/// instance's value for it is dropped rather than kept for a parameter
/// that a later version may declare again with another meaning.
final class MaterialRemoveUpdate extends MaterialUpdate {
  /// A removal of [name] at `version`.
  const MaterialRemoveUpdate(super.version, this.name);

  /// The parameter whose value is dropped.
  final String name;

  @override
  Map<String, List<double>> apply(Map<String, List<double>> values) =>
      values..remove(name);

  @override
  String toString() => '$version: remove $name';
}

/// The material language version of a file with no `f3dmat` line: every
/// file written before the line existed.
const int materialLanguageFirstVersion = 1;

/// The version from which a `vertex` block is drawn on instanced and
/// lightmapped draws too, as `<name>VertexInstanced` and
/// `<name>VertexLightmapped`, and reads `instance`. An older source keeps
/// the engine's stages for those draws, as it always had.
const int materialLanguageVariantsVersion = 3;

/// The version of a material that says none (`material Hatch { … }` rather
/// than `material Hatch version 3 { … }`), and of an instance that
/// predates material versions. A material's versions count from it.
const int firstMaterialVersion = 1;

/// An instance written for a version of a material this build does not
/// have: a newer one, or none at all.
final class MaterialVersionException extends Flutter3dFormatException {
  /// The refusal for an instance of [material] written for [written] when
  /// the build has [current].
  const MaterialVersionException(this.material, this.written, this.current);

  /// The material's name.
  final String material;

  /// The version the instance says it was written for.
  final int written;

  /// The version the material is at in this build.
  final int current;

  @override
  String get message => written < firstMaterialVersion
      ? 'an instance of "$material" says it was written for version '
            '$written, and versions count from $firstMaterialVersion'
      : 'an instance of "$material" was written for its version $written, '
            'and this build has version $current: update the material, or '
            'the build, to one that has version $written';

  @override
  String toString() => 'MaterialVersionException: $message';
}

/// A material read from source: its name, what it declares, and its body.
final class MaterialProgram {
  /// A program as the parser builds it; every block not given is absent,
  /// and the program a version 1 surface at material version 1.
  const MaterialProgram({
    required this.name,
    required this.parameters,
    required this.textures,
    required this.body,
    required this.inputsUsed,
    this.light,
    this.languageVersion = materialLanguageFirstVersion,
    this.kind = MaterialStageKind.surface,
    this.state = MaterialFileState.none,
    this.vertex,
    this.ambient,
    this.composite,
    this.workgroupSize = const WorkgroupSize(8, 8, 1),
    this.version = firstMaterialVersion,
    this.updates = const <MaterialUpdate>[],
    this.lightTypes = const <String, String>{},
    this.lighting,
    this.surface,
  });

  /// The material's name as the source declares it: `Glow` for
  /// `material Glow { … }`.
  final String name;

  /// The engine's model the material is lit by — `lighting standard;`,
  /// version 4 ([materialStandardLighting]) — or null for a material that
  /// lights itself through its own `light` and `fragment` blocks.
  ///
  /// **The standard model with injection points.** A material lit by the
  /// standard model is the engine's metal-rough stage, its environment, its
  /// maps and its shadows, with three places of the material's own: its
  /// `surface` block rewrites the surface before any light; its `light`
  /// block answers each light, reading the model's own answer as
  /// `standard`; and a `lighttype` it declares is lit by the model in its
  /// light loop, as a point light, where the engine's own stages skip it.
  /// It has no `fragment` body: the model writes the surface.
  final String? lighting;

  /// Whether the material is lit by the engine's standard model.
  bool get isStandard => lighting == materialStandardLighting;

  /// What the `globals` block declares — version 5: each global's
  /// `MaterialParams` member ([materialGlobalPrefix] and its name), by the
  /// name the block gives it.
  Map<String, MaterialParameter> get globals => <String, MaterialParameter>{
    for (final parameter in parameters)
      if (parameter.name.startsWith(materialGlobalPrefix))
        parameter.name.substring(materialGlobalPrefix.length): parameter,
  };

  /// The `surface` block — version 4, beside `lighting standard`: `let`s
  /// and [MaterialOutput]s of [materialSurfaceOutputs], run once per
  /// fragment before any light. Null for a material without one.
  final List<MaterialStatement>? surface;

  /// Each `lighttype` declaration, version 3: the name the `light` block
  /// reads (one for a light of that type) to the light type's name
  /// (`acme.tube`).
  final Map<String, String> lightTypes;

  /// Whether the `light` block reads the light's row beyond what the
  /// engine samples: `lightKind`, `lightParams` or a `lighttype` — version
  /// 3. Its lights are gathered through the material's own loop, which
  /// hands a plugin's light type to the block rather than skipping it.
  bool get readsLightRow =>
      lightTypes.isNotEmpty ||
      inputsUsed.contains('lightKind') ||
      inputsUsed.contains('lightParams');

  /// What the source declares a draw may set, or folds: each `uniform` and
  /// `param`, with its width and default. A source says no unit yet, so
  /// none is filled in.
  MaterialParameterSchema get schema =>
      MaterialParameterSchema(<ParameterDeclaration>[
        for (final parameter in parameters)
          ParameterDeclaration(
            parameter.name,
            components: parameter.width,
            defaultValue: List<double>.unmodifiable(parameter.defaultValue),
            isUniform: parameter.uniform,
          ),
      ]);

  /// The material language version the source was written in: its
  /// `f3dmat <version>` line, or 1 when it has none. See
  /// `materialLanguageVersion`.
  final int languageVersion;

  /// The material's own version — `material Hatch version 3 { … }`,
  /// language version 3 — or 1 for a material that says none.
  ///
  /// Not the language's: this counts the changes to one material's
  /// parameters (a rename, a new scale), so that what a level or a saved
  /// instance set for an older version is carried forward by [updates]
  /// rather than silently read under the new meaning.
  final int version;

  /// How a parameter value written for an older [version] becomes one for
  /// this version, in the order the `updates` block says them; [lift]
  /// applies them.
  final List<MaterialUpdate> updates;

  /// [values], parameter values an instance set for version [from] of this
  /// material, carried to [version] through every update after [from], in
  /// version order and, within a version, in the order written.
  ///
  /// A value no update names is kept as it is, under its name, so a value
  /// for a parameter this material no longer has is still there for its
  /// reader to report. Throws [MaterialVersionException] for a [from] newer
  /// than [version] or below 1: an instance from a newer material cannot be
  /// read back into an older one.
  Map<String, List<double>> lift(
    Map<String, List<double>> values, {
    required int from,
  }) {
    if (from > version || from < firstMaterialVersion) {
      throw MaterialVersionException(name, from, version);
    }
    // By version, and within a version in the order written.
    // Indices into [updates], so the order written is part of the key.
    final ordered =
        <int>[
          for (var i = 0; i < updates.length; i++)
            if (updates[i].version > from) i,
        ]..sort(
          (a, b) => updates[a].version != updates[b].version
              ? updates[a].version.compareTo(updates[b].version)
              : a.compareTo(b),
        );
    return ordered.fold(
      Map<String, List<double>>.of(values),
      (lifted, step) => updates[step].apply(lifted),
    );
  }

  /// What the source is: a surface, a full-screen stage or a compute
  /// kernel — version 2. Every version 1 file is a surface.
  final MaterialStageKind kind;

  /// The `state` block — version 2. [MaterialFileState.none] without one.
  final MaterialFileState state;

  /// The `vertex` block — version 2: `let`s and [MaterialOutput]s, run for
  /// every vertex in the scene pass, the depth pre-draw and the shadow
  /// passes alike, so geometry it moves casts the shadow it draws. Null for
  /// a material that keeps the engine's vertex stage.
  final List<MaterialStatement>? vertex;

  /// The `ambient` block — version 2: the light the surface takes from its
  /// surroundings, a `vec3`, in place of the engine's
  /// `albedo * (ambient + lightmap)`. Only beside a `light` block.
  final List<MaterialStatement>? ambient;

  /// The `composite` block — version 2: how `lit` is added up from
  /// `direct`, `indirect` and the surface, a `vec3`, in place of the
  /// engine's `(direct + indirect) * occlusion + emissive`. Only beside a
  /// `light` block.
  final List<MaterialStatement>? composite;

  /// A [MaterialStageKind.compute] kernel's workgroup — its `workgroup x
  /// y` or `workgroup x y z` line, eight by eight by one without one.
  final WorkgroupSize workgroupSize;

  /// Each `param` and `uniform` the source declares, in declaration order.
  final List<MaterialParameter> parameters;

  /// Each texture the source samples or declares, in declaration order.
  final List<MaterialTextureSlot> textures;

  /// The fragment body's statements, ending in a [MaterialReturn]; empty
  /// for a material lit by the standard model.
  final List<MaterialStatement> body;

  /// The `light` block, or null for a material that gathers no lights —
  /// `P8`. Run once per light, its return a `vec3`: how the surface responds
  /// to that light, which the engine multiplies by the light's radiance, its
  /// `n·l` and its shadow, as it does `ShadeLight` of every lit model. The
  /// sum reaches the fragment body as [materialLitInput].
  final List<MaterialStatement>? light;

  /// Which of [materialInputs] the body actually reads.
  ///
  /// **This is the binding metadata `gfx-84n` asks the toolchain to
  /// generate.** `LightingModel`'s `uses…` flags are declared by hand today,
  /// with a comment saying reflection cannot answer the question — a uniform
  /// block is reported present because the GLSL declared it, even when the
  /// compiled shader binds nothing for it, and binding that phantom block
  /// segfaults inside Metal. A material whose source this package parsed does
  /// not have that problem: what it reads is what is written down.
  final Set<String> inputsUsed;

  /// Whether the stage gathers lights: a surface with a `light` block, or
  /// one lit by the engine's standard model.
  bool get isLit => light != null || isStandard;

  /// Whether the fragment body reads the scene behind it —
  /// [materialSceneInputs], or a full-screen stage's `sceneDepth`.
  bool get readsSceneDepth =>
      inputsUsed.contains('sceneDepth') || inputsUsed.contains('scenePosition');

  /// The vertex stage the build makes of the `vertex` block, or null for a
  /// material without one: the material's name with `Vertex` after it. The
  /// skinned half is this with `Skinned` after it, as `LightingModel`'s
  /// `vertexShaderName` says.
  String? get vertexStageName => vertex == null ? null : '${name}Vertex';

  /// Returns the parameter declared as [name], or null when there is none.
  MaterialParameter? parameter(String name) {
    for (final parameter in parameters) {
      if (parameter.name == name) return parameter;
    }
    return null;
  }
}

/// One compiled entry point: a program with its parameters pinned.
///
/// The name is the entry point a `LightingModel` asks the bundle for, so two
/// variants of one source are two shaders on the GPU and two stages on the
/// software backend — which is what they have to be, since a parameter is a
/// constant folded into the code.
final class MaterialVariant {
  /// A variant named [name], setting [values]; none by default.
  const MaterialVariant(this.name, {this.values = const {}});

  /// The entry point the variant compiles to, and what a `LightingModel`
  /// asks the bundle for.
  final String name;

  /// Parameter name to value. Anything not named keeps its default; a
  /// `uniform` cannot be named here.
  final Map<String, List<double>> values;
}

/// [program] with [variant]'s parameter values folded in, ready to emit or to
/// evaluate.
///
/// **Folding is what makes a variant an entry point rather than a setting.**
/// Every [MaterialParamRef] becomes the number the variant gives it, and a
/// subtree that is then entirely constant collapses — so `pow(x, rimPower)`
/// with `rimPower = 2.0` reaches the GPU as `pow(x, 2.0)` and reaches the
/// software backend as the same multiplication, from one decision.
///
/// Throws [ArgumentError] for a value of the wrong width or a name the program
/// does not declare: a variant that set `rimPowr` would otherwise compile to
/// the default and look like the parameter not working.
MaterialProgram specializeMaterial(
  MaterialProgram program,
  MaterialVariant variant,
) {
  for (final MapEntry(:key, :value) in variant.values.entries) {
    final parameter = program.parameter(key);
    if (parameter == null) {
      throw ArgumentError(
        'Variant "${variant.name}" sets "$key", which '
        '"${program.name}" does not declare.',
      );
    }
    if (value.length != parameter.type.components) {
      throw ArgumentError(
        'Variant "${variant.name}" gives "$key" ${value.length} components, '
        'and it is a ${parameter.type}.',
      );
    }
  }

  for (final key in variant.values.keys) {
    if (program.parameter(key)!.uniform) {
      throw ArgumentError(
        'Variant "${variant.name}" sets "$key", which "${program.name}" '
        'declares as a uniform: set it on the material, in '
        'Material.parameters, rather than in a variant.',
      );
    }
  }

  final folder = _Folder(variant);
  List<MaterialStatement> fold(
    List<MaterialStatement> body,
  ) => <MaterialStatement>[
    for (final statement in body) statement.accept(_StatementFolder(folder)),
  ];

  List<MaterialStatement>? foldOptional(List<MaterialStatement>? body) =>
      body == null ? null : fold(body);

  return MaterialProgram(
    name: variant.name,
    parameters: program.parameters,
    textures: program.textures,
    body: fold(program.body),
    light: foldOptional(program.light),
    vertex: foldOptional(program.vertex),
    ambient: foldOptional(program.ambient),
    composite: foldOptional(program.composite),
    inputsUsed: program.inputsUsed,
    languageVersion: program.languageVersion,
    kind: program.kind,
    state: program.state,
    workgroupSize: program.workgroupSize,
    version: program.version,
    updates: program.updates,
    lightTypes: program.lightTypes,
    lighting: program.lighting,
    surface: foldOptional(program.surface),
  );
}

/// Each statement with its expression folded by [folder].
final class _StatementFolder
    extends MaterialStatementVisitor<MaterialStatement> {
  const _StatementFolder(this.folder);

  final _Folder folder;

  @override
  MaterialStatement visitLet(MaterialLet statement) =>
      MaterialLet(statement.name, statement.value.accept(folder));

  @override
  MaterialStatement visitReturn(MaterialReturn statement) =>
      MaterialReturn(statement.value.accept(folder));

  @override
  MaterialStatement visitOutput(MaterialOutput statement) =>
      MaterialOutput(statement.output, statement.value.accept(folder));

  @override
  MaterialStatement visitUnknown(MaterialStatement statement) =>
      throw ArgumentError.value(
        statement,
        'statement',
        'not a statement this build of the material language knows',
      );
}

/// An expression with a variant's parameters folded in, and every subtree
/// that is then constant collapsed to a [ExpressionConstant].
final class _Folder extends MaterialExpressionVisitor<Expression> {
  const _Folder(this.variant);

  final MaterialVariant variant;

  @override
  Expression visitConstant(ExpressionConstant expression) => expression;

  @override
  Expression visitInputRef(MaterialInputRef expression) => expression;

  @override
  Expression visitLocalRef(MaterialLocalRef expression) => expression;

  // A uniform stays a reference: its value arrives with each draw.
  @override
  Expression visitParamRef(MaterialParamRef expression) {
    final parameter = expression.parameter;
    if (parameter.uniform) return expression;
    return ExpressionConstant(
      variant.values[parameter.name] ?? parameter.defaultValue,
      parameter.type,
    );
  }

  @override
  Expression visitConstruct(ExpressionConstruct expression) {
    final folded = <Expression>[
      for (final argument in expression.arguments) argument.accept(this),
    ];
    if (folded.every((f) => f is ExpressionConstant)) {
      return ExpressionConstant(<double>[
        for (final f in folded) ...(f as ExpressionConstant).value,
      ], expression.type);
    }
    return ExpressionConstruct(folded, expression.type);
  }

  @override
  Expression visitSwizzle(ExpressionSwizzle expression) {
    final folded = expression.target.accept(this);
    if (folded is ExpressionConstant) {
      return ExpressionConstant(<double>[
        for (final index in expression.components) folded.value[index],
      ], expression.type);
    }
    return ExpressionSwizzle(folded, expression.components, expression.type);
  }

  @override
  Expression visitNegate(ExpressionNegate expression) {
    final folded = expression.operand.accept(this);
    if (folded is ExpressionConstant) {
      return ExpressionConstant(<double>[
        for (final component in folded.value) -component,
      ], folded.type);
    }
    return ExpressionNegate(folded);
  }

  @override
  Expression visitBinary(ExpressionBinary expression) {
    final a = expression.left.accept(this);
    final b = expression.right.accept(this);
    if (a is ExpressionConstant && b is ExpressionConstant) {
      return ExpressionConstant(
        applyBinary(expression.op, a.value, b.value),
        expression.type,
      );
    }
    return ExpressionBinary(expression.op, a, b, expression.type);
  }

  @override
  Expression visitCall(ExpressionCall expression) {
    final folded = <Expression>[
      for (final argument in expression.arguments) argument.accept(this),
    ];
    if (folded.every((f) => f is ExpressionConstant)) {
      return ExpressionConstant(
        expression.builtin.apply(
          broadcastArguments(<List<double>>[
            for (final f in folded) (f as ExpressionConstant).value,
          ], expression.builtin),
        ),
        expression.type,
      );
    }
    return ExpressionCall(expression.builtin, folded, expression.type);
  }

  @override
  Expression visitSample(MaterialSample expression) =>
      MaterialSample(expression.slot, expression.uv.accept(this));

  // An array is a uniform, so its element stays a read whatever the index
  // folds to: the values arrive with each draw.
  @override
  Expression visitArrayRead(MaterialArrayRead expression) =>
      MaterialArrayRead(expression.array, expression.index.accept(this));

  @override
  Expression visitUnknown(Expression expression) => throw ArgumentError.value(
    expression,
    'expression',
    'not an expression this build of the material language knows',
  );
}

/// `+ - * /` on two values, with GLSL's broadcasting: the expression
/// language's [applyExpressionOperator].
///
/// Exported because the software backend evaluates the same operators and a
/// second implementation of "what does vec3 * float mean" is exactly the drift
/// this language exists to remove.
List<double> applyBinary(String op, List<double> a, List<double> b) =>
    applyExpressionOperator(op, a, b);

/// Spreads a one-component argument across the widest one, for the builtins
/// that take a float beside a vector: the expression language's
/// [broadcastExpressionArguments].
List<List<double>> broadcastArguments(
  List<List<double>> arguments,
  ExpressionBuiltin builtin,
) => broadcastExpressionArguments(arguments, builtin);
