/// OpenXR for flutter3d: an `XrSession` over the OpenXR loader.
///
///     Flutter3dView(
///       xr: XrSettings(session: OpenXrSession()),
///       ...
///     )
///
/// [OpenXrSession] drives a headset's runtime through `Flutter3dView(xr:)`
/// as any `XrSession` does: Meta Quest, Android XR and Pico on Android,
/// SteamVR (and Monado) on Windows and Linux. The frame is drawn on the
/// engine's own device and copied into the runtime's images; the runtime's
/// pace, display times, eyes, controllers, hands and passthrough come back
/// through the contract, so a headset session records and replays as any
/// other run does.
///
/// [OpenXrRuntime] is the seam the native calls sit behind;
/// `package:flutter3d_openxr/testing.dart` has the fake a test drives.
library;

export 'src/openxr_extensions.dart';
export 'src/openxr_runtime.dart';
export 'src/openxr_session.dart';
export 'src/openxr_swapchain.dart';
