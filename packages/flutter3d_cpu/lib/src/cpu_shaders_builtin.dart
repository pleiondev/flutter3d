/// The engine's shaders, written in Dart.
///
/// **Every one of them, and the count is checked rather than written down
/// here.** `requiredShaders` in `flutter3d_shaders` is the list — the mesh
/// vertex stages, the lighting models and the flat one the x-ray stage draws
/// with, the shadow passes and the atlas tile reset, the bloom chain, the
/// composite, reflections, occlusion, the sky, the probe pair, object id,
/// luminance, debug lines and particles — and `test/shader_names_test.dart`
/// holds [builtinCpuShaders] to it in both directions, so a stage added to the
/// engine fails here until it is written or listed as unimplemented. This
/// paragraph used to open with a number instead: "all twenty-four of them",
/// true when it was written and left alone through thirteen more.
///
/// How close it lands to Impeller is measured, per scene, in
/// `test/cross_backend_test.dart`, which is also where the reasons live. Not
/// repeated here: the spread this paragraph used to quote was a third of the
/// current scene set and an order of magnitude under the current worst case,
/// and a measurement copied away from the file that takes it has no way of
/// hearing that it moved.
///
/// `kUnimplementedCpuVertexShaders` and its fragment twin are empty and stay
/// in place: they are what a stage is added to when the engine grows one, and
/// a test fails until it is either written or listed.
///
/// **Transcribed from the GLSL, not invented.** The first version of this file
/// was written from memory of what a renderer's uniforms are usually called,
/// and it drew two black spheres on a light background: `light_count` does not
/// exist (the count is `frame_params.y`), and `material` is metallic and
/// roughness rather than the colour. Both names were plausible and neither was
/// real, and nothing anywhere reported a missing member — a Dart shader reads
/// zeros for what it asks for wrongly, exactly as a compiled one does. The
/// sources under `packages/flutter3d_shaders/shaders` are the contract; where
/// this file departs from them it says so.
///
/// **Split by pass rather than kept as one file.** Every class below used to
/// live here; they now live in `cpu_shaders_*.dart` beside this one, grouped
/// the way the GLSL sources they transcribe are grouped — `surface.glsl`,
/// `shadow.glsl`, `color.glsl`, and one file per pass or family of passes. This
/// file is what is left once the shaders move out: the registry that answers a
/// name with a stage, and the two lists of names nothing here implements yet.
/// All of it is re-exported from here, so nothing outside this directory has
/// to learn the new file names.
library;

import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show DeviceResourceException;
import 'package:flutter3d_shaders/kernel.dart' show engineKernels;
import 'package:vector_math/vector_math.dart';

import 'cpu_kernel_stage.dart' show CpuKernelStage;
import 'cpu_resources.dart' show cpuBackendName;
import 'cpu_shader.dart';
import 'cpu_shaders_bloom.dart';
import 'cpu_shaders_contact_shadow.dart';
import 'cpu_shaders_debug.dart';
import 'cpu_shaders_decal.dart';
import 'cpu_shaders_environment_occlusion.dart';
import 'cpu_shaders_evsm.dart';
import 'cpu_shaders_eye_dome.dart';
import 'cpu_shaders_fog_sky.dart';
import 'cpu_shaders_high_contrast.dart';
import 'cpu_shaders_impostor.dart';
import 'cpu_shaders_irradiance.dart';
import 'cpu_shaders_lens.dart';
import 'cpu_shaders_lit.dart';
import 'cpu_shaders_mesh_vertex.dart';
import 'cpu_shaders_models.dart';
import 'cpu_shaders_motion_blur.dart';
import 'cpu_shaders_particles.dart';
import 'cpu_shaders_planar.dart';
import 'cpu_shaders_polyline.dart';
import 'cpu_shaders_post.dart';
import 'cpu_shaders_probe.dart';
import 'cpu_shaders_reactive.dart';
import 'cpu_shaders_reflections.dart';
import 'cpu_shaders_shadow_catcher.dart';
import 'cpu_shaders_shadow_passes.dart';
import 'cpu_shaders_sky.dart';
import 'cpu_shaders_smaa.dart';
import 'cpu_shaders_ssao.dart';
import 'cpu_shaders_temporal.dart';
import 'cpu_shaders_velocity.dart';
import 'cpu_shaders_vertex_probe.dart';
import 'cpu_shaders_video.dart';
import 'cpu_shaders_volumetric_fog.dart';

