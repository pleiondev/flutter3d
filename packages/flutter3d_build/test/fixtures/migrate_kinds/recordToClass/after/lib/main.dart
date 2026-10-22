// dart format off
// What the migration writes, compared byte for byte: not reformatted.
import 'package:flutter3d_kinds/flutter3d_kinds.dart';

int width(String text) {
  final span = spanOf(text);
  return span.end - span.start;
}

String label(String text) => spanOf(text).label;

int start(String text) {
  // TODO(flutter3d-1.0): `Span` is a class in 1.0.0-rc.1, not a record: `.$1` is `.start`, `.$2` is `.end`. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Span-class
  final (first, _, label: _) = spanOf(text);
  return first;
}

Frame framed(int w) => Frame(width: w, height: w * 2);

Future<Frame> later(int w) async {
  return Frame(width: w, height: w);
}

int build(Frame Function() make) => make().width;

final int built = build(() {
  return Frame(width: 1, height: 2);
});

final List<Frame> frames = <Frame>[Frame(width: 1, height: 1)];

const List<Frame> fixed = <Frame>[Frame(width: 1, height: 1)];

int area({required Frame frame}) => frame.width * frame.height;

final int deep = area(frame: Frame(width: 2, height: 3, depth: 1));

int takes(Frame frame) => frame.width;

int later() {
  final f = Frame(width: 1, height: 2);
  return takes(f);
}

int kept() {
  final Frame f = frameOf(2);
  return f.width;
}

final List<Frame> grown = <Frame>[
  for (var i = 1; i < 3; i++) Frame(width: i, height: i),
  if (frames.isEmpty) Frame(width: 0, height: 0),
];

final sized = <String, Frame>{'unit': Frame(width: 1, height: 1)};

int measured(String text) {
  final size = const Ruler().measure(text);
  return size.width * size.height;
}

// A positional record where the class goes is a creation by name; the
// project's own record types meeting the class are a person's to change.
const Pin pin = Pin(at: Spot(x: 1.0, y: 2.0));

// TODO(flutter3d-1.0): `Spot` is a class in 1.0.0-rc.1, not a record: `.$1` is `.x`, `.$2` is `.y`. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Spot-class
Pin pinAt((double, double) at) => Pin(at: at);

// TODO(flutter3d-1.0): `Spot` is a class in 1.0.0-rc.1, not a record: `.$1` is `.x`, `.$2` is `.y`. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Spot-class
int counted() => pinned(<int, (double, double)>{1: (0.0, 0.0)});

(double, double) placed(Map<int, (double, double)> mine, int id) =>
    // TODO(flutter3d-1.0): `Spot` is a class in 1.0.0-rc.1, not a record: `.$1` is `.x`, `.$2` is `.y`. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Spot-class
    mine[id] ?? spotNear(id) ?? (0.0, 0.0);

// A value whose branches meet as `Object`, one of them the class now, and a
// list the project typed by the record's shape.
double spotSum(bool near) {
  // TODO(flutter3d-1.0): `Spot` is a class in 1.0.0-rc.1, not a record: `.$1` is `.x`, `.$2` is `.y`. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Spot-class
  final (double x, double y) = near ? spotAt(1) : (0.0, 0.0);
  return x + y;
}

final List<(double, double)> spots = <(double, double)>[
  for (var i = 0; i < 2; i++)
    // TODO(flutter3d-1.0): `Spot` is a class in 1.0.0-rc.1, not a record: `.$1` is `.x`, `.$2` is `.y`. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Spot-class
    spotAt(i),
];
