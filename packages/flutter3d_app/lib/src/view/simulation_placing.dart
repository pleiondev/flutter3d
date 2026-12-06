/// How a `Flutter3dView` puts its simulation where [SimulationPlacement]
/// says. Not exported: the view's own, with the platform's answer to "can
/// an isolate be spawned here" a parameter, so both answers are tested on
/// one machine.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show ExternalStateInput;
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show
        EngineLoop,
        IsolateSimulation,
        LocalSimulation,
        SeatInput,
        SimulationHandle,
        SimulationSetup,
        XrActionSource,
        XrControlReading;

import 'view_settings.dart';

/// A simulation where it was placed: the handle the view and the game read,
/// how the view steps it by a frame's seconds, and how it is let go.
final class PlacedSimulation {
  PlacedSimulation._(
    this.handle,
    this._advance,
    this._dispose, [
    this._feed,
    this._controls,
    this._letGo,
  ]);

  /// What the game submits to and the view reads published state from.
  final SimulationHandle handle;

  final void Function(double seconds)? _advance;
  final Future<void> Function() _dispose;
  final void Function(ExternalStateInput input)? _feed;
  final void Function(Map<String, XrControlReading> readings)? _controls;
  final void Function()? _letGo;

  /// Steps the simulation by [seconds] of a frame, when it runs apart from
  /// the view's loop; the view's own loop is stepped by the view itself.
  void advance(double seconds) => _advance?.call(seconds);

  /// Feeds [input] to the simulation's loop for its next step, when it runs
  /// apart from the view's loop: a headset's poses reach the world that
  /// steps, wherever it was placed. The view's own loop is fed by the view.
  void feedExternal(ExternalStateInput input) => _feed?.call(input);

  /// Hands one frame's XR controls to the simulation, when it runs apart
  /// from the view's loop: its setup's `SimulationSetup.xrActions` write
  /// them into the input of the world that steps. The view's own loop takes
  /// them through `XrSettings.actions`.
  void feedXrControls(Map<String, XrControlReading> readings) =>
      _controls?.call(readings);

  /// Lets go of every XR control held down in a simulation placed apart:
  /// the session ended.
  void letGoXrControls() => _letGo?.call();

  /// Lets the simulation go: the isolate is stopped, the handle's
  /// registrations on a loop cancelled.
  Future<void> dispose() => _dispose();
}

/// The simulation [placement] asks for, beside [loop], the view's own.
///
/// [isolates] says whether this platform can spawn one: false in a browser,
/// where an isolate placement builds its setup here and the view steps it.
Future<PlacedSimulation> placeSimulation(
  SimulationPlacement placement,
  EngineLoop loop, {
  required bool isolates,
}) async {
  final factory = placement.factory;
  if (factory == null) {
    final apply = placement.applyInput;
    final local = LocalSimulation(
      loop,
      applyInput: (SeatInput input) => apply?.call(input),
    );
    return PlacedSimulation._(local, null, local.close);
  }
  if (isolates) {
    final apart = await IsolateSimulation.open(
      factory,
      arguments: placement.arguments,
      ownsClock: false,
      debugName: placement.debugName,
    );
    return PlacedSimulation._(
      apart,
      apart.update,
      apart.close,
      apart.feedExternal,
      apart.feedXrControls,
      apart.letGoXrControls,
    );
  }
  final SimulationSetup setup = factory(placement.arguments);
  final here = setup.local();
  final xr = setup.xrActions.isEmpty
      ? null
      : XrActionSource(input: setup.loop.input, bindings: setup.xrActions);
  return PlacedSimulation._(
    here,
    (double seconds) => setup.loop.frame(seconds),
    here.close,
    setup.loop.input.feedExternal,
    xr?.apply,
    xr?.letGo,
  );
}