export 'cpu_shaders_bloom.dart';
export 'cpu_shaders_clip.dart';
export 'cpu_shaders_color.dart';
export 'cpu_shaders_contact_shadow.dart';
export 'cpu_shaders_debug.dart';
export 'cpu_shaders_decal.dart';
export 'cpu_shaders_environment_occlusion.dart';
export 'cpu_shaders_high_contrast.dart';
export 'cpu_shaders_irradiance.dart';
export 'cpu_shaders_layout.dart';
export 'cpu_shaders_lens.dart';
export 'cpu_shaders_lighting.dart';
export 'cpu_shaders_lit.dart';
export 'cpu_shaders_mesh_vertex.dart';
export 'cpu_shaders_models.dart';
export 'cpu_shaders_motion_blur.dart';
export 'cpu_shaders_particles.dart';
export 'cpu_shaders_planar.dart';
export 'cpu_shaders_post.dart';
export 'cpu_shaders_probe.dart';
export 'cpu_shaders_reactive.dart';
export 'cpu_shaders_reflections.dart';
export 'cpu_shaders_shadow_directional.dart';
export 'cpu_shaders_shadow_passes.dart';
export 'cpu_shaders_shadow_point.dart';
export 'cpu_shaders_sky.dart';
export 'cpu_shaders_smaa.dart';
export 'cpu_shaders_ssao.dart';
export 'cpu_shaders_surface.dart';
export 'cpu_shaders_temporal.dart';
export 'cpu_shaders_velocity.dart';
export 'cpu_shaders_vertex_probe.dart';
export 'cpu_shaders_video.dart';
export 'cpu_shaders_volumetric_fog.dart';

/// A stage that exists so the name resolves and fails if anybody draws with it.
///
/// The conformance suite asks that every entry point the engine names is
/// answered, and answering is genuinely required — the engine resolves all of
/// them at `Renderer.create` and throws on the first missing one, so a backend
/// with gaps cannot start at all. Answering with something that draws would be
/// worse than answering with something that says no.
final class _UnimplementedVertex extends CpuVertexShader {
  const _UnimplementedVertex(this.name);
  final String name;

  @override
  int get varyingCount => 0;

  @override
  Vector4 run(Float32List a, ShaderBindings b, Float32List out) =>
      throw _refusal(name);
}

/// The fragment half of [_UnimplementedVertex].
final class _UnimplementedFragment extends CpuFragmentShader {
  const _UnimplementedFragment(this.name);
  final String name;

  @override
  Vector4? run(Float32List a, ShaderBindings b, FragmentContext context) =>
      throw _refusal(name);
}

DeviceResourceException _refusal(String name) => DeviceResourceException(
  operation: name,
  backend: cpuBackendName,
  reason:
      'the stage is not written in Dart. This backend answers to every name '
      'the engine asks for so that it can start, and refuses the ones it '
      'cannot draw rather than drawing something else',
);

/// The stages that are not written in Dart, by name.
///
/// Public, and the single source of the fact. `builtinCpuShaders` builds the
/// refusing stubs from it and `test/shader_names_test.dart` checks that every
/// name on it really does refuse — so implementing one means deleting it here,
/// and the test fails until that is done. A stub that quietly stopped being a
/// stub is exactly the drift this list exists to prevent.
const List<String> kUnimplementedCpuVertexShaders = <String>[];

/// The fragment half of [kUnimplementedCpuVertexShaders].
const List<String> kUnimplementedCpuFragmentShaders = <String>[];

