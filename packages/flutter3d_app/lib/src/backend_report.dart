/// The line `openDevice` prints when the device it opened is not the first
/// it tried — since 1.0.0-rc.3 — and the one it prints when nothing opened,
/// every candidate with why it was rejected — since 1.0.0-rc.4.
///
/// The registry tells each refusal as it happens. This is the summary after
/// it: what was chosen, every backend passed over and every adapter its own
/// backend skipped, with why, in one line a tester can paste into a bug
/// report. The same answer stays on the device as
/// `BackendChoice.of(device)`, for a diagnostics panel that wants it later,
/// with the compute devices that would not start added as frames ask for
/// them.
library;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// Prints [device]'s [BackendChoice] when anything was passed over for it,
/// and nothing when the first backend and adapter started.
void reportBackendChoice(GraphicsDevice device) {
  final choice = BackendChoice.of(device);
  if (choice == null || !choice.isFallback) return;
  debugPrint('flutter3d_app: ${choice.describe()}');
}

/// Prints every backend [error]'s registry tried, each with why it was
/// rejected ([DeviceReport.describe]), when [error] carries a report; the
/// line a tester pastes into a support report when nothing would open.
void reportDeviceUnavailable(DeviceUnavailableException error) {
  final report = error.report;
  if (report == null) return;
  debugPrint('flutter3d_app: no backend opened; ${report.describe()}');
}
