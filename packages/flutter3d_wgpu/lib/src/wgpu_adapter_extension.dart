/// What a wgpu device offers beyond the HAL, reached through any wrapper
/// with `device.extension<WgpuAdapterExtension>()` — since 1.0.0-rc.3.
///
/// **No `dart:ffi` here**, so the barrel exports it to the browser too,
/// where no device lists it and every lookup answers null.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:meta/meta.dart';

import 'wgpu_adapter.dart';
import 'wgpu_compositor_target.dart';
import 'wgpu_surface.dart';

/// The adapter a wgpu device opened on, and the native texture under one of
/// its textures: listed by both halves of the package, the drawing device
/// ([draws] true) and the compute sidecar ([draws] false).
///
/// **Made by the package only.** A final class whose constructor is
/// `@internal`: the two devices that list it live in libraries of their
/// own, and nothing outside has an adapter to report.
final class WgpuAdapterExtension extends DeviceExtension {
  /// For the package's two devices: the adapter's reader and the native
  /// texture's, and for the drawing device how a window's surface and a
  /// compositor's target are made.
  @internal
  const WgpuAdapterExtension(
    this._adapter,
    this._metalTextureOf, {
    required this.draws,
    WgpuSurface Function(
      WgpuWindowHandle window, {
      required int width,
      required int height,
      required bool usesVsync,
    })?
    surfaceOf,
    WgpuCompositorTarget Function()? compositorTargetOf,
    // A named parameter may not be private, so these cannot be
    // initializing formals.
    // ignore: prefer_initializing_formals
  }) : _surfaceOf = surfaceOf,
       // ignore: prefer_initializing_formals
       _compositorTargetOf = compositorTargetOf;

  /// Whether the device draws (the wgpu drawing backend) rather than only
  /// computing (the sidecar). Both answer `BackendId.wgpu`; this is what
  /// tells them apart.
  final bool draws;

  final WgpuAdapterInfo Function() _adapter;
  final NativeHandle? Function(TextureHandle texture) _metalTextureOf;
  final WgpuSurface Function(
    WgpuWindowHandle window, {
    required int width,
    required int height,
    required bool usesVsync,
  })?
  _surfaceOf;
  final WgpuCompositorTarget Function()? _compositorTargetOf;

  /// `wgpu.device` for the drawing device, `wgpu.sidecar` for the sidecar.
  @override
  String get name => draws ? 'wgpu.device' : 'wgpu.sidecar';

  /// The adapter: its name, the backend it was opened on, and whether it is
  /// a software one.
  WgpuAdapterInfo get adapter => _adapter();

  /// [texture]'s `id<MTLTexture>` as a [NativeHandle] where the adapter is
  /// Metal; null elsewhere, and for a texture of another device.
  NativeHandle? metalTextureOf(TextureHandle texture) =>
      _metalTextureOf(texture);

  /// A surface over [window], configured to [width] by [height] pixels,
  /// that the device's frames are presented to — since 1.0.0-rc.4.
  ///
  /// Throws [DeviceUnavailableException] saying why for the sidecar, which
  /// draws nothing, and where wgpu cannot make a surface for [window]: a
  /// handle of another platform's windowing system, or a null one.
  WgpuSurface createSurface(
    WgpuWindowHandle window, {
    required int width,
    required int height,
    bool usesVsync = true,
  }) {
    final open = _surfaceOf;
    if (open == null) {
      throw const DeviceUnavailableException(
        'the wgpu sidecar computes and draws nothing: open the drawing '
        'device to show frames in a window',
        backend: 'the wgpu sidecar',
      );
    }
    return open(window, width: width, height: height, usesVsync: usesVsync);
  }

  /// A target that draws the device's frames into textures a compositor
  /// hands out — since 1.0.0-rc.4, experimental. See
  /// [WgpuCompositorTarget].
  ///
  /// Throws [DeviceUnavailableException] saying why for the sidecar, which
  /// draws nothing.
  WgpuCompositorTarget createCompositorTarget() {
    final open = _compositorTargetOf;
    if (open == null) {
      throw const DeviceUnavailableException(
        'the wgpu sidecar computes and draws nothing: open the drawing '
        'device to draw frames into a compositor\'s textures',
        backend: 'the wgpu sidecar',
      );
    }
    return open();
  }
}
