/// The engine's stages in WGSL, as the wgpu drawing device reads them —
/// since 1.0.0-rc.3.
///
/// **One table for two backends.** `flutter3d_webgpu` generates the
/// engine's WGSL and its reflection for the browser; wgpu-native compiles
/// the same WGSL natively, so the native device is handed that table rather
/// than a second one. Plain Dart on both sides: nothing here reaches the
/// browser's API.
library;

import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';

/// [webGpuEngineShaders] as the wgpu device's [WgslStages], built once.
final WgslStages wgpuEngineStages = WgslStages(
  vertex: _converted(vertex: true),
  fragment: _converted(vertex: false),
);

// The browser backend's reflection types are not exported by name; their
// members are, and inference reaches them.
Map<String, WgslStage> _converted({
  required bool vertex,
}) => <String, WgslStage>{
  for (final MapEntry(:key, :value)
      in (vertex ? webGpuEngineShaders.vertex : webGpuEngineShaders.fragment)
          .entries)
    key: WgslStage(
      wgsl: value.wgsl,
      attributes: <WgslAttribute>[
        for (final a in value.attributes)
          WgslAttribute(name: a.name, location: a.location, format: a.format),
      ],
      blocks: <WgslBlock>[
        for (final b in value.blocks)
          WgslBlock(
            name: b.name,
            group: b.group,
            binding: b.binding,
            sizeInBytes: b.sizeInBytes,
            members: <WgslBlockMember>[
              for (final m in b.members)
                WgslBlockMember(
                  name: m.name,
                  offsetInBytes: m.offsetInBytes,
                  sizeInBytes: m.sizeInBytes,
                ),
            ],
          ),
      ],
      samplers: <WgslSampler>[
        for (final s in value.samplers)
          WgslSampler(
            name: s.name,
            group: s.group,
            textureBinding: s.textureBinding,
            samplerBinding: s.samplerBinding,
            dimension: WgslTextureDimension.values.firstWhere(
              (WgslTextureDimension d) => d.wireName == s.dimension.gpuName,
            ),
            comparison: s.comparison,
          ),
      ],
    ),
};
