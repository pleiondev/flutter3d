/// The streak a dash leaves behind the runner.
///
///     flutter test test/dash_trail_test.dart
library;

import 'package:flutter3d_demo_platformer/src/dash_trail.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_platformer/flutter3d_game_platformer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the dash trail', () {
    test('a dash lays a streak for a moment; a step without one lays none', () {
      // Mutation: never open the window in `heard`.
      final idle = DashTrail()..heard(const <GameEvent>[Jumped()]);
      final dashing = DashTrail()..heard(const <GameEvent>[Dashed()]);
      for (var i = 0; i < 10; i++) {
        final at = Vector3(i * 0.3, 1.0, 0.0);
        idle.follow(at, 1.0 / 60.0);
        dashing.follow(at, 1.0 / 60.0);
      }
      expect(idle.trail.count, 0);
      expect(dashing.trail.count, greaterThanOrEqualTo(2));
      // Long after: the window has shut and the streak has aged out.
      for (var i = 0; i < 60; i++) {
        dashing.follow(Vector3(10.0 + i, 1.0, 0.0), 1.0 / 60.0);
      }
      expect(dashing.isLaying, isFalse);
    });
  });
}
