import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:flutter3d_sim/flutter3d_sim.dart';

import '../theme/game_ui_theme.dart';
import 'touch_face.dart';

/// A button that holds an action down while a finger is on it: round for a
/// thumb's cluster, or a pedal ([TouchButton.pedal]) for a control held
/// for whole corners at a time.
///
/// Pressed rather than measured: a phone has no travel to report, and
/// inventing a curve from how far up the pad a finger landed would be a
/// number nobody asked for. `InputState.value` reads a press as all of it, so
/// a game gets full throttle from a thumb and a trigger's real travel from a
/// controller without knowing which it has.
///
/// One pointer owns it: a second finger landing on a held button does not
/// take it over, and the press is let go when the finger that made it lifts,
/// is cancelled, or the widget is unmounted under it.
///
/// Labelled for a screen reader with [label], which is also what it says on
/// its face: a player with low vision meets "jump" or "throttle" rather than
/// an unnamed shape.
final class TouchButton extends StatefulWidget {
  /// A round button of [radius].
  const TouchButton({
    super.key,
    required this.state,
    required this.action,
    required this.label,
    this.radius = 34.0,
  }) : _pedalWidth = null,
       _pedalHeight = null;

  /// A pedal: a rounded rectangle of [width] by [height], its label across
  /// it. Until 1.0.0-rc.1 this was a widget of its own, `Pedal`, doing the
  /// same job as the round button in another shape.
  const TouchButton.pedal({
    super.key,
    required this.state,
    required this.action,
    required this.label,
    double width = 84.0,
    double height = 108.0,
  }) : radius = 0.0,
       _pedalWidth = width,
       _pedalHeight = height;

  /// The input the press is written into, as a device would.
  final InputState state;

  /// The action held down while the owning finger is on the button.
  final GameAction action;

  /// What it says, on its face and to a screen reader.
  final String label;

  /// The radius of a round button, in logical pixels; nought for a pedal.
  final double radius;

  /// A pedal's width and height, or null for a round button.
  PedalSize? get pedal {
    final width = _pedalWidth;
    final height = _pedalHeight;
    return width == null || height == null
        ? null
        : PedalSize(width: width, height: height);
  }

  /// [pedal] as the constructor can hold it, in logical pixels: a const
  /// constructor cannot make a [PedalSize] of its parameters. Both null for
  /// a round button.
  final double? _pedalWidth;
  final double? _pedalHeight;

  @override
  State<TouchButton> createState() => _TouchButtonState();
}

/// The size of a [TouchButton.pedal], as [TouchButton.pedal] holds it.
final class PedalSize {
  /// A pedal [width] by [height] logical pixels.
  const PedalSize({required this.width, required this.height});

  /// Side to side, in logical pixels.
  final double width;

  /// Top to bottom, in logical pixels.
  final double height;

  @override
  bool operator ==(Object other) =>
      other is PedalSize && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => 'PedalSize($width × $height)';
}

class _TouchButtonState extends State<TouchButton> {
  int? _pointer;

  /// What the finger on this button pressed, and where.
  ///
  /// Remembered rather than read back off [widget] at the release: the
  /// buttons are laid out by position, so a game that changes its list while
  /// a thumb is down — out of the car, into a menu — hands this state a
  /// different action, and releasing *that* one leaves the pressed action
  /// held for good.
  _Press? _pressed;

  void _release() {
    setState(() => _pointer = null);
    _letGo();
  }

  void _letGo() {
    final pressed = _pressed;
    _pressed = null;
    if (pressed != null) pressed.state.release(pressed.action);
  }

  @override
  void dispose() {
    // Unmounted mid-hold — settings opened over the control, a level swapped
    // out under it — is a normal path, and no pointer-up ever reaches a widget
    // that is gone. The [InputState] is shared and outlives this button, so
    // the press has to be let go here or the action stays held for good.
    _letGo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final down = _pointer != null;
    return Semantics(button: true, label: widget.label, child: _listener(down));
  }

  Widget _listener(bool down) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (PointerDownEvent event) {
        if (_pointer != null) return;
        setState(() => _pointer = event.pointer);
        _pressed = _Press(widget.state, widget.action);
        widget.state.press(widget.action);
      },
      onPointerUp: (PointerUpEvent event) {
        if (event.pointer == _pointer) _release();
      },
      onPointerCancel: (PointerCancelEvent event) {
        if (event.pointer == _pointer) _release();
      },
      child: switch (widget.pedal) {
        final pedal? => _pedal(pedal, down),
        null => _round(down),
      },
    );
  }

  Widget _round(bool down) => CustomPaint(
    size: Size.square(widget.radius * 2),
    painter: _ButtonPainter(
      down: down,
      radius: widget.radius,
      theme: GameUiTheme.of(context),
    ),
    child: SizedBox(
      width: widget.radius * 2,
      height: widget.radius * 2,
      child: Padding(
        padding: EdgeInsets.all(widget.radius * 0.25),
        child: TouchFace(
          widget.label,
          color: GameUiTheme.of(context).touchGlyph,
          fontSize: math.min(15.0, widget.radius * 0.5),
        ),
      ),
    ),
  );

  Widget _pedal(PedalSize pedal, bool down) {
    final theme = GameUiTheme.of(context);
    return Container(
      width: pedal.width,
      height: pedal.height,
      decoration: BoxDecoration(
        color: down ? theme.touchHeld : theme.touchTrack,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.touchOutline),
      ),
      padding: const EdgeInsets.all(8),
      child: TouchFace(
        widget.label,
        color: theme.touchGlyph,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _ButtonPainter extends CustomPainter {
  _ButtonPainter({
    required this.down,
    required this.radius,
    required this.theme,
  });

  final bool down;

  /// The radius, in logical pixels.
  final double radius;
  final GameUiTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    // A dark face and a light rim: whichever the frame behind is, one of the
    // two stands out from it (`GameUiTheme.contrastPairs`).
    canvas
      ..drawCircle(
        center,
        radius,
        Paint()..color = down ? theme.touchPressed : theme.touchFill,
      )
      ..drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = theme.touchOutline,
      );
  }

  @override
  bool shouldRepaint(_ButtonPainter old) =>
      old.down != down || old.theme != theme;
}

/// A press a finger made: the input it went into and the action held.
final class _Press {
  const _Press(this.state, this.action);

  final InputState state;
  final GameAction action;
}
