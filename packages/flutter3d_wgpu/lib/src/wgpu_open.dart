/// Opening wgpu-native, for the compute sidecar and the drawing device
/// alike: the library's ABI checked, the backend tried, the adapter's
/// report read — since 1.0.0-rc.3 a file of its own, which both devices
/// call.
///
/// **The platform's order is tried here, one backend at a time**, where the
/// C side used to try it in one call: the order is the same (Direct3D 12
/// then Vulkan on Windows, Metal on Apple platforms, Vulkan then OpenGL
/// elsewhere), and each backend that found no adapter is now kept as a
/// [BackendPassedOver], which the device publishes as an
/// [AdaptersPassedOver] and `BackendChoice` reads.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'wgpu_adapter.dart';
import 'wgpu_bindings.dart' as w;

/// How a refusal to open names the library.
const String wgpuLibraryName = 'the wgpu sidecar';

/// The C side's number for [preference]: `F3D_WGPU_POWER_NONE`, the API's
/// default, for [PowerPreference.none] and for null.
int wgpuPowerCode(PowerPreference? preference) => switch (preference) {
  PowerPreference.lowPower => w.wgpuPowerLow,
  PowerPreference.highPerformance => w.wgpuPowerHigh,
  _ => w.wgpuPowerNone,
};

/// The C side's number for [backend].
int wgpuBackendCode(WgpuBackend backend) => switch (backend) {
  WgpuBackend.dx12 => w.wgpuBackendDx12,
  WgpuBackend.vulkan => w.wgpuBackendVulkan,
  WgpuBackend.metal => w.wgpuBackendMetal,
  WgpuBackend.gl => w.wgpuBackendGl,
  _ => throw ArgumentError.value(
    backend,
    'backend',
    'the sidecar opens dx12, vulkan, metal or gl',
  ),
};

/// The backend the C side reports for [code].
WgpuBackend wgpuBackendOf(int code) => switch (code) {
  w.wgpuBackendDx12 => WgpuBackend.dx12,
  w.wgpuBackendVulkan => WgpuBackend.vulkan,
  w.wgpuBackendMetal => WgpuBackend.metal,
  w.wgpuBackendGl => WgpuBackend.gl,
  _ => WgpuBackend.other,
};

/// What is tried on this platform when no backend is asked for, in order.
List<WgpuBackend> wgpuPlatformOrder() => Platform.isWindows
    ? const <WgpuBackend>[WgpuBackend.dx12, WgpuBackend.vulkan]
    : Platform.isMacOS || Platform.isIOS
    ? const <WgpuBackend>[WgpuBackend.metal]
    : const <WgpuBackend>[WgpuBackend.vulkan, WgpuBackend.gl];

/// Opens wgpu-native on [backend], or on the platform's backends in order
/// when it is null, keeping each that found no adapter in [passedOver];
/// throws [DeviceUnavailableException] saying why when none opens: no
/// library in this build, a library of another ABI, or no adapter.
Pointer<w.F3dWgpu> openWgpuNative({
  WgpuBackend? backend,
  bool fallbackAdapter = false,
  DeviceRequest? request,
  List<BackendPassedOver>? passedOver,
  String name = wgpuLibraryName,
}) {
  final int abi;
  try {
    abi = w.f3d_wgpu_abi_version();
  } on ArgumentError catch (_, stack) {
    Error.throwWithStackTrace(
      DeviceUnavailableException(
        'there is no wgpu sidecar in this build: wgpu-native was not fetched '
        'for this target, so compute runs on the device or the CPU',
        backend: name,
      ),
      stack,
    );
  }
  if (abi != w.wgpuAbiVersion) {
    throw DeviceUnavailableException(
      'the sidecar library speaks ABI $abi and this build '
      '${w.wgpuAbiVersion}',
      backend: name,
    );
  }
  final order = backend == null ? wgpuPlatformOrder() : <WgpuBackend>[backend];
  final label = request?.label;
  final labelBytes = label == null
      ? nullptr
      : label.toNativeUtf8().cast<Uint8>();
  try {
    for (final candidate in order) {
      final gpu = w.f3d_wgpu_open_with(
        wgpuBackendCode(candidate),
        fallbackAdapter ? 1 : 0,
        wgpuPowerCode(request?.powerPreference),
        (request?.validation ?? false) ? 1 : 0,
        labelBytes,
      );
      if (gpu != nullptr) return gpu;
      passedOver?.add(
        BackendPassedOver(
          candidate.name,
          'wgpu-native found no ${fallbackAdapter ? 'software ' : ''}adapter '
          'on ${candidate.name}',
        ),
      );
    }
  } finally {
    if (labelBytes != nullptr) calloc.free(labelBytes);
  }
  throw DeviceUnavailableException(
    'wgpu-native found no '
    '${fallbackAdapter ? 'software ' : ''}adapter on '
    '${order.map((WgpuBackend b) => b.name).join(', then ')} on this machine',
    backend: name,
  );
}

/// The adapter [gpu] opened on, as it names itself, with its backend and
/// whether it is a software one.
WgpuAdapterInfo wgpuAdapterInfoOf(Pointer<w.F3dWgpu> gpu) {
  final out = calloc<Uint8>(1024);
  try {
    final n = w.f3d_wgpu_adapter_name(gpu, out, 1024);
    return WgpuAdapterInfo(
      name: utf8.decode(out.asTypedList(n < 1023 ? n : 1023)),
      backend: wgpuBackendOf(w.f3d_wgpu_adapter_backend(gpu)),
      isFallback: w.f3d_wgpu_adapter_is_fallback(gpu) != 0,
    );
  } finally {
    calloc.free(out);
  }
}
