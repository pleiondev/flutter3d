/// Water a runner can be inside, and what being inside it changes.
///
/// **A volume rather than a surface.** Everything else this genre stands on is
/// a floor with numbers hung off it — ice, mud, a conveyor — and the surface
/// table handles all of them. Water is the first thing that is not underfoot:
/// a runner is *in* it, at any height, and what changes is gravity, the top
/// speed, and whether up is a direction they can go. A surface could express
/// none of that.
///
/// **A [Mechanism], because it is a trigger volume and this genre already has
/// those.** A level names one exactly as it names a spring, and the level
/// format needed nothing new.
library;

import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:vector_math/vector_math.dart';

/// How a body behaves in water.
///
/// **Separate from [RunnerSettings] on purpose.** A level with two pools — a
/// shallow one to cross and a tar pit that nearly holds you — says so by
/// giving them different tuning, and a game with one kind of water passes the
/// same object twice. Putting these on the runner would have made every pool
/// in a level identical.
final class SwimSettings {
  /// Settings with each field at the default its own doc gives.
  const SwimSettings({
    this.buoyancyRatio = 0.25,
    this.sinkSpeed = 2.0,
    this.riseSpeed = 3.0,
    this.drag = 3.0,
    this.speed = 3.4,
  });

  /// A copy with the given fields replaced.
  SwimSettings copyWith({
    double? buoyancyRatio,
    double? sinkSpeed,
    double? riseSpeed,
    double? drag,
    double? speed,
  }) => SwimSettings(
    buoyancyRatio: buoyancyRatio ?? this.buoyancyRatio,
    sinkSpeed: sinkSpeed ?? this.sinkSpeed,
    riseSpeed: riseSpeed ?? this.riseSpeed,
    drag: drag ?? this.drag,
    speed: speed ?? this.speed,
  );

  /// The water's push up on a submerged runner, as a fraction of the gravity
  /// the runner falls by: a ratio, no unit. The default quarter is the 6 m/s²
  /// it always was under the run's 24.
  ///
  /// **Below one on purpose**, so a runner who does nothing sinks slowly
  /// rather than bobbing to the top: floating up by itself reads as a bug the
  /// first time a player wants to reach something underneath.
  ///
  /// **A share of gravity, not an acceleration**, because Archimedes' push is
  /// the displaced water's weight — ρ_water·V·g — and so goes with g as the
  /// fall does. Before 1.0 it was `buoyancy`, a fixed 6 m/s², and in a level
  /// set on the Moon (1.62 m/s²) that pushed a runner up nearly four times
  /// harder than the Moon pulled him down: he flew out of every pool.
  final double buoyancyRatio;

  /// The fastest a runner sinks, in metres a second.
  final double sinkSpeed;

  /// How fast holding jump carries a runner upwards.
  /// In metres per second.
  final double riseSpeed;

  /// How hard the water slows horizontal movement, per second.
  final double drag;

  /// Top speed while swimming, in metres a second.
  final double speed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SwimSettings &&
          other.buoyancyRatio == buoyancyRatio &&
          other.sinkSpeed == sinkSpeed &&
          other.riseSpeed == riseSpeed &&
          other.drag == drag &&
          other.speed == speed;

  @override
  int get hashCode =>
      Object.hash(buoyancyRatio, sinkSpeed, riseSpeed, drag, speed);
}

/// A body of water, as a trigger a runner can be inside.
///
/// Holds no state of its own: whether a runner is in it is a question about
/// where the runner is, asked once a step, and a mechanism that remembered the
/// answer would be a mechanism that disagreed with the world after a teleport.
final class Water extends Mechanism {
  /// Water filling [collider], made a trigger and pointed back here, that a
  /// runner swims in as [settings] says.
  Water({
    super.name,
    required this.collider,
    this.settings = const SwimSettings(),
  }) {
    collider
      ..kind = ColliderKind.trigger
      ..userData = this;
  }

  /// The trigger volume the water fills; only a box holds anything, so
  /// [holds] is false for every point in water of any other shape.
  final Collider collider;

  /// How a runner moves while in this water: buoyancy, sinking, rising,
  /// drag and top speed.
  final SwimSettings settings;

  @override
  Vector3 get origin => collider.position.clone();

  /// Whether [point] is under the surface.
  ///
  /// **The point rather than the body**, and the caller passes the runner's
  /// chest: a capsule whose toes are wet is walking through a puddle, and one
  /// whose head is under is swimming. Choosing which point decides it is the
  /// game's, and it is the difference between wading and drowning.
  bool holds(Vector3 point) {
    final box = collider.shape;
    if (box is! CollisionBox) return false;
    final at = collider.position;
    final half = box.halfExtents;
    return (point.x - at.x).abs() <= half.x &&
        (point.y - at.y).abs() <= half.y &&
        (point.z - at.z).abs() <= half.z;
  }

  /// Nothing to activate. Water is somewhere you are, not something you press.
  @override
  ActivationOutcome activate(Activation by) => const NothingToDo();

  /// **Nothing to save.** A pool is where the level put it and holds no state
  /// of its own; whether somebody is in it is a question about where they are,
  /// asked fresh every step. A mechanism that saved the answer would disagree
  /// with the world after a teleport.
  @override
  Map<String, Object?> save() => const <String, Object?>{};

  @override
  void restore(Map<String, Object?> from) {}
}
