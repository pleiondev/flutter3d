// The lines a versioned tape's harness prints, the same lines the racing
// and shooter tapes print (`../tape_play.dart`): `parity <tape> start
// <digest>`, then one every hundred steps, and one for the tape's last step
// when that is not on a hundred. A digest is `StateDigest` of the run's
// whole save, as a checkpoint holds it.
// ignore_for_file: depend_on_referenced_packages, avoid_print
library;

import 'package:flutter3d_sim/flutter3d_sim.dart';

/// Steps between digests.
const int digestEvery = 100;

/// The digests of one tape's run, as lines.
final class DigestLines {
  /// The lines of tape [tape].
  DigestLines(this.tape);

  /// The tape's name in the lines.
  final String tape;

  final List<String> _lines = <String>[];
  int _last = -1;

  /// What has been taken so far.
  List<String> get lines => List<String>.unmodifiable(_lines);

  static String _hex(Map<String, Object?> save) =>
      StateDigest.of(save).toRadixString(16).padLeft(8, '0');

  /// The run as it stands before its first step.
  void start(Map<String, Object?> save) =>
      _lines.add('parity $tape start ${_hex(save)}');

  /// The run after step [step], kept when [step] is on a hundred.
  void after(int step, Map<String, Object?> Function() save) {
    if (step % digestEvery != 0) return;
    _lines.add('parity $tape $step ${_hex(save())}');
    _last = step;
  }

  /// The run after its last step, [step], kept unless [after] already did.
  void end(int step, Map<String, Object?> save) {
    if (step != _last) _lines.add('parity $tape $step ${_hex(save)}');
  }

  /// Prints every line.
  void printAll() => _lines.forEach(print);
}
