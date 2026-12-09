/// A value that says when it changes: the engine's own notifier, for the
/// places Flutter's `ValueListenable`, `ValueNotifier` and `ChangeNotifier`
/// stood in a package that is not a widget.
///
/// Decision F5 of `tasks/1.0-audits/55-without-flutter-inventory.md`. A hot
/// swap's report, a head tracker's pose and a game's settings change while a
/// program runs, and a window under `dart run` or a server watches them as a
/// widget does. `flutter3d` carries a signal across to a `ValueListenable`
/// for a widget (`asListenable`) and back.
library;

import 'registration.dart';

/// A value that can change, and tells whoever listens when it has.
///
/// The reading half: what a package hands out when the caller watches the
/// value but is not the one who sets it. [SettableSignal] is the half that
/// sets it.
///
/// **A base class**, so a member a later minor adds comes with a body and
/// breaks no signal of a caller's own; one extends it and answers [value]
/// and [listen].
abstract base class ValueSignal<T> {
  /// For a subclass.
  const ValueSignal();

  /// A signal holding [value] for good: it never changes, so a listener is
  /// never called. For a caller that has to hand a [ValueSignal] over and
  /// has a fixed value.
  const factory ValueSignal.constant(T value) = _ConstantSignal<T>;

  /// The value now.
  T get value;

  /// Calls [onChange] with the new value each time it changes, until the
  /// [Registration] is cancelled. Not called with the value it holds now:
  /// a caller that wants that reads [value] first.
  Registration listen(void Function(T value) onChange);
}

/// A [ValueSignal] whose holder sets it.
///
/// Setting [value] to one equal to the one it holds changes nothing and
/// calls nobody, as `ValueNotifier` does. A listener added or cancelled
/// while the others are being called takes effect from the next change.
final class SettableSignal<T> extends ValueSignal<T> {
  /// A signal holding [initial].
  SettableSignal(T initial) : _value = initial;

  T _value;
  final List<_Listener<T>> _listeners = <_Listener<T>>[];
  bool _closed = false;

  @override
  T get value => _value;

  /// Replaces the value and, when it differs from the one before, calls
  /// every listener with it.
  set value(T next) {
    if (next == _value) return;
    _value = next;
    _notify();
  }

  /// Calls every listener with the value it holds, for a holder whose value
  /// changed inside (a list it filled, an object it edited) where [value]'s
  /// setter cannot see a change.
  void notify() => _notify();

  /// Whether anything listens now.
  bool get hasListeners => _listeners.isNotEmpty;

  /// Whether [close] has been called.
  bool get isClosed => _closed;

  /// Drops every listener and refuses new ones: what the holder calls when
  /// it is done, as a `ChangeNotifier` is disposed. The value can still be
  /// read; setting it calls nobody.
  void close() {
    _closed = true;
    _listeners.clear();
  }

  @override
  Registration listen(void Function(T value) onChange) {
    if (_closed) {
      throw StateError('a listener was added to a SettableSignal after close');
    }
    final listener = _Listener<T>(onChange);
    _listeners.add(listener);
    return Registration(() => _listeners.remove(listener));
  }

  void _notify() {
    for (final listener in List<_Listener<T>>.of(_listeners)) {
      if (_listeners.contains(listener)) listener.onChange(_value);
    }
  }

  @override
  String toString() => 'SettableSignal($_value)';
}

/// One listener, kept as an object of its own so the same function added
/// twice is cancelled once at a time.
final class _Listener<T> {
  _Listener(this.onChange);

  final void Function(T value) onChange;
}

final class _ConstantSignal<T> extends ValueSignal<T> {
  const _ConstantSignal(this.value);

  @override
  final T value;

  @override
  Registration listen(void Function(T value) onChange) => Registration(_none);

  static void _none() {}
}
