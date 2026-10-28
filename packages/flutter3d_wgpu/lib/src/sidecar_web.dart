/// The sidecar in the browser: there is none, because WebGPU computes for
/// itself and `dart:ffi` is not there to reach wgpu-native.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'wgpu_adapter.dart';
import 'wgsl_stages.dart';

/// See `WgpuSidecar.open`: refused, saying why.
Future<GraphicsDevice> openSidecar({
  WgpuBackend? backend,
  bool fallbackAdapter = false,
  DeviceRequest? request,
}) async => throw const DeviceUnavailableException(
  'there is no wgpu sidecar in the browser: WebGPU computes on the '
  'device itself, and a frame without it places its compute on the CPU',
  backend: 'the wgpu sidecar',
);

/// See `WgpuSidecar.metalTextureOf`.
NativeHandle? sidecarMetalTexture(
  GraphicsDevice device,
  TextureHandle texture,
) => null;

/// See `WgpuSidecar.adapterName`.
String? sidecarAdapterName(GraphicsDevice device) => null;

/// See `WgpuSidecar.adapterInfo`.
WgpuAdapterInfo? sidecarAdapterInfo(GraphicsDevice device) => null;

/// See `WgpuDrawing.open`: refused, saying why.
Future<GraphicsDevice> openDrawing({
  required DeviceRequest request,
  required WgslStages stages,
  WgpuBackend? backend,
  bool fallbackAdapter = false,
}) async => throw const DeviceUnavailableException(
  'there is no wgpu device in the browser: the browser draws through its '
  'own WebGPU or WebGL2',
  backend: 'wgpu',
);

/// See `WgpuDrawing.adapterInfo`.
WgpuAdapterInfo? drawingAdapterInfo(GraphicsDevice device) => null;

/// See `WgpuDrawing.stagesOf`.
WgslStages? drawingStages(GraphicsDevice device) => null;
