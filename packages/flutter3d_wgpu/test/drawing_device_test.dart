/// The drawing device as an application meets it: added to a registry and
/// opened at the size asked, drawing a bundle's own WGSL, and saying which
/// adapter it is on.
///
/// A machine with no adapter skips each test with the reason.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_conformance/flutter3d_conformance.dart'
    show ConformanceDeclinedException, capabilityChecks, computeChecks;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart' show MaskedDevice;
import 'package:flutter3d_shaders/kernel.dart';
import 'package:flutter3d_shaders/translate.dart' show WebGpuSectionStages;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:flutter3d_wgpu/src/wgpu_draw_device.dart' show WgpuDevice;
import 'package:test/test.dart';

import 'float_images.dart';

/// A full-screen triangle filled with the colour in `Tint`.
const String _vertex = '''
@vertex fn main(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
  let x = f32((i << 1u) & 2u) * 2.0 - 1.0;
  let y = f32(i & 2u) * 2.0 - 1.0;
  return vec4<f32>(x, y, 0.0, 1.0);
}
''';

const String _fragment = '''
struct Tint { colour: vec4<f32>, }
@group(0) @binding(0) var<uniform> tint: Tint;
@fragment fn main() -> @location(0) vec4<f32> { return tint.colour; }
''';

/// A 16-byte block [name] at group 0, [binding], of one `vec4` member.
Map<String, Object> _block(String name, int binding, String member) =>
    <String, Object>{
      'name': name,
      'group': 0,
      'binding': binding,
      'size': 16,
      'members': <Object>[
        <String, Object>{'name': member, 'offset': 0, 'size': 16},
      ],
    };

/// Nine blocks of a material's own, `A0` to `A8`, each read by the fill:
/// past the eight dynamic uniform buffers a layout is guaranteed unless
/// they are packed into one binding.
final String _nineBlocks = <String>[
  for (var i = 0; i < 9; i++) ...<String>[
    'struct A$i { v: vec4<f32>, }',
    '@group(0) @binding($i) var<uniform> a$i: A$i;',
  ],
  '@fragment fn main() -> @location(0) vec4<f32> {',
  '  return ${[for (var i = 0; i < 9; i++) 'a$i.v'].join(' + ')};',
  '}',
].join('\n');

/// A fill whose colour is read from a storage buffer, times a texel of a
/// read-only storage texture — since 1.0.0-rc.4.
const String _storageFragment = '''
@group(0) @binding(0) var<storage, read> paint: array<vec4<f32>>;
@group(0) @binding(1) var scale: texture_storage_2d<r32float, read>;
@fragment fn main() -> @location(0) vec4<f32> {
  return paint[0] * textureLoad(scale, vec2<i32>(0, 0)).r;
}
''';

/// The lower-left half of the target, its edge across the diagonal: the
/// pixels on it are partly covered.
const String _halfVertex = '''
@vertex fn main(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
  var corners = array<vec2<f32>, 3>(
    vec2<f32>(-1.0, -1.0), vec2<f32>(1.0, -1.0), vec2<f32>(-1.0, 1.0));
  return vec4<f32>(corners[i], 0.0, 1.0);
}
''';

ByteData _bundle({
  String vertex = _vertex,
  String fragment = _fragment,
  List<Object>? blocks,
  List<Object>? storage,
}) {
  final section = jsonEncode(<String, Object>{
    'version': 1,
    'vertex': <String, Object>{
      'FillVertex': <String, Object>{
        'wgsl': vertex,
        'attributes': <Object>[],
        'blocks': <Object>[],
        'samplers': <Object>[],
      },
    },
    'fragment': <String, Object>{
      'Fill': <String, Object>{
        'wgsl': fragment,
        'attributes': <Object>[],
        'blocks': blocks ?? <Object>[_block('Tint', 0, 'colour')],
        'samplers': <Object>[],
        'storage': ?storage,
      },
    },
  });
  return ShaderBundle(
    name: 'fill',
    sdk: '3.12.0',
    stages: const <ShaderBundleStage>[
      ShaderBundleStage('FillVertex'),
      ShaderBundleStage('Fill', fragment: true),
    ],
    sections: <String, ByteData>{
      ShaderBundle.webgpuSection: ByteData.sublistView(
        Uint8List.fromList(utf8.encode(section)),
      ),
    },
  ).encode();
}

