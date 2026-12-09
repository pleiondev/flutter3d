/// The compute sidecar: a compute-only `GraphicsDevice` over wgpu-native,
/// reached through `dart:ffi` — the [ComputePlacement.sidecar] a frame places
/// its compute steps on when the device that draws it has no compute
/// (Impeller until flutter_gpu has it, WebGL2).
///
/// **The same kernels, the same bytes.** The sidecar loads a bundle's kernel
/// section as WebGPU does, through `flutter3d_shaders`' WGSL, and the
/// conformance kernels give the CPU's bytes on it. What it computes reaches
/// the drawing device through `SharedBuffer` and `SharedTexture`: by a copy
/// through host memory today, since flutter_gpu cannot import a native
/// texture; [WgpuSidecar.metalTextureOf] is the sidecar's half of the copy
/// that will not be needed.
///
/// **Native only.** wgpu-native is linked in by this package's build hook,
/// the one pinned release in `tool/hook/wgpu_native.dart`. In the browser,
/// and in a build where wgpu-native could not be fetched,
/// [WgpuSidecar.open] refuses with the reason, and the frame places its
/// compute on the CPU.
///
/// **And a device that draws, since 1.0.0-rc.3.** [WgpuDrawing.open] opens
/// wgpu-native as a whole drawing device — Direct3D 12, Vulkan or Metal —
/// over the engine's stages in WGSL ([WebGpuSectionStages], the document a bundle's
/// `webgpu` section is), passing the contract suite as the other backends
/// do. Its frame is shown by copy; [registerWgpuDrawingBackend] adds it to
/// a registry, which is how a Linux build draws on its GPU.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Registration;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/translate.dart' show WebGpuSectionStages;

import 'src/sidecar_native.dart'
    if (dart.library.js_interop) 'src/sidecar_web.dart';
import 'src/wgpu_adapter.dart';
import 'src/wgpu_adapter_extension.dart';
import 'src/wgpu_compositor_target.dart';
import 'src/wgpu_surface.dart';

export 'src/wgpu_adapter.dart';

/// What a wgpu device offers beyond the HAL, through any wrapper.
export 'src/wgpu_adapter_extension.dart';

/// A compositor's textures the drawing device draws its frames into.
export 'src/wgpu_compositor_target.dart';

/// A window's native handle, and the surface the drawing device shows its
/// frames in.
export 'src/wgpu_surface.dart';

/// How a multiview pass with view transforms places each view: the vertex
/// stage wrapped, public for the test that holds every engine stage to it.
export 'src/wgsl_multiview.dart';

/// Opening the sidecar, and what only it can answer.
abstract final class WgpuSidecar {
  /// The sidecar on the best adapter of [backend]: a device with
  /// `DeviceFeature.compute` that draws nothing.
  ///
  /// **The backend is the sidecar's decision, never wgpu's guess.** Left
  /// null it is the platform's own, tried in order and each alone:
  /// Direct3D 12 then Vulkan on Windows, Metal on Apple platforms, Vulkan
  /// then OpenGL elsewhere; [adapterInfo] says which one answered.
  /// [fallbackAdapter] asks for the software adapter instead, WARP on
  /// Direct3D 12, which is how CI computes on a runner with no GPU.
  ///
  /// Throws [DeviceUnavailableException] saying why where there is none:
  /// the browser, a build without wgpu-native, no adapter on what was
  /// asked. Throws an [ArgumentError] for [WgpuBackend.other].
  ///
  /// [request] reaches wgpu-native: its power preference picks the adapter
  /// (the API's default for none and for no request; before 1.0.0-rc.2 the
  /// discrete GPU was asked for whatever was wanted), `validation` switches
  /// on the API's validation layer, and `label` names the device.
  static Future<GraphicsDevice> open({
    WgpuBackend? backend,
    bool fallbackAdapter = false,
    DeviceRequest? request,
  }) => openSidecar(
    backend: backend,
    fallbackAdapter: fallbackAdapter,
    request: request,
  );

  /// The `MTLTexture` behind [texture], a texture the sidecar [device] made,
  /// as a [NativeHandle] another Metal device could import; null off Metal
  /// and for any other device.
  ///
  /// Not `GraphicsDevice.exportTexture`: the sidecar cannot import one back,
  /// so it does not report `DeviceFeature.sharedTextures`, and a
  /// `SharedTexture` between it and Impeller copies.
  static NativeHandle? metalTextureOf(
    GraphicsDevice device,
    TextureHandle texture,
  ) => _sidecar(device)?.metalTextureOf(texture);

  /// The adapter wgpu-native chose for [device], or null for a device that
  /// is not the sidecar.
  static String? adapterName(GraphicsDevice device) =>
      _sidecar(device)?.adapter.name;

  /// The adapter the sidecar [device] opened, with the backend it runs on
  /// and whether it is a software one; null for a device that is not the
  /// sidecar.
  static WgpuAdapterInfo? adapterInfo(GraphicsDevice device) =>
      _sidecar(device)?.adapter;

  /// [device]'s [WgpuAdapterExtension] when it is the sidecar, through any
  /// wrapper (`MaskedDevice`, `ValidatingDevice`, a recorder).
  static WgpuAdapterExtension? _sidecar(GraphicsDevice device) =>
      switch (device.extension<WgpuAdapterExtension>()) {
        final WgpuAdapterExtension found when !found.draws => found,
        _ => null,
      };
}

