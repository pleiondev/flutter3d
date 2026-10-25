/// The drawing device reads the `webgpu` section the shaders package
/// writes, field for field, and refuses one it cannot read by name.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/translate.dart'
    show
        PackedStage,
        PreparedAttribute,
        PreparedBlock,
        PreparedMember,
        PreparedSampler,
        PreparedStage,
        wgslSectionDocument;
import 'package:flutter3d_wgpu/src/wgsl_stages.dart';
import 'package:test/test.dart';

ByteData _bytes(String text) =>
    ByteData.sublistView(Uint8List.fromList(utf8.encode(text)));

void main() {
  test('what the shaders package writes reads back whole', () {
    // Mutation: misspell any key the reader looks for ("texture" for the
    // texture binding, "size" for a block's), and the round trip fails
    // here rather than as a refused bundle on somebody's machine.
    final document = wgslSectionDocument(
      vertex: <String, PackedStage>{
        'ProbeVertex': const PackedStage(
          wgsl: '@vertex fn main() -> @builtin(position) vec4<f32> {}',
          prepared: PreparedStage(
            glsl: '',
            attributes: <PreparedAttribute>[
              PreparedAttribute(
                name: 'position',
                location: 0,
                format: 'float32x3',
              ),
            ],
            blocks: <PreparedBlock>[
              PreparedBlock(
                name: 'FrameInfo',
                group: 0,
                binding: 1,
                sizeInBytes: 64,
                members: <PreparedMember>[
                  PreparedMember(
                    name: 'mvp',
                    offsetInBytes: 0,
                    sizeInBytes: 64,
                  ),
                ],
              ),
            ],
            samplers: <PreparedSampler>[
              PreparedSampler(
                name: 'probe_texture',
                group: 0,
                textureBinding: 2,
                samplerBinding: 3,
                dimension: 'cube',
              ),
            ],
          ),
        ),
      },
      fragment: const <String, PackedStage>{},
    );
    final stages = decodeWgslStages(_bytes(document));
    final stage = stages.vertex['ProbeVertex']!;
    expect(stage.wgsl, startsWith('@vertex'));
    expect(stage.attributes.single.name, 'position');
    expect(stage.attributes.single.format, VertexFormat.float32x3);
    final block = stage.blocks.single;
    expect(
      (block.name, block.group, block.binding, block.sizeInBytes),
      ('FrameInfo', 0, 1, 64),
    );
    expect(block.member('mvp')?.sizeInBytes, 64);
    final sampler = stage.samplers.single;
    expect(
      (sampler.textureBinding, sampler.samplerBinding, sampler.dimension),
      (2, 3, WgslTextureDimension.cube),
    );
    expect(stage.declared.samplers, <String>{'probe_texture'});
  });

  test('every texture dimension is found by its spelling, and no other', () {
    // Mutation: drop a dimension from `values`, or have the lookup throw
    // instead of answering null, and a section naming it, or one naming a
    // dimension a later version adds, is misread here.
    for (final dimension in WgslTextureDimension.values) {
      expect(WgslTextureDimension.byWireName(dimension.wireName), dimension);
    }
    expect(
      WgslTextureDimension.values.map((d) => d.wireName).toSet(),
      hasLength(WgslTextureDimension.values.length),
    );
    expect(WgslTextureDimension.byWireName('multisampled-2d'), isNull);
    expect(WgslTextureDimension.byWireName('2D'), isNull);
  });

  test('a section it cannot read is refused naming what is wrong', () {
    // Mutation: read a version from the future as this one, and a bundle
    // packed by a newer engine has its reflection misread.
    expect(
      () => decodeWgslStages(
        _bytes(
          '{"version": 2, "vertex": {}, '
          '"fragment": {}}',
        ),
      ),
      throwsA(
        isA<WgslStagesException>().having(
          (e) => e.message,
          'message',
          contains('version 2'),
        ),
      ),
    );
    expect(
      () => decodeWgslStages(
        _bytes(
          '{"vertex": {"V": {"wgsl": "", '
          '"attributes": [], "blocks": [], "samplers": [{"name": "s", '
          '"group": 0, "texture": 0, "sampler": 1, "dimension": "4d"}]}}, '
          '"fragment": {}}',
        ),
      ),
      throwsA(
        isA<WgslStagesException>().having(
          (e) => e.message,
          'message',
          contains('"4d"'),
        ),
      ),
    );
    expect(
      () => decodeWgslStages(_bytes('not json')),
      throwsA(isA<WgslStagesException>()),
    );
  });

  test('a bundle without the section is refused naming the bundle', () {
    // Mutation: answer an empty library, and the renderer fails at the
    // first draw naming a stage, not the bundle to rebuild.
    final bundle = ShaderBundle(
      name: 'materials',
      sdk: '3.12.0',
      stages: const <ShaderBundleStage>[],
      sections: const <String, ByteData>{},
    );
    expect(
      () => wgslStagesOf(bundle),
      throwsA(
        isA<ShaderBundleException>().having((e) => e.name, 'name', 'materials'),
      ),
    );
  });
}
