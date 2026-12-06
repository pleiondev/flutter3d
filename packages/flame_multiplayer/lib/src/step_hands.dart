/// A game's view of each player's hand on a step, the same whichever way
/// the machines share the game.
///
/// A rollback's step says where each slot's frame came from in the
/// rollback's words ([InputStatus]: confirmed, predicted, disconnected), a
/// party's step in the party's ([PartyInput]: fresh, reused, gone). A genre
/// asks one question of both — may I act on this hand, and is anybody still
/// sending it — so [StepHands] reads either into [PlayerHand]: fresh, held
/// from the last one heard, or dropped with the machine that sent it.
///
/// **What a dropped player is fed is the game's to say** ([DroppedHand]).
/// rc.2 repeated the last hand, and still does by default; a shooter whose
/// player left mid-burst would rather they let go of the trigger.
library;

import 'package:flutter3d_net/flutter3d_net.dart'
    show InputStatus, RollbackStep;
import 'package:flutter3d_sim/flutter3d_sim.dart' show HandStatus;

import 'party.dart' show PartyInput, PartyStep;

/// Where a player's hand on a step stands, for the game that acts on it.
///
/// **Open, with constants**, as [InputStatus] and [PartyInput] are: a minor
/// may name more (a bot's hand, a spectator's seat), and a `switch` over
/// these keeps a default.
final class PlayerHand {
  const PlayerHand._(this.name);

  /// Sent for this step by the player's machine: act on it.
  static const PlayerHand fresh = PlayerHand._('fresh');

  /// Not heard yet: the last hand again. The step may be run again when the
  /// true one comes, so what it starts may be taken back.
  static const PlayerHand held = PlayerHand._('held');

  /// The player's machine is gone: nobody will send another hand. A game
  /// freezes the player, hands them to a bot, or lets go ([DroppedHand]).
  static const PlayerHand dropped = PlayerHand._('dropped');

  /// Every value this version names, in declaration order.
  static const List<PlayerHand> values = <PlayerHand>[fresh, held, dropped];

  /// The value called [name], or null for one this version does not know.
  static PlayerHand? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// [status] as a game reads it; a status this build does not name is
  /// held, the answer that takes nothing back wrongly.
  static PlayerHand ofRollback(InputStatus status) => switch (status) {
    InputStatus.confirmed => fresh,
    InputStatus.disconnected => dropped,
    _ => held,
  };

  /// [input] as a game reads it; one this build does not name is held.
  static PlayerHand ofParty(PartyInput input) => switch (input) {
    PartyInput.fresh => fresh,
    PartyInput.gone => dropped,
    _ => held,
  };

  /// The stable name.
  final String name;

  /// This hand as a genre reads it, in `flutter3d_sim`'s words: what a
  /// shooter, a platformer or a car asks of a hand whatever net layer sent it.
  HandStatus get status => switch (name) {
    'fresh' => HandStatus.fresh,
    'dropped' => HandStatus.dropped,
    _ => HandStatus.held,
  };

  @override
  String toString() => 'PlayerHand.$name';
}

/// What a game feeds a player whose hand is [PlayerHand.dropped].
///
/// **Open, with constants**, for [PlayerHand]'s reason.
final class DroppedHand {
  const DroppedHand._(this.name);

  /// The last hand heard, again: what rc.2 did.
  static const DroppedHand hold = DroppedHand._('hold');

  /// An empty frame: the player lets go of everything and stands.
  static const DroppedHand release = DroppedHand._('release');

  /// Every value this version names, in declaration order.
  static const List<DroppedHand> values = <DroppedHand>[hold, release];

  /// The value called [name], or null for a name this version does not
  /// know.
  static DroppedHand? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name.
  final String name;

  @override
  String toString() => 'DroppedHand.$name';
}

/// Every player's hand on one step, as a game reads them.
///
/// Made from the step a game's `applyAndStep` is handed, during the call;
/// it reads the step and keeps nothing else.
final class StepHands {
  StepHands._(this.step, this._frames, this._handOf);

  /// The hands of a [RollbackSession] step.
  factory StepHands.rollback(RollbackStep step) => StepHands._(
    step.step,
    step.frames,
    (int slot) => PlayerHand.ofRollback(step.statusOf(slot)),
  );

  /// The hands of an `AuthorityServer`'s or a `PartyTapeWatcher`'s step.
  factory StepHands.party(PartyStep step) => StepHands._(
    step.step,
    step.frames,
    (int slot) => PlayerHand.ofParty(step.inputOf(slot)),
  );

  /// The step's number.
  final int step;

  final Map<int, Map<String, Object?>> _frames;
  final PlayerHand Function(int slot) _handOf;

  /// The slots the step has a hand for, in ascending order.
  List<int> get slots => _frames.keys.toList()..sort();

  /// Where [slot]'s hand stands. Throws a [RangeError] for a slot the step
  /// has no hand for.
  PlayerHand handOf(int slot) => _handOf(slot);

  /// The slots whose hand is held, ascending.
  List<int> get held => <int>[
    for (final slot in slots)
      if (handOf(slot) == PlayerHand.held) slot,
  ];

  /// The slots whose machine is gone, ascending.
  List<int> get dropped => <int>[
    for (final slot in slots)
      if (handOf(slot) == PlayerHand.dropped) slot,
  ];

  /// [slot]'s frame for the game to run, a dropped one as [dropped] says.
  Map<String, Object?> frameOf(
    int slot, {
    DroppedHand dropped = DroppedHand.hold,
  }) {
    final hand = handOf(slot);
    if (hand == PlayerHand.dropped && dropped == DroppedHand.release) {
      return const <String, Object?>{};
    }
    return _frames[slot]!;
  }

  /// Every slot's frame for the game to run, as [frameOf] gives each.
  Map<int, Map<String, Object?>> frames({
    DroppedHand dropped = DroppedHand.hold,
  }) => <int, Map<String, Object?>>{
    for (final slot in slots) slot: frameOf(slot, dropped: dropped),
  };

  @override
  String toString() =>
      'StepHands($step: '
      '${[for (final slot in slots) '$slot ${handOf(slot).name}'].join(', ')})';
}
