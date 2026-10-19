import 'dart:math' as math;

import 'package:flutter3d_physics/backend.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:vector_math/vector_math.dart';

import '../math/motion.dart';
import '../math/tolerances.dart';
import '../physics/layers.dart';
import 'mechanism.dart';
import 'rider.dart';

/// Where a mover is in its trip.
///
/// Derived from the numbers rather than stored beside them, so there is no way
/// for the state and the position to disagree.
///
/// **An open class with constants, not an enum** (§A.2): a later minor may
/// add a state — held, jammed — and a `switch` written against four would
/// stop compiling. A `switch` over this needs a default.
final class MoverState {
  const MoverState._(this.name);

  /// Sitting where it was authored.
  static const MoverState closed = MoverState._('closed');

  /// On its way to the far end.
  static const MoverState opening = MoverState._('opening');

  /// Sitting at the far end.
  static const MoverState open = MoverState._('open');

  /// On its way back.
  static const MoverState closing = MoverState._('closing');

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static MoverState? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// Every state this build knows, in the order the enum declared them.
  static const List<MoverState> values = <MoverState>[
    closed,
    opening,
    open,
    closing,
  ];

  /// Its word in a file and a message.
  final String name;

  @override
  String toString() => 'MoverState.$name';
}

/// A block of level geometry that travels between two places.
///
/// Doors, lifts and platforms are one machine with three schedules. The machine
/// — a kinematic collider sliding along an offset at a fixed speed, refusing to
/// squash anybody, and recording its motion so the character controller can
/// carry a passenger — is all here. What differs is only who decides where it
/// should be going, which is the one method a subclass writes.
///
/// Travel is expressed as an offset from where the brush was authored, not as a
/// second position, because that is what an editor can show as a drag handle
/// and what survives moving the whole thing three metres left.
abstract base class Mover extends Mechanism {
  /// A mover over [collider], resting where the collider is now and going
  /// [travel] metres when open, at [speed] (two metres a second) and
  /// holding for [wait] (three seconds). Makes the collider kinematic.
  Mover({
    super.name,
    required this.collider,
    required Vector3 travel,
    this.speed = 2.0,
    this.wait = 3.0,
  }) : rest = collider.position.clone(),
       travel = travel.clone(),
       _span = travel.length {
    collider.kind = ColliderKind.kinematic;
    collider.userData = this;
  }

  /// The body that actually moves, already in the collision world.
  final Collider collider;

  /// Where it sits when closed.
  final Vector3 rest;

  /// How far, and in which direction, it goes when open.
  final Vector3 travel;

  /// Metres per second. Constant: easing a door looks better and makes the
  /// moment it becomes passable impossible to predict.
  final double speed;

  /// Seconds to hold at the far end before starting back. Zero or less means
  /// it stays there.
  final double wait;

  final double _span;

  /// 0 at [rest], 1 at `rest + travel`.
  double _progress = 0.0;

  /// The 0..1 fraction of [travel] it has covered: 0 at [rest], 1 at
  /// `rest + travel`.
  double get progress => _progress;

  /// Where the subclass wants it, as a fraction of [travel]: 0 or 1.
  double goal = 0.0;

  /// How long it has been sitting still at whichever end it is at.
  double _held = 0.0;

  /// The same, read from outside.
  ///
  /// The mover decides on its own when to set off again, so nothing here reads
  /// the clock it is counting. It is for a game that wants to warn before a door
  /// closes — a sound, or a light that starts blinking a second out — which
  /// needs the dwell time and not merely the state.
  double get heldFor => _held;

  /// Where it is in its trip, worked out from [progress] and [goal].
  MoverState get state {
    if (_progress <= 0.0) return MoverState.closed;
    if (_progress >= 1.0) return MoverState.open;
    return goal > _progress ? MoverState.opening : MoverState.closing;
  }

  /// Whether it has not reached its [goal]; true also while it stalls
  /// against a body.
  bool get isMoving => _progress != goal;

  /// What [isMoving] said when this last reported itself.
  ///
  /// On the mover rather than in a set held by the world: it is this object's
  /// own history, and a `Set<Mover>` rebuilt every step allocates for a level
  /// whose doors are almost always still.
  bool _wasMoving = false;

  @override
  Vector3 get origin => collider.position.clone();

  @override
  void collect(MechanismEvents into) {
    final moving = isMoving;
    if (moving == _wasMoving) return;
    _wasMoving = moving;
    (moving ? into.started : into.stopped).add(this);
  }

  /// Whether backing off when it meets a body is the right answer.
  ///
  /// True for a door, because a door that closes on the player is a door that
  /// kills them through no mistake of theirs. False for a platform, which
  /// should simply stall — a platform that reverses whenever a monster wanders
  /// under it never completes a circuit, and the level stops working.
  bool get reversesWhenBlocked => true;

  /// Decides where this mover wants to be. The one thing a subclass owes.
  void schedule(double dt);

  @override
  void step(double dt) {
    schedule(dt);

    if (_progress == goal) {
      _held += dt;
      return;
    }
    _held = 0.0;

    // A zero-length trip would divide by zero and is meaningless anyway; the
    // validator warns about it, and here it simply arrives.
    final rate = _span < GeometryTolerance.zeroLength
        ? double.infinity
        : speed / _span;
    final next = approach(_progress, goal, rate * dt);

    _at(next, _candidate);
    if (_isBlocked(_candidate)) {
      if (reversesWhenBlocked) {
        goal = goal > _progress ? 0.0 : 1.0;
      }
      return;
    }

    _progress = next;
    collider.moveTo(_candidate);
  }

  @override
  Map<String, Object?> save() => <String, Object?>{
    'progress': _progress,
    'goal': goal,
    'held': _held,
    'wasMoving': _wasMoving,
  };

  @override
  void restore(Map<String, Object?> from) {
    _progress = (from['progress'] as num?)?.toDouble() ?? 0.0;
    goal = (from['goal'] as num?)?.toDouble() ?? 0.0;
    _held = (from['held'] as num?)?.toDouble() ?? 0.0;
    // Saved so a door that was already moving when the save was taken is not
    // reported as *starting* on the first step after the load, which would put
    // a stone-grinding noise in a room where nothing changed.
    _wasMoving = from['wasMoving'] == true;
    _at(_progress, _candidate);
    collider.moveTo(_candidate);
    collider.clearDelta();
  }

  /// Puts the mover back where it started, motionless.
  ///
  /// For a level restart, which must not leave a door standing open because the
  /// player opened it before dying.
  void reset() {
    _progress = 0.0;
    goal = 0.0;
    _held = 0.0;
    collider.moveTo(rest);
    collider.clearDelta();
  }

  void _at(double progress, Vector3 out) {
    out
      ..setFrom(travel)
      ..scale(progress)
      ..add(rest);
  }

  /// Whether a solid body is standing where this is about to be.
  ///
  /// Only bodies, never level geometry: a door closing into its own frame
  /// overlaps the wall by design, and testing against the world would jam every
  /// door in the level shut.
  ///
  /// **And never a passenger.** A body standing on this mover overlaps where it
  /// is about to be on every single step, which used to mean no lift in the
  /// level could move while anybody rode it — see [Rider], which is where the
  /// whole story is written down.
  bool _isBlocked(Vector3 candidate) {
    world.collisions.overlap(
      collider.shape,
      candidate,
      _touching,
      mask: CollisionLayers.player | CollisionLayers.actor,
      ignore: collider,
      includeTriggers: false,
    );
    for (final body in _touching) {
      final owner = body.userData;
      if (owner is Rider && identical(owner.carriedBy, collider)) continue;
      return true;
    }
    return false;
  }

  final Vector3 _candidate = Vector3.zero();
  final List<Collider> _touching = <Collider>[];
}

