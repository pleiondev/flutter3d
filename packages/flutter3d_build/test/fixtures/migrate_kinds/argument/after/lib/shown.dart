// dart format off
// What the migration writes, compared byte for byte: not reformatted.
// A value rewritten into a class the file's import leaves out of its `show`.
import 'package:flutter3d_kinds/flutter3d_kinds.dart' show Lamp, Vector3, LinearColor;

Lamp attic() => Lamp.tinted(LinearColor(0.4, 0.5, 0.6));
