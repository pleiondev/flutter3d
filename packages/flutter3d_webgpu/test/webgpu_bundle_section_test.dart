/// The bundle section, written and read back.
///
/// Runs on both platforms, which is the point of the file it tests: the packer
/// writes it on the VM and the device reads it in a browser, and one codec both
/// import is how the two stay the same document rather than two hand-kept
/// transcriptions of a format nobody wrote down.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/translate.dart'
    show BundleSectionFormatException;
import 'package:flutter3d_webgpu/src/webgpu_bundle_section.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final stage = WebGpuStage(
    wgsl:
        '@vertex fn main() -> @builtin(position) vec4<f32> '
        '{ return vec4<f32>(0.0); }',
    attributes: const <WebGpuAttribute>[
      WebGpuAttribute(
        name: 'position',
        location: 0,
        format: VertexFormat.float32x3,
      ),
      WebGpuAttribute(
        name: 'texcoord',
        location: 1,
        format: VertexFormat.float32x2,
      ),
    ],
    blocks: const <WebGpuBlock>[
      WebGpuBlock(
        name: 'FrameInfo',
        group: 0,
        binding: 0,
        sizeInBytes: 80,
        members: <WebGpuBlockMember>[
          WebGpuBlockMember(name: 'mvp', offsetInBytes: 0, sizeInBytes: 64),
          WebGpuBlockMember(name: 'tint', offsetInBytes: 64, sizeInBytes: 16),
        ],
      ),
    ],
    samplers: const <WebGpuSampler>[
      WebGpuSampler(
        name: 'sky_texture',
        group: 0,
        textureBinding: 1,
        samplerBinding: 2,
        dimension: WebGpuTextureDimension.cube,
      ),
    ],
  );

  test('a section comes back the way it went in', () {
    final decoded = decodeWebGpuSection(
      encodeWebGpuSection(
        vertex: <String, WebGpuStage>{'MeshVertex': stage},
        fragment: <String, WebGpuStage>{},
      ),
    );

    final back = decoded.vertex['MeshVertex']!;
    expect(decoded.fragment, isEmpty);
    expect(back.wgsl, stage.wgsl);
    expect(
      back.attributes.map((a) => _Attribute(a.name, a.location, a.format)),
      const <_Attribute>[
        _Attribute('position', 0, VertexFormat.float32x3),
        _Attribute('texcoord', 1, VertexFormat.float32x2),
      ],
    );
    final block = back.blocks.single;
    expect(block.name, 'FrameInfo');
    expect(block.group, 0);
    expect(block.binding, 0);
    expect(block.sizeInBytes, 80);
    expect(
      block.members.map((m) => _Member(m.name, m.offsetInBytes, m.sizeInBytes)),
      const <_Member>[_Member('mvp', 0, 64), _Member('tint', 64, 16)],
    );
    final sampler = back.samplers.single;
    expect(sampler.name, 'sky_texture');
    expect(sampler.group, 0);
    expect(sampler.textureBinding, 1);
    expect(sampler.samplerBinding, 2);
    expect(sampler.dimension, WebGpuTextureDimension.cube);
  });

  test('a sampler carries two bindings, because WGSL needs two', () {
    // The one shape worth restating in a test: `bindTexture('sky_texture', …)`
    // is one call on the contract and two bind group entries underneath, and a
    // section that carried one number would leave the device guessing the
    // other.
    final sampler = stage.samplers.single;
    expect(sampler.samplerBinding, isNot(sampler.textureBinding));
  });

  group('refusals', () {
    ByteData bytes(Object document) =>
        Uint8List.fromList(utf8.encode(jsonEncode(document))).buffer
            .asByteData();

    test('bytes that are not the document', () {
      expect(
        () => decodeWebGpuSection(bytes(<Object>[])),
        throwsA(isA<BundleSectionFormatException>()),
      );
      expect(
        () => decodeWebGpuSection(bytes(<String, Object>{'vertex': 1})),
        throwsA(isA<BundleSectionFormatException>()),
      );
    });

    test('a stage with no WGSL in it', () {
      expect(
        () => decodeWebGpuSection(
          bytes(<String, Object>{
            'vertex': <String, Object>{
              'A': <String, Object>{
                'attributes': <Object>[],
                'blocks': <Object>[],
                'samplers': <Object>[],
              },
            },
            'fragment': <String, Object>{},
          }),
        ),
        throwsA(isA<BundleSectionFormatException>()),
      );
    });

    test('a vertex format nothing in the contract answers to', () {
      // Not a theoretical refusal: a section written by a newer packer against
      // an older contract would land here, and the alternative to refusing is
      // a pipeline built with a format the device silently picked.
      expect(
        () => decodeWebGpuSection(
          bytes(<String, Object>{
            'vertex': <String, Object>{
              'A': <String, Object>{
                'wgsl': '',
                'attributes': <Object>[
                  <String, Object>{
                    'name': 'position',
                    'location': 0,
                    'format': 'float16x3',
                  },
                ],
                'blocks': <Object>[],
                'samplers': <Object>[],
              },
            },
            'fragment': <String, Object>{},
          }),
        ),
        throwsA(isA<BundleSectionFormatException>()),
      );
    });

    test('a texture dimension this backend has no view for', () {
      expect(
        () => decodeWebGpuSection(
          bytes(<String, Object>{
            'vertex': <String, Object>{},
            'fragment': <String, Object>{
              'A': <String, Object>{
                'wgsl': '',
                'attributes': <Object>[],
                'blocks': <Object>[],
                'samplers': <Object>[
                  <String, Object>{
                    'name': 'volume',
                    'group': 1,
                    'texture': 0,
                    'sampler': 1,
                    // `3d` became a view this backend has in 1.0; a name
                    // `GPUTextureViewDimension` does not have stays refused.
                    'dimension': '4d',
                  },
                ],
              },
            },
          }),
        ),
        throwsA(isA<BundleSectionFormatException>()),
      );
    });
  });

  test('a comparison sampler and the 1.0 shapes come back as they went', () {
    // Mutation: drop `comparison` from the writer. The slot comes back an
    // ordinary one, its layout says `filtering`, and the comparison sampler
    // bound to it is a bind group the browser refuses.
    final shapes = WebGpuStage(
      wgsl: '',
      attributes: const <WebGpuAttribute>[],
      blocks: const <WebGpuBlock>[],
      samplers: <WebGpuSampler>[
        const WebGpuSampler(
          name: 'shadow_map',
          group: 1,
          textureBinding: 0,
          samplerBinding: 1,
          dimension: WebGpuTextureDimension.twoDimensionalArray,
          comparison: true,
        ),
        for (final MapEntry(key: i, value: dimension)
            in <WebGpuTextureDimension>[
              WebGpuTextureDimension.oneDimensional,
              WebGpuTextureDimension.threeDimensional,
              WebGpuTextureDimension.cubeArray,
            ].asMap().entries)
          WebGpuSampler(
            name: 'map$i',
            group: 1,
            textureBinding: 2 + i * 2,
            samplerBinding: 3 + i * 2,
            dimension: dimension,
          ),
      ],
    );
    final back = decodeWebGpuSection(
      encodeWebGpuSection(
        vertex: const <String, WebGpuStage>{},
        fragment: <String, WebGpuStage>{'Shadowed': shapes},
      ),
    ).fragment['Shadowed']!;
    expect(
      back.samplers.map((WebGpuSampler s) => s.dimension),
      <WebGpuTextureDimension>[
        WebGpuTextureDimension.twoDimensionalArray,
        WebGpuTextureDimension.oneDimensional,
        WebGpuTextureDimension.threeDimensional,
        WebGpuTextureDimension.cubeArray,
      ],
    );
    expect(back.samplers.map((WebGpuSampler s) => s.comparison), <bool>[
      true,
      false,
      false,
      false,
    ]);
  });

  test('a section with no comparison slot is written as it always was', () {
    // Mutation: write `comparison: false` for every sampler. A section packed
    // before 1.0 and repacked now differs by a key in every sampler, and the
    // bundle hash moves with nothing having changed.
    final json = utf8.decode(
      encodeWebGpuSection(
        vertex: <String, WebGpuStage>{'MeshVertex': stage},
        fragment: const <String, WebGpuStage>{},
      ).buffer.asUint8List(),
    );
    expect(json, isNot(contains('comparison')));
  });
}

/// A vertex attribute as the test compares it: name, location and format.
final class _Attribute {
  const _Attribute(this.name, this.location, this.format);

  final String name;
  final int location;
  final VertexFormat format;

  @override
  bool operator ==(Object other) =>
      other is _Attribute &&
      other.name == name &&
      other.location == location &&
      other.format == format;

  @override
  int get hashCode => Object.hash(name, location, format);

  @override
  String toString() => '($name, $location, $format)';
}

/// A block member as the test compares it: name, offset and size in bytes.
final class _Member {
  const _Member(this.name, this.offset, this.size);

  final String name;
  final int offset;
  final int size;

  @override
  bool operator ==(Object other) =>
      other is _Member &&
      other.name == name &&
      other.offset == offset &&
      other.size == size;

  @override
  int get hashCode => Object.hash(name, offset, size);

  @override
  String toString() => '($name, $offset, $size)';
}
