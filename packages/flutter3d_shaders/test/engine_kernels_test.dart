/// The engine's compute stages in the kernel language: the names and
/// bindings the GLSL had, and the answers it gave.
///
///     dart test test/engine_kernels_test.dart
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_shaders/flutter3d_shaders.dart' show computeShaders;
import 'package:flutter3d_shaders/kernel.dart';
import 'package:test/test.dart';

ByteData _u32(List<int> values) {
  final data = ByteData(values.length * 4);
  for (var i = 0; i < values.length; i++) {
    data.setUint32(i * 4, values[i], Endian.little);
  }
  return data;
}

List<int> _read(ByteData data, [int? count]) => <int>[
  for (var i = 0; i < (count ?? data.lengthInBytes ~/ 4); i++)
    data.getUint32(i * 4, Endian.little),
];

void main() {
  test('every engine compute stage is a kernel of version 3', () {
    // Mutation: leave a stage out of the source, and a backend asked for
    // it by name answers null.
    expect(engineKernels.keys.toSet(), computeShaders.toSet());
    for (final kernel in engineKernels.values) {
      expect(kernel.languageVersion, 3, reason: kernel.name);
      expect(kernel.workgroupSize, const WorkgroupSize(256, 1, 1));
    }
    expect(
      kernelsOf(engineKernelBundle()).keys.toSet(),
      computeShaders.toSet(),
    );
  });

  test('the bindings keep the names the GLSL gave them', () {
    // A caller binds by these: Values, SortKeys, SortInfo with its sort.
    String names(String stage) =>
        engineKernels[stage]!.bindings.map((b) => b.name).join(' ');
    expect(names('PrefixSum'), 'Values');
    expect(names('SplatSortCount'), 'SortKeys SortCounts SortInfo');
    expect(names('SplatSortScan'), 'SortCounts SortInfo');
    expect(
      names('SplatSortScatter'),
      'SortKeysIn SortOrderIn SortOffsets SortKeysOut SortOrderOut SortInfo',
    );
    final info = engineKernels['SplatSortScan']!.binding('SortInfo')!;
    expect(info.kind, KernelBindingKind.uniform);
    expect(info.block!.members.single.name, 'sort');
  });

  test('PrefixSum scans 1024 integers in one workgroup', () {
    // The answer is i(i+1)/2, which knows nothing of how it was reached.
    // Mutation: drop the barrier between the read and the write of a
    // doubling step, and the scan adds sums already added.
    final values = _u32(<int>[for (var i = 0; i < 1024; i++) i]);
    engineKernels['PrefixSum']!.toDartKernel().dispatch(
      KernelInputs(buffers: <String, ByteData>{'Values': values}),
      1,
    );
    expect(_read(values), <int>[
      for (var i = 0; i < 1024; i++) i * (i + 1) ~/ 2,
    ]);
  });

  test('the splat sort orders keys as a stable sort does', () {
    // Two 8-bit passes as the renderer runs them over 700 16-bit keys,
    // three tiles with a short last one. Mutation: rank a key among the
    // tile's later ones, and equal keys come out of order.
    const count = 700;
    final random = math.Random(7);
    final keys = <int>[for (var i = 0; i < count; i++) random.nextInt(1 << 16)];
    final tiles = (count + 255) ~/ 256;
    final countStage = engineKernels['SplatSortCount']!.toDartKernel();
    final scanStage = engineKernels['SplatSortScan']!.toDartKernel();
    final scatterStage = engineKernels['SplatSortScatter']!;
    final scatter = scatterStage.toDartKernel();
    final block = scatterStage.binding('SortInfo')!.block!;
    final keysA = _u32(keys);
    final keysB = ByteData(count * 4);
    final orderB = ByteData(count * 4);
    final counts = ByteData(tiles * 256 * 4);
    final indices = ByteData(count * 6 * 4);
    for (final shift in const <int>[0, 8]) {
      final last = shift == 8;
      final info = block.pack(<String, Float32List>{
        'sort': Float32List.fromList(<double>[
          count.toDouble(),
          shift.toDouble(),
          tiles.toDouble(),
          if (last) 2.0 else 0.0,
        ]),
      });
      final keysIn = last ? keysB : keysA;
      countStage.dispatch(
        KernelInputs(
          buffers: <String, ByteData>{'SortKeys': keysIn, 'SortCounts': counts},
          uniforms: <String, ByteData>{'SortInfo': info},
        ),
        tiles,
      );
      scanStage.dispatch(
        KernelInputs(
          buffers: <String, ByteData>{'SortCounts': counts},
          uniforms: <String, ByteData>{'SortInfo': info},
        ),
        1,
      );
      scatter.dispatch(
        KernelInputs(
          buffers: <String, ByteData>{
            'SortKeysIn': keysIn,
            'SortOrderIn': last ? orderB : keysA,
            'SortOffsets': counts,
            'SortKeysOut': last ? keysA : keysB,
            'SortOrderOut': last ? indices : orderB,
          },
          uniforms: <String, ByteData>{'SortInfo': info},
        ),
        tiles,
      );
    }
    final order = <int>[for (var i = 0; i < count; i++) i]
      ..sort((a, b) {
        final byKey = keys[a].compareTo(keys[b]);
        return byKey != 0 ? byKey : a.compareTo(b);
      });
    expect(_read(indices), <int>[
      for (final splat in order)
        for (var k = 0; k < 6; k++) splat * 6 + k,
    ]);
  });

  test('naga reads each stage\'s WGSL', () {
    // The WGSL WebGPU and the sidecar compile, held to a compiler here:
    // a barrier naga finds outside uniform control would fail on every
    // GPU. Skipped where naga is not installed.
    if (Process.runSync('which', <String>['naga']).exitCode != 0) {
      markTestSkipped('naga is not installed');
      return;
    }
    final dir = Directory.systemTemp.createTempSync('engine_kernels');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final kernel in engineKernels.values) {
      final file = File('${dir.path}/${kernel.name}.wgsl')
        ..writeAsStringSync(kernel.toWgsl().code);
      final result = Process.runSync('naga', <String>[file.path]);
      expect(result.exitCode, 0, reason: '${kernel.name}: ${result.stderr}');
    }
  });
}
