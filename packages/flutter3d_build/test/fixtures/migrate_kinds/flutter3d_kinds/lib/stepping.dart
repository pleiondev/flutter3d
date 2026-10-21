/// What the engine's own step calls, apart from the API a game uses.
library;

import 'flutter3d_kinds.dart';

extension MeterStepping on Meter {
  void settle() => reading = 0;
}
