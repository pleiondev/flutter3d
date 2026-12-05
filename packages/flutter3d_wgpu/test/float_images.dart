/// A kernel writes three float images and a second loads them into a
/// buffer: what both wgpu devices are held to, so a float image keeps its
/// exact values from the store to the load.
library;

import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/kernel.dart';
import 'package:test/test.dart';

/// The two kernels: `Write` stores into an `rgba32float`, an `rgba16float`
/// and an `r32float` image, `Read` loads the three as textures, nine floats
/// a texel into `out`.
const String floatImageKernels = '''
kernel 3
compute Write {
  workgroup 4, 4;
  image wide: rgba32float;
  image narrow: rgba16float;
  image single: r32float;
  kernel {
    let x = i32(id.x);
    let y = i32(id.y);
    if x >= 4 || y >= 4 { return; }
    let v = f32(x + y * 4) * 0.333333343;
    store(wide, x, y, vec4(v, v + 1.0, -v, 0.125));
    store(narrow, x, y, vec4(f32(x) * 0.25, f32(y) * 0.5, 2.0, 1.0));
    store(single, x, y, vec4(v * 1000.0, 0.0, 0.0, 1.0));
  }
}

compute Read {
  workgroup 4, 4;
  texture wide: rgba32float;
  texture narrow: rgba16float;
  texture single: r32float;
  buffer out: f32[] read_write;
  kernel {
    let x = i32(id.x);
    let y = i32(id.y);
    if x >= 4 || y >= 4 { return; }
    let i = u32(x + y * 4) * 9u;
    let a = load(wide, x, y);
    let b = load(narrow, x, y);
    let c = load(single, x, y);
    out[i] = a.x;
    out[i + 1u] = a.y;
    out[i + 2u] = a.z;
    out[i + 3u] = a.w;
    out[i + 4u] = b.x;
    out[i + 5u] = b.y;
    out[i + 6u] = b.z;
    out[i + 7u] = b.w;
    out[i + 8u] = c.x;
  }
}
''';

final Float32List _f = Float32List(1);

double _f32(double x) {
  _f[0] = x;
  return _f[0];
}

/// The 144 floats `Read` writes, worked out here: each product rounded to
/// f32 where the kernel rounds it.
List<double> floatImageAnswer() => <double>[
  for (var y = 0; y < 4; y++)
    for (var x = 0; x < 4; x++)
      ...() {
        final v = _f32(_f32((x + y * 4).toDouble()) * _f32(0.333333343));
        return <double>[
          v,
          _f32(v + 1.0),
          -v,
          0.125,
          x * 0.25,
          y * 0.5,
          2.0,
          1.0,
          _f32(v * 1000.0),
        ];
      }(),
];

/// Runs the two kernels on [device] and holds `out` to [floatImageAnswer]
/// float for float.
Future<void> checkFloatImages(GraphicsDevice device) async {
  final library = await device.loadShaders(
    kernelBundle(
      'float images',
      ComputeKernel.parseAll(floatImageKernels),
    ).encode(),
  );
  final write = library['Write']!;
  final read = library['Read']!;
  TextureHandle image(TextureFormat format) => device.createTexture(
    TextureDescriptor(
      width: 4,
      height: 4,
      format: format,
      usage: TextureUsage.storage | TextureUsage.sampled,
    ),
  );
  final wide = image(TextureFormat.r32g32b32a32Float);
  final narrow = image(TextureFormat.r16g16b16a16Float);
  final single = image(TextureFormat.r32Float);
  final out = device.createBuffer(
    BufferDescriptor(
      lengthInBytes: 16 * 9 * 4,
      usage: BufferUsage.standardStorage | BufferUsage.hostReadable,
    ),
  );
  try {
    final first = device.beginComputePass(label: 'Write')
      ..bindPipeline(device.createComputePipeline(write));
    expect(first.bindStorageTexture(write, 'wide', wide), isTrue);
    expect(first.bindStorageTexture(write, 'narrow', narrow), isTrue);
    expect(first.bindStorageTexture(write, 'single', single), isTrue);
    first
      ..dispatch(1)
      ..submit();
    final second = device.beginComputePass(label: 'Read')
      ..bindPipeline(device.createComputePipeline(read));
    expect(second.bindTexture(read, 'wide', wide), isTrue);
    expect(second.bindTexture(read, 'narrow', narrow), isTrue);
    expect(second.bindTexture(read, 'single', single), isTrue);
    expect(second.bindStorageBuffer(read, 'out', out), isTrue);
    second
      ..dispatch(1)
      ..submit();
    final bytes = await device.readBuffer(out);
    final got = <double>[
      for (var i = 0; i < 16 * 9; i++) bytes.getFloat32(i * 4, Endian.little),
    ];
    expect(got, floatImageAnswer());
  } finally {
    device.releaseStorageBuffer(out);
    for (final texture in <TextureHandle>[wide, narrow, single]) {
      device.releaseTexture(texture);
    }
  }
}
