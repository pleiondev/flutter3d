/// The desktop and mobile backend: `flutter_gpu`, through Impeller — with a
/// software rasteriser to fall back to if Impeller will not start.
///
/// **Neither backend is named here.** Each adds itself to a
/// `flutter3d_hardware` device registry — see
/// `flutter3d_impeller/src/gpu_backend_registration.dart` and
/// `flutter3d_cpu/src/cpu_backend_registration.dart` — and this file only
/// makes sure both have, then asks the registry to open one. A third,
/// native backend registers itself the same way, from its own package;
/// nothing here would have to change for it to be tried.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/widgets.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/flutter3d_impeller.dart';
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart'
    show
        WgpuBackend,
        WgpuDrawing,
        registerWgpuDrawingBackend,
        registerWgpuSidecar;

import 'backend_report.dart';
import 'cpu_frame_presenter.dart';
import 'materials/material_language_stage.dart';
import 'surface/scene_surface.dart';
import 'wgpu_engine_stages.dart';
import 'wgpu_frame_presenter.dart';

/// Whether this build's frames are best drawn at a size the application
/// fixes.
///
/// False here: Impeller allocates its frame targets at whatever size the widget
/// was laid out at, so the picture is native resolution on any window, and a
/// game has the fill rate to keep it so.
///
/// A caller reads this rather than asking which backend it got, which is the
/// difference between branching on a property and branching on a name. It is
/// also, deliberately, a compile-time constant — `kShadowCascades`-style
/// declarations in a game's own `backend.dart` depend on being able to fold it
/// at compile time. The software fallback [openDevice] can reach for is a
/// runtime decision and cannot update this: a fallback frame is drawn at a
/// fixed size too, and that is a known limit of [fixedResolution] being a
/// constant, not something this file resolves.
const bool fixedResolution = false;

/// Whether a device shows in one widget only: false here, where a frame is
/// an image any number of widgets show.
const bool presentsInOneWidget = false;

/// Whether [platformDevices] offers the wgpu drawing device: on Linux and
/// Windows, where Flutter GPU is off or young — since 1.0.0-rc.3.
bool get wgpuDrawsHere => Platform.isLinux || Platform.isWindows;

/// Whether [platformDevicesOn] adds the wgpu compute sidecar on [platform]:
/// on the desktops, where wgpu-native is linked in, so a frame drawn on a
/// device without compute (Impeller on a Flutter stable, which has no
/// compute pass) runs its kernels on the GPU beside it before the CPU —
/// since 1.0.0-rc.4. Not on Android and iOS: no wgpu-native is fetched for
/// them, and there a frame drawn without compute computes on the CPU
/// executor, the kernels translated to Dart (SUPPORT.md, "Where compute
/// runs").
bool wgpuComputesOn(TargetPlatform platform) => switch (platform) {
  TargetPlatform.macOS ||
  TargetPlatform.windows ||
  TargetPlatform.linux => true,
  _ => false,
};

/// The platform [platformDevices] picks the order for: the one this process
/// runs on, read from `dart:io` so a test's
/// `debugDefaultTargetPlatformOverride` does not move a real backend.
///
/// **Every platform from `dart:io`, since 1.0.0-rc.4**, where macOS was
/// `defaultTargetPlatform`: under `flutter test` that answers Android on a
/// Mac, and the Mac's registry then had no wgpu sidecar.
TargetPlatform get _hostPlatform => Platform.isWindows
    ? TargetPlatform.windows
    : Platform.isLinux
    ? TargetPlatform.linux
    : Platform.isMacOS
    ? TargetPlatform.macOS
    : Platform.isIOS
    ? TargetPlatform.iOS
    : Platform.isAndroid
    ? TargetPlatform.android
    : defaultTargetPlatform;

/// A registry holding this platform's backends, each with its presenter:
/// Impeller, preferred, and the software rasteriser as the fallback; on
/// Linux the wgpu drawing device between them, and on Windows wgpu first,
/// then Impeller, then the software rasteriser (since 1.0.0-rc.4).
///
/// **Compute beside them**: the drawing device's own where it has compute,
/// then the wgpu sidecar on the desktops ([wgpuComputesOn]), then the
/// software rasteriser's CPU executor, which [registerCpuBackend] adds
/// (since 1.0.0-rc.4; the sidecar was the application's to add before).
///
/// **A new registry each call**, which an engine owns — a `Flutter3dView`
/// makes one, two engines in one isolate make two — so nothing one adds is
/// another's (API review A.4). [openDevice] without a registry makes one for
/// the call; there is no registry for the whole process to add to, since
/// 1.0 (`defaultDevices` was one). A test that wants a fake in front of the
/// real backends adds it to a registry of its own and hands that over.
DeviceRegistry<FramePresenter> platformDevices() =>
    platformDevicesOn(_hostPlatform);

