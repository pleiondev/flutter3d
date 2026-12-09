import 'package:flutter3d_physics/flutter3d_physics.dart';

import 'mechanism.dart';

/// A panel on a wall that fires its target when the player presses use.
///
/// Its collider is a trigger, so walking into it is impossible and the ray from
/// the crosshair still finds it. A button that blocked movement would be a
/// button players get stuck on.
final class Button extends Signal {
  /// A button over [collider], which it turns into a trigger; locked by
  /// [key] when one is given.
  Button({
    super.name,
    required super.target,
    required this.collider,
    super.once = false,
    this.key,
  }) {
    collider.kind = ColliderKind.trigger;
    collider.userData = this;
  }

  /// The panel the crosshair's ray finds; a trigger, so nothing bumps it.
  final Collider collider;

  /// A key the player must be carrying, or null.
  final String? key;

  @override
  ActivationOutcome activate(Activation by) {
    final needed = key;
    if (needed != null && !by.keys.contains(needed)) {
      return Refused('You need the $needed key.');
    }
    return fire(by);
  }
}

/// A volume that fires its target when something walks into it.
///
/// Listens for the collision rather than polling, so a fast body cannot cross
/// a thin trigger between two steps without being noticed — the world's sweep
/// found the overlap, and this only has to hear about it.
final class TriggerVolume extends Signal with CollisionListener {
  /// A volume over [collider], which it turns into a trigger listening to
  /// itself.
  TriggerVolume({
    super.name,
    required super.target,
    required this.collider,
    super.once = false,
  }) {
    collider
      ..kind = ColliderKind.trigger
      ..userData = this
      ..onContact(this);
  }

  /// The volume a body walks into; its `userData` is this trigger.
  final Collider collider;

  /// The last thing this told the player, for the frame it happened on.
  ///
  /// A trigger fires from inside the physics step, where there is nobody to
  /// return an outcome to; the game reads this afterwards. Cleared on read so
  /// a message shows once rather than for as long as the player stands there.
  @override
  void collect(MechanismEvents into) {
    final said = drainOutcome()?.message;
    if (said != null) into.messages.add(said);
  }

  /// The outcome the last trigger left, taken so it is not read twice; null
  /// when nothing has been said since the last call (absent, not an error).
  ActivationOutcome? drainOutcome() {
    final outcome = _outcome;
    _outcome = null;
    return outcome;
  }

  ActivationOutcome? _outcome;

  @override
  void onCollisionStart(CollisionContext context) {
    final other = context.other;
    _outcome = fire(world.activationBy(other));
  }

  /// Stepping into a trigger is the activation; asking it directly does the
  /// same thing, which is what lets one trigger be chained from another.
  @override
  ActivationOutcome activate(Activation by) => fire(by);
}
