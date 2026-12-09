import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';

void main() {
  group('SettableSignal', () {
    test('calls its listeners with a new value, and not with an equal one', () {
      final signal = SettableSignal<int>(1);
      final heard = <int>[];
      signal.listen(heard.add);
      signal.value = 2;
      signal.value = 2;
      signal.value = 3;
      expect(heard, <int>[2, 3]);
      expect(signal.value, 3);
    });

    test('stops calling a listener whose registration is cancelled', () {
      final signal = SettableSignal<String>('a');
      final heard = <String>[];
      final registration = signal.listen(heard.add);
      expect(signal.hasListeners, isTrue);
      signal.value = 'b';
      registration.cancel();
      registration.cancel();
      signal.value = 'c';
      expect(heard, <String>['b']);
      expect(signal.hasListeners, isFalse);
    });

    test('the same function added twice is cancelled one at a time', () {
      final signal = SettableSignal<int>(0);
      var calls = 0;
      void count(int _) => calls++;
      final first = signal.listen(count);
      signal.listen(count);
      first.cancel();
      signal.value = 1;
      expect(calls, 1);
    });

    test('notify calls every listener with the value it holds', () {
      final list = <int>[];
      final signal = SettableSignal<List<int>>(list);
      final heard = <List<int>>[];
      signal.listen(heard.add);
      list.add(1);
      signal.notify();
      expect(heard, hasLength(1));
      expect(heard.single, same(list));
    });

    test('a listener cancelled by another during a change is not called', () {
      final signal = SettableSignal<int>(0);
      final heard = <String>[];
      late final Registration second;
      signal.listen((_) {
        heard.add('first');
        second.cancel();
      });
      second = signal.listen((_) => heard.add('second'));
      signal.value = 1;
      expect(heard, <String>['first']);
    });

    test('close drops the listeners and refuses new ones', () {
      final signal = SettableSignal<int>(0);
      final heard = <int>[];
      signal.listen(heard.add);
      signal.close();
      signal.value = 1;
      expect(heard, isEmpty);
      expect(signal.value, 1);
      expect(signal.isClosed, isTrue);
      expect(() => signal.listen(heard.add), throwsStateError);
    });
  });

  test('ValueSignal.constant holds its value and calls nobody', () {
    const signal = ValueSignal<int>.constant(7);
    var called = false;
    final registration = signal.listen((_) => called = true);
    registration.cancel();
    expect(signal.value, 7);
    expect(called, isFalse);
  });
}