/// Opens when somebody asks, waits, and closes itself.
///
/// The lock lives on the door rather than on the button that opens it, because
/// a door with two buttons and a trigger should be locked from all three, and
/// the alternative is remembering to write the key on each of them.
final class Door extends Mover {
  /// A door, locked by [key] when one is given.
  Door({
    super.name,
    required super.collider,
    required super.travel,
    super.speed = defaultSpeed,
    super.wait = defaultWait,
    this.key,
  });

  /// Read by the level reader when a document does not say, so the default
  /// lives in one place rather than in the class and the reader both. In
  /// metres per second.
  static const double defaultSpeed = 2.5;

  /// The [Mover.wait] a document gets when it does not say, in seconds.
  static const double defaultWait = 3.0;

  /// The key colour this door demands, or null when it opens for anyone.
  final String? key;

  /// Whether it demands a key; it stays locked even once opened.
  bool get isLocked => key != null;

  @override
  ActivationOutcome activate(Activation by) {
    final needed = key;
    if (needed != null && !by.keys.contains(needed)) {
      return Refused('You need the $needed key.');
    }
    if (goal == 1.0 && _progress >= 1.0) {
      // Already open: hold it open a little longer rather than doing nothing,
      // so leaning on the use key keeps a door open behind you.
      _held = 0.0;
      return const NothingToDo();
    }
    goal = 1.0;
    return const Activated();
  }

