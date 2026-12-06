import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/flutter3d_shaders.dart';

import '../flutter3d_conformance.dart';

/// Checks that [device]'s library answers every name in `requiredShaders`,
/// failing with the missing names.
Future<void> checkShaderNames(GraphicsDevice device) async {
  // The one requirement GraphicsDevice cannot express. The engine asks a
  // library for entry points by name, so a backend written from the interface
  // alone compiles, runs, and draws nothing — and the frame that comes back is
  // empty for a reason nothing reports.
  //
  // Named individually rather than counted: "seventeen of twenty-three" sends
  // somebody to diff two lists by hand.
  final missing = <String>[];
  for (final shader in requiredShaders) {
    if (device.shaders[shader.name] == null) missing.add(shader.name);
  }
  require(
    missing.isEmpty,
    'the bundle has no ${missing.join(', ')}. Every backend ships its own '
    'bundle and every bundle answers to the same names; see '
    'package:flutter3d_shaders.',
  );
}

/// Checks that every stage pair the engine builds links on [device]: each
/// lighting model under each mesh vertex layout, and the other pairs it draws
/// with.
Future<void> checkLinking(GraphicsDevice device) async {
  // Compiling is not linking. A stage pair can hold two shaders that each
  // compile and refuse to link together, and the one that fails is not the one
  // that looks wrong.
  //
  // Measured rather than assumed, because the obvious version of this claim is
  // false: a fragment input that is *declared and never read* links fine even
  // with no matching vertex output — the compiler drops it. What does fail is
  // an input the fragment stage actually reads and the vertex stage never
  // writes. Checked by making exactly that mutation and watching this fail.
  //
  // The pairs the engine actually builds, not every combination: a bundle is
  // allowed to hold stages that are never linked together.
  //
  // **This list said it held those pairs and held about half of them.** It
  // carried `Pbr` against all four vertex stages and no other lighting model
  // against any, so five of the six models a material may name were linked by
  // nothing here — and `ParticleTextured` and `ParticleMesh`, both of which the
  // engine draws, were absent too. That mattered most on Impeller, which has no
  // parity link test of its own: this table is the only link check that backend
  // runs, so a varying or an output the two ends disagree about had exactly one
  // place left to be caught and was not in it. The web backend's
  // `engine_parity_test.dart` already links the full set in a browser, which is
  // where the shape below comes from.
  //
  // Written as a product rather than as fifty-odd literals, because that is
  // what it is: a material names a lighting model and a mesh arrives under one
  // of four vertex layouts, and every combination of the two is a pipeline
  // `_pipelineFor` will build.
  const meshVertices = <String>[
    'MeshVertex',
    'MeshSkinnedVertex',
    'MeshInstancedVertex',
    'MeshLightmappedVertex',
  ];
  // `LightingModel.builtIn`, by name. Not read from `flutter3d`, which this
  // package deliberately does not depend on — a suite a backend runs cannot
  // need the engine.
  const lightingModels = <String>[
    'Unlit',
    'Lambert',
    'BlinnPhong',
    'Pbr',
    'Toon',
    'Normals',
    // `M1`: not in `builtIn`, and drawn through every mesh stage all the same.
    'PbrLayered',
    // The layered stage with its three textures, asked for by a loader.
    'PbrLayeredFull',
  ];
  final pairs = <_StagePair>[
    for (final vertex in meshVertices) ...<_StagePair>[
      for (final model in lightingModels) _StagePair(vertex, model),
      // Every mesh casts, through the layout it already has.
      _StagePair(vertex, 'ShadowDepth'),
      _StagePair(vertex, 'ShadowDistance'),
      // `gfx-60n`: the cut-out twins of both, which declare a sampler the
      // plain ones do not, so they are a different link.
      _StagePair(vertex, 'ShadowDepthMasked'),
      _StagePair(vertex, 'ShadowDistanceMasked'),
      // `ShadowSettings.translucentCasters`: a see-through mesh into the
      // sun's atlas, reading the normal the others ignore.
      _StagePair(vertex, 'ShadowTransmittance'),
    ],
    // The picking pass draws every mesh again through the stage its layout
    // needs — plain, skinned or instanced; a lightmapped mesh has the plain
    // layout and draws through the plain stage — so the id stage has to link
    // with these three.
    //
    // The x-ray stage reaches the same three, for the same reason. It declares
    // one output where the others declare two, which is the pairing least like
    // the rest of this table and the one most worth linking here. `P4`'s
    // planar reflection is drawn over its surfaces the same way, and declares
    // one output for the same reason.
    for (final vertex in <String>[
      'MeshVertex',
      'MeshSkinnedVertex',
      'MeshInstancedVertex',
    ]) ...<_StagePair>[
      _StagePair(vertex, 'ObjectId'),
      _StagePair(vertex, 'Xray'),
      _StagePair(vertex, 'PlanarReflection'),
    ],
    // `ShadowSettings.caustics`: a refracting caster's faces into its maps,
    // through the static stage, and its photons, whose vertex stage reads
    // three textures and draws one quad per instance.
    _StagePair('MeshVertex', 'CausticSurface'),
    _StagePair('CausticPhotonVertex', 'CausticPhoton'),
    // `R1`: the three stages a moved node is drawn through into the velocity
    // buffer, each with the one fragment stage that differences them.
    // `R4`: and with the stage that marks a blended surface reactive, which
    // reads one of the three things they hand on. `N9`: and with the stage
    // that writes a node's ring colour, which reads the same one.
    for (final vertex in <String>[
      'VelocityVertex',
      'VelocitySkinnedVertex',
      'VelocityInstancedVertex',
    ]) ...<_StagePair>[
      _StagePair(vertex, 'Velocity'),
      _StagePair(vertex, 'Reactive'),
      _StagePair(vertex, 'OutlineMask'),
    ],
    _StagePair('ShadowTileResetVertex', 'ShadowTileReset'),
    // Every post stage the renderer builds a pipeline for, through the one
    // vertex stage they all share. The probe's convolution reads a cube through
    // it, which no other post pass does, and `MrtProbe` is the stage that
    // decides whether a second colour attachment is honoured at all.
    for (final post in <String>[
      'Composite',
      'Luminance',
      // `C3`: the surface buffer reduced for the occlusion readback.
      'DepthPyramid',
      'ProbePrefilter',
      // `F1`: two probes' chains mixed for a mesh in both boxes' bands.
      'ProbeBlend',
      // `P4`: a render texture's light into the bytes a material reads.
      'RenderTextureEncode',
      // A video frame's two planes into the picture a material reads.
      'VideoPlanes',
      // The room's depth taking the scene away where the room is nearer.
      'EnvironmentOcclusion',
      'BloomThreshold',
      'BloomDownsample',
      'BloomUpsample',
      'Reflections',
      'Ssao',
      'SsaoBlur',
      'ContactShadow',
      // The contact shadow's dither averaged away when no temporal resolve
      // runs.
      'ContactShadowResolve',
      // `R1`: the reconstruction the temporal resolve reprojects through.
      'CameraVelocity',
      // `R2`: four samplers and the history it keeps.
      'TemporalResolve',
      // `R3`: the history the occlusion and the contact shadow are blended
      // into.
      'TemporalAccumulate',
      'LightShafts',
      // `S4`: the half-resolution march and the upsample that lays it over
      // the scene.
      'VolumetricFog',
      'VolumetricFogUpsample',
      'DepthOfField',
      // `gfx-34n`: the circle's tile search in front of the gather.
      'DofTileMax',
      // `R6`: the two tile passes and the gather behind them.
      'VelocityTileMax',
      'VelocityNeighborMax',
      'MotionBlur',
      'ViewportShade',
      // `N9`: the high-contrast look, over the frame, the surface buffer
      // and the marks.
      'HighContrast',
      // Eye-dome lighting per pixel, over the light and the surface buffer.
      'EyeDome',
      // `P3`: the decals, over the surface and albedo buffers.
      'Decal',
      'MrtProbe',
      // `H5`: the field kernel the conformance suite steps `FieldPass` with.
      'FieldDecay',
      // `L4`: the kernel that folds a probe's capture into the field.
      'IrradianceConvolve',
      // `S2`: the directional atlas turned into blurred moments.
      'EvsmFilter',
      // `R8`: the transparent layers, averaged back over the scene.
      'WboitResolve',
      // `M3`: the levels of the scene the transmissive draws read.
      'SceneColorCopy',
    ])
      _StagePair('FullscreenVertex', post),
    _StagePair('DebugLineVertex', 'DebugLine'),
    // `gfx-86n`: the polyline stage behind the one fragment stage
    // `LightingModel.polyline` pairs it with. A stage a material brings has to
    // write every varying the fragment side reads, and this is the pair where
    // that is least likely to have been copied right — the line writes a normal
    // and a tangent it has no geometry for.
    _StagePair('PolylineVertex', 'Unlit'),
    // `LightingModel.polylinePatterned`: the same vertex stage behind the
    // patterned line, the one fragment stage that reads the line's distance and
    // shares the stage's block.
    _StagePair('PolylineVertex', 'PolylinePatterned'),
    // `C4`: the card and the stage that reads the atlases through it. The
    // vertex stage repacks the varyings — the eye's direction rides in the
    // colour — so this is the other pair where a copied varying could be
    // missing.
    _StagePair('ImpostorVertex', 'Impostor'),
    // Both particle fragment stages, and the mesh particle's own vertex stage,
    // which is the only one in the bundle with a per-instance buffer.
    _StagePair('ParticleVertex', 'Particle'),
    _StagePair('ParticleVertex', 'ParticleTextured'),
    // `N6`: the six-way stage reads the same three varyings, and is the one
    // particle stage that also reads the light list.
    _StagePair('ParticleVertex', 'ParticleSixWay'),
    // `gfx-80n` shares that vertex stage rather than adding a third one, so
    // this pair is the check that it really does read the same three
    // attributes and the same two varyings.
    _StagePair('ParticleVertex', 'Splat'),
    // A point of a cloud: the splat's varyings, and the surface buffer's
    // second output beside the colour.
    _StagePair('ParticleVertex', 'Point'),
    // `R4`: both of them marked reactive, through the same vertex stage.
    _StagePair('ParticleVertex', 'ReactiveSprite'),
    // `N5`: the unsorted splat reads what the sorted one reads.
    _StagePair('ParticleVertex', 'SplatHashed'),
    _StagePair('ParticleMeshVertex', 'ParticleMesh'),
    // The sky is the only pair where both stages are new at once, so it is the
    // one where a varying can disagree with nothing to compare against. Both
    // pairs, because only one of them is exercised by any given frame.
    //
    // **This table said `SkyVertex` for both, and had stopped being true.** The
    // cube grew a vertex stage of its own when the gradient's vertices changed
    // shape — the gradient carries six colours per vertex now and the cube
    // carries one tint — so `SkyCube` reads a `v_tint` that `SkyVertex` has
    // never written. A browser refuses to link exactly that, which is what this
    // check is for; nothing caught it because these tests only run in a browser
    // and nothing ran them.
    _StagePair('SkyVertex', 'Sky'),
    _StagePair('SkyCubeVertex', 'SkyCube'),
    // `P5`: the air's pair, whose seven varyings are new on both sides.
    _StagePair('SkyPhysicalVertex', 'SkyPhysical'),
  ];

  for (final _StagePair(:vertexName, :fragmentName) in pairs) {
    final vertex = device.shaders[vertexName];
    final fragment = device.shaders[fragmentName];
    require(
      vertex != null && fragment != null,
      '$vertexName + $fragmentName: one of the stages is missing',
    );
    // A refused link is reported, not thrown, since 1.0 (see
    // `GraphicsDevice.pipelineRefusals`), so the record is asked as well as
    // the call. A throw still fails: it is what a backend that predates the
    // record does.
    final PipelineHandle pipeline;
    try {
      pipeline = device.createPipelineFrom(
        PipelineDescriptor(vertex: vertex!, fragment: fragment!),
      );
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        ConformanceFailureException(
          '$vertexName + $fragmentName does not link: '
          '$error',
        ),
        stackTrace,
      );
    }
    final refusal = device.pipelineRefusals.refusalOf(pipeline);
    if (refusal != null) {
      throw ConformanceFailureException(
        '$vertexName + $fragmentName does not link: ${refusal.message}',
      );
    }
  }
}

/// A vertex stage and a fragment stage that the renderer links, by name.
final class _StagePair {
  const _StagePair(this.vertexName, this.fragmentName);

  final String vertexName;
  final String fragmentName;
}
