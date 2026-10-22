// dart format off
// What the migration writes, compared byte for byte: not reformatted.
import 'package:flutter3d_kinds/flutter3d_kinds.dart' show Bench, ringOnce;

// A function and a method whose answers changed type: the call, and a read
// of what it answered where the new type does not fit.
void Function() stopRinging = ringOnce();

({Bench bench, int legs}) rig() {
  final attached = Bench().attach();
  return (
    bench: attached,
    legs: 4,
  );
}
