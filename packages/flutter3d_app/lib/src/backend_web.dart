/// The browser backend: WebGPU tried first, and WebGL2 over a canvas the
/// browser composites where WebGPU will not start — or where a build says
/// it does not want WebGPU at all.
///
/// **WebGL2 is not named here either** — it registers itself with
/// `flutter3d_hardware`'s device registry, the same way the native half's
/// two backends do; see `flutter3d_webgl/src/webgl_backend_registration.dart`.
/// **WebGPU is the one backend this file still registers directly**, and
/// deliberately: registering it from inside `flutter3d_webgpu` itself would
/// make the `--dart-define=FLUTTER3D_WEBGPU=true` flag pointless, since the
/// registration call would still reach `WebGpuDevice.open` and keep the whole
/// backend reachable — and reachable code is code dart2js ships — in every
/// web build, flag or not. See [_tryWebGpu] for the measurement.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart'
    show CpuDevice, CpuTexture, cpuComputeDevice;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu_web.dart';

import 'backend_report.dart';
import 'cpu_frame_presenter.dart';
import 'surface/scene_surface.dart';
import 'webgpu_define.dart';

/// Whether this build's frames are best drawn at a size the application
/// fixes.
///
/// True here, and it is a hint about the platform rather than a limit of the
/// backend: fill rate and memory on the web are a tab's, so a game that reads
/// this picks a frame size of its own (`DeviceSettings.canvasSize`,
/// `CanvasSize.fixed`) and the shadow budgets beside it. A `Flutter3dView`
/// left to its default draws at the layout's size times the pixel ratio, and
/// the canvas follows: WebGL2's and WebGPU's alike take the size of the frame
/// they are handed, so a resize is a frame of the new size and a 2560×1440
/// window is not a stretched 720p picture. A frame of a fixed size is shown
/// stretched by CSS, which is why [presentFrame] takes a `BoxFit`.
///
/// **What size** is the application's, not this file's: 720p in the crypt and
/// the platformer, 960×540 in the racing game, each with its own reason written
/// where the number is.
const bool fixedResolution = true;

/// Whether a device shows in one widget only: false here too, since rc.3.
/// A device's own canvas is one element of the page, but the WebGL2 and
/// WebGPU presenters no longer show it: each owns a canvas of its own and
/// copies the frame into it, so one device shows in every view that
/// borrows it, and a page of them holds one context.
const bool presentsInOneWidget = false;

/// Whether this build may try WebGPU before settling for WebGL2.
///
///     flutter build web --dart-define=FLUTTER3D_WEBGPU=false   # WebGL2 only
///
/// **On by default since 1.0.0** (first in 1.0.0-rc.1), when WebGPU's golden
/// set held every scene the other three hold (nothing left in
/// `cross_backend_test.dart`'s `_provisional`) — decision 18's condition for a backend a build reaches
/// without asking. Where a browser hands out no adapter, the registry's
/// fallback opens WebGL2, as it always did for a build that asked.
///
/// **The define stays, and it is a decision about bundle size rather than
/// about WebGPU.** The probe cannot be a compile-time choice the way
/// web-or-native is:
/// whether a browser hands out a WebGPU adapter depends on the browser, the
/// driver and the machine's blocklist, none of which anything at compile time
/// can see — so finding out means trying, and trying means the WebGPU device is
/// reachable code. A define is what keeps that from being every game's problem:
/// `bool.fromEnvironment` folds to a constant, the branch below folds with it,
/// and a build that did not ask carries one backend rather than two. Turn it on
/// and the build carries both, plus one adapter request before the first frame.
///
/// **376,649 bytes**, measured rather than assumed, and measured again on the
/// day this sentence was last edited: `flutter build web --release` on
/// `apps/flutter3d_demo_strategy` writes a 2,529,865-byte `main.dart.js` with
/// this off and a 2,906,514-byte one with it on — 14.9% more script, and 368 KiB
/// on the whole of `build/web`. That is the WebGPU device, its encoder, its
/// pipeline cache and its WGSL arriving in a bundle that will never open them.
/// So the flag is the price tag, and a game that would rather not pay it —
/// a small one, served where WebGL2 is all its players have — turns it off;
/// the same shape as the resolution and the shadow budget this package
/// already refuses to decide. The figure is re-measured rather than
/// carried forward, because both halves grow: the reading before this one was
/// 372,686 bytes over a tree eleven thousand bytes smaller.
///
/// It was off until the pictures were in: a default that moved every
/// browser build onto a backend whose references were still being recorded
/// would have changed what three shipped games look like with nothing to
/// say whether it changed them for the worse.
///
/// The constant itself is `webGpuInThisBuild`, shared with every other web
/// file that calls into `flutter3d_webgpu`, so each of them folds away with
/// this one.
const bool _tryWebGpu = webGpuInThisBuild;

