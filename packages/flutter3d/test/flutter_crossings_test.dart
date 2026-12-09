import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a point, a size and a rectangle cross to Flutter and back exactly', () {
    const point = LogicalPoint(1.25, -3.5);
    expect(point.toOffset(), const Offset(1.25, -3.5));
    expect(point.toOffset().toLogicalPoint(), point);
    const size = LogicalSize(320, 240.5);
    expect(size.toSize(), const Size(320, 240.5));
    expect(size.toSize().toLogicalSize(), size);
    const rect = LogicalRect.fromLTRB(1, 2, 3, 4);
    expect(rect.toRect(), const Rect.fromLTRB(1, 2, 3, 4));
    expect(rect.toRect().toLogicalRect(), rect);
  });

  group('asListenable', () {
    test('reads the signal and calls a listener until it is removed', () {
      final signal = SettableSignal<int>(1);
      final listenable = signal.asListenable();
      var calls = 0;
      void listener() => calls++;
      listenable.addListener(listener);
      signal.value = 2;
      expect(listenable.value, 2);
      expect(calls, 1);
      listenable.removeListener(listener);
      listenable.removeListener(listener);
      signal.value = 3;
      expect(calls, 1);
      expect(signal.hasListeners, isFalse);
    });
  });

  group('asSignal', () {
    test('reads the notifier and calls a listener until it is cancelled', () {
      final notifier = ValueNotifier<String>('a');
      addTearDown(notifier.dispose);
      final signal = notifier.asSignal();
      final heard = <String>[];
      final registration = signal.listen(heard.add);
      notifier.value = 'b';
      expect(signal.value, 'b');
      registration.cancel();
      notifier.value = 'c';
      expect(heard, <String>['b']);
    });
  });
}
