/// The streak a dash leaves: a ribbon laid behind the runner for as long as
/// the dash carries them, fading over half a second.
///
/// The burst of blue `Effects.dash` throws is where the dash began; this is
/// where it went. A `RibbonTrail` metres wide rather than pixels, so it thins
/// as the camera falls behind, and turned to the eye, so a dash seen from
/// the side is still a streak.
///
/// **Read from the step, drawn at the display's rate.** [heard] opens the
/// window on a `Dashed` event; [follow] lays the ribbon along the drawn
/// runner every frame while the window is open, and ages it always. Nothing
/// here touches the run.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_game_platformer/flutter3d_game_platformer.dart'
    show Dashed;
import 'package:flutter3d_particles/flutter3d_particles.dart'
    show RibbonTrail, RibbonTrailNode;
import 'package:flutter3d_sim/flutter3d_sim.dart' show GameEvent;

/// The ribbon a dash leaves, and when it is being laid.
final class DashTrail {
  /// A trail that lays for [seconds] after each dash.
  DashTrail({this.seconds = 0.32})
    : trail = RibbonTrail(
        capacity: 48,
        lifetimeSeconds: 0.5,
        width: 0.55,
        spacing: 0.08,
        color: const LinearColor(0.55, 0.85, 1.4),
      );

  /// How long after a dash the ribbon is laid, s.
  final double seconds;

  /// The points laid.
  final RibbonTrail trail;

  double _left = 0.0;

  /// Whether the ribbon is being laid now.
  bool get isLaying => _left > 0.0;

  /// Opens the window if [events], one step's, has a dash in it.
  void heard(Iterable<GameEvent> events) {
    if (events.any((GameEvent e) => e is Dashed)) {
      // A new dash starts its own streak rather than joining the last
      // one's tail across the room.
      if (!isLaying) trail.clear();
      _left = seconds;
    }
  }

  /// Lays the ribbon at [at], the drawn runner's middle, while the window is
  /// open, and ages it by [dt] seconds.
  void follow(Vector3 at, double dt) {
    if (_left > 0.0) {
      trail.moveTo(at);
      _left -= dt;
    }
    trail.update(dt);
  }

  /// Forgets the streak: a respawn or a new level.
  void clear() {
    _left = 0.0;
    trail.clear();
  }

  /// The node that draws it on [device], with an additive material.
  RibbonTrailNode nodeOn(GraphicsDevice device) => RibbonTrailNode(
    device: device,
    trail: trail,
    material: RibbonTrail.material(additive: true, name: 'dash trail'),
    name: 'dash trail',
  );
}
