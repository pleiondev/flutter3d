/// The crossings between the engine's [ValueSignal] and Flutter's
/// `ValueListenable`.
///
/// Decision F5 of `tasks/1.0-audits/55-without-flutter-inventory.md`: a
/// package that is not a widget hands out a [ValueSignal], and a widget that
/// rebuilds on it (`ValueListenableBuilder`, `AnimatedBuilder`) takes it
/// through [ValueSignalToListenable.asListenable]. A Flutter listenable a
/// widget holds goes the other way through
/// [ValueListenableToSignal.asSignal].
library;

import 'package:flutter/foundation.dart' show ValueListenable, VoidCallback;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Registration, ValueSignal;

/// A [ValueSignal] seen as a Flutter [ValueListenable].
extension ValueSignalToListenable<T> on ValueSignal<T> {
  /// This signal as a [ValueListenable]: [ValueListenable.value] reads it,
  /// and a listener added is called each time it changes until it is
  /// removed. Each call makes a new view over the same signal; a listener
  /// is removed from the view it was added to.
  ValueListenable<T> asListenable() => _SignalListenable<T>(this);
}

/// A Flutter [ValueListenable] seen as a [ValueSignal].
extension ValueListenableToSignal<T> on ValueListenable<T> {
  /// This listenable as a [ValueSignal], for a widget handing a Flutter
  /// notifier to a package that is not a widget. Cancelling the
  /// [Registration] removes the listener it added.
  ValueSignal<T> asSignal() => _ListenableSignal<T>(this);
}

final class _SignalListenable<T> implements ValueListenable<T> {
  _SignalListenable(this._signal);

  final ValueSignal<T> _signal;
  final List<(VoidCallback, Registration)> _added =
      <(VoidCallback, Registration)>[];

  @override
  T get value => _signal.value;

  @override
  void addListener(VoidCallback listener) {
    _added.add((listener, _signal.listen((_) => listener())));
  }

  @override
  void removeListener(VoidCallback listener) {
    final index = _added.indexWhere(
      ((VoidCallback, Registration) entry) => entry.$1 == listener,
    );
    if (index < 0) return;
    _added.removeAt(index).$2.cancel();
  }
}

final class _ListenableSignal<T> extends ValueSignal<T> {
  _ListenableSignal(this._listenable);

  final ValueListenable<T> _listenable;

  @override
  T get value => _listenable.value;

  @override
  Registration listen(void Function(T value) onChange) {
    void listener() => onChange(_listenable.value);
    _listenable.addListener(listener);
    return Registration(() => _listenable.removeListener(listener));
  }
}
