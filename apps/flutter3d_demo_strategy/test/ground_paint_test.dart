/// The hillside is painted in a browser as well as on a desktop.
///
///     flutter test test/ground_paint_test.dart
///     flutter test --platform chrome test/ground_paint_test.dart
///
/// The painting went to `Isolate.run`, which a browser does not have: it
/// threw "Unsupported operation: new RawReceivePort", the kit did not load,
/// and the site's strategy demo was an empty frame. Every test here ran on
/// the VM, where there are isolates. tool/ci.sh runs this file in Chrome
/// too. Mutation: put `Isolate.run(job.paint)` back — the Chrome run fails.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_demo_strategy/src/ground_paint.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// A square tile of one colour.
Rgba8Image _tile(int r, int g, int b) => Rgba8Image(
  width: 4,
  height: 4,
  pixels: Uint8List.fromList(<int>[
    for (var i = 0; i < 16; i++) ...<int>[r, g, b, 255],
  ]),
);

void main() {
  test('a small hillside is painted, wherever the test runs', () async {
    final ground = Heightfield(
      columns: 3,
      rows: 3,
      cellSize: 1.0,
      heights: Float32List.fromList(<double>[0, 0, 0, 0, 1, 0, 0, 0, 0]),
    );
    final painted = await paintGround(
      ground: ground,
      swatches: GroundSwatches(
        grass: _tile(40, 160, 40),
        meadow: _tile(120, 180, 60),
        earth: _tile(120, 80, 40),
        rock: _tile(128, 128, 128),
        sand: _tile(220, 200, 140),
      ),
      size: 8,
    );
    expect(painted.width, 8);
    expect(painted.height, 8);
    expect(painted.pixels.any((byte) => byte != 0), isTrue);
  });

  test('the lattice hash is the VM\'s number in a browser too', () {
    // Where the map's trees stand comes from this hash, and the trees are
    // bodies in the world a match's save holds. Exact arithmetic is the
    // reference: BigInt is exact on every platform. Mutation: multiply the
    // mixed word by the constant in one step, as it was — the Chrome run of
    // this file fails, at most lattice points.
    final BigInt word = BigInt.from(0xffffffff);
    double exact(int x, int z) {
      final BigInt seeded =
          (BigInt.from(x) * BigInt.from(374761393) +
              BigInt.from(z) * BigInt.from(668265263)) &
          word;
      final BigInt mixed =
          ((seeded ^ (seeded >> 13)) * BigInt.from(1274126177)) & word;
      return ((mixed ^ (mixed >> 16)) & BigInt.from(0xffff)).toInt() / 65535.0;
    }

    final points = <(int, int)>[
      for (var i = -60; i <= 120; i += 7)
        for (var j = -60; j <= 120; j += 11) (i, j),
    ];
    final differ = <(int, int)>[
      for (final (x, z) in points)
        if (latticeHash(x, z) != exact(x, z)) (x, z),
    ];
    expect(differ, isEmpty, reason: '${differ.length} of ${points.length}');
  });
}
