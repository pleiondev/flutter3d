import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

/// What every actor running a behaviour tree last decided, drawn where it
/// stands.
///
/// **Read-only, and that is the condition for having it at all.** It reads
/// the boards through `BehaviorBrain.pathOf` and `goalOf`, which never make
/// one, so switching the overlay on cannot change a snapshot — an overlay that
/// did would make a run under the debugger a different run.
///
/// Above each actor, one short upright stroke per node on the path, root
/// lowest, coloured by how the node came out: amber running, green success,
/// red failure. A line from the actor to where its running leaf is taking it.
/// Lines cannot carry words, so the names are [describe]'s, for whatever text
/// the game shows beside the picture.
///
/// Hand [draw] to `Renderer.addDebugLines`.
final class BehaviorOverlay {
  /// An overlay over [actors].
  BehaviorOverlay(this.actors);

  /// The actors whose decisions are drawn; read, never written.
  final ActorSystem actors;

  /// How far apart the strokes are, and how tall, in metres.
  static const double _pitch = 0.16;
  static const double _stroke = 0.12;

  /// The line colour for [status], linear: the amber, green and red picked
  /// on screen, which the overlay encodes back to exactly those. A status a
  /// later release adds is drawn grey until it has a colour of its own.
  static LinearColor colorOf(BehaviorStatus status) => switch (status) {
    BehaviorStatus.running => _running,
    BehaviorStatus.success => _success,
    BehaviorStatus.failure => _failure,
    _ => _unknown,
  };

  static final LinearColor _running = LinearColor.fromSrgb(1.0, 0.75, 0.1);
  static final LinearColor _success = LinearColor.fromSrgb(0.3, 0.9, 0.35);
  static final LinearColor _failure = LinearColor.fromSrgb(0.95, 0.25, 0.2);
  static final LinearColor _unknown = LinearColor.fromSrgb(0.6, 0.6, 0.6);

  /// Draws, into [lines], each living actor's path as strokes above it and
  /// a line to its goal. An actor with no body is skipped.
  void draw(DebugDraw lines) {
    for (final actor in actors.actors) {
      final body = actor.body;
      if (body == null || !actor.isAlive) continue;
      final path = BehaviorBrain.pathOf(actor);
      if (path.isEmpty) continue;
      final at = body.position;
      final top = at.y + body.shape.boundsHalfExtents.y + 0.2;
      for (var i = 0; i < path.length; i++) {
        final step = path[i];
        final y = top + i * _pitch;
        lines.addLine(
          Vector3(at.x, y, at.z),
          Vector3(at.x, y + _stroke, at.z),
          colorOf(step.status),
        );
      }
      final goal = BehaviorBrain.goalOf(actor, actors);
      if (goal != null) lines.addLine(at, goal, colorOf(path.last.status));
    }
  }

  /// One line per actor running a tree: who, and the path by name —
  /// `a1: utility › patrol › goTo (running)`.
  List<String> describe() => <String>[
    for (final actor in actors.actors)
      if (BehaviorBrain.pathOf(actor) case final path when path.isNotEmpty)
        [
          '${actor.name ?? '#${actor.ordinal}'}:',
          path.map((step) => step.label).join(' › '),
          '(${path.last.status.name})',
        ].join(' '),
  ];
}