/// Whether a frame drawn without compute computes on the CPU here: the
/// `FLUTTER3D_CPU_COMPUTE` define, on unless a build passes
/// `--dart-define=FLUTTER3D_CPU_COMPUTE=false` — since 1.0.0-rc.4.
///
/// **WebGL2 has no compute shaders**, and a browser has no wgpu sidecar, so
/// before rc.4 every compute step of a WebGL2 frame was unsupported, and a
/// `bitExact` step on WebGPU whose kernels divide had nowhere to run. With
/// this the software rasteriser's CPU executor stands behind both: the
/// kernels translated to Dart, the same bytes the conformance kernels give
/// on every other placement.
///
/// **A define for the same reason as [_tryWebGpu]**: the executor is the
/// software rasteriser, reachable code a build ships. A game that runs no
/// compute, or only on WebGPU, turns it off and does not carry it. Its
/// size in `main.dart.js` is not measured yet.
const bool _cpuComputeInThisBuild = bool.fromEnvironment(
  'FLUTTER3D_CPU_COMPUTE',
  defaultValue: true,
);

/// A registry holding this platform's backends: WebGL2 as the fallback and,
/// unless `FLUTTER3D_WEBGPU=false`, WebGPU preferred, each with its
/// presenter. A new registry each call, which an engine owns; see the native
/// half's doc.
///
/// **Compute beside them**: WebGPU's own, and the CPU executor
/// ([_cpuComputeInThisBuild]) for a frame drawn on WebGL2 and for work
/// WebGPU cannot run exactly — since 1.0.0-rc.4. No sidecar: wgpu-native
/// is native code.
DeviceRegistry<FramePresenter> platformDevices() {
  final registry = DeviceRegistry<FramePresenter>();
  registerWebGlBackend(registry);
  // The software rasteriser is never opened here, but a page may hand a view
  // one it made itself (a test, a replay, a fallback of its own), and its
  // frame is pixels a `dart:ui` image shows in a browser as anywhere else.
  // Without this the view threw "no presenter added for CpuDevice" there.
  registry.addPresenter<CpuDevice>(
    (
      GraphicsDevice device,
      TextureHandle frame, {
      BoxFit fit = BoxFit.fill,
      FilterQuality quality = FilterQuality.none,
    }) => CpuFrame(
      texture: frame.backend as CpuTexture,
      fit: fit,
      quality: quality,
    ),
  );
  if (_cpuComputeInThisBuild) {
    // Only the compute device: the software rasteriser never draws a
    // browser frame, WebGL2 is the fallback (`registerCpuBackend` would
    // make the rasteriser the fallback instead).
    registry.addComputeDevice(
      ComputePlacement.cpu,
      'the software rasteriser',
      (DeviceRequest _) async => cpuComputeDevice(),
    );
  }
  if (_tryWebGpu) {
    registry
      ..addBackend(
        BackendId.webgpu,
        (DeviceRequest request) => WebGpuDevice.open(
          width: request.width,
          height: request.height,
          request: request,
        ),
      )
      ..addPresenter<WebGpuDevice>(
        (
          GraphicsDevice device,
          TextureHandle frame, {
          BoxFit fit = BoxFit.fill,
          FilterQuality quality = FilterQuality.none,
        }) => WebGpuFramePresenter(
          device: device.presented as WebGpuDevice,
          frame: frame,
          fit: fit,
          quality: quality,
        ),
      );
  }
  return registry;
}

