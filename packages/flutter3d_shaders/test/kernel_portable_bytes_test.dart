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
const List<_Line> _fixture = <_Line>[
  _Line('sin(0.5)', 0x3ef57744),
  _Line('cos(0.5)', 0x3f60a940),
  _Line('sin(1.0)', 0x3f576aa4),
  _Line('cos(1.0)', 0x3f0a5140),
  _Line('sin(3.1415927)', 0xb3bbbd2e),
  _Line('cos(3.1415927)', 0xbf800000),
  _Line('sin(-7.25)', 0xbf52b56e),
  _Line('cos(-7.25)', 0x3f11637b),
  _Line('sin(100.0)', 0xbf01a12e),
  _Line('cos(100.0)', 0x3f5cc0ee),
  _Line('sin(12345.678)', 0xbf344b08),
  _Line('cos(12345.678)', 0x3f35be20),
  _Line('pow(2.0, 0.5)', 0x3fb504f3),
  _Line('pow(10.0, -3.0)', 0x3a83126f),
  _Line('pow(0.3, 2.7)', 0x3d1eb42d),
  _Line('pow(7.0, 1.1)', 0x41080f26),
  _Line('pow(1.5, 20.0)', 0x454fd41c),
];

/// A call the kernel stores, and the f32 bits of what it should store.
final class _Line {
  const _Line(this.call, this.bits);

  final String call;
  final int bits;
}

void main() {
  test('sin, cos and pow give the same bytes on every machine', () {
    final kernel = ComputeKernel.parse('''
compute Transcendental {
  workgroup 1;
  buffer out: f32[] read_write;
  kernel {
${[for (var i = 0; i < _fixture.length; i++) '    out[${i}u] = ${_fixture[i].call};'].join('\n')}
  }
}
''');
    final out = ByteData(_fixture.length * 4);
    kernel.toDartKernel().dispatch(KernelInputs(buffers: {'out': out}), 1);
    final got = <String>[
      for (var i = 0; i < _fixture.length; i++)
        '${_fixture[i].call} = 0x${out.getUint32(i * 4, Endian.little).toRadixString(16).padLeft(8, '0')}',
    ];
    final want = <String>[
      for (final _Line(:call, :bits) in _fixture)
        '$call = 0x${bits.toRadixString(16).padLeft(8, '0')}',
    ];
    expect(got, want);
  });
}
