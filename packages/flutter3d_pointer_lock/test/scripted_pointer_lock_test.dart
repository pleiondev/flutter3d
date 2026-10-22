/// `ScriptedPointerLock` reports as a platform reports, read through the
/// real `PointerLock` a game captures the mouse with.
library;

import 'package:flutter3d_pointer_lock/flutter3d_pointer_lock.dart';
import 'package:flutter3d_pointer_lock/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'motion while held reaches the lock; motion before it does not',
    () async {
      // Mutation: report motion in `move` while free — the cursor's travel
      // before the capture turns the camera.
      final platform = ScriptedPointerLock()..move(const Offset(9, 9));
      final lock = PointerLock(platform: platform);
      await lock.capture();
      platform.move(const Offset(2, 3));
      expect(lock.isCaptured, isTrue);
      expect(lock.drainDelta(), const Offset(2, 3));
      await lock.close();
    },
  );

  test('a lost focus is a release nobody asked for', () async {
    final platform = ScriptedPointerLock();
    final lock = PointerLock(platform: platform);
    final heard = <CaptureState>[];
    final listening = lock.stateChanges.listen(heard.add);
    await lock.capture();
    platform.loseFocus();
    await pumpEventQueue();
    expect(heard, <CaptureState>[CaptureState.captured, CaptureState.released]);
    expect(lock.isCaptured, isFalse);
    await listening.cancel();
    await lock.close();
  });

  test('a refused capture leaves the pointer free and says nothing', () async {
    // Mutation: report `captured` before checking `refuses` — a game hides
    // its touch controls for a mouse it does not hold.
    final platform = ScriptedPointerLock()..refuses = true;
    final lock = PointerLock(platform: platform);
    await lock.capture();
    expect(lock.isCaptured, isFalse);
    // A lock resets the platform when it is made, for a hot restart.
    expect(platform.calls, <String>['reset', 'capture']);
    await lock.close();
  });
}
