/// The port between an `IsolateSimulation` and the isolate its loop runs in:
/// the words both ends speak, and the end the view holds.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

import '../input/xr_input.dart' show XrControlReading;
import 'simulation_handle.dart';

/// The words of the link: every message is a list whose first entry is one
/// of these, and whose rest is plain values. Not exported.
abstract final class LinkWords {
  /// The simulation's first words: `[ready, port, version, state]`.
  static const String ready = 'ready';

  /// To the simulation: `[submit, seat, input]`.
  static const String submit = 'submit';

  /// To the simulation: `[advance, seconds]`, one frame of its loop.
  static const String advance = 'advance';

  /// To the simulation: `[external, ExternalStateInput.toJson()]`, fed to
  /// its loop's input for the next step.
  static const String external = 'external';

  /// To the simulation: `[controls, readings]`, one frame's XR controls by
  /// source id as [encodeXrControls] writes them, applied to its loop's
  /// input through its setup's `xrActions`; `[controls, null]` lets every
  /// one go.
  static const String controls = 'controls';

  /// To the simulation: `[ask, id, name, arguments]`.
  static const String ask = 'ask';

  /// To the simulation: `[rewind, id, step]`.
  static const String rewind = 'rewind';

  /// To the simulation: `[close]`; it lets everything go and exits.
  static const String close = 'close';

  /// From the simulation: `[published, PublishedState.toWire()]`.
  static const String published = 'published';

  /// From the simulation: `[answer, id, value]`.
  static const String answer = 'answer';

  /// From the simulation: `[refused, id, sentence]`, a
  /// [SimulationCapabilityException] there.
  static const String refused = 'refused';

  /// From the simulation: `[failed, id, sentence]`, any other error there.
  static const String failed = 'failed';

  /// From the link itself: `[exited, sentence]`, the isolate is gone.
  static const String exited = 'exited';
}

/// [readings] as plain values that cross an isolate: each source id to
/// `[pressed, touched, value, x, y]`. Not exported.
Map<String, List<Object>> encodeXrControls(
  Map<String, XrControlReading> readings,
) => <String, List<Object>>{
  for (final MapEntry(key: id, value: r) in readings.entries)
    id: <Object>[r.pressed, r.touched, r.value, r.x, r.y],
};

/// What [encodeXrControls] wrote, read back; an entry of another shape is
/// passed over. Not exported.
Map<String, XrControlReading> decodeXrControls(Map<Object?, Object?> wire) =>
    <String, XrControlReading>{
      for (final MapEntry(:key, :value) in wire.entries)
        if ((key, value) case (
          final String id,
          [
            final bool pressed,
            final bool touched,
            final num v,
            final num x,
            final num y,
          ],
        ))
          id: XrControlReading(
            pressed: pressed,
            touched: touched,
            value: v.toDouble(),
            x: x.toDouble(),
            y: y.toDouble(),
          ),
    };

/// What a simulation says first over the link: its version and the state it
/// published first. Not exported.
final class LinkGreeting {
  /// The [simulation]'s version and its [published] state.
  const LinkGreeting(this.simulation, this.published);

  /// The simulation's version.
  final SimulationVersion simulation;

  /// The state the simulation published first.
  final PublishedState published;
}

/// The view's end of the link to a simulation's isolate. Not exported: made
/// by `openIsolateLink`, held by `IsolateSimulation`.
abstract base class IsolateLink {
  /// Lets the platform's link extend this.
  IsolateLink();

  /// The simulation's version and the state it published first, as its
  /// [LinkWords.ready] message said.
  LinkGreeting get first;

  /// Starts handing every message after [LinkWords.ready] to [onMessage],
  /// those that arrived before this first.
  void listen(void Function(List<Object?> message) onMessage);

  /// Sends [message] to the simulation.
  void send(List<Object?> message);

  /// Tells the simulation to let go and waits for its isolate to end.
  Future<void> close();
}
