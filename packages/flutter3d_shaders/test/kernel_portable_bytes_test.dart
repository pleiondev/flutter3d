/// The bytes the kernel language's Dart translation gives for `sin`, `cos`
/// and `pow`, written down as hex.
///
/// `ComputeRequirement.bitExact` lands a kernel on the CPU executor, which
/// runs it through this translation, and promises the same bytes on every
/// machine. The translation computes the three through `Portable`, which
/// is built from operations the specification pins; these values were
/// taken on the VM, and the same file run with `-p chrome` holds them in a
/// browser. Mutation: compute `sin` with `math.sin`. The values here do not
/// all move with it on one machine (rounding to f32 hides most of a libm's
/// disagreement), which is why the structure rule "a bit-exact kernel asks
/// no machine for an answer" holds the call sites and this file holds the
/// bytes.
library;

import 'dart:typed_data';

import 'package:flutter3d_shaders/kernel.dart';
import 'package:test/test.dart';

/// Each line of the kernel, and the f32 bits it stores.
const List<(String, int)> _fixture = <(String, int)>[
  ('sin(0.5)', 0x3ef57744),
  ('cos(0.5)', 0x3f60a940),
  ('sin(1.0)', 0x3f576aa4),
  ('cos(1.0)', 0x3f0a5140),
  ('sin(3.1415927)', 0xb3bbbd2e),
  ('cos(3.1415927)', 0xbf800000),
  ('sin(-7.25)', 0xbf52b56e),
  ('cos(-7.25)', 0x3f11637b),
  ('sin(100.0)', 0xbf01a12e),
  ('cos(100.0)', 0x3f5cc0ee),
  ('sin(12345.678)', 0xbf344b08),
  ('cos(12345.678)', 0x3f35be20),
  ('pow(2.0, 0.5)', 0x3fb504f3),
  ('pow(10.0, -3.0)', 0x3a83126f),
  ('pow(0.3, 2.7)', 0x3d1eb42d),
  ('pow(7.0, 1.1)', 0x41080f26),
  ('pow(1.5, 20.0)', 0x454fd41c),
];

void main() {
  test('sin, cos and pow give the same bytes on every machine', () {
    final kernel = ComputeKernel.parse('''
compute Transcendental {
  workgroup 1;
  buffer out: f32[] read_write;
  kernel {
${[for (final (i, (call, _)) in _fixture.indexed) '    out[${i}u] = $call;'].join('\n')}
  }
}
''');
    final out = ByteData(_fixture.length * 4);
    kernel.toDartKernel().dispatch(KernelInputs(buffers: {'out': out}), 1);
    final got = <String>[
      for (var i = 0; i < _fixture.length; i++)
        '${_fixture[i].$1} = 0x${out.getUint32(i * 4, Endian.little).toRadixString(16).padLeft(8, '0')}',
    ];
    final want = <String>[
      for (final (call, bits) in _fixture)
        '$call = 0x${bits.toRadixString(16).padLeft(8, '0')}',
    ];
    expect(got, want);
  });
}
