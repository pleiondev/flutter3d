/// What a material loaded while the game runs is spliced into on the wgpu
/// drawing device — since 1.0.0-rc.3.
///
/// **The browser's road, on wgpu-native.** `flutter3d_core`'s
/// `RuntimeShaders` writes a material's body as WGSL into the engine's
/// compiled `Unlit` stage, which is how WebGPU gets a plugin's material with
/// no compiler in the game. The wgpu device reads the same WGSL, and
/// wgpu-native's naga compiles whatever it is handed when a pipeline is made,
/// so the spliced stage needs nothing more on this device than it does in a
/// browser: the host, read off the stages the device was opened over.
library;

import 'package:flutter3d_shaders/translate.dart'
    show
        PackedStage,
        PreparedAttribute,
        PreparedBlock,
        PreparedMember,
        PreparedSampler,
        PreparedStage,
        cubeDimension,
        twoDimensional;

import 'wgsl_stages.dart';

/// [stages]' compiled `Unlit` fragment stage, its WGSL and its reflection,
/// in the shape `RuntimeShaders` takes as `webGpuHost`.
///
/// ```dart
/// final stages = WgpuDrawing.stagesOf(device)!;
/// final shaders = RuntimeShaders(
///   backend: device.backendId,
///   loadShaders: device.loadShaders,
///   addMaterials: renderer.renderSteps.addMaterials,
///   webGpuHost: wgslMaterialHostOf(stages),
///   webGpuFullscreenUvLocation: wgslFullscreenUvLocationOf(stages),
/// );
/// ```
///
/// Throws a [StateError] when [stages] has no `Unlit` fragment stage, or one
/// that samples by comparison or reads a texture neither 2D nor a cube: a
/// material's reflection carries neither.
PackedStage wgslMaterialHostOf(WgslStages stages) {
  final unlit = stages.fragment['Unlit'];
  if (unlit == null) {
    throw StateError(
      'the wgpu stages have no Unlit fragment stage to host a material',
    );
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
            dimension: _preparedDimension(sampler),
          ),
      ],
    ),
  );
}

/// Where the engine's full-screen stages in [stages] read `v_uv`, which
/// `RuntimeShaders` takes as `webGpuFullscreenUvLocation`: read off the
/// compiled `SceneColorCopy` stage, as on WebGPU.
///
/// Throws a [StateError] when [stages] has no full-screen stage reading
/// `v_uv`.
int wgslFullscreenUvLocationOf(WgslStages stages) {
  final copy = stages.fragment['SceneColorCopy'];
  final location = copy == null
      ? null
      : RegExp(r'@location\((\d+)\) v_uv\b').firstMatch(copy.wgsl)?.group(1);
  if (location == null) {
    throw StateError(
      'the wgpu stages have no full-screen stage reading v_uv to take its '
      'location from',
    );
  }
  return int.parse(location);
}

/// [sampler]'s dimension the way a preparation names it: the Dart name of
/// WebGPU's dimension, where the section carries `GPUTextureViewDimension`'s.
String _preparedDimension(WgslSampler sampler) {
  if (sampler.comparison) {
    throw StateError(
      'the Unlit stage samples "${sampler.name}" by comparison, which a '
      'material\'s reflection cannot carry',
    );
  }
  if (sampler.dimension == WgslTextureDimension.d2) return twoDimensional;
  if (sampler.dimension == WgslTextureDimension.cube) return cubeDimension;
  throw StateError(
    'the Unlit stage samples "${sampler.name}" as a '
    '${sampler.dimension.name} texture, which a material\'s reflection '
    'cannot carry',
  );
}
