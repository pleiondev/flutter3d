/// Kernel language 3: workgroup memory and barriers, the ids within a
/// workgroup, uniform blocks, storage-texture formats past RGBA8, and the
/// `atomic` a binding says it is — each read once, translated to WGSL and to
/// Dart, and the Dart kernel computing what the WGSL means.
///
///     dart test test/kernel_language_3_test.dart
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/kernel.dart';
import 'package:test/test.dart';

/// An inclusive scan of 64 values in one workgroup, through workgroup
/// memory: wrong somewhere if a barrier does not hold.
const String _scan = '''
kernel 3
compute Scan {
  workgroup 64;
  buffer values: u32[] read_write;
  shared partial: u32[64];
  kernel {
    let t = local_id.x;
    let i = group_id.x * 64u + t;
    partial[t] = values[i];
    barrier();
    for k in 0u .. 6u {
      let offset = 1u << k;
      var add = 0u;
      if t >= offset { add = partial[t - offset]; }
      barrier();
      partial[t] = partial[t] + add;
      barrier();
    }
    values[i] = partial[t];
  }
}
''';

ByteData _u32(List<int> values) {
  final data = ByteData(values.length * 4);
  for (var i = 0; i < values.length; i++) {
    data.setUint32(i * 4, values[i], Endian.little);
  }
  return data;
}

List<int> _read(ByteData data) => <int>[
  for (var i = 0; i < data.lengthInBytes ~/ 4; i++)
    data.getUint32(i * 4, Endian.little),
];

Matcher _refused(String reason) => throwsA(
  isA<ComputeKernelException>().having(
    (e) => e.reason,
    'reason',
    contains(reason),
  ),
);

/// A one-workgroup kernel of version 3 with [declarations] and [body].
String _v3(String declarations, String body, {int workgroup = 4}) =>
    '''
kernel 3
compute Probe {
  workgroup $workgroup;
  buffer out: u32[] read_write;
  $declarations
  kernel {
    $body
  }
}
''';

/// A storage image that keeps the floats a kernel stores, unrounded.
final class _FloatImage extends KernelImage {
  _FloatImage(this.width, this.height)
    : texels = Float32List(width * height * 4);

  @override
  final int width;

  @override
  final int height;

  final Float32List texels;

  @override
  void store(int x, int y, Float32List rgba) {
    texels.setRange((y * width + x) * 4, (y * width + x) * 4 + 4, rgba);
  }
}

