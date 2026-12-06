/// Where a player's input on a step stands, for the genre that acts on it.
///
/// **Lower than any net code, so every genre can read it** and every net layer
/// can write it. A rollback session's step says where each slot's frame came
/// from in its own words, a party's step in the party's; each maps its words
/// onto these three, and a genre asks one question of all of them: may I
/// act on this hand for good, and is anybody still sending it.
///
/// **What a held hand may start is a genre's to say.** A held hand is the
/// last one heard, acted on while the true one is in the post, and the step
/// may be run again when it comes: a genre may move a body by it and must
/// not stage what cannot be taken back (a sound, a score, a pickup) until the
/// hand is [fresh] — [isFinal]. A [dropped] hand will never come, and what a
/// body does without one is the genre's too: it lets go.
library;

import 'input_state.dart';

/// One hand's standing, open with constants as `InputStatus` is: a minor may
/// name more, so a `switch` over these keeps a default.
final class HandStatus {
  const HandStatus._(this.name);

  /// Sent for this step by the player's machine: act on it.
  static const HandStatus fresh = HandStatus._('fresh');

  /// Not heard yet, the last hand again: move by it, stage nothing for good.
  static const HandStatus held = HandStatus._('held');

  /// The player's machine is gone and nobody will send another hand.
  static const HandStatus dropped = HandStatus._('dropped');

  /// Every value this version names, in declaration order.
  static const List<HandStatus> values = <HandStatus>[fresh, held, dropped];

  /// The value called [name], or null for one this version does not know.
  static HandStatus? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name.
  final String name;

  /// Whether what a step does by this hand is settled: only a [fresh] hand's.
  bool get isFinal => this == fresh;

  /// Whether somebody is still sending this hand: not [dropped].
  bool get isSent => this != dropped;

  @override
  String toString() => 'HandStatus.$name';
}

/// An [InputState] fed by a hand's standing.
extension HandInput on InputState {
  /// Lets go of everything when [hand] is [HandStatus.dropped], as a player
  /// does who has left the keyboard; leaves it as it is for a fresh or held
  /// hand. Returns whether it let go.
  ///
  /// What a shooter or a platformer calls once a step, before it reads the
  /// state, with the hand the net layer reports for this player: the same
  /// state on the server and on every client, which is the whole point.
  bool letGoWhenDropped(HandStatus hand) {
    if (hand != HandStatus.dropped) return false;
    clear();
    return true;
  }
}
