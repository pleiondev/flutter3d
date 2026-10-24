/// A lesson watching a laboratory run elsewhere — a teacher's bench, a
/// plant — through the relay's observer path, and showing what its probes
/// read.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter3d/flutter3d.dart'
    show PublishedState, SimulationProfile, SimulationVersion;
import 'package:flutter3d_net/flutter3d_net.dart';

/// Where a lesson watches a laboratory from: a relay, the code of the party
/// whose slot 0 runs the laboratory, and the owner's token that lets a
/// watcher in.
final class ObservedLab {
  /// The laboratory in party [code] on the relay at [relay], watched with
  /// [owner]'s token.
  const ObservedLab({
    required this.relay,
    required this.code,
    required this.owner,
  });

  /// Reads the form `--dart-define=observe=` takes:
  /// `wss://relay.example/?code=K7Q2&owner=…`, the relay with the party's
  /// code and the owner's token as its query. Null for an empty text, or
  /// one without a code or an owner.
  static ObservedLab? parse(String text) {
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    final code = uri?.queryParameters['code'];
    final owner = uri?.queryParameters['owner'];
    if (uri == null || code == null || owner == null) return null;
    return ObservedLab(
      relay: Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
        path: uri.path,
      ),
      code: code,
      owner: owner,
    );
  }

  /// The relay, with no query.
  final Uri relay;

  /// The party's code.
  final String code;

  /// The owner's token.
  final String owner;
}

/// The lesson's end of the observer path: a `SimulationObserver` on [wire]
/// asking for the laboratory's published state, whatever simulation it
/// runs, since a lesson viewer replays no tape — it runs no simulation of
/// its own.
///
/// **What it was sent is [shown]**: the step, the time, the poses and the
/// probe readings of the last state the laboratory published, or null
/// before the first. Say [join] again until [started]: the feed may not
/// have heard the first.
final class LessonObserver {
  /// An observer on [wire], wanting the probes [filter] names.
  LessonObserver(
    this.wire, {
    ObserverFilter filter = ObserverFilter.everything,
  }) {
    _observer = SimulationObserver(
      wire: wire,
      simulation: viewer,
      filter: filter,
      wantsTape: false,
      onShow: (state) => _shown.value = state,
    )..join();
  }

  /// What the viewer says it runs: no genre's simulation, so the feed sends
  /// it poses.
  static const SimulationVersion viewer = SimulationVersion(
    genre: 'flutter3d.lesson_viewer',
    profile: SimulationProfile.accurate,
  );

  /// The wire to the laboratory.
  final PeerWire wire;

  late final SimulationObserver _observer;
  bool _closed = false;

  final ValueNotifier<PublishedState?> _shown = ValueNotifier<PublishedState?>(
    null,
  );

  /// The last state the laboratory published, or null before the first.
  ValueListenable<PublishedState?> get shown => _shown;

  /// Whether the laboratory has answered.
  bool get started => _observer.mode != null;

  /// Says again that the lesson is watching; nothing once closed.
  void join() {
    if (!_closed) _observer.join();
  }

  /// Stops listening; a second close does nothing.
  void close() {
    if (_closed) return;
    _closed = true;
    _observer.close();
    _shown.dispose();
  }
}
