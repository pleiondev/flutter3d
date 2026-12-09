import 'dart:math' as math;

import 'package:flutter3d_sim/flutter3d_sim.dart';

import 'action_map.dart';
import 'bindings.dart';

/// Turns what sources are doing into action values, for the bindings of an
/// [ActionMap] that are not buttons.
///
/// **The arithmetic every device shares**, which is why it is not in any of
/// them: `DesktopInput` reports a key going down, `PadInput` a button, an
/// axis and a stick, and from there the composites, the dead zones, the
/// sensitivity and the inversion are the same sums whichever device spoke.
/// Buttons stay where they were — the devices press and release them through
/// [ActionMap.buttons] as they always have.
///
/// ## Two sources on one action
///
/// The largest wins: `I` held on the keyboard and the pad's stick half way
/// on the same lift give the lift at one, not at one and a half and not at
/// whichever reported last. A pair is compared by its length.
final class ActionInput {
  /// Resolves [map]'s non-button bindings into [state].
  ActionInput({required this.state, required this.map});

  /// Where the resolved action values are written.
  final InputState state;

  /// The bindings that say which source moves which action.
  final ActionMap map;

  /// Digital sources that are down.
  final Set<InputSource> _down = <InputSource>{};

  /// The last reading of each one-number analogue source.
  final Map<InputSource, double> _analogue = <InputSource, double>{};

  /// The last reading of each two-number analogue source.
  final Map<InputSource, _StickReading> _pairs = <InputSource, _StickReading>{};

  /// The actions this has written, so [letGo] clears exactly those.
  final Set<InputAction<Object>> _written = <InputAction<Object>>{};

  /// Whether [source] reaches an action through this — see [ActionMap.routes].
  bool routes(InputSource source) => map.routes(source);

  /// [source] went down. Repeats are ignored: a key's auto-repeat is not a
  /// second press.
  void sourceDown(InputSource source) {
    if (_down.add(source)) _resolveFor(source);
  }

  /// [source] came up. A source that was not down is ignored.
  void sourceUp(InputSource source) {
    if (_down.remove(source)) _resolveFor(source);
  }

  /// [source] reads [value] — a trigger, one axis of a stick.
  void sourceValue(InputSource source, double value) {
    if (_analogue[source] == value) return;
    _analogue[source] = value;
    _resolveFor(source);
  }

  /// [source] reads ([x], [y]) — a whole stick.
  void sourcePair(InputSource source, double x, double y) {
    final last = _pairs[source];
    if (last != null && last.x == x && last.y == y) return;
    _pairs[source] = _StickReading(x, y);
    _resolveFor(source);
  }

  /// One frame of a headset's controls, by source id
  /// (`InputSource.xr`, `xr:<hand>/<control>`): what an XR session's frame
  /// reads for each.
  ///
  /// **A controller is a device like a pad.** Its pressed state is a
  /// digital source, its pull (or a stick's x) a one-number one, a stick a
  /// pair, each through the map's axis bindings; and, since no device of
  /// this package presses a headset's buttons, a control bound in
  /// [ActionMap.buttons] presses and releases its action here, on the
  /// edges, with the pull as the action's value. A control nothing binds is
  /// passed over.
  void xrControls(Map<String, XrControlReading> readings) {
    for (final MapEntry(key: id, value: reading) in readings.entries) {
      final source = InputSource(id);
      if (map.buttons[source] case final GameAction button) {
        if (reading.pressed && _xrDown.add(source)) state.press(button);
        if (!reading.pressed && _xrDown.remove(source)) state.release(button);
        if (reading.value > 0.0) {
          state.setMagnitude(button, reading.value.clamp(0.0, 1.0));
        } else {
          state.clearMagnitude(button);
        }
      }
      if (!routes(source)) continue;
      reading.pressed ? sourceDown(source) : sourceUp(source);
      sourceValue(source, reading.x != 0.0 ? reading.x : reading.value);
      sourcePair(source, reading.x, reading.y);
    }
  }

