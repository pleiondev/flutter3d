/// Opening the sidecar, and since 1.0.0-rc.3 the drawing device, natively.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/translate.dart';

import 'wgpu_adapter.dart';
import 'wgpu_device.dart';
import 'wgpu_draw_device.dart';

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

/// See `WgpuDrawing.open`.
Future<GraphicsDevice> openDrawing({
  required DeviceRequest request,
  required WebGpuSectionStages stages,
  WgpuBackend? backend,
  bool fallbackAdapter = false,
}) async => openWgpuDevice(
  request: request,
  stages: stages,
  backend: backend,
  fallbackAdapter: fallbackAdapter,
);
