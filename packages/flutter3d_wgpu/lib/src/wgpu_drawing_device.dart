/// The type the wgpu drawing device is, for a caller that matches on it —
/// since 1.0.0-rc.3.
///
/// **No `dart:ffi` here**, so the barrel exports it to the browser too: a
/// presenter is added for a device type (`DeviceRegistry.addPresenter<T>`),
/// and an application that registers one for the wgpu device names this
/// type whatever platform it compiles for. Only the native device extends
/// it.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'wgpu_adapter.dart';

/// The wgpu device that draws, as a type; see the library comment.
abstract base class WgpuDrawingDevice extends GraphicsDevice {
  /// For the native device, which is the one implementation.
  WgpuDrawingDevice();

  /// The adapter wgpu opened, as it names itself, with its backend.
  WgpuAdapterInfo get adapterInfo;

  /// The size the device was opened at: its `DeviceRequest`'s size.
  int get width;

  /// See [width].
  int get height;
}