  /// The headset's controls this has pressed a button action for.
  final Set<InputSource> _xrDown = <InputSource>{};

  /// Motion since the last call on [source], shaped by its binding to
  /// [action] — the mouse's sensitivity and inverted look — or as it came
  /// when no binding names that source.
  ShapedPair shapeDelta(
    DualAxisAction action,
    InputSource source,
    double dx,
    double dy,
  ) {
    for (final binding in map.axisBindings) {
      if (binding
          case DualAxisBinding(
            action: final bound,
            source: final from,
            :final settings,
          )
          when bound == action && from == source) {
        return settings.shapeDelta(dx, dy);
      }
    }
    return ShapedPair(x: dx, y: dy);
  }

  /// Lets go of every source and every action this wrote — a pad unplugged,
  /// a window that lost focus.
  void letGo() {
    for (final source in _xrDown) {
      if (map.buttons[source] case final GameAction button) {
        state
          ..release(button)
          ..clearMagnitude(button);
      }
    }
    _xrDown.clear();
    _down.clear();
    _analogue.clear();
    _pairs.clear();
    for (final action in _written) {
      switch (action) {
        case final AxisAction axis:
          state.clearAxis(axis);
        case final DualAxisAction pair:
          state.clearDualAxis(pair);
        case GameAction():
        default:
          throw UnsupportedError('no input path for $action');
      }
    }
    _written.clear();
  }

  void _resolveFor(InputSource source) {
    final actions = <InputAction<Object>>{
      for (final binding in map.axisBindings)
        if (binding.sources.contains(source)) binding.action,
    };
    actions.forEach(_resolve);
  }

  double _held(InputSource source) => _down.contains(source) ? 1.0 : 0.0;

  void _resolve(InputAction<Object> action) {
    final bindings = map.axisBindings.where((b) => b.action == action);
    switch (action) {
      case final AxisAction axis:
        final value = bindings.fold<double>(0.0, (best, binding) {
          final v = switch (binding) {
            AxisComposite(:final negative, :final positive) =>
              _held(positive) - _held(negative),
            AxisBinding(:final source, :final settings) => settings.shape(
              _analogue[source] ?? 0.0,
            ),
            _ => 0.0,
          };
          return v.abs() > best.abs() ? v : best;
        });
        _written.add(axis);
        state.setAxis(axis, value);
      case final DualAxisAction pair:
        if (pair.isDelta) return; // Motion goes through [shapeDelta].
        final ShapedPair(:x, :y) = bindings.fold<ShapedPair>(ShapedPair.zero, (
          best,
          binding,
        ) {
          final v = switch (binding) {
            DualAxisComposite(
              :final up,
              :final down,
              :final left,
              :final right,
            ) =>
              _unit(_held(right) - _held(left), _held(up) - _held(down)),
            DualAxisBinding(:final source, :final settings) =>
              switch (_pairs[source]) {
                _StickReading(:final x, :final y) => settings.shapePair(x, y),
                null => ShapedPair.zero,
              },
            _ => ShapedPair.zero,
          };
          return _length(v) > _length(best) ? v : best;
        });
        _written.add(pair);
        state.setDualAxis(pair, x, y);
      case GameAction():
      // Buttons are the devices' own, through [ActionMap.buttons].
      default:
        throw UnsupportedError('no input path for $action');
    }
  }

  static double _length(ShapedPair v) => math.sqrt(v.x * v.x + v.y * v.y);

  /// No longer than one, so a diagonal of two keys is not faster than one.
  static ShapedPair _unit(double x, double y) {
    final length = math.sqrt(x * x + y * y);
    return length > 1.0
        ? ShapedPair(x: x / length, y: y / length)
        : ShapedPair(x: x, y: y);
  }
}

/// The last reading of a two-number source, a stick's x and y.
final class _StickReading {
  const _StickReading(this.x, this.y);

  /// The stick across, −1 to 1; no unit.
  final double x;

  /// The stick up and down, −1 to 1; no unit.
  final double y;
}