Future<GraphicsDevice?> _open({int width = 8, int height = 8}) async {
  try {
    return await WgpuDrawing.open(
      request: DeviceRequest(width: width, height: height),
      stages: const WebGpuSectionStages(),
    );
  } on DeviceUnavailableException catch (refused) {
    markTestSkipped('no wgpu adapter here: ${refused.message}');
    return null;
  }
}

void main() {
  test(
    'a registry opens it at the size asked, and it names its adapter',
    () async {
      // Mutation: register it under another id, or open it at a fixed size,
      // and a tool asking for `wgpu` at 32 by 16 gets something else.
      final registry = DeviceRegistry();
      registerWgpuDrawingBackend(
        registry,
        stages: () => const WebGpuSectionStages(),
      );
      final GraphicsDevice device;
      try {
        device = await registry.openById(
          BackendId.wgpu,
          const DeviceRequest(width: 32, height: 16),
        );
      } on DeviceUnavailableException catch (refused) {
        markTestSkipped('no wgpu adapter here: ${refused.message}');
        return;
      }
      expect(device.backendId, BackendId.wgpu);
      final adapter = WgpuDrawing.adapterInfo(device)!;
      expect(adapter.name, isNotEmpty);
      expect(adapter.backend, isNot(WgpuBackend.other));
      expect(
        WgpuDrawing.adapterInfo(
          MaskedDevice(device, disabledFeatures: const <DeviceFeature>[]),
        ),
        isNotNull,
        reason: 'the adapter answers through a wrapper, by its extension',
      );
      expect(WgpuDrawing.draws(ValidatingDevice(device)), isTrue);
      expect(WgpuSidecar.adapterInfo(device), isNull);
      expect(BackendChoice.of(device)?.passedOver, isEmpty);
      device.dispose();
    },
  );

  test('its size is the request\'s, on a fallback adapter too', () async {
    // Mutation: take the size from anywhere but the request (a fixed
    // default, or the two swapped), and a device asked for at 64 by 32
    // reports another size.
    for (final fallbackAdapter in <bool>[true, false]) {
      final GraphicsDevice device;
      try {
        device = await WgpuDrawing.open(
          request: const DeviceRequest(width: 64, height: 32),
          stages: const WebGpuSectionStages(),
          fallbackAdapter: fallbackAdapter,
        );
      } on DeviceUnavailableException catch (refused) {
        expect(refused.message, isNotEmpty, reason: 'a refusal says why');
        if (!fallbackAdapter) {
          markTestSkipped('no wgpu adapter here: ${refused.message}');
        }
        continue;
      }
      final drawing = device as WgpuDevice;
      expect((drawing.width, drawing.height), (64, 32));
      device.dispose();
    }
  });

  test('a bundle\'s own WGSL draws, its block filled by name', () async {
    // Mutation: drop the uniform block's landing in the arena, and the
    // triangle draws the zeros an unbound block reads.
    final device = await _open();
    if (device == null) return;
    final library = await device.loadShaders(_bundle());
    final vertex = library['FillVertex']!;
    final fragment = library['Fill']!;
    final pipeline = device.createPipeline(vertex, fragment);
    final target = device.createTexture(
      const RenderTargetDescriptor(
        width: 8,
        height: 8,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    final pass = device.beginRenderPass(
      RenderPassDescriptor(colors: <ColorTarget>[ColorTarget(texture: target)]),
    )..bindPipeline(pipeline);
    expect(
      pass.bindUniformBlock(fragment, 'Tint', <String, Float32List>{
        'colour': Float32List.fromList(<double>[0, 1, 0, 1]),
      }),
      isTrue,
    );
    pass
      ..drawNonIndexed(vertexCount: 3)
      ..submit();
    final pixels = Uint8List.sublistView(await device.readback(target));
    expect(pixels.sublist(4 * 36, 4 * 36 + 4), <int>[0, 255, 0, 255]);
    expect(device.pipelineRefusals.drain(), isEmpty);
    device.dispose();
  });

  test(
    'nine blocks of a material\'s own draw, packed in one binding',
    () async {
      // Mutation: compile the section's stage unpacked, and the layout asks
      // for nine dynamic uniform buffers and is refused; land a packed block
      // at offset zero, and only the last one bound reaches the shader.
      final device = await _open();
      if (device == null) return;
      final library = await device.loadShaders(
        _bundle(
          fragment: _nineBlocks,
          blocks: <Object>[for (var i = 0; i < 9; i++) _block('A$i', i, 'v')],
        ),
      );
      final vertex = library['FillVertex']!;
      final fragment = library['Fill']!;
      final pipeline = device.createPipeline(vertex, fragment);
      final target = device.createTexture(
        const RenderTargetDescriptor(
          width: 8,
          height: 8,
          format: TextureFormat.r8g8b8a8UNormInt,
        ),
      );
      final pass = device.beginRenderPass(
        RenderPassDescriptor(
          colors: <ColorTarget>[ColorTarget(texture: target)],
        ),
      )..bindPipeline(pipeline);
      for (var i = 0; i < 9; i++) {
        // Eight eighths of green, and the alpha from the last.
        final v = i < 8 ? <double>[0, 0.125, 0, 0] : <double>[0, 0, 0, 1];
        expect(
          pass.bindUniformBlock(fragment, 'A$i', <String, Float32List>{
            'v': Float32List.fromList(v),
          }),
          isTrue,
        );
      }
      pass
        ..drawNonIndexed(vertexCount: 3)
        ..submit();
      final pixels = Uint8List.sublistView(await device.readback(target));
      expect(device.pipelineRefusals.drain(), isEmpty);
      expect(pixels.sublist(4 * 36, 4 * 36 + 4), <int>[0, 255, 0, 255]);
      device.dispose();
    },
  );

  test(
    'four samples resolve, through the pass and through a transfer',
    () async {
      // Mutation: draw one sample again, or drop the resolve target's index
      // from the pass, and the diagonal is all or nothing, or never resolved.
      final device = await _open();
      if (device == null) return;
      expect(device.features.has(DeviceFeature.offscreenMultisample), isTrue);
      expect(device.preferredSampleCount, 4);
      final library = await device.loadShaders(_bundle(vertex: _halfVertex));
      final vertex = library['FillVertex']!;
      final fragment = library['Fill']!;
      final pipeline = device.createPipeline(vertex, fragment);
      const format = TextureFormat.r8g8b8a8UNormInt;
      final samples = device.createTexture(
        const RenderTargetDescriptor(
          width: 8,
          height: 8,
          format: format,
          sampleCount: 4,
        ),
      );
      TextureHandle single() => device.createTexture(
        const RenderTargetDescriptor(width: 8, height: 8, format: format),
      );
      final throughPass = single();
      final throughTransfer = single();
      final pass = device.beginRenderPass(
        RenderPassDescriptor(
          colors: <ColorTarget>[
            ColorTarget(
              texture: samples,
              resolveTexture: throughPass,
              storeAction: StoreAction.storeAndMultisampleResolve,
            ),
          ],
        ),
      )..bindPipeline(pipeline);
      pass
        ..bindUniformBlock(fragment, 'Tint', <String, Float32List>{
          'colour': Float32List.fromList(<double>[0, 1, 0, 1]),
        })
        ..drawNonIndexed(vertexCount: 3)
        ..submit();
      device.beginTransferPass()
        ..resolveTexture(
          TextureCopyLocation(samples),
          TextureCopyLocation(throughTransfer),
        )
        ..submit();
      for (final resolved in <TextureHandle>[throughPass, throughTransfer]) {
        final pixels = Uint8List.sublistView(await device.readback(resolved));
        int green(int x, int y) => pixels[(y * 8 + x) * 4 + 1];
        // Inside, outside, and on the diagonal: partly covered.
        expect(green(1, 6), 255);
        expect(green(6, 1), 0);
        final edge = <int>[for (var i = 0; i < 8; i++) green(i, i)];
        expect(
          edge.where((g) => g > 0 && g < 255),
          isNotEmpty,
          reason: 'the diagonal is $edge',
        );
      }
      expect(device.pipelineRefusals.drain(), isEmpty);
      expect(
        () => device.readback(samples),
        throwsA(isA<DeviceResourceException>()),
      );
      device.dispose();
    },
  );

  test(
    'depth is a float where the adapter has one, and runs reversed',
    () async {
      // Mutation: keep the 24-bit depth and leave `reversedDepth` out. The
      // renderer draws this device the ordinary way round while Impeller and
      // WebGPU draw reversed, and every picture of a raw shadow atlas is the
      // other way round from theirs.
      final device = await _open();
      if (device == null) return;
      addTearDown(device.dispose);
      if (device.textureFormatSupport(TextureFormat.d32FloatS8UInt) ==
          TextureFormatSupport.none) {
        expect(device.defaultDepthStencilFormat, TextureFormat.d24UnormS8Uint);
        expect(device.features.has(DeviceFeature.reversedDepth), isFalse);
        markTestSkipped('this adapter has no depth32float-stencil8');
        return;
      }
      expect(device.defaultDepthStencilFormat, TextureFormat.d32FloatS8UInt);
      expect(device.features.has(DeviceFeature.reversedDepth), isTrue);
      final depth = device.createTexture(
        RenderTargetDescriptor(
          width: 8,
          height: 8,
          format: device.defaultDepthStencilFormat,
        ),
      );
      final colour = device.createTexture(
        const RenderTargetDescriptor(
          width: 8,
          height: 8,
          format: TextureFormat.r8g8b8a8UNormInt,
        ),
      );
      device
          .beginRenderPass(
            RenderPassDescriptor(
              colors: <ColorTarget>[ColorTarget(texture: colour)],
              depth: DepthTarget(texture: depth, clearValue: 0.0),
            ),
          )
          .submit();
      expect(device.pipelineRefusals.drain(), isEmpty);
    },
  );

  test('ASTC 8x8 is sampled where the adapter has ASTC', () async {
    // Mutation: answer none for the 8x8 family again, and an adapter that
    // holds it never offers it to a KTX2 transcoder.
    final device = await _open();
    if (device == null) return;
    if (device.textureFormatSupport(TextureFormat.astc4x4LDR) ==
        TextureFormatSupport.none) {
      device.dispose();
      markTestSkipped('this adapter has no ASTC');
      return;
    }
    for (final format in const <TextureFormat>[
      TextureFormat.astc8x8LDR,
      TextureFormat.astc8x8LDRSRGB,
    ]) {
      expect(device.textureFormatSupport(format).sampled, isTrue);
    }
    // The format check asks one block of each format's own size.
    await capabilityChecks
        .firstWhere((c) => c.name == 'every format answer is honest')
        .run(device);
    device.dispose();
  });

  test(
    'a module wgpu will not compile is a refused pipeline, not a throw',
    () async {
      // Mutation: throw from the draw, and one bad material fails every frame
      // where the contract skips its draws and tells the refusal once.
      final device = await _open();
      if (device == null) return;
      final broken = ShaderBundle.decode(_bundle());
      final section = utf8
          .decode(
            Uint8List.sublistView(broken.section(ShaderBundle.webgpuSection)!),
          )
          .replaceFirst('return tint.colour;', 'return nonsense;');
      final library = await device.loadShaders(
        ShaderBundle(
          name: 'broken',
          sdk: broken.sdk,
          stages: broken.stages,
          sections: <String, ByteData>{
            ShaderBundle.webgpuSection: ByteData.sublistView(
              Uint8List.fromList(utf8.encode(section)),
            ),
          },
        ).encode(),
      );
      final pipeline = device.createPipeline(
        library['FillVertex']!,
        library['Fill']!,
      );
      final target = device.createTexture(
        const RenderTargetDescriptor(
          width: 8,
          height: 8,
          format: TextureFormat.r8g8b8a8UNormInt,
        ),
      );
      device.beginRenderPass(
          RenderPassDescriptor(
            colors: <ColorTarget>[ColorTarget(texture: target)],
          ),
        )
        ..bindPipeline(pipeline)
        ..drawNonIndexed(vertexCount: 3)
        ..drawNonIndexed(vertexCount: 3)
        ..submit();
      final refusals = device.pipelineRefusals.drain();
      expect(refusals, hasLength(1));
      expect(refusals.single.reason, PipelineRefusalReason.compile);
      expect(device.pipelineRefusals.isRefused(pipeline), isTrue);
      device.dispose();
    },
  );

  // Since 1.0.0-rc.3 the device that draws computes as well.
  for (final check in computeChecks) {
    test('it computes: ${check.name}', () async {
      // Mutation: leave compute out of the features, and every check
      // declines; bind an image through a view of the wrong level, and the
      // blur's bytes differ.
      final device = await _open();
      if (device == null) return;
      try {
        await check.run(device);
      } on ConformanceDeclinedException catch (declined) {
        fail('the wgpu device declined: ${declined.reason}');
      } finally {
        device.dispose();
      }
    });
  }

  test('a kernel\'s float images keep their exact values here too', () async {
    // Mutation: hand a kernel the image itself instead of a view of it, and
    // the dispatch is refused; leave the format off the kind, and the load
    // is.
    final device = await _open();
    if (device == null) return;
    try {
      await checkFloatImages(device);
    } finally {
      device.dispose();
    }
  });

  test('a bundle of kernels alone loads, with no stages to draw', () async {
    // Mutation: read the webgpu section of every bundle, and one of kernels
    // alone is refused for having no WGSL.
    final device = await _open();
    if (device == null) return;
    try {
      final library = await device.loadShaders(
        kernelBundle(
          'float images',
          ComputeKernel.parseAll(floatImageKernels),
        ).encode(),
      );
      expect(library['Write'], isNotNull);
      expect(library['FillVertex'], isNull);
      expect(device.features.has(DeviceFeature.compute), isTrue);
      expect(device.limits.maxComputeInvocationsPerWorkgroup, greaterThan(0));
    } finally {
      device.dispose();
    }
  });

  test('a compute pass and a render pass write their times', () async {
    // Mutation: drop the timestamp writes from either pass's descriptor,
    // and its two queries read nought.
    final device = await _open();
    if (device == null) return;
    try {
      if (!device.features.has(DeviceFeature.timestampQuery)) {
        expect(
          () => device.createQuerySet(QueryType.timestamp, 4),
          throwsA(isA<UnsupportedCapabilityException>()),
        );
        markTestSkipped('the adapter has no timestamp queries');
        return;
      }
      final times = device.createQuerySet(QueryType.timestamp, 4);
      final library = await device.loadShaders(_bundle());
      final target = device.createTexture(
        const RenderTargetDescriptor(
          width: 8,
          height: 8,
          format: TextureFormat.r8g8b8a8UNormInt,
        ),
      );
      device.beginRenderPass(
          RenderPassDescriptor(
            colors: <ColorTarget>[ColorTarget(texture: target)],
            timestampWrites: PassTimestampWrites(
              querySet: times,
              beginningOfPassIndex: 0,
              endOfPassIndex: 1,
            ),
          ),
        )
        ..bindPipeline(
          device.createPipeline(library['FillVertex']!, library['Fill']!),
        )
        ..drawNonIndexed(vertexCount: 3)
        ..submit();
      // A pass with work in it: Metal runs no encoder that has none.
      final kernels = await device.loadShaders(
        kernelBundle(
          'scan',
          ComputeKernel.parseAll('''
compute Fill {
  workgroup 64;
  buffer out: u32[] read_write;
  kernel { if id.x < len(out) { out[id.x] = id.x; } }
}
'''),
        ).encode(),
      );
      final fill = kernels['Fill']!;
      final out = device.createBuffer(
        const BufferDescriptor(
          lengthInBytes: 256,
          usage: BufferUsage.standardStorage,
        ),
      );
      final compute = device.beginComputePass(
        timestampWrites: PassTimestampWrites(
          querySet: times,
          beginningOfPassIndex: 2,
          endOfPassIndex: 3,
        ),
      )..bindPipeline(device.createComputePipeline(fill));
      expect(compute.bindStorageBuffer(fill, 'out', out), isTrue);
      compute
        ..dispatch(1)
        ..submit();
      final read = await device.readQueryResults(times);
      expect(read, hasLength(4));
      // Each pass's end is written, and not before its start.
      expect(read[1], greaterThan(0));
      expect(read[1], greaterThanOrEqualTo(read[0]));
      expect(read[3], greaterThan(0));
      expect(read[3], greaterThanOrEqualTo(read[2]));
      // Pipeline statistics are wgpu-native's on Vulkan and Direct3D 12
      // alone, and refused by name here.
      expect(
        () => device.createQuerySet(QueryType.pipelineStatistics, 1),
        throwsA(isA<UnsupportedCapabilityException>()),
      );
      times.dispose();
    } finally {
      device.dispose();
    }
  });

  test('a batch of indirect draws draws as many as its count says', () async {
    // Mutation: ignore the count buffer, and the batch counted to one draws
    // its second record too; read the count where the adapter counts on the
    // GPU, or not at all where it does not, and one of the two is wrong.
    final device = await _open();
    if (device == null) return;
    try {
      expect(device.features.has(DeviceFeature.multiDrawIndirect), isTrue);
      final library = await device.loadShaders(_bundle(vertex: _halfVertex));
      final pipeline = device.createPipeline(
        library['FillVertex']!,
        library['Fill']!,
      );
      // The first record draws nothing, the second the lower-left half.
      final records = device.createBuffer(
        const BufferDescriptor(lengthInBytes: 40, usage: BufferUsage.indirect),
        contents: ByteData(40)
          ..setUint32(20, 3, Endian.little)
          ..setUint32(24, 1, Endian.little),
      );
      StorageBuffer count(int n) => device.createBuffer(
        const BufferDescriptor(lengthInBytes: 4, usage: BufferUsage.indirect),
        contents: ByteData(4)..setUint32(0, n, Endian.little),
      );
      Future<List<int>> draw(StorageBuffer? counted) async {
        final target = device.createTexture(
          const RenderTargetDescriptor(
            width: 8,
            height: 8,
            format: TextureFormat.r8g8b8a8UNormInt,
          ),
        );
        final pass = device.beginRenderPass(
          RenderPassDescriptor(
            colors: <ColorTarget>[ColorTarget(texture: target)],
          ),
        )..bindPipeline(pipeline);
        pass
          ..bindUniformBlock(library['Fill']!, 'Tint', <String, Float32List>{
            'colour': Float32List.fromList(<double>[0, 1, 0, 1]),
          })
          ..bindIndexData(
            ByteData.sublistView(Uint32List.fromList(<int>[0, 1, 2])),
            IndexType.int32,
            3,
          )
          ..multiDrawIndirect(records, 2, countBuffer: counted)
          ..submit();
        final pixels = Uint8List.sublistView(await device.readback(target));
        // The texel at (1, 6), well inside the lower-left half.
        return pixels.sublist(4 * (6 * 8 + 1), 4 * (6 * 8 + 1) + 4);
      }

      expect(await draw(null), <int>[0, 255, 0, 255]);
      expect(await draw(count(2)), <int>[0, 255, 0, 255]);
      expect(await draw(count(1)), <int>[0, 0, 0, 0]);
    } finally {
      device.dispose();
    }
  });
  // Since 1.0.0-rc.4: what wgpu itself has, on the device that draws.

  test(
    'a fragment stage reads a storage buffer and a storage texture',
    () async {
      // Mutation: lay a read-only buffer out as read_write, or bind the
      // buffer from offset nought, and the pipeline is refused or the second
      // colour is not the one drawn.
      final device = await _open();
      if (device == null) return;
      try {
        expect(device.features.has(DeviceFeature.renderStageStorage), isTrue);
        final library = await device.loadShaders(
          _bundle(
            fragment: _storageFragment,
            blocks: const <Object>[],
            storage: const <Object>[
              <String, Object>{
                'name': 'paint',
                'group': 0,
                'binding': 0,
                'access': 'readOnly',
              },
              <String, Object>{
                'name': 'scale',
                'group': 0,
                'binding': 1,
                'access': 'readOnly',
                'format': 'r32Float',
              },
            ],
          ),
        );
        final fill = library['Fill']!;
        final pipeline = device.createPipeline(library['FillVertex']!, fill);
        final alignment = device.limits.minStorageBufferOffsetAlignment;
        // Red at the start, the colour drawn one alignment in.
        final colours = ByteData(alignment + 16);
        for (final (i, v) in <double>[1, 0, 0, 1].indexed) {
          colours.setFloat32(i * 4, v, Endian.little);
        }
        for (final (i, v) in <double>[0, 1, 0.5, 1].indexed) {
          colours.setFloat32(alignment + i * 4, v, Endian.little);
        }
        final paint = device.createBuffer(
          BufferDescriptor(
            lengthInBytes: colours.lengthInBytes,
            usage: BufferUsage.storage,
          ),
          contents: colours,
        );
        final scale = device.createTexture(
          const TextureDescriptor(
            width: 1,
            height: 1,
            format: TextureFormat.r32Float,
            usage: TextureUsage.storage,
          ),
        );
        device.writeTexture(
          scale,
          ByteData(4)..setFloat32(0, 1, Endian.little),
        );
        final target = device.createTexture(
          const RenderTargetDescriptor(
            width: 8,
            height: 8,
            format: TextureFormat.r8g8b8a8UNormInt,
          ),
        );
        final pass = device.beginRenderPass(
          RenderPassDescriptor(
            colors: <ColorTarget>[ColorTarget(texture: target)],
          ),
        )..bindPipeline(pipeline);
        expect(pass.bindStorageBuffer(fill, 'nothing', paint), isFalse);
        expect(pass.bindStorageTexture(fill, 'paint', scale), isFalse);
        // Unbound, a draw is a mistake, not a draw of zeros.
        expect(
          () => pass.drawNonIndexed(vertexCount: 3),
          throwsA(isA<StateError>()),
        );
        expect(
          pass.bindStorageBuffer(
            fill,
            'paint',
            paint,
            offsetInBytes: alignment,
            sizeInBytes: 16,
          ),
          isTrue,
        );
        expect(
          pass.bindStorageTexture(
            fill,
            'scale',
            scale,
            access: StorageTextureAccess.readOnly,
          ),
          isTrue,
        );
        pass
          ..drawNonIndexed(vertexCount: 3)
          ..submit();
        expect(device.pipelineRefusals.drain(), isEmpty);
        final pixels = Uint8List.sublistView(await device.readback(target));
        expect(pixels.sublist(0, 4), <int>[0, 255, 128, 255]);
      } finally {
        device.dispose();
      }
    },
  );

  test(
    'a bundle draws what it recorded, and only into its own formats',
    () async {
      // Mutation: execute no bundle in the pass, and the target stays clear;
      // let a bundle set a viewport, and it reaches no pass.
      final device = await _open();
      if (device == null) return;
      try {
        final library = await device.loadShaders(_bundle(vertex: _halfVertex));
        final recorder =
            device.createRenderBundleEncoder(
              const RenderBundleDescriptor(
                colorFormats: <TextureFormat>[TextureFormat.r8g8b8a8UNormInt],
              ),
            )..bindPipeline(
              device.createPipeline(library['FillVertex']!, library['Fill']!),
            );
        expect(recorder, isNot(isA<CommandEncoder>()));
        expect(
          () => recorder.setViewport(
            const PassViewport(x: 0, y: 0, width: 4, height: 4),
          ),
          throwsA(isA<StateError>()),
        );
        expect(
          () => recorder.beginOcclusionQuery(0),
          throwsA(isA<StateError>()),
        );
        recorder
          ..bindUniformBlock(library['Fill']!, 'Tint', <String, Float32List>{
            'colour': Float32List.fromList(<double>[0, 0, 1, 1]),
          })
          ..drawNonIndexed(vertexCount: 3);
        final bundle = recorder.finish(label: 'the lower-left half');
        expect(() => recorder.drawNonIndexed(vertexCount: 3), throwsStateError);
        for (final round in <int>[1, 2]) {
          final target = device.createTexture(
            const RenderTargetDescriptor(
              width: 8,
              height: 8,
              format: TextureFormat.r8g8b8a8UNormInt,
            ),
          );
          device.beginRenderPass(
              RenderPassDescriptor(
                colors: <ColorTarget>[ColorTarget(texture: target)],
              ),
            )
            ..executeBundles(<RenderBundle>[bundle])
            ..submit();
          final pixels = Uint8List.sublistView(await device.readback(target));
          expect(pixels.sublist(4 * (6 * 8 + 1), 4 * (6 * 8 + 1) + 4), <int>[
            0,
            0,
            255,
            255,
          ], reason: 'replay $round, inside the half');
          expect(pixels.sublist(4 * (1 * 8 + 6), 4 * (1 * 8 + 6) + 4), <int>[
            0,
            0,
            0,
            0,
          ], reason: 'replay $round, outside it');
        }
        final other = device.createTexture(
          const RenderTargetDescriptor(
            width: 8,
            height: 8,
            format: TextureFormat.r16g16b16a16Float,
          ),
        );
        final pass = device.beginRenderPass(
          RenderPassDescriptor(
            colors: <ColorTarget>[ColorTarget(texture: other)],
          ),
        );
        expect(
          () => pass.executeBundles(<RenderBundle>[bundle]),
          throwsArgumentError,
        );
        pass.submit();
        bundle.dispose();
      } finally {
        device.dispose();
      }
    },
  );

  test(
    'an occlusion query counts a draw, and may not outlive its pass',
    () async {
      // Mutation: open the pass without its occlusion set, and the draw
      // counts nothing; let the pass end with the query open, and wgpu ends
      // the process on the submit it refuses rather than answering.
      final device = await _open();
      if (device == null) return;
      try {
        final library = await device.loadShaders(_bundle());
        final set = device.createQuerySet(QueryType.occlusion, 1);
        final target = device.createTexture(
          const RenderTargetDescriptor(
            width: 8,
            height: 8,
            format: TextureFormat.r8g8b8a8UNormInt,
          ),
        );
        final pass = device.beginRenderPass(
          RenderPassDescriptor(
            colors: <ColorTarget>[ColorTarget(texture: target)],
            occlusionQuerySet: set,
          ),
        )..beginOcclusionQuery(0);
        expect(() => pass.beginOcclusionQuery(0), throwsStateError);
        expect(pass.submit, throwsStateError);
        pass
          ..bindPipeline(
            device.createPipeline(library['FillVertex']!, library['Fill']!),
          )
          ..drawNonIndexed(vertexCount: 3)
          ..endOcclusionQuery()
          ..submit();
        final counted = await device.readQueryResults(set);
        expect(counted, hasLength(1));
        expect(counted.single, greaterThan(0));
        set.dispose();
      } finally {
        device.dispose();
      }
    },
  );

  test(
    'a frame places its compute on this device, the sidecar behind it',
    () async {
      // Mutation: list compute no more, and the step lands on the sidecar.
      final device = await _open();
      if (device == null) return;
      final GraphicsDevice sidecar;
      try {
        sidecar = await WgpuSidecar.open();
      } on DeviceUnavailableException catch (refused) {
        device.dispose();
        markTestSkipped('no sidecar here: ${refused.message}');
        return;
      }
      try {
        final placed = ComputeExecutors(
          device: device,
          sidecar: sidecar,
        ).place(step: 'particles');
        expect(placed.placement, ComputePlacement.device);
        expect(placed.device, same(device));
        final withoutCompute = MaskedDevice(
          device,
          disabledFeatures: const <DeviceFeature>[DeviceFeature.compute],
        );
        final fallen = ComputeExecutors(
          device: withoutCompute,
          sidecar: sidecar,
        ).place(step: 'particles');
        expect(fallen.placement, ComputePlacement.sidecar);
        expect(fallen.device, same(sidecar));
      } finally {
        sidecar.dispose();
        device.dispose();
      }
    },
  );
}
