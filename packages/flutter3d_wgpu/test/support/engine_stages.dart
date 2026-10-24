/// The engine's WGSL table, as the drawing device reads stages: the one
/// `flutter3d_webgpu` generates, field for field.
library;

import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter3d_wgpu/src/wgsl_stages.dart';

/// [webGpuEngineShaders] as [WgslStages].
final WgslStages engineStages = WgslStages(
  vertex: _converted(vertex: true),
  fragment: _converted(vertex: false),
);

// The reflection classes are not exported by name; their members are, and
// inference reaches them.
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
