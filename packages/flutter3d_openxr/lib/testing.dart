/// The OpenXR runtime a test drives, with no headset behind it:
///
///     import 'package:flutter3d_openxr/testing.dart';
///
///     final runtime = FakeOpenXrRuntime();
///     final session = OpenXrSession(runtime: runtime);
///
/// Kept out of the main library, so an app does not carry its tests' fake.
library;

export 'src/fake_openxr_runtime.dart';
