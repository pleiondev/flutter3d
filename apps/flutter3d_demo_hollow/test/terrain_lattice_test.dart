/// The valley's ground is the same ground in a browser.
///
///     flutter test test/terrain_lattice_test.dart
///     flutter test --platform chrome test/terrain_lattice_test.dart
///
/// The ground's roll is value noise over a lattice hash whose second
/// multiply wants 62 bits; a browser keeps 53 of an `int`, so the hash came
/// out otherwise there and the heightfield the car drives on stood at other
/// heights than the one the valley's tape was recorded on. tool/ci.sh runs
/// this file in Chrome too.
library;

import 'package:flutter3d_demo_hollow/src/terrain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the lattice is the VM\'s number wherever the test runs', () {
    // Exact arithmetic is the reference: BigInt is exact on every platform.
    // Mutation: multiply the mixed word by the constant in one step, as it
    // was — the Chrome run of this file fails, at most lattice points.
    final BigInt low31 = BigInt.from(0x7fffffff);
    double exact(int i, int j) {
      final BigInt seeded =
          (BigInt.from(i) * BigInt.from(374761393) +
              BigInt.from(j) * BigInt.from(668265263)) &
          low31;
      final BigInt mixed =
          ((seeded ^ (seeded >> 13)) * BigInt.from(1274126177)) & low31;
      return (mixed & BigInt.from(0xffff)).toInt() / 0xffff;
    }

    // The lattice the valley's two octaves read: x / 2.5 over its width.
    final points = <(int, int)>[
      for (var i = -1; i <= 60; i += 3)
        for (var j = -1; j <= 60; j += 4) (i, j),
    ];
    final differ = <(int, int)>[
      for (final (i, j) in points)
        if (latticeAt(i, j) != exact(i, j)) (i, j),
    ];
    expect(differ, isEmpty, reason: '${differ.length} of ${points.length}');
  });
}
