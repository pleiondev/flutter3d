/// The clock a material's `time`, `deltaTime` and `frame` read — version 5
/// of the material language.
library;

import 'render_settings.dart' show RenderSettings, SettingsSlot;

/// What a material written in the material language reads as `time`,
/// `deltaTime` and `frame` for one frame — version 5.
///
/// **The view's clock, not the renderer's.** A view that draws a world in
/// its own time — slowed, stepped by hand, replayed from a log — hands the
/// renderer that time in its settings, and every material that moves with
/// `time` moves with the world, so a replay draws the frame it drew:
///
/// ```dart
/// settings.withExtension(
///   MaterialTime.slot,
///   MaterialTime(seconds: world.seconds, deltaSeconds: step, frame: tick),
/// )
/// ```
///
/// Settings that say nothing read [rendererClock]: the seconds since the
/// renderer was made, the seconds between its frames, and its frame number,
/// which is what a view that does not keep a time of its own wants.
final class MaterialTime {
  /// A frame [seconds] into the world's time, [deltaSeconds] after the frame
  /// before, numbered [frame].
  const MaterialTime({
    required this.seconds,
    this.deltaSeconds = 0.0,
    this.frame = 0,
  });

  const MaterialTime._rendererClock()
    : seconds = 0.0,
      deltaSeconds = 0.0,
      frame = -1;

  /// The renderer's own clock: what [slot] reads in settings that hold no
  /// time of their own.
  static const MaterialTime rendererClock = MaterialTime._rendererClock();

  /// Where [RenderSettings] carries the frame's [MaterialTime]. Kept in
  /// memory only, since a time is the frame's and not a document's.
  static const SettingsSlot<MaterialTime> slot = SettingsSlot<MaterialTime>(
    'flutter3d_core.materialTime',
    defaults: rendererClock,
  );

  /// The frame's time in seconds: `time`.
  final double seconds;

  /// The seconds since the frame before: `deltaTime`.
  final double deltaSeconds;

  /// The frame's number: `frame`, a whole number a stage reads as a float,
  /// exact up to two to the twenty-fourth.
  final int frame;

  /// Whether this is [rendererClock], which the renderer answers from its own
  /// clock.
  bool get isRendererClock => identical(this, rendererClock);

  @override
  bool operator ==(Object other) =>
      other is MaterialTime &&
      other.isRendererClock == isRendererClock &&
      other.seconds == seconds &&
      other.deltaSeconds == deltaSeconds &&
      other.frame == frame;

  @override
  int get hashCode => Object.hash(seconds, deltaSeconds, frame);

  @override
  String toString() => isRendererClock
      ? 'MaterialTime.rendererClock'
      : 'MaterialTime(seconds: $seconds, deltaSeconds: $deltaSeconds, '
            'frame: $frame)';
}
