/// A material's own blocks share one binding on the drawing device, and the
/// engine's blocks keep theirs.
library;

import 'package:flutter3d_shaders/translate.dart';
import 'package:flutter3d_wgpu/src/wgsl_material_blocks.dart';
import 'package:test/test.dart';

WebGpuBlock _block(String name, int binding, int size) => WebGpuBlock(
  name: name,
  group: 2,
  binding: binding,
  sizeInBytes: size,
  members: <WebGpuBlockMember>[
    WebGpuBlockMember(name: 'value', offsetInBytes: 0, sizeInBytes: size),
  ],
);

const String _wgsl = '''
struct FrameInfo { value: vec4<f32>, }
struct MaterialParams { value: vec4<f32>, }
struct Strands { value: vec4<f32>, more: vec4<f32>, }
@group(2) @binding(0) var<uniform> frame_info: FrameInfo;
@group(2) @binding(1) var<uniform> material_params: MaterialParams;
@group(2) @binding(2) var<uniform> strands: Strands;
@fragment fn main() -> @location(0) vec4<f32> {
  return frame_info.value + material_params.value + strands.more;
}
''';

void main() {
  test('two blocks of a material\'s own become one binding', () {
    // Mutation: leave the blocks at their own bindings, and a lit model
    // with a block beside MaterialParams asks a layout for nine dynamic
    // uniform buffers where eight are guaranteed.
    final stage = WebGpuStage(
      wgsl: _wgsl,
      blocks: <WebGpuBlock>[
        _block('FrameInfo', 0, 16),
        _block('MaterialParams', 1, 16),
        _block('Strands', 2, 32),
      ],
    );
    final packed = packWgslMaterialBlocks(stage);
    final byName = {for (final b in packed.blocks) b.name: b};
    final params = byName['MaterialParams']!;
    final strands = byName['Strands']!;
    expect(params.binding, 1);
    expect(strands.binding, 1, reason: 'the pack takes the first binding');
    expect(params.offsetInBinding, 0);
    expect(strands.offsetInBinding, 16);
    expect(params.bindingSizeInBytes, 48);
    expect(strands.bindingSizeInBytes, 48);
    expect(params.isPacked && strands.isPacked, isTrue);
    expect(strands.sizeInBytes, 32, reason: 'a block keeps its own size');
    // The engine's block keeps its binding, alone.
    expect(byName['FrameInfo']!.binding, 0);
    expect(byName['FrameInfo']!.isPacked, isFalse);
    // Reads go through the pack, and no declaration is left at binding 2.
    expect(packed.wgsl, contains('f3d_material_blocks_2.m1.more'));
    expect(packed.wgsl, contains('f3d_material_blocks_2.m0.value'));
    expect(packed.wgsl, contains('frame_info.value'));
    expect(packed.wgsl, isNot(contains('@binding(2)')));
    expect(packed.wgsl, contains('@align(16) @size(32) m1: Strands'));
  });

  test('one block of a material\'s own is left as it is', () {
    final stage = WebGpuStage(
      wgsl: _wgsl,
      blocks: <WebGpuBlock>[
        _block('FrameInfo', 0, 16),
        _block('MaterialParams', 1, 16),
      ],
    );
    expect(packWgslMaterialBlocks(stage), same(stage));
  });

  test('a declaration in a shape it does not read leaves the stage', () {
    // Mutation: pack what it found and drop the rest, and a block whose
    // declaration spans lines is read from a binding that is gone.
    final stage = WebGpuStage(
      wgsl: _wgsl.replaceFirst(
        'var<uniform> strands: Strands;',
        'var<uniform>\n  strands : array<Strands, 1>;',
      ),
      blocks: <WebGpuBlock>[
        _block('MaterialParams', 1, 16),
        _block('Strands', 2, 32),
      ],
    );
    expect(packWgslMaterialBlocks(stage), same(stage));
  });
}