/// Every stage, by the name the engine uses.
Map<String, CpuStage> builtinCpuShaders() {
  final stages = <String, CpuStage>{
    'MeshVertex': const CpuStage.vertex(MeshVertexShader()),
    'FullscreenVertex': const CpuStage.vertex(FullscreenVertexShader()),
    'Unlit': const CpuStage.fragment(UnlitShader()),
    'Xray': const CpuStage.fragment(XrayShader()),
    'PlanarReflection': const CpuStage.fragment(PlanarReflectionShader()),
    'Lambert': const CpuStage.fragment(LambertShader()),
    'ShadowCatcher': const CpuStage.fragment(ShadowCatcherShader()),
    'BlinnPhong': const CpuStage.fragment(BlinnPhongShader()),
    'Pbr': const CpuStage.fragment(PbrShader()),
    'PbrLayered': const CpuStage.fragment(PbrShader.layered()),
    'PbrLayeredFull': const CpuStage.fragment(PbrShader.layeredFull()),
    'PbrLayeredFullDebug': const CpuStage.fragment(PbrShader.layeredFull()),
    'Toon': const CpuStage.fragment(ToonShader()),
    // `A1.2`: the lit models' opaque variants, which leave the alpha cut to
    // the depth pre-draw. The same transcriptions: a fragment this rasteriser
    // reaches through one has already passed that pre-draw's `equal` test,
    // so the cut it still makes throws away nothing the variant would have
    // drawn, and there is no early depth here for a `discard` to cost.
    'UnlitOpaque': const CpuStage.fragment(UnlitShader()),
    'LambertOpaque': const CpuStage.fragment(LambertShader()),
    'BlinnPhongOpaque': const CpuStage.fragment(BlinnPhongShader()),
    'PbrOpaque': const CpuStage.fragment(PbrShader()),
    'PbrLayeredOpaque': const CpuStage.fragment(PbrShader.layered()),
    'ToonOpaque': const CpuStage.fragment(ToonShader()),
    // The debug twins: the stages and opaque variants with `F3D_DEBUG_VIEWS`
    // compiled in, which the renderer draws through only while a view is on.
    // The same transcriptions again — here the views stay a branch in
    // `writeDebugView`, which costs a rasteriser in Dart nothing it would
    // notice.
    'UnlitDebug': const CpuStage.fragment(UnlitShader()),
    'LambertDebug': const CpuStage.fragment(LambertShader()),
    'BlinnPhongDebug': const CpuStage.fragment(BlinnPhongShader()),
    'PbrDebug': const CpuStage.fragment(PbrShader()),
    'PbrLayeredDebug': const CpuStage.fragment(PbrShader.layered()),
    'ToonDebug': const CpuStage.fragment(ToonShader()),
    'UnlitOpaqueDebug': const CpuStage.fragment(UnlitShader()),
    'LambertOpaqueDebug': const CpuStage.fragment(LambertShader()),
    'BlinnPhongOpaqueDebug': const CpuStage.fragment(BlinnPhongShader()),
    'PbrOpaqueDebug': const CpuStage.fragment(PbrShader()),
    'PbrLayeredOpaqueDebug': const CpuStage.fragment(PbrShader.layered()),
    'ToonOpaqueDebug': const CpuStage.fragment(ToonShader()),
    // D49: the subsurface, cloth and hair models, and their debug twins.
    'Subsurface': const CpuStage.fragment(SubsurfaceShader()),
    'SubsurfaceDebug': const CpuStage.fragment(SubsurfaceShader()),
    'Cloth': const CpuStage.fragment(ClothShader()),
    'ClothDebug': const CpuStage.fragment(ClothShader()),
    'Hair': const CpuStage.fragment(HairShader()),
    'HairDebug': const CpuStage.fragment(HairShader()),
    // D50: the terrain's layers and the grass stage.
    'TerrainLayers': const CpuStage.fragment(TerrainLayersShader()),
    'TerrainLayersDebug': const CpuStage.fragment(TerrainLayersShader()),
    'Grass': const CpuStage.fragment(GrassShader()),
    'GrassDebug': const CpuStage.fragment(GrassShader()),
    'GrassVertex': const CpuStage.vertex(GrassVertexShader()),
    'GrassVertexInstanced': const CpuStage.vertex(GrassInstancedVertexShader()),
    'DepthPredraw': const CpuStage.fragment(DepthPredrawShader()),
    'Normals': const CpuStage.fragment(NormalsShader()),
    'ObjectId': const CpuStage.fragment(ObjectIdShader()),
    'ObjectIdDepth': const CpuStage.fragment(ObjectIdDepthShader()),
    'Luminance': const CpuStage.fragment(LuminanceShader()),
    // `C3`: the surface buffer reduced for the occlusion readback.
    'DepthPyramid': const CpuStage.fragment(DepthPyramidShader()),
    'FieldDecay': const CpuStage.fragment(FieldDecayShader()),
    // `H6`: the compute stages, from `flutter3d.compute.json`: kernels since
    // kernel language 3, translated to Dart as any loaded kernel is.
    'PrefixSum': CpuStage.compute(
      CpuKernelStage(
        engineKernels['PrefixSum']!.source,
        engineKernels['PrefixSum']!.toDartKernel(),
      ),
    ),
    'BloomThreshold': const CpuStage.fragment(BloomThresholdShader()),
    'BloomDownsample': const CpuStage.fragment(BloomDownsampleShader()),
    'BloomUpsample': const CpuStage.fragment(BloomUpsampleShader()),
    'MeshSkinnedVertex': const CpuStage.vertex(MeshSkinnedVertexShader()),
    'MeshInstancedVertex': const CpuStage.vertex(MeshInstancedVertexShader()),
    'MeshLightmappedVertex': const CpuStage.vertex(
      MeshLightmappedVertexShader(),
    ),
    'DebugLineVertex': const CpuStage.vertex(DebugLineVertexShader()),
    'PolylineVertex': const CpuStage.vertex(PolylineVertexShader()),
    'PolylinePatterned': const CpuStage.fragment(PolylinePatternedShader()),
    'PolylinePatternedDebug': const CpuStage.fragment(
      PolylinePatternedShader(),
    ),
    // `C4`: the octahedral impostor's card and the stage that reads its
    // atlases.
    'ImpostorVertex': const CpuStage.vertex(ImpostorVertexShader()),
    'Impostor': const CpuStage.fragment(ImpostorShader()),
    'ImpostorDebug': const CpuStage.fragment(ImpostorShader()),
    'VertexTextureProbeVertex': const CpuStage.vertex(
      VertexTextureProbeVertexShader(),
    ),
    'VertexTextureProbe': const CpuStage.fragment(VertexTextureProbeShader()),
    'DebugLine': const CpuStage.fragment(DebugLineShader()),
    'ParticleVertex': const CpuStage.vertex(ParticleVertexShader()),
    'ParticleMeshVertex': const CpuStage.vertex(ParticleMeshVertexShader()),
    'ParticleMesh': const CpuStage.fragment(ParticleMeshShader()),
    'ParticleTextured': const CpuStage.fragment(ParticleTexturedShader()),
    'ParticleSixWay': const CpuStage.fragment(ParticleSixWayShader()),
    'Particle': const CpuStage.fragment(ParticleShader()),
    'ParticleSoft': const CpuStage.fragment(ParticleShader(soft: true)),
    'ParticleTexturedSoft': const CpuStage.fragment(
      ParticleTexturedShader(soft: true),
    ),
    'ParticleSixWaySoft': const CpuStage.fragment(
      ParticleSixWayShader(soft: true),
    ),
    'Splat': const CpuStage.fragment(SplatShader()),
    'Point': const CpuStage.fragment(PointShader()),
    'SplatHashed': const CpuStage.fragment(SplatHashedShader()),
    'Reflections': const CpuStage.fragment(ReflectionsShader()),
    'AoDepthMip': const CpuStage.fragment(AoDepthMipShader()),
    'FogSky': const CpuStage.fragment(FogSkyShader()),
    'Ssao': const CpuStage.fragment(SsaoShader()),
    'ContactShadow': const CpuStage.fragment(ContactShadowShader()),
    'ContactShadowResolve': const CpuStage.fragment(
      ContactShadowResolveShader(),
    ),
    'CameraVelocity': const CpuStage.fragment(CameraVelocityShader()),
    'Velocity': const CpuStage.fragment(VelocityShader()),
    'Reactive': const CpuStage.fragment(ReactiveShader()),
    'ReactiveSprite': const CpuStage.fragment(ReactiveSpriteShader()),
    'TemporalResolve': const CpuStage.fragment(TemporalResolveShader()),
    'TemporalAccumulate': const CpuStage.fragment(TemporalAccumulateShader()),
    'IrradianceConvolve': const CpuStage.fragment(IrradianceConvolveShader()),
    'VelocityVertex': const CpuStage.vertex(VelocityVertexShader()),
    'VelocitySkinnedVertex': const CpuStage.vertex(
      VelocitySkinnedVertexShader(),
    ),
    'VelocityInstancedVertex': const CpuStage.vertex(
      VelocityInstancedVertexShader(),
    ),
    'SsaoBlur': const CpuStage.fragment(SsaoBlurShader()),
    'LightShafts': const CpuStage.fragment(LightShaftsShader()),
    'VolumetricFog': const CpuStage.fragment(VolumetricFogShader()),
    'VolumetricFogUpsample': const CpuStage.fragment(
      VolumetricFogUpsampleShader(),
    ),
    'DepthOfField': const CpuStage.fragment(DepthOfFieldShader()),
    'DofTileMax': const CpuStage.fragment(DofTileMaxShader()),
    'VelocityTileMax': const CpuStage.fragment(VelocityTileMaxShader()),
    'VelocityNeighborMax': const CpuStage.fragment(VelocityNeighborMaxShader()),
    'MotionBlur': const CpuStage.fragment(MotionBlurShader()),
    'ViewportShade': const CpuStage.fragment(ViewportShadeShader()),
    'OutlineMask': const CpuStage.fragment(OutlineMaskShader()),
    'HighContrast': const CpuStage.fragment(HighContrastShader()),
    'EyeDome': const CpuStage.fragment(EyeDomeShader()),
    'Decal': const CpuStage.fragment(DecalShader()),
    'ShadowDepthMasked': const CpuStage.fragment(ShadowDepthMaskedShader()),
    'ShadowDistanceMasked': const CpuStage.fragment(
      ShadowDistanceMaskedShader(),
    ),
    'ProbePrefilter': const CpuStage.fragment(ProbePrefilterShader()),
    'ProbeBlend': const CpuStage.fragment(ProbeBlendShader()),
    'RenderTextureEncode': const CpuStage.fragment(RenderTextureEncodeShader()),
    'VideoPlanes': const CpuStage.fragment(VideoPlanesShader()),
    'EnvironmentOcclusion': const CpuStage.fragment(
      EnvironmentOcclusionShader(),
    ),
    'MrtProbe': const CpuStage.fragment(MrtProbeShader()),
    'WboitResolve': const CpuStage.fragment(WboitResolveShader()),
    'SceneColorCopy': const CpuStage.fragment(SceneColorCopyShader()),
    'Composite': const CpuStage.fragment(CompositeShader()),
    'Easu': const CpuStage.fragment(EasuShader()),
    'Fxaa': const CpuStage.fragment(FxaaShader()),
    'SmaaEdges': const CpuStage.fragment(SmaaEdgesShader()),
    'SmaaWeights': const CpuStage.fragment(SmaaWeightsShader()),
    'SmaaBlend': const CpuStage.fragment(SmaaBlendShader()),
    'LensFlare': const CpuStage.fragment(LensFlareShader()),
    'LocalExposure': const CpuStage.fragment(LocalExposureShader()),
    'LocalExposureBlur': const CpuStage.fragment(LocalExposureBlurShader()),
    'ShadowDepth': const CpuStage.fragment(ShadowDepthShader()),
    'ShadowDistance': const CpuStage.fragment(ShadowDistanceShader()),
    'ShadowCopy': const CpuStage.fragment(ShadowCopyShader()),
    'ShadowTransmittance': const CpuStage.fragment(ShadowTransmittanceShader()),
    'CausticSurface': const CpuStage.fragment(CausticSurfaceShader()),
    'CausticPhotonVertex': const CpuStage.vertex(CausticPhotonVertexShader()),
    'CausticPhoton': const CpuStage.fragment(CausticPhotonShader()),
    'EvsmFilter': const CpuStage.fragment(EvsmFilterShader()),
    'ShadowTileReset': const CpuStage.fragment(ShadowTileResetShader()),
    'ShadowTileResetVertex': const CpuStage.vertex(
      ShadowTileResetVertexShader(),
    ),
    'SkyVertex': const CpuStage.vertex(SkyVertexShader()),
    'SkyCubeVertex': const CpuStage.vertex(SkyCubeVertexShader()),
    'Sky': const CpuStage.fragment(SkyShader()),
    'SkyCube': const CpuStage.fragment(SkyCubeShader()),
    'SkyBackdrop': const CpuStage.fragment(SkyBackdropShader()),
    // `P5`. The same pass-through vertex stage as the gradient's: see
    // [SkyPhysicalShader] for why one class answers to both names.
    'SkyPhysicalVertex': const CpuStage.vertex(SkyVertexShader()),
    'SkyPhysical': const CpuStage.fragment(SkyPhysicalShader()),
  };

  for (final name in kUnimplementedCpuVertexShaders) {
    stages[name] = CpuStage.vertex(_UnimplementedVertex(name));
  }
  for (final name in kUnimplementedCpuFragmentShaders) {
    stages[name] = CpuStage.fragment(_UnimplementedFragment(name));
  }
  return stages;
}