  @override
  void schedule(double dt) {
    if (wait <= 0.0) return;
    if (goal == 1.0 && _progress >= 1.0 && _held >= wait) goal = 0.0;
  }
}

/// Travels to the far end when called, and comes back.
///
/// The difference from a [Door] is what a second activation means: pressing a
/// door again holds it open, calling a lift again while it is up sends it back
/// down. A lift is a toggle; a door is a request.
final class Lift extends Mover {
  /// A lift at the lift's default speed and wait.
  Lift({
    super.name,
    required super.collider,
    required super.travel,
    super.speed = defaultSpeed,
    super.wait = defaultWait,
  });

  /// The [Mover.speed] a document gets when it does not say, in metres per
  /// second.
  static const double defaultSpeed = 1.6;

  /// The [Mover.wait] a document gets when it does not say, in seconds.
  static const double defaultWait = 4.0;

  @override
  ActivationOutcome activate(Activation by) {
    // Mid-travel calls are ignored rather than queued. A lift that changes its
    // mind halfway is a lift that drops its passenger.
    if (isMoving) return const NothingToDo();
    goal = _progress >= 1.0 ? 0.0 : 1.0;
    _held = 0.0;
    return const Activated();
  }

  @override
  void schedule(double dt) {
    if (wait <= 0.0) return;
    if (_progress >= 1.0 && goal == 1.0 && _held >= wait) goal = 0.0;
  }
}

/// Goes back and forth for ever, whether or not anyone is watching.
///
/// Nobody activates it, which is why [activate] says so instead of pretending.
/// Timing is the level designer's problem and the reason [Mover.wait] exists:
/// a platform that pauses at each end is one a player can step onto.
///
/// **Called `Platform` until a second game needed `dart:io`.** A type with that
/// name in a barrel that games import wholesale shadows the one every Dart
/// program already has, so a file that wanted to know where `HOME` is had to
/// hide a mover to get at it. The level format's word is still `platform` — a
/// document's vocabulary is not a Dart identifier and every level ever authored
/// uses it.
final class MovingPlatform extends Mover {
  /// A platform that sets off for the far end at once.
  MovingPlatform({
    super.name,
    required super.collider,
    required super.travel,
    super.speed = defaultSpeed,
    super.wait = defaultWait,
  }) {
    goal = 1.0;
  }

  /// The [Mover.speed] a document gets when it does not say, in metres per
  /// second.
  static const double defaultSpeed = 1.5;

  /// The [Mover.wait] a document gets when it does not say, in seconds.
  static const double defaultWait = 1.5;

  /// A platform stalls rather than reversing — see [Mover.reversesWhenBlocked].
  @override
  bool get reversesWhenBlocked => false;

  @override
  ActivationOutcome activate(Activation by) => const NothingToDo();

  @override
  void schedule(double dt) {
    if (isMoving) return;
    if (_held < wait) return;
    goal = _progress >= 1.0 ? 0.0 : 1.0;
  }

  /// Offsets the cycle, so a row of platforms does not move as one slab.
  ///
  /// Called once at spawn with the level's `phase`, in seconds.
  void offsetBy(double seconds) {
    if (seconds <= 0.0) return;
    var remaining = seconds;
    // Stepped rather than solved, because the answer has to respect the same
    // waits and reversals the running platform will, and a closed form would
    // be a second implementation of the schedule that could disagree with it.
    const tick = 1.0 / 60.0;
    while (remaining > 0.0) {
      step(math.min(tick, remaining));
      remaining -= tick;
    }
    collider.clearDelta();
  }
}