/// A registry for a headset's frame: [platformDevices] itself in the
/// browser, where WebXR draws through WebGL2 and WebGL2 has multiview with
/// `OVR_multiview2`. The native half's doc says what it adds there.
DeviceRegistry<FramePresenter> xrDevices() => platformDevices();

/// The registry each device [openDevice] opened came from, so [presentFrame]
/// finds its presenter without being handed the registry again.
final Expando<DeviceRegistry> _openedFrom = Expando<DeviceRegistry>(
  'the registry a device was opened from',
);

/// This platform's presenters, for [presentFrame] asked about a device that
/// [openDevice] did not open and handed no registry. Nothing outside this
/// file can add to it: a backend or presenter of one's own goes into a
/// registry the caller owns, from [platformDevices], and is passed.
DeviceRegistry<FramePresenter> get _platformPresenters =>
    _presenters ??= platformDevices();
DeviceRegistry<FramePresenter>? _presenters;

/// Opens the backend, or throws with something worth putting on screen.
///
/// **Sugar, and nothing else**: `(registry ?? platformDevices()).open(width:,
/// height:)`, printing each backend that refused before the next is tried,
/// with the device remembering its registry. When none opens it prints
/// every candidate with why it was rejected (`DeviceReport.describe`)
/// before the refusal is rethrown. Every backend opens in that one
/// shape since 1.0 — asynchronous, given the size — so this adds no way of
/// opening of its own.
///
/// With no [registry], this platform's backends ([platformDevices], made for
/// the call); hand one over to try a backend of your own first — a test's
/// fake, say. The device remembers the registry it came from, so
/// [presentFrame] finds its presenter there.
Future<GraphicsDevice> openDevice({
  required int width,
  required int height,
  DeviceRegistry? registry,
}) async {
  final from = registry ?? platformDevices();
  final GraphicsDevice device;
  try {
    device = await from.open(
      width: width,
      height: height,
      onIssue: (issue) => debugPrint('flutter3d_app: $issue'),
    );
  } on DeviceUnavailableException catch (error) {
    reportDeviceUnavailable(error);
    rethrow;
  }
  _openedFrom[device] = from;
  reportBackendChoice(device);
  return device;
}

/// The widget that shows [frame], for whichever [device] this build's
/// [openDevice] actually returned — or for any other [GraphicsDevice] a
/// caller registered with `registerDevicePresenter`, web backend or not.
///
/// A registry lookup rather than a `switch` on a sealed type — see
/// `backend_native.dart`'s twin for why.
Widget presentFrame(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
  DeviceRegistry? registry,
}) {
  final from = registry ?? _openedFrom[device] ?? _platformPresenters;
  return switch (from.presenterFor(device)) {
    final FramePresenter present => present(
      device,
      frame,
      fit: fit,
      quality: quality,
    ),
    null => throw ArgumentError(
      'presentFrame: no presenter added for ${device.runtimeType} — call '
      'registry.addPresenter<${device.runtimeType}>(...) on the registry the '
      'device came from, before presenting a frame from this backend',
    ),
    final Object other => throw ArgumentError(
      'presentFrame: the presenter added for ${device.runtimeType} is a '
      '${other.runtimeType}, not a FramePresenter — make the registry a '
      'DeviceRegistry<FramePresenter> (platformDevices() is one), so a '
      'presenter of another type is refused where it is added',
    ),
  };
}

/// The API under [device]: null in the browser, which does not tell a page
/// what its WebGL or WebGPU runs on. `backend_native.dart`'s twin says
/// where it can.
String? nativeApiOf(GraphicsDevice device) => null;