/// Opening the wgpu device that draws, and what only it can answer — since
/// 1.0.0-rc.3.
abstract final class WgpuDrawing {
  /// A drawing device on the best adapter of [backend] (the platform's own,
  /// in order, when null), whose library is [stages]: the engine's WGSL,
  /// which `flutter3d_webgpu`'s `engine_shaders.dart` holds for the browser
  /// and which wgpu-native compiles as it is. [request] is the one source
  /// of its size (`width` and `height` are the size it starts at) and of
  /// its power preference, validation and label.
  ///
  /// Throws [DeviceUnavailableException] saying why where there is none:
  /// the browser, a build without wgpu-native, no adapter.
  static Future<GraphicsDevice> open({
    required DeviceRequest request,
    required WebGpuSectionStages stages,
    WgpuBackend? backend,
    bool fallbackAdapter = false,
  }) => openDrawing(
    request: request,
    stages: stages,
    backend: backend,
    fallbackAdapter: fallbackAdapter,
  );

  /// The adapter [device] opened on, or null for a device that is not the
  /// wgpu drawing device; answered through any wrapper.
  static WgpuAdapterInfo? adapterInfo(GraphicsDevice device) =>
      switch (device.extension<WgpuAdapterExtension>()) {
        final WgpuAdapterExtension found when found.draws => found.adapter,
        _ => null,
      };

  /// Whether [device] is the wgpu drawing device, or a wrapper of it: what
  /// a presenter for its frames is added for
  /// (`DeviceRegistry.addPresenterWhere`).
  static bool draws(GraphicsDevice device) =>
      device.extension<WgpuAdapterExtension>()?.draws ?? false;

  /// A surface over [window] that [device]'s frames are shown in,
  /// configured to [width] by [height] pixels — since 1.0.0-rc.4: how a
  /// program with a window of its own, and no Flutter, shows what the
  /// device drew. Answered through any wrapper.
  ///
  /// Throws [DeviceUnavailableException] saying why for a device that is
  /// not the wgpu drawing device, and where wgpu makes no surface for
  /// [window].
  static WgpuSurface createSurface(
    GraphicsDevice device,
    WgpuWindowHandle window, {
    required int width,
    required int height,
    bool usesVsync = true,
  }) {
    final extension = device.extension<WgpuAdapterExtension>();
    if (extension == null) {
      throw DeviceUnavailableException(
        '${device.backendName} is not the wgpu drawing device, and only '
        'that one shows frames in a window of its own',
        backend: device.backendName,
      );
    }
    return extension.createSurface(
      window,
      width: width,
      height: height,
      usesVsync: usesVsync,
    );
  }

  /// A target that draws [device]'s frames into the textures a compositor
  /// hands out each frame — since 1.0.0-rc.4, experimental: how an
  /// immersive space on visionOS, which has no window and no surface,
  /// shows what the device drew. See [WgpuCompositorTarget]. Answered
  /// through any wrapper.
  ///
  /// Throws [DeviceUnavailableException] saying why for a device that is
  /// not the wgpu drawing device.
  static WgpuCompositorTarget createCompositorTarget(GraphicsDevice device) {
    final extension = device.extension<WgpuAdapterExtension>();
    if (extension == null) {
      throw DeviceUnavailableException(
        '${device.backendName} is not the wgpu drawing device, and only '
        'that one draws into a compositor\'s textures',
        backend: device.backendName,
      );
    }
    return extension.createCompositorTarget();
  }
}

/// Adds the wgpu drawing device to [registry] under [BackendId.wgpu],
/// opened over [stages] at the size each request asks — preferred, or the
/// fallback when [asFallback]. The registration takes it out again.
///
/// [stages] is called the first time the backend is tried, so a registry
/// that never reaches it never builds the table.
///
/// With [requireMultiview], a device without `DeviceFeature.multiview` —
/// a build over the released wgpu-native, or an adapter that cannot draw
/// two views at once — is closed again and refused, so the registry tries
/// the next backend: how a headset's frame is drawn on wgpu where wgpu can
/// draw both eyes in one pass, and on the platform's own device elsewhere.
Registration registerWgpuDrawingBackend(
  DeviceRegistry registry, {
  required WebGpuSectionStages Function() stages,
  WgpuBackend? backend,
  bool asFallback = false,
  bool requireMultiview = false,
}) => registry.addBackend(BackendId.wgpu, (DeviceRequest request) async {
  final device = await WgpuDrawing.open(
    request: request,
    stages: stages(),
    backend: backend,
  );
  if (requireMultiview && !device.features.has(DeviceFeature.multiview)) {
    device.dispose();
    throw const DeviceUnavailableException(
      'the wgpu device has no multiview here: this build links the '
      'released wgpu-native (the `multiview` user define of '
      'flutter3d_wgpu builds one that can), or the adapter draws one view '
      'a pass',
      backend: 'wgpu',
    );
  }
  return device;
}, asFallback: asFallback);

/// Adds the sidecar to [registry] as [ComputePlacement.sidecar]: a frame
/// drawn on a device without compute places its compute steps there before
/// the CPU. The registration takes it out again.
Registration registerWgpuSidecar(DeviceRegistry registry) =>
    registry.addComputeDevice(
      ComputePlacement.sidecar,
      'the wgpu sidecar',
      (DeviceRequest request) => WgpuSidecar.open(request: request),
    );
