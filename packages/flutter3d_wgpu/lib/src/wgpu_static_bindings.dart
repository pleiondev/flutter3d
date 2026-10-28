/// Which uniform blocks of a pipeline the wgpu drawing device binds without
/// a dynamic offset.
library;

/// The blocks of a pipeline bound at a fixed offset, as the bindings of each
/// group (index *n* for `@group(n)`), given each group's uniform block
/// bindings in binding order in [blocks]: none while every block fits in
/// [maxDynamic], and otherwise as many as are over it, the first in group
/// and binding order.
///
/// **The grass stages need it.** Their vertex stage reads the blade's own
/// block and the view-projection beside the mesh stage's two, their
/// lighting reads the block again beside the engine's six, and the pair
/// binds ten blocks with a dynamic offset where wgpu on Metal allows eight
/// (`maxDynamicUniformBuffersPerPipelineLayout`). wgpu refused the pipeline
/// layout and the grass drew nothing, on a device with room for all ten as
/// plain uniform buffers.
///
/// **The first ones, because they sit in the vertex stage's group**, which
/// holds a texture or two where the fragment stage's holds a material's
/// dozen: a block at a fixed offset makes its group's bind group one draw's
/// alone, and the group made again for each draw is then the small one.
/// The browser's WebGPU device chooses the same blocks, so both devices
/// bind a pair the same way.
List<Set<int>> wgpuStaticBindings(List<List<int>> blocks, int maxDynamic) {
  final total = blocks.fold(0, (int n, List<int> group) => n + group.length);
  final fixed = <(int, int)>[
    for (final (group, bindings) in blocks.indexed)
      for (final binding in bindings) (group, binding),
  ].take(total > maxDynamic ? total - maxDynamic : 0).toList();
  return <Set<int>>[
    for (var group = 0; group < blocks.length; group++)
      <int>{
        for (final (inGroup, binding) in fixed)
          if (inGroup == group) binding,
      },
  ];
}
