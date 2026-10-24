import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Registration;

import 'graph/animation_graph.dart' show PassedMarker;

/// The listeners of `AnimationGraph.onMarker` and
/// `AnimationPlayer.onMarker`: one copy of add, cancel and fire, so the two
/// cannot disagree on whether a listener cancelled while others are told
/// still hears.
///
/// Not exported: the type a caller sees is the [Registration] [add] hands
/// back.
final class MarkerListeners {
  final List<_MarkerListener> _listeners = <_MarkerListener>[];

  /// Whether nobody listens: what a caller asks before collecting markers.
  bool get isEmpty => _listeners.isEmpty;

  /// Adds [listener] until the registration is cancelled.
  Registration add(void Function(PassedMarker marker) listener) {
    final entry = _MarkerListener(listener);
    _listeners.add(entry);
    return Registration(() => _listeners.remove(entry));
  }

  /// Tells every listener of each of [markers], in order. A listener added
  /// while they are told hears from the next step; one cancelled hears no
  /// more, even of this step's.
  void fire(List<PassedMarker> markers) {
    if (markers.isEmpty || _listeners.isEmpty) return;
    final listening = List<_MarkerListener>.of(_listeners);
    for (final marker in markers) {
      for (final entry in listening) {
        if (_listeners.contains(entry)) entry.listener(marker);
      }
    }
  }
}

/// A box, so the same function added twice is cancelled one at a time.
final class _MarkerListener {
  _MarkerListener(this.listener);

  final void Function(PassedMarker marker) listener;
}
