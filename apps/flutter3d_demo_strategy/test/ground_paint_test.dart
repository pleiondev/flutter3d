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
}
