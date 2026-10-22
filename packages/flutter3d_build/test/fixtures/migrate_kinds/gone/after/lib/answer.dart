// dart format off
// What the migration writes, compared byte for byte: not reformatted.
import 'package:flutter3d_kinds/flutter3d_kinds.dart' show Bench, ringOnce;

// A function and a method whose answers changed type: the call, and a read
// of what it answered where the new type does not fit.
// TODO(flutter3d-1.0): It answers a `Subscription` where it answered a function: call its `cancel` where the function was called. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-ringOnce
void Function() stopRinging = ringOnce();

({Bench bench, int legs}) rig() {
  // TODO(flutter3d-1.0): It answers the `Subscription` that detaches the bench, where it answered the bench. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Bench-attach
  final attached = Bench().attach();
  // TODO(flutter3d-1.0): It answers the `Subscription` that detaches the bench, where it answered the bench. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Bench-attach
  return (
    bench: attached,
    legs: 4,
  );
}
