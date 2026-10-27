import 'package:flutter3d_shaders/translate.dart'
    show
        PackedStage,
        PreparedAttribute,
        PreparedBlock,
        PreparedMember,
        PreparedSampler,
        PreparedStage;

import '../engine_shaders.dart';
import 'webgpu_bundle_section.dart';
import 'webgpu_engine_stages.dart';

/// The stage a material loaded while the game runs is spliced into on this
/// backend: the engine's compiled `Unlit` fragment stage, with its WGSL and
/// its reflection, in the shape `flutter3d_core`'s `RuntimeShaders`
/// (`package:flutter3d_core/data_plugins.dart`) takes as `webGpuHost`.
///
/// ```dart
/// final shaders = RuntimeShaders(
///   backend: RuntimeBackends.webgpu,
///   loadShaders: device.loadShaders,
///   addMaterials: renderer.renderSteps.addMaterials,
///   webGpuHost: webGpuMaterialHostOf(
///     device.extension<WebGpuEngineStages>()!.stages,
///   ),
/// );
/// ```
///
/// **Why a host, and not a compiler.** The engine's WGSL is made in the build,
/// by glslang and naga, and neither ships with a game. A material without a
/// `light` block is `unlit.frag` with a different `main` — the same header
/// with the same two switches — so the stage the build already compiled is
/// the material's stage once its `main` is rewritten from the material's
/// tree, and everything else in it stays what naga made. `RuntimeShaders`
/// does the rewriting and says what it cannot rewrite.
///
/// [stages] is the table the device was opened over, [webGpuEngineShaders] when
/// nothing else was. **Naming no [stages] ships that table**: dart2js keeps
/// all of it in `main.dart.js` for this call, beside the project's bundle a
/// device opens over. With a device, hand its stages to
/// [webGpuMaterialHostOf] instead.
PackedStage webGpuMaterialHost({WebGpuSectionStages? stages}) =>
    webGpuMaterialHostOf(stages ?? webGpuEngineShaders);

/// [webGpuMaterialHost] of [stages], the table the device was opened over
/// ([WebGpuEngineStages]) — since 1.0.0-rc.3.
///
/// **The call a page makes**, because it never names the table
/// `flutter3d_webgpu` was compiled with: that table is a deferred library
/// the device loads only for an application with no shader bundle, and
/// [webGpuMaterialHost] with no stages pulled all of it into
/// `main.dart.js`, 1.27 MB of the example's WebGPU page gzipped.
///
/// Throws a [StateError] when [stages] has no `Unlit` fragment stage, or
/// one that samples by comparison.
PackedStage webGpuMaterialHostOf(WebGpuSectionStages stages) {
  final unlit = stages.fragment['Unlit'];
  if (unlit == null) {
    throw StateError(
      'the WebGPU stages have no Unlit fragment stage to host a material',
    );
  }
  for (final sampler in unlit.samplers) {
    if (sampler.comparison) {
      throw StateError(
        'the Unlit stage samples "${sampler.name}" by comparison, which a '
        'material\'s reflection cannot carry',
      );
    }
  }
  return PackedStage(
    wgsl: unlit.wgsl,
    prepared: PreparedStage(
      // Nothing reads it: the WGSL is already compiled.
      glsl: '',
      attributes: <PreparedAttribute>[
        for (final attribute in unlit.attributes)
          PreparedAttribute(
            name: attribute.name,
            location: attribute.location,
            format: attribute.format.name,
          ),
      ],
      blocks: <PreparedBlock>[
        for (final block in unlit.blocks)
          PreparedBlock(
            name: block.name,
            group: block.group,
            binding: block.binding,
            sizeInBytes: block.sizeInBytes,
            members: <PreparedMember>[
              for (final member in block.members)
                PreparedMember(
                  name: member.name,
                  offsetInBytes: member.offsetInBytes,
                  sizeInBytes: member.sizeInBytes,
                ),
            ],
          ),
      ],
      samplers: <PreparedSampler>[
        for (final sampler in unlit.samplers)
          PreparedSampler(
            name: sampler.name,
            group: sampler.group,
            textureBinding: sampler.textureBinding,
            samplerBinding: sampler.samplerBinding,
            dimension: sampler.dimension.name,
          ),
      ],
    ),
  );
}

/// Where the engine's full-screen stages read `v_uv` on this backend — what
/// `flutter3d_core`'s `RuntimeShaders` takes as
/// `webGpuFullscreenUvLocation`, so a full-screen stage written in the
/// material language while the game runs (version 2) meets the shared
/// `FullscreenVertex` at the location the engine's own post stages do.
///
/// Read off the engine's compiled `SceneColorCopy` stage in [stages],
/// [webGpuEngineShaders] when nothing else was given, which ships that
/// table as [webGpuMaterialHost] says; [webGpuFullscreenUvLocationOf]
/// takes a device's stages instead.
int webGpuFullscreenUvLocation({WebGpuSectionStages? stages}) =>
    webGpuFullscreenUvLocationOf(stages ?? webGpuEngineShaders);

/// [webGpuFullscreenUvLocation] read off [stages], the table the device was
/// opened over, never the compiled one ([webGpuMaterialHostOf] says why) —
/// since 1.0.0-rc.3.
///
/// Throws a [StateError] when [stages] has no full-screen stage reading
/// `v_uv`.
int webGpuFullscreenUvLocationOf(WebGpuSectionStages stages) {
  final copy = stages.fragment['SceneColorCopy'];
  final location = copy == null
      ? null
      : RegExp(r'@location\((\d+)\) v_uv\b').firstMatch(copy.wgsl)?.group(1);
  if (location == null) {
    throw StateError(
      'the WebGPU stages have no full-screen stage reading v_uv to take its '
      'location from',
    );
  }
  return int.parse(location);
}
