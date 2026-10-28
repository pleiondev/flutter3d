/// The runner's scarf, swung after the body on spring bones.
///
///     flutter test test/scarf_test.dart
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_demo_platformer/src/scarf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the scarf', () {
    test(
      'a runner who moves leaves the tail behind; it hangs, unstretched',
      () {
        // Mutation: hand the spring no steps in `advance`, and the tail stays
        // pointing straight back however the runner moves.
        final scarf = RunnerScarf();
        final world = Matrix4.identity();
        scarf.advance(RunnerScarf.step, world);
        final rest = scarf.points;
        double lengthOf(List<Vector3> p) => <double>[
          for (var i = 2; i + 1 < p.length; i++) (p[i + 1] - p[i]).length,
        ].fold(0.0, (a, b) => a + b);
        // Sideways to +X in a quarter of a second: the tail, behind at -Z,
        // is left trailing towards -X.
        var lag = 0.0;
        for (var i = 0; i < 15; i++) {
          world.setTranslationRaw(i * 0.2, 0.0, 0.0);
          scarf.advance(RunnerScarf.step, world);
          final tipLeft = world.getTranslation().x - scarf.points.last.x;
          if (tipLeft > lag) lag = tipLeft;
        }
        expect(rest.last.x.abs(), lessThan(1e-6), reason: 'straight back');
        expect(lag, greaterThan(0.1), reason: 'dragged behind');
        for (var i = 0; i < 240; i++) {
          scarf.advance(RunnerScarf.step, world);
        }
        final hung = scarf.points;
        expect(
          hung.last.y,
          lessThan(rest.last.y),
          reason: 'falls under weight',
        );
        expect(lengthOf(hung), closeTo(lengthOf(rest), 1e-3));
      },
    );
  });
}
