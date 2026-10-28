/// What one backend offers beyond the HAL, reached by type —
/// `GraphicsDevice.extension<T>()`, since 1.0.0-rc.3.
///
/// **Why a door and not a cast.** The HAL is what every backend has. Some
/// have more: the wgpu sidecar's adapter report and the `MTLTexture` under
/// a texture, WebGPU's raw `GPUDevice`, Impeller's own context. Before this
/// a caller reached them by `device is WgpuComputeDevice`, which stops
/// working the moment the device is wrapped (a `MaskedDevice`, a recorder,
/// a `ValidatingDevice`) and ties the caller to the backend's concrete
/// class. An extension is a small interface the backend publishes; a
/// wrapper hands its inner device's extensions on, so `flutter3d_wgpu`'s
/// `device.extension<WgpuAdapterExtension>()` answers through any number of
/// them, and a wrapper may add its own (`ValidatingDevice` lists
/// `DeclaredUseChecks`).
///
/// **Outside the contract on purpose.** What an extension does is its
/// backend's to define and to version; a caller that uses one has a path
/// for the device that answers null, as for a missing feature.
library;

import 'package:meta/meta.dart';

/// One thing a backend offers beyond the HAL; see the library comment.
///
/// A backend extends it once per facility and lists the instances in
/// `GraphicsDevice.extensions`. It is an `abstract base` class, so a
/// backend outside this package extends it and cannot `implements` it.
@immutable
abstract base class DeviceExtension {
  /// Const, so a backend can list its extensions as constants.
  const DeviceExtension();

  /// The stable name a report writes: who publishes it, a dot, and the
  /// facility — `<backend id>.<facility>` for an engine backend
  /// (`wgpu.device`, `wgpu.sidecar`), `<package>.<facility>` for a backend
  /// outside the engine (`my_vulkan.queues`). The prefix `hardware.` is the
  /// HAL's own, for what it publishes itself or through a wrapper
  /// (`hardware.adaptersPassedOver`, `hardware.declaredUse`); no backend
  /// takes it.
  String get name;

  @override
  String toString() => 'DeviceExtension($name)';
}