/// [platformDevices] as [platform] would order it, for a test that checks
/// the Windows and Linux orders on a machine that is neither. Registering
/// opens nothing, so the registry is real; opening the wgpu device from it
/// still needs wgpu-native.
@visibleForTesting
DeviceRegistry<FramePresenter> platformDevicesOn(TargetPlatform platform) {
  final registry = DeviceRegistry<FramePresenter>();
  // Since 1.0.0-rc.3, on the desktops where Flutter GPU is off or young:
  // wgpu-native on Vulkan (Linux) or Direct3D 12 (Windows), its frame shown
  // by copy. The last backend added is tried first. On Linux it is added
  // before Impeller, so Impeller is tried before it; on Windows, since
  // 1.0.0-rc.4, after Impeller, so it is tried first: wgpu is the path the
  // engine stands behind there (SUPPORT.md, "Windows").
  void addWgpu() {
    registerWgpuDrawingBackend(registry, stages: () => wgpuEngineStages);
    // Told by its extension: the device's class is the package's own.
    registry.addPresenterWhere(
      WgpuDrawing.draws,
      (
        GraphicsDevice device,
        TextureHandle frame, {
        BoxFit fit = BoxFit.fill,
        FilterQuality quality = FilterQuality.none,
      }) => WgpuFrame(device: device, frame: frame, fit: fit, quality: quality),
    );
  }

  if (platform == TargetPlatform.linux) addWgpu();
  registerGpuBackend(registry);
  if (platform == TargetPlatform.windows) addWgpu();
  // `P8`: a bundle built from a `.f3dmat` draws here with no Dart of its own.
  // Its CPU executor computes for a frame whose device and sidecar do not.
  registerCpuBackend(registry, materialCompiler: materialLanguageCompiler);
  // Since 1.0.0-rc.4: Impeller on a Flutter stable has no compute pass, so
  // without this every kernel of a desktop frame drawn there ran on the CPU.
  // Opened the first time a frame asks for compute, and left out, with the
  // reason in `BackendChoice.computePassedOver`, where wgpu will not start.
  if (wgpuComputesOn(platform)) registerWgpuSidecar(registry);
  // The one presenter this file adds directly: `CpuFrame` moved here from
  // `flutter3d_cpu` once that package went flat (mcp-02n), so nowhere else
  // can build it.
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
  return registry;
}

/// A registry for a headset's frame — since 1.0.0-rc.3: [platformDevices]
/// with the wgpu drawing device tried first wherever it draws two views in
/// one multiview pass, as an OpenXR session's two eyes want.
///
/// **Where multiview is, not where wgpu is.** Impeller has no multiview
/// (flutter_gpu has no 2D array texture, no layered render target and no
/// view index in its stages), and the released wgpu-native cannot be told
/// the views a pass draws; an application built with the `multiview` user
/// define of `flutter3d_wgpu` links one that can. There, on Vulkan (Quest,
/// Android XR, Linux), Direct3D 12 or Metal, this opens wgpu and the frame
/// draws both eyes in one scene pass under `RenderSettings.multiview`;
/// everywhere else the wgpu device is refused with the reason, and the
/// platform's own backends open as [platformDevices] would. Either way the
/// frame reaches the runtime's swapchain as it always does, by copy
/// (`OpenXrSwapchain`). Hand it to `Flutter3dView` as its `devices`.
DeviceRegistry<FramePresenter> xrDevices() {
  final registry = platformDevices();
  registerWgpuDrawingBackend(
    registry,
    stages: () => wgpuEngineStages,
    requireMultiview: true,
  );
  if (!wgpuDrawsHere) {
    registry.addPresenterWhere(
      WgpuDrawing.draws,
      (
        GraphicsDevice device,
        TextureHandle frame, {
        BoxFit fit = BoxFit.fill,
        FilterQuality quality = FilterQuality.none,
      }) => WgpuFrame(device: device, frame: frame, fit: fit, quality: quality),
    );
  }
  return registry;
}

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
/// [width] and [height] are not held by Impeller, which sizes itself per
/// frame; the software rasteriser it falls back to draws at them.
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
/// caller added with `DeviceRegistry.addPresenter`, native backend or not.
///
/// A registry lookup rather than a `switch` on a sealed type, because
/// `GraphicsDevice` cannot be sealed: its implementations live in separate
/// packages, and Dart requires every subtype of a sealed type in the same
/// library. See `flutter3d_hardware/src/device_registry.dart` for why the
/// registry itself lives there rather than here.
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

/// The API under [device], by the lower-case names a plugin manifest's
/// `nativeApis` uses, or null where the backend does not say.
///
/// Only the wgpu drawing device says: its adapter names the API it opened
/// on. Impeller does not tell which of Metal, Vulkan or OpenGL ES it chose,
/// and the software rasteriser runs on none of them.
String? nativeApiOf(GraphicsDevice device) =>
    switch (WgpuDrawing.adapterInfo(device)?.backend) {
      WgpuBackend.dx12 => 'dx12',
      WgpuBackend.vulkan => 'vulkan',
      WgpuBackend.metal => 'metal',
      WgpuBackend.gl => 'gles',
      _ => null,
    };
