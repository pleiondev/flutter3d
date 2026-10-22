// dart format off
// What the migration writes, compared byte for byte: not reformatted.
import 'package:flutter3d_kinds/flutter3d_kinds.dart';

int width(String text) {
  final span = spanOf(text);
  return span.$2 - span.$1;
}

String label(String text) => spanOf(text).label;

int start(String text) {
  final (first, _, label: _) = spanOf(text);
  return first;
}

Frame framed(int w) => (width: w, height: w * 2);

Future<Frame> later(int w) async {
  return (width: w, height: w);
}

int build(Frame Function() make) => make().width;

final int built = build(() {
  return (width: 1, height: 2);
});

final List<Frame> frames = <Frame>[(width: 1, height: 1)];

const List<Frame> fixed = <Frame>[(width: 1, height: 1)];

int area({required Frame frame}) => frame.width * frame.height;

final int deep = area(frame: (width: 2, height: 3, depth: 1));

int takes(Frame frame) => frame.width;

int later() {
  final f = (width: 1, height: 2);
  return takes(f);
}

int kept() {
  final ({int width, int height}) f = frameOf(2);
  return f.width;
}

final List<Frame> grown = <Frame>[
  for (var i = 1; i < 3; i++) (width: i, height: i),
  if (frames.isEmpty) (width: 0, height: 0),
];

final sized = <String, Frame>{'unit': (width: 1, height: 1)};

int measured(String text) {
  final size = const Ruler().measure(text);
  return size.$1 * size.$2;
}

// A positional record where the class goes is a creation by name; the
// project's own record types meeting the class are a person's to change.
const Pin pin = Pin(at: (1.0, 2.0));

Pin pinAt((double, double) at) => Pin(at: at);

int counted() => pinned(<int, (double, double)>{1: (0.0, 0.0)});

(double, double) placed(Map<int, (double, double)> mine, int id) =>
    mine[id] ?? spotNear(id) ?? (0.0, 0.0);

// A value whose branches meet as `Object`, one of them the class now, and a
// list the project typed by the record's shape.
double spotSum(bool near) {
  final (double x, double y) = near ? spotAt(1) : (0.0, 0.0);
  return x + y;
}

final List<(double, double)> spots = <(double, double)>[
  for (var i = 0; i < 2; i++)
    spotAt(i),
];
