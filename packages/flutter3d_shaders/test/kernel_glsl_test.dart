/// The kernel language as GLSL, the form `impellerc` compiles into the
/// engine's compute stages for Impeller — 1.0.0-rc.4.
///
/// Held to the names flutter_gpu binds by and to what WGSL gives and GLSL
/// does not; that the four engine kernels compile and compute the CPU's
/// bytes is `flutter3d_impeller`'s `compute_gpu_test.dart` and
/// `flutter3d_app`'s `impeller_splat_sort_test.dart`, on a GPU.
library;

import 'package:flutter3d_shaders/kernel.dart';
import 'package:test/test.dart';

void main() {
  test('a binding keeps its name, as flutter_gpu looks it up', () {
    // Mutation: prefix the block's name as the WGSL does, and
    // getStorageBufferSlot("Values") finds nothing.
    final glsl = engineKernels['PrefixSum']!.toGlsl();
    expect(
      glsl,
      contains(
        'layout(std430, binding = 0) buffer Values { uint data[]; } b_Values;',
      ),
    );
    final scatter = engineKernels['SplatSortScatter']!.toGlsl();
    expect(scatter, contains('readonly buffer SortKeysIn'));
    expect(
      scatter,
      contains('uniform SortInfo {\n  vec4 sort;\n} b_SortInfo;'),
    );
  });

  test('workgroup memory starts at zero, as WGSL gives it', () {
    // Mutation: leave the clearing loop out, and a shared array starts with
    // whatever the last workgroup left in it.
    final glsl = engineKernels['SplatSortCount']!.toGlsl();
    final clear = glsl.indexOf('s_digits[f3d_i] = 0u;');
    expect(clear, greaterThan(0));
    expect(glsl.indexOf('barrier();', clear), greaterThan(clear));
    expect(clear, lessThan(glsl.indexOf('SortInfo.sort')));
  });

  test('rounding, remainders and sums are the other placements\'', () {
    // Mutation: emit `round` as GLSL's, which may round a half away from
    // zero, or a float remainder as `mod`, which floors.
    final glsl = ComputeKernel.parse('''
compute Shape {
  workgroup 64;
  buffer values: f32[] read_write;
  buffer counts: i32[] read_write;
  kernel {
    let i = id.x;
    values[i] = round(values[i] * 2.0) + values[i] % 3.0;
    counts[i] = counts[i] % 4;
  }
}
''').toGlsl();
    expect(glsl, contains('roundEven('));
    expect(glsl, contains('trunc('));
    expect(glsl, isNot(contains('mod(')));
    expect(glsl, contains('f3d_exact('));
    expect(glsl, contains('f3d_zero = gl_GlobalInvocationID.z >> 31u;'));
  });

  test('a binding named with a word GLSL keeps is refused by name', () {
    // Mutation: emit it anyway, and impellerc stops on a syntax error that
    // names neither the kernel nor the binding.
    final kernel = ComputeKernel.parse('''
compute Copy {
  workgroup 64;
  buffer input: u32[] read;
  buffer sums: u32[] read_write;
  kernel { sums[id.x] = input[id.x]; }
}
''');
    expect(
      kernel.toGlsl,
      throwsA(
        isA<UnsupportedError>().having(
          (e) => e.message,
          'message',
          allOf(contains('Copy'), contains('"input"')),
        ),
      ),
    );
  });
}
