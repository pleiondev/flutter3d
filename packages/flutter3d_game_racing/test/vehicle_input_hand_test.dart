/// A car whose driver has gone brakes to a stop — `VehicleInput.applyHand`,
/// 1.0.0-rc.3.
library;

import 'package:flutter3d_game_racing/flutter3d_game_racing.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show HandStatus;
import 'package:flutter_test/flutter_test.dart';

VehicleInput _driving() => VehicleInput()
  ..throttle = 0.8
  ..steer = -0.4
  ..boost = true
  ..handbrake = true;

void main() {
  test('a fresh or held hand leaves the driver\'s input as written', () {
    for (final hand in <HandStatus>[HandStatus.fresh, HandStatus.held]) {
      final input = _driving();
      expect(input.applyHand(hand), isFalse);
      expect(input.throttle, 0.8);
      expect(input.steer, -0.4);
    }
  });

  test('a dropped hand brakes to a stop, the same for every copy', () {
    final server = _driving();
    final client = _driving();
    expect(server.applyHand(HandStatus.dropped), isTrue);
    expect(client.applyHand(HandStatus.dropped), isTrue);
    for (final input in <VehicleInput>[server, client]) {
      expect(input.throttle, 0.0);
      expect(input.brake, 1.0);
      expect(input.steer, 0.0);
      expect(input.handbrake, isFalse);
      expect(input.boost, isFalse);
    }
  });
}
