/// Opening the sidecar, and since 1.0.0-rc.3 the drawing device, natively.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'wgpu_adapter.dart';
import 'wgpu_device.dart';
import 'wgpu_draw_device.dart';
import 'wgsl_stages.dart';

/// See `WgpuSidecar.open`.
Future<GraphicsDevice> openSidecar({
  WgpuBackend? backend,
  bool fallbackAdapter = false,
  DeviceRequest? request,
}) async => openWgpuComputeDevice(
  backend: backend,
  fallbackAdapter: fallbackAdapter,
  request: request,
);

/// See `WgpuSidecar.metalTextureOf`.
NativeHandle? sidecarMetalTexture(
  GraphicsDevice device,
  TextureHandle texture,
) => device is WgpuComputeDevice ? device.metalTextureOf(texture) : null;

/// See `WgpuSidecar.adapterName`.
String? sidecarAdapterName(GraphicsDevice device) =>
    device is WgpuComputeDevice ? device.adapterName : null;

/// See `WgpuSidecar.adapterInfo`.
WgpuAdapterInfo? sidecarAdapterInfo(GraphicsDevice device) =>
    device is WgpuComputeDevice ? device.adapterInfo : null;

/// See `WgpuDrawing.open`.
Future<GraphicsDevice> openDrawing({
  required DeviceRequest request,
  required WgslStages stages,
  WgpuBackend? backend,
  bool fallbackAdapter = false,
}) async => openWgpuDevice(
  request: request,
  stages: stages,
  backend: backend,
  fallbackAdapter: fallbackAdapter,
);

/// See `WgpuDrawing.adapterInfo`.
WgpuAdapterInfo? drawingAdapterInfo(GraphicsDevice device) =>
    device.extension<WgpuDeviceExtension>()?.adapter;

/// See `WgpuDrawing.stagesOf`.
WgslStages? drawingStages(GraphicsDevice device) =>
    device.extension<WgpuDeviceExtension>()?.stages;
