// dart format off
// What the migration writes, compared byte for byte: not reformatted.
import 'package:flutter3d_kinds/flutter3d_kinds.dart';
import 'package:flutter3d_kinds_board/flutter3d_kinds_board.dart';
import 'package:flutter3d_kinds/tools.dart' show MeterStepping;

final class Strict extends Judge {
  @override
  void judge(Judging judging) {
    final match = judging.match;
    final score = judging.score;
    print('$match $score');
  }
}

void heard(String what, int times) {}

Bell bell() => Bell(onRing: (ring) => (heard)(ring.what, ring.times));

// A top-level function's callback handed one object where it was handed
// two numbers.
void heardStep(int done, int total) {}

void count() => tally(3, onStep: (step) => (heardStep)(step.done, step.total));

// The board's `Unit`, which `flutter3d_kinds`'s unit of measurement shadows.
bool ours(BoardUnit unit) => unit.side == 0;

int fire(Tool tool) => tool.runOn(1, 2);

// 1.0's call already, which the rewrite of the old one leaves alone.
int again(Tool tool) => tool.run(const Shift(1, 2));

// A positional argument whose type changed, wrapped once however many
// passes run.
void fade(Fader f) => f.fadeTo(1, Duration(microseconds: 300000));

// A positional argument whose type changed and that became named: both,
// once.
void dim(Dimmer d) => d.fadeTo(1, fade: Duration(microseconds: 300000));

// A member that moved into an extension of another library: the same call,
// once the extension is imported.
void reset(Meter meter) => meter.zero();

double framed(Lens lens) => lens.toMatrix(LensRequest(aspect: 16 / 9));

// A closure that names no type for its parameter, which takes the new one
// and so fits it whatever its body was written for: wrapped once.
Chime chime() => Chime(onStrike: (strike) => ((strikes) => print(strikes + 1))(strike.count));