void main() {
  test('the language is at version 3', () {
    // Mutation: leave the version at 2, and every source below is refused
    // as newer than this build.
    expect(kernelLanguageVersion, 3);
    expect(ComputeKernel.parse(_scan).languageVersion, 3);
  });

  group('workgroup memory and barriers', () {
    test('a scan through workgroup memory is right in every workgroup', () {
      // Mutation: run each invocation to its end before the next starts,
      // as versions 1 and 2 do, and the scan reads partial sums no one has
      // written yet.
      final kernel = ComputeKernel.parse(_scan);
      expect(kernel.workgroupMemoryBytes, 64 * 4);
      final input = <int>[for (var i = 0; i < 128; i++) (i * 7 + 3) % 50];
      final values = _u32(input);
      kernel.toDartKernel().dispatch(
        KernelInputs(buffers: <String, ByteData>{'values': values}),
        2,
      );
      final want = <int>[];
      for (var g = 0; g < 2; g++) {
        var total = 0;
        for (var t = 0; t < 64; t++) {
          total += input[g * 64 + t];
          want.add(total);
        }
      }
      expect(_read(values), want);
    });

    test('workgroup memory starts at zero in every workgroup', () {
      // WGSL zeroes workgroup memory; the second workgroup must not see
      // what the first left. Mutation: keep one array for the dispatch.
      final kernel = ComputeKernel.parse(
        _v3('shared seen: u32[4];', '''
let t = local_id.x;
out[group_id.x * 4u + t] = seen[t];
seen[t] = 9u;
'''),
      );
      final out = ByteData(32);
      kernel.toDartKernel().dispatch(
        KernelInputs(buffers: <String, ByteData>{'out': out}),
        2,
      );
      expect(_read(out), List<int>.filled(8, 0));
    });

    test('the ids within a workgroup', () {
      // Mutation: hand local_id the global id, and the second workgroup
      // writes 4 to 7 where 0 to 3 belong.
      final kernel = ComputeKernel.parse(
        _v3('', '''
out[id.x * 3u] = local_id.x;
out[id.x * 3u + 1u] = group_id.x;
out[id.x * 3u + 2u] = local_id.y + group_id.y + local_id.z + group_id.z;
''', workgroup: 2),
      );
      final out = ByteData(4 * 3 * 4);
      kernel.toDartKernel().dispatch(
        KernelInputs(buffers: <String, ByteData>{'out': out}),
        2,
      );
      expect(_read(out), <int>[0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 1, 0]);
    });

    test('an invocation that returned after the last barrier is done', () {
      // A return once every barrier is behind is allowed, and the
      // invocations that return write nothing after it.
      final kernel = ComputeKernel.parse(
        _v3('shared s: u32[4];', '''
let t = local_id.x;
s[t] = t + 10u;
barrier();
if t == 2u { return; }
out[t] = s[3u - t];
'''),
      );
      final out = _u32(<int>[7, 7, 7, 7]);
      kernel.toDartKernel().dispatch(
        KernelInputs(buffers: <String, ByteData>{'out': out}),
        1,
      );
      expect(_read(out), <int>[13, 12, 7, 10]);
    });

    test('a barrier inside a loop and a branch every invocation takes', () {
      // Uniform control: a bound from a uniform block, a let of it, and a
      // branch on the workgroup's id.
      final kernel = ComputeKernel.parse(
        _v3('shared s: u32[4];\n  uniform info { rounds: u32; }', '''
let t = local_id.x;
let n = info.rounds;
s[t] = t;
barrier();
for r in 0u .. n {
  let next = s[(t + 1u) % 4u];
  barrier();
  s[t] = next;
  barrier();
}
if group_id.x == 0u {
  barrier();
  out[t] = s[t];
}
'''),
      );
      final out = ByteData(16);
      kernel.toDartKernel().dispatch(
        KernelInputs(
          buffers: <String, ByteData>{'out': out},
          uniforms: <String, ByteData>{
            'info': kernel.binding('info')!.block!.pack(<String, Float32List>{
              'rounds': Float32List.fromList(<double>[1]),
            }),
          },
        ),
        1,
      );
      expect(_read(out), <int>[1, 2, 3, 0]);
    });

    test('a barrier some invocations would not reach is refused', () {
      // WGSL refuses each of these too; a kernel that would not compile
      // on a GPU is refused where it is written, for every placement.
      // Mutation: drop the uniformity check, and the first is read.
      expect(
        () => ComputeKernel.parse(_v3('', 'if id.x < 2u { barrier(); }')),
        _refused('every invocation of a workgroup'),
      );
      expect(
        () => ComputeKernel.parse(
          _v3('', 'for i in 0u .. local_id.x { barrier(); }'),
        ),
        _refused('every invocation of a workgroup'),
      );
      expect(
        () => ComputeKernel.parse(
          _v3('', 'if id.x >= 2u { return; }\nbarrier();'),
        ),
        _refused('returned'),
      );
      expect(
        () => ComputeKernel.parse(
          _v3('', '''
for i in 0u .. 4u {
  barrier();
  if out[i] == 0u { break; }
}
'''),
        ),
        _refused('returned'),
      );
      expect(
        () => ComputeKernel.parse(
          _v3('', 'var n = 2u;\nfor i in 0u .. n { barrier(); }'),
        ),
        _refused('every invocation of a workgroup'),
      );
    });

    test('workgroup memory is held to what every device has', () {
      // WebGPU's guaranteed 16384 bytes. Mutation: allow more, and the
      // kernel compiles here and fails on a device at its own limit.
      expect(
        () => ComputeKernel.parse(
          _v3('shared a: f32[4096];\n  shared b: u32[1];', 'out[0] = 1u;'),
        ),
        _refused('16384 bytes'),
      );
      expect(
        () => ComputeKernel.parse(_v3('shared a: f32[0];', 'out[0] = 1u;')),
        _refused('at least one'),
      );
      expect(
        () => ComputeKernel.parse(
          _v3('shared out2: u32[2];', 'out2[0] = 1u;\nout[0] = len(out2);'),
        ),
        _refused('"out2" is not a buffer'),
      );
    });

    test('the WGSL declares workgroup memory and barriers', () {
      final wgsl = ComputeKernel.parse(_scan).toWgsl().code;
      expect(wgsl, contains('var<workgroup> s_partial: array<u32, 64>;'));
      expect(wgsl, contains('workgroupBarrier();'));
      expect(wgsl, contains('storageBarrier();'));
      expect(wgsl, contains('@builtin(local_invocation_id) f3d_local'));
      expect(wgsl, contains('@builtin(workgroup_id) f3d_group'));
    });
  });

  group('uniform blocks', () {
    const source = '''
kernel 3
compute Tint {
  workgroup 1;
  buffer out: f32[] read_write;
  uniform params {
    scale: f32;
    offset: vec2;
    tint: vec4;
    count: u32;
    shift: i32;
    axis: vec3;
  }
  kernel {
    out[0] = params.scale;
    out[1] = params.offset.y;
    out[2] = params.tint.z;
    out[3] = f32(params.count);
    out[4] = f32(params.shift);
    out[5] = params.axis.x + params.axis.z;
  }
}
''';

    test('a block is laid out as WGSL lays out a uniform struct', () {
      // Mutation: lay vec3 at an 8-byte boundary, and the axis is read
      // from inside the count.
      final binding = ComputeKernel.parse(source).binding('params')!;
      expect(binding.kind, KernelBindingKind.uniform);
      expect(binding.writable, isFalse);
      final block = binding.block!;
      expect(
        block.members.map((m) => '${m.name}:${m.type}@${m.offsetInBytes}'),
        <String>[
          'scale:f32@0',
          'offset:vec2@8',
          'tint:vec4@16',
          'count:u32@32',
          'shift:i32@36',
          'axis:vec3@48',
        ],
      );
      expect(block.sizeInBytes, 64);
    });

    test('a block packs from float lists, integers as whole numbers', () {
      // Mutation: copy an integer member's float bits, and the kernel reads
      // 1077936128 for a count of 3.
      final kernel = ComputeKernel.parse(source);
      final bytes = kernel.binding('params')!.block!.pack(<String, Float32List>{
        'scale': Float32List.fromList(<double>[2.5]),
        'offset': Float32List.fromList(<double>[1, -4]),
        'tint': Float32List.fromList(<double>[0, 0, 0.75, 0]),
        'count': Float32List.fromList(<double>[3]),
        'shift': Float32List.fromList(<double>[-2]),
        'axis': Float32List.fromList(<double>[1, 0, 2]),
      });
      expect(bytes.lengthInBytes, 64);
      expect(bytes.getUint32(32, Endian.little), 3);
      expect(bytes.getInt32(36, Endian.little), -2);
      final out = ByteData(24);
      kernel.toDartKernel().dispatch(
        KernelInputs(
          buffers: <String, ByteData>{'out': out},
          uniforms: <String, ByteData>{'params': bytes},
        ),
        1,
      );
      expect(
        <double>[
          for (var i = 0; i < 6; i++) out.getFloat32(i * 4, Endian.little),
        ],
        <double>[2.5, -4, 0.75, 3, -2, 3],
      );
      final block = kernel.binding('params')!.block!;
      expect(
        () => block.pack(<String, Float32List>{
          'count': Float32List.fromList(<double>[1.5]),
        }),
        throwsArgumentError,
      );
      expect(
        () => block.pack(<String, Float32List>{
          'missing': Float32List.fromList(<double>[1]),
        }),
        throwsArgumentError,
      );
      expect(
        () => block.pack(<String, Float32List>{
          'offset': Float32List.fromList(<double>[1, 2, 3]),
        }),
        throwsArgumentError,
      );
    });

    test('a block is read only, and read by member', () {
      expect(
        () => ComputeKernel.parse(_v3('uniform p { a: u32; }', 'p.a = 1u;')),
        _refused('read only'),
      );
      expect(
        () =>
            ComputeKernel.parse(_v3('uniform p { a: u32; }', 'out[0] = p.b;')),
        _refused('no member "b"'),
      );
      expect(
        () =>
            ComputeKernel.parse(_v3('uniform p { a: bool; }', 'out[0] = 1u;')),
        _refused('f32, i32, u32 or vec2 to vec4'),
      );
      expect(
        () => ComputeKernel.parse(_v3('uniform p { }', 'out[0] = 1u;')),
        _refused('at least one member'),
      );
    });

    test('the material form\'s uniform is still named in a version 3 '
        'source', () {
      expect(
        () => ComputeKernel.parse('''
kernel 3
compute Ripples {
  uniform float time = 0.0;
  kernel { return vec4(1.0); }
}
'''),
        _refused('lowerMaterialCompute'),
      );
    });

    test('the WGSL is a uniform struct in group zero', () {
      final wgsl = ComputeKernel.parse(source).toWgsl();
      expect(wgsl.code, contains('struct U_params {'));
      expect(wgsl.code, contains('  m_axis: vec3<f32>,'));
      expect(
        wgsl.code,
        contains('@group(0) @binding(1) var<uniform> b_params: U_params;'),
      );
      expect(wgsl.code, contains('b_params.m_scale'));
    });
  });

  group('storage-texture formats', () {
    test('an image names its format, and binds as it', () {
      // Mutation: answer RGBA8 for every image, as versions 1 and 2 do, and
      // WebGPU's layout refuses a float texture bound to it.
      final kernel = ComputeKernel.parse('''
kernel 3
compute Formats {
  workgroup 1;
  texture src: rgba16float;
  image a: rgba8;
  image b: rgba16float;
  image c: rgba32float;
  image d: r32float;
  kernel {
    let v = load(src, 0, 0);
    store(a, 0, 0, v);
    store(b, 0, 0, v);
    store(c, 0, 0, vec4(0.1, 0.2, 0.3, 0.4));
    store(d, 0, 0, v);
  }
}
''');
      expect(
        <TextureFormat>[
          for (final name in <String>['a', 'b', 'c', 'd'])
            kernel.binding(name)!.textureFormat,
        ],
        <TextureFormat>[
          TextureFormat.r8g8b8a8UNormInt,
          TextureFormat.r16g16b16a16Float,
          TextureFormat.r32g32b32a32Float,
          TextureFormat.r32Float,
        ],
      );
      expect(kernel.binding('src')!.element, 'rgba16float');
      final wgsl = kernel.toWgsl().code;
      expect(wgsl, contains('var b_src: texture_2d<f32>;'));
      expect(wgsl, contains('texture_storage_2d<rgba32float, write>'));
      expect(wgsl, contains('texture_storage_2d<r32float, write>'));
      // Only RGBA8 is rounded to its level in the kernel: a float format is
      // the device's own conversion.
      expect(
        wgsl,
        contains('textureStore(b_a, vec2<i32>(0i, 0i), f3d_unorm8('),
      );
      expect(wgsl, contains('textureStore(b_c, vec2<i32>(0i, 0i), vec4<f32>('));
      expect(wgsl, contains('textureStore(b_d, vec2<i32>(0i, 0i), l_v);'));
    });

    test('a float image is handed the floats, unrounded', () {
      final kernel = ComputeKernel.parse('''
kernel 3
compute Float {
  workgroup 1;
  image c: rgba32float;
  kernel { store(c, 0, 0, vec4(0.1, 2.0, -3.0, 0.4)); }
}
''');
      final image = _FloatImage(1, 1);
      kernel.toDartKernel().dispatch(
        KernelInputs(images: <String, KernelImage>{'c': image}),
        1,
      );
      expect(image.texels, Float32List.fromList(<double>[0.1, 2, -3, 0.4]));
    });

    test('a format past RGBA8 is version 3', () {
      expect(
        () => ComputeKernel.parse('''
kernel 2
compute A {
  workgroup 1;
  image c: rgba32float;
  kernel { store(c, 0, 0, vec4(1.0)); }
}
'''),
        _refused('kernel language 3'),
      );
    });
  });

  test('a binding says whether it is atomic', () {
    // Mutation: leave `atomic` off the public binding, and a backend has
    // no way to lay out an atomic buffer but to read the source again.
    final kernel = ComputeKernel.parse('''
kernel 3
compute A {
  workgroup 1;
  buffer count: u32[] atomic;
  buffer plain: u32[] read_write;
  kernel { atomicAdd(count, 0, 1u); plain[0] = 1u; }
}
''');
    expect(kernel.binding('count')!.atomic, isTrue);
    expect(kernel.binding('plain')!.atomic, isFalse);
  });

  test('naga reads every version 3 kernel here as WGSL', () {
    // The uniformity WGSL demands of a barrier is a compiler's to judge:
    // a kernel this parser accepts and naga refuses would fail on every
    // GPU. Skipped where naga is not installed.
    final naga = Process.runSync('which', <String>['naga']);
    if (naga.exitCode != 0) {
      markTestSkipped('naga is not installed');
      return;
    }
    final dir = Directory.systemTemp.createTempSync('kernel3');
    addTearDown(() => dir.deleteSync(recursive: true));
    final sources = <String>[
      _scan,
      _v3('shared s: u32[4];\n  uniform info { rounds: u32; }', '''
let t = local_id.x;
let n = info.rounds;
s[t] = t;
barrier();
for r in 0u .. n {
  let next = s[(t + 1u) % 4u];
  barrier();
  s[t] = next;
  barrier();
}
if group_id.x == 0u {
  barrier();
  out[t] = s[t];
}
if len(out) > 4u { barrier(); }
if t == 2u { return; }
out[t] = s[3u - t];
'''),
    ];
    for (final (i, source) in sources.indexed) {
      final file = File('${dir.path}/k$i.wgsl')
        ..writeAsStringSync(ComputeKernel.parse(source).toWgsl().code);
      final result = Process.runSync('naga', <String>[file.path]);
      expect(result.exitCode, 0, reason: '${result.stderr}\n${file.path}');
    }
  });

  test('the inexact operations are read off the tree', () {
    // Mutation: count every "/" in the text, as a scan of the source did,
    // and an integer division keeps a bit-exact workload off every GPU.
    final kernel = ComputeKernel.parse('''
kernel 3
compute Ops {
  workgroup 1;
  buffer out: f32[] read_write;
  buffer n: u32[] read_write;
  kernel {
    // sqrt(x) in a comment is not a call, nor a / b.
    n[0] = n[1] / 3u;
    n[2] = n[3] % 3u;
    out[0] = sin(out[1]);
  }
}
''');
    expect(kernel.inexactOperations, <String>{'sin'});
    final divides = ComputeKernel.parse('''
compute Div {
  workgroup 1;
  buffer out: f32[] read_write;
  kernel { out[0] = out[1] / 2.0; out[2] = pow(out[3], 2.0); }
}
''');
    expect(divides.inexactOperations, <String>{'/', 'pow'});
  });
}
