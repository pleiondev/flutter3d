/// The kernel language on WebGPU: a bundle's kernel section loads as compute
/// stages, translated to WGSL by `flutter3d_shaders`, with the bindings the
/// pipeline layout is built from; a reload compiles a kernel in use again.
///
/// Runs on both platforms, as `webgpu_loaded_shaders_test.dart` does: the
/// translation and the reflection are decided before anything touches a GPU.
library;

import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/kernel.dart';
import 'package:flutter3d_webgpu/src/webgpu_bundle_section.dart';
import 'package:flutter3d_webgpu/src/webgpu_compute_stage.dart';
import 'package:flutter3d_webgpu/src/webgpu_loaded_shaders.dart';
import 'package:flutter3d_webgpu/src/webgpu_shaders.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Compiler with WgslModuleCompiler {
  final List<String> compiled = <String>[];

  @override
  Object compileModule(String name, String wgsl) {
    compiled.add(wgsl);
    return Object();
  }
}

const String _blur = '''
compute Blur {
  workgroup 8, 8;
  buffer weights: f32[] read;
  texture source: rgba8;
  image target: rgba8;
  kernel {
    let x = i32(id.x);
    let y = i32(id.y);
    store(target, x, y, load(source, x, y) * weights[0]);
  }
}
''';

void main() {
  test('a kernel bundle loads with no WGSL section of its own', () {
    // Mutation: demand the webgpu section, and a bundle of kernels is
    // refused by the one backend whose compute runs them natively.
    final compiler = _Compiler();
    final library = WebGpuLoadedShaderLibrary.load(
      compiler,
      kernelBundle('kernels', ComputeKernel.parseAll(_blur)).encode(),
    );
    final handle = library['Blur']!;
    final shader = handle.backend as WebGpuComputeShader;
    expect(shader.stage.workgroupSize, const WorkgroupSize(8, 8, 1));
    expect(
      compiler.compiled.single,
      contains('@compute @workgroup_size(8, 8, 1)'),
    );
  });

  test('every binding is reflected in group zero, in declaration order', () {
    // Mutation: give the texture a sampler slot, and the layout names a
    // binding the WGSL does not declare: the browser refuses the pipeline.
    final stage = webgpuKernelStage(ComputeKernel.parse(_blur));
    expect(stage.storage.single.name, 'weights');
    expect(stage.storage.single.binding, 0);
    expect(stage.storage.single.readOnly, isTrue);
    expect(stage.loadedTextures.single.name, 'source');
    expect(stage.loadedTextures.single.binding, 1);
    expect(stage.textures, isEmpty);
    expect(stage.storageTextures.single.binding, 2);
    expect(stage.storageTextures.single.format, TextureFormat.r8g8b8a8UNormInt);
    expect(stage.storageTextures.single.access, StorageTextureAccess.writeOnly);
  });

  test('a reload compiles a kernel in use from its new source', () {
    // Mutation: skip compute handles on a reload, and a pipeline made after
    // it still runs the old kernel.
    final compiler = _Compiler();
    final library = WebGpuLoadedShaderLibrary.load(
      compiler,
      kernelBundle('kernels', ComputeKernel.parseAll(_blur)).encode(),
    );
    final handle = library['Blur']!;
    library.refresh(
      kernelBundle(
        'kernels',
        ComputeKernel.parseAll(
          _blur.replaceAll('workgroup 8, 8', 'workgroup 4, 4'),
        ),
      ).encode(),
    );
    expect(library['Blur'], same(handle));
    expect(
      (handle.backend as WebGpuComputeShader).stage.workgroupSize,
      const WorkgroupSize(4, 4, 1),
    );
    expect(
      () => library.refresh(
        kernelBundle('kernels', const <ComputeKernel>[]).encode(),
      ),
      throwsA(
        isA<ShaderBundleException>().having(
          (e) => e.reason,
          'reason',
          contains('kernel "Blur"'),
        ),
      ),
    );
  });

  test('a version 3 kernel reflects its uniform block and image formats', () {
    // Mutation: leave the block out of the reflection, and the layout has
    // no uniform binding where the WGSL declares one: the browser refuses
    // the pipeline; answer RGBA8 for the float image, and the bind group
    // over an rgba32float view is refused.
    final kernel = ComputeKernel.parse('''
kernel 3
compute Tint {
  workgroup 8;
  buffer out: f32[] read_write;
  uniform params { scale: f32; count: u32; tint: vec4; }
  image target: rgba32float;
  kernel {
    out[id.x] = params.scale * f32(params.count);
    store(target, 0, 0, params.tint);
  }
}
''');
    final stage = webgpuKernelStage(kernel);
    final block = stage.blocks.single;
    expect(block.name, 'params');
    expect((block.group, block.binding), (0, 1));
    expect(block.sizeInBytes, 32);
    expect(
      block.members.map((m) => '${m.name}@${m.offsetInBytes}+${m.sizeInBytes}'),
      <String>['scale@0+4', 'count@4+4', 'tint@16+16'],
    );
    expect(
      stage.storageTextures.single.format,
      TextureFormat.r32g32b32a32Float,
    );
    // The bytes a bind of the block writes: the count as an integer.
    final bytes = webgpuBlockBytes(stage, block, <String, Float32List>{
      'scale': Float32List.fromList(<double>[0.5]),
      'count': Float32List.fromList(<double>[3]),
    });
    expect(bytes.getFloat32(0, Endian.little), 0.5);
    expect(bytes.getUint32(4, Endian.little), 3);
  });

  test('a generated stage\'s block keeps writing floats where it says', () {
    const block = WebGpuBlock(
      name: 'Info',
      group: 0,
      binding: 0,
      sizeInBytes: 16,
      members: <WebGpuBlockMember>[
        WebGpuBlockMember(name: 'v', offsetInBytes: 0, sizeInBytes: 16),
      ],
    );
    const stage = WebGpuComputeStage(
      wgsl: '',
      storage: <WebGpuStorageBinding>[],
      blocks: <WebGpuBlock>[block],
      workgroupSize: WorkgroupSize(1, 1, 1),
    );
    final bytes = webgpuBlockBytes(stage, block, <String, Float32List>{
      'v': Float32List.fromList(<double>[1, 2, 3, 4]),
    });
    expect(bytes.getFloat32(8, Endian.little), 3);
    expect(
      () => webgpuBlockBytes(stage, block, <String, Float32List>{
        'w': Float32List(1),
      }),
      throwsStateError,
    );
  });

  test('the engine\'s compute stages are its kernels, translated', () {
    // Mutation: keep answering PrefixSum from the generated GLSL table,
    // and WebGPU runs a different translation from the sidecar and the
    // CPU, which the same bytes cannot be held to.
    final compiler = _Compiler();
    final library = WebGpuShaderLibrary(
      compiler,
      const WebGpuSectionStages(
        vertex: <String, WebGpuStage>{},
        fragment: <String, WebGpuStage>{},
      ),
    );
    for (final name in engineKernels.keys) {
      final shader = library[name]!.backend as WebGpuComputeShader;
      expect(shader.stage.wgsl, engineKernels[name]!.toWgsl().code);
      expect(shader.stage.kernel, same(engineKernels[name]));
    }
    final scan = library['SplatSortScan']!.backend as WebGpuComputeShader;
    expect(scan.stage.storage.single.name, 'SortCounts');
    expect(scan.stage.blocks.single.name, 'SortInfo');
  });
}
