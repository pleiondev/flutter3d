import 'package:flutter3d_game/flutter3d_game.dart' show PadMotors;
import 'package:flutter3d_game_kit/reactions.dart' show Felt, Jolt, Reaction;

/// What [reaction] feels like in a pad's two motors: its haptic pulses by
/// name, and its camera's kicks and shakes by how hard they are — since
/// 1.0.0-rc.3. [PadMotors.stop] when it has neither.
///
/// **Felt as well as seen and heard.** A reaction already decides what the
/// camera does about a landing and what a phone buzzes; a pad in the
/// player's hands is the same news, and a player who cannot see the shake
/// well or hear the bang feels it. The pulses and jolts of one frame are
/// felt as one rumble, the strongest of each motor for the longest time.
/// A widening of the view is not felt: it is a look, not a knock.
///
/// ```dart
/// final reaction = reactions.drain()..feel(camera.rig);
/// pad.rumble(padMotorsOf(reaction));
/// ```
PadMotors padMotorsOf(Reaction reaction) {
  var felt = PadMotors.stop;
  for (final pulse in reaction.haptics) {
    if (PadMotors.forPulse(pulse.name) case final motors?) {
      felt = felt.max(motors);
    }
  }
  for (final jolt in reaction.jolts) {
    felt = felt.max(_motorsOf(jolt));
  }
  return felt;
}

/// A kick under eight centimetres is a light knock and a harder one a firm
/// one; a shake runs the heavy motor at its width over half a metre, for
/// as long as it lasts.
PadMotors _motorsOf(Felt jolt) {
  if (identical(jolt.jolt, Jolt.kick)) {
    final metres = jolt.offset?.length ?? 0.0;
    if (metres <= 0.0) return PadMotors.stop;
    return metres < 0.08 ? PadMotors.light : PadMotors.medium;
  }
  if (identical(jolt.jolt, Jolt.shake)) {
    if (jolt.amount <= 0.0 || jolt.seconds <= 0.0) return PadMotors.stop;
    final share = (jolt.amount / 0.5).clamp(0.0, 1.0);
    return PadMotors(
      strong: PadMotors.heavy.strong * share,
      weak: PadMotors.heavy.weak * share,
      duration: Duration(microseconds: (jolt.seconds * 1e6).round()),
    );
  }
  return PadMotors.stop;
}
