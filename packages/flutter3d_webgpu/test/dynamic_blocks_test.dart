/// Every engine stage drawn over the mesh vertex stage stays within the 8
/// uniform blocks with a dynamic offset WebGPU promises a pipeline layout.
///
///     flutter test test/dynamic_blocks_test.dart
///
/// **Every uniform block here is bound with a dynamic offset**
/// (`WebGpuBindingLayouts`), so every one counts towards
/// `maxDynamicUniformBuffersPerPipelineLayout`, and a device on an adapter
/// that reports only WebGPU's minimum refuses a pipeline over 8. The mesh
/// vertex stage takes two, which leaves a fragment stage six. The section cut
/// once took a seventh as a block of its own, and every lit pipeline asked
/// for nine; it lives at the end of FragInfo now, and this holds it there.
///
/// Read off the committed table, so it runs in a browser as well as on the
/// VM, as `engine_shaders_test.dart` does.
library;

import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter3d_webgpu/src/webgpu_bundle_section.dart';
import 'package:flutter_test/flutter_test.dart';

/// WebGPU's guaranteed `maxDynamicUniformBuffersPerPipelineLayout`.
const int _guaranteed = 8;

/// The bindings of [stage]'s uniform blocks, by group and number.
Set<(int, int)> _slots(WebGpuStage stage) => <(int, int)>{
  for (final block in stage.blocks) (block.group, block.binding),
};

void main() {
  final fragments = webGpuEngineShaders.fragment;

  test('every fragment stage over the mesh vertex stage takes at most 8', () {
    // Mutation: put the section cut back in a `ClipInfo` block of its own in
    // `surface.glsl` and regenerate; `PbrLayered` then binds seven, and with
    // the mesh stage's two the pipeline asks for nine.
    for (final vertex in <String>['MeshVertex', 'MeshLightmappedVertex']) {
      final mesh = _slots(webGpuEngineShaders.vertex[vertex]!);
      expect(mesh, hasLength(2), reason: vertex);
      for (final MapEntry(key: name, value: stage) in fragments.entries) {
        final slots = <(int, int)>{...mesh, ..._slots(stage)};
        expect(
          slots.length,
          lessThanOrEqualTo(_guaranteed),
          reason:
              '$vertex+$name binds ${stage.blocks.map((b) => b.name)} '
              'beside the mesh stage\'s two',
        );
      }
    }
  });

  test('the lit stages read the section cut out of FragInfo', () {
    // Mutation: as above; the lit stages then declare `ClipInfo` again.
    final lit = <String>[
      for (final MapEntry(:key, :value) in fragments.entries)
        if (value.blocks.any((b) => b.name == 'FragInfo')) key,
    ];
    expect(lit, containsAll(<String>['Pbr', 'PbrLayered', 'Toon', 'Unlit']));
    for (final name in lit) {
      final stage = fragments[name]!;
      expect(
        stage.blocks.map((b) => b.name),
        isNot(contains('ClipInfo')),
        reason: name,
      );
      final frag = stage.blocks.singleWhere((b) => b.name == 'FragInfo');
      expect(
        frag.members.map((m) => m.name),
        containsAll(<String>['clip_params', 'clip_planes', 'clip_box']),
        reason: name,
      );
    }
    // The two stages with no FragInfo keep the block of their own.
    for (final name in <String>['DepthPredraw', 'ObjectId']) {
      expect(
        fragments[name]!.blocks.map((b) => b.name),
        contains('ClipInfo'),
        reason: name,
      );
    }
  });

  test('the opaque variants never discard, the cut included', () {
    // Mutation: include `clip.glsl` in `surface.glsl` with `F3D_OPAQUE`
    // defined; the variant then discards and loses its early depth on every
    // draw, cut or not.
    final opaque = <String>[
      for (final name in fragments.keys)
        if (name.contains('Opaque')) name,
    ];
    expect(opaque, contains('PbrOpaque'));
    for (final name in opaque) {
      expect(fragments[name]!.wgsl, isNot(contains('discard')), reason: name);
    }
  });
}
