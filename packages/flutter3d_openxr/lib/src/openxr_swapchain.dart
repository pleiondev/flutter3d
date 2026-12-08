/// A runtime's images as textures of the device that draws: imported where
/// the device can, copied into through host memory where it cannot.
library;

import 'dart:typed_data';

import 'package:flutter3d_app/flutter3d_app.dart' show XrSwapchain;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'openxr_runtime.dart';

/// The name a [SharingException] gives the runtime's side.
const String openXrRuntimeSide = 'the OpenXR runtime';

/// The images of an OpenXR swapchain, as `XrDriver` draws into them.
///
/// **2K's two paths, chosen at the first [acquire].** Where the runtime
/// port hands out an image ([OpenXrRuntime.imageHandle]) of a
/// [NativeHandleKind] the device imports (`DeviceFeature.sharedTextures`),
/// each image is imported once and drawn into in place
/// ([SharingMode.zeroCopy]); the frame is ordered before the runtime's
/// composition by a [GpuFence] the device signals, where the port has one
/// and the device `DeviceFeature.sharedFences`. Everywhere else the frame
/// is drawn into a texture of the device's own and [release] reads each
/// layer back and writes it into the runtime's image
/// ([SharingMode.hostCopy]), the path every device has and the one every
/// backend in this repository takes today. Which one it took is [mode].
final class OpenXrSwapchain extends XrSwapchain {
  /// Swapchain [info] of [runtime], seen by the device as [descriptor]; the
  /// runtime's images are in [runtimeFormat]. [demand] insists on one
  /// sharing mode, as [SharedTexture.create] does.
  OpenXrSwapchain(
    this._runtime,
    this.info, {
    required this.descriptor,
    required this.runtimeFormat,
    this.demand,
  });

  final OpenXrRuntime _runtime;

  /// The runtime's swapchain.
  final OpenXrSwapchainInfo info;

  @override
  final TextureDescriptor descriptor;

  /// The runtime's format, by `TextureFormat.name`. Where it is the
  /// device's format with red and blue swapped, the copy swaps them.
  final String runtimeFormat;

  /// The mode insisted on, or null to take zero copy where it exists.
  final SharingMode? demand;

  /// Which path the images took; null before the first [acquire].
  SharingMode? get mode => _mode;
  SharingMode? _mode;

  GraphicsDevice? _device;
  TextureHandle? _own;
  final Map<int, TextureHandle> _imported = <int, TextureHandle>{};
  GpuFence? _fence;
  int _fenceValue = 0;
  int? _image;

  /// The device that drew into the images, once one has.
  GraphicsDevice? get device => _device;

  /// The image acquired and not yet released, or null; for a tool or a
  /// debugger following the frame.
  int? get acquiredImage => _image;

  /// The sharing mode [device] and the runtime's [image] allow: zero copy
  /// where the device imports the image's kind, the copy otherwise.
  /// Throws a [SharingException] naming the missing half where [demand]
  /// asks for zero copy and it does not fit.
  static SharingMode chooseMode(
    GraphicsDevice device,
    NativeHandle? image, {
    SharingMode? demand,
  }) {
    final imports = device.features.has(DeviceFeature.sharedTextures);
    final zeroCopy =
        image != null && imports && device.shareableKinds.contains(image.kind);
    if (demand == SharingMode.zeroCopy && !zeroCopy) {
      throw SharingException(
        mode: SharingMode.zeroCopy,
        producer: device.backendName,
        consumer: openXrRuntimeSide,
        reason: image == null
            ? 'the runtime port hands out no image to import'
            : !imports
            ? '${device.backendName} cannot import one (no sharedTextures)'
            : '${device.backendName} does not import ${image.kind.name}',
      );
    }
    return zeroCopy && demand != SharingMode.hostCopy
        ? SharingMode.zeroCopy
        : SharingMode.hostCopy;
  }

  @override
  TextureHandle acquire(GraphicsDevice device) {
    if (_image != null) {
      throw StateError('an image is acquired twice without a release');
    }
    final index = _runtime.acquireImage(OpenXrImageAcquire(swapchain: info.id));
    _image = index;
    _device = device;
    final handle = _runtime.imageHandle(
      OpenXrImageRef(swapchain: info.id, image: index),
    );
    final mode = _mode ??= _firstMode(device, handle);
    if (mode == SharingMode.zeroCopy && handle != null) {
      return _imported[index] ??= device.importTexture(handle, descriptor);
    }
    return _own ??= device.createTexture(descriptor);
  }

  SharingMode _firstMode(GraphicsDevice device, NativeHandle? handle) {
    final mode = chooseMode(device, handle, demand: demand);
    if (mode == SharingMode.hostCopy && descriptor.depthOrArrayLayers > 1) {
      // `readbackLevel` reads a layer past the first through a buffer.
      for (final feature in <DeviceFeature>[
        DeviceFeature.buffers,
        DeviceFeature.bufferTextureCopy,
      ]) {
        if (!device.features.has(feature)) {
          throw UnsupportedCapabilityException(
            feature,
            backend: device.backendName,
            reason:
                "each eye's layer is copied into the runtime's image through "
                'a buffer, and this device has no ${feature.name}',
          );
        }
      }
    }
    if (mode == SharingMode.zeroCopy &&
        device.features.has(DeviceFeature.sharedFences)) {
      final fence = _runtime.swapchainFence(
        OpenXrSwapchainRef(swapchain: info.id),
      );
      if (fence != null && fence.kind.isFence) {
        _fence = device.importFence(fence);
      }
    }
    return mode;
  }

  @override
  Future<void> release() async {
    final index = _image;
    if (index == null) {
      throw StateError('an image is released that was not acquired');
    }
    try {
      final device = _device!;
      if (_mode == SharingMode.zeroCopy) {
        final fence = _fence;
        if (fence != null) device.signalFence(fence, ++_fenceValue);
      } else {
        final own = _own!;
        for (var layer = 0; layer < descriptor.depthOrArrayLayers; layer++) {
          final texels = await device.readbackLevel(
            TextureCopyLocation(own, z: layer),
            width: descriptor.width,
            height: descriptor.height,
          );
          _runtime.writeImage(
            OpenXrImageWrite(
              swapchain: info.id,
              image: index,
              layer: layer,
              texels: matchOrder(texels, descriptor.format.name, runtimeFormat),
            ),
          );
        }
      }
    } finally {
      _runtime.releaseImage(
        OpenXrImageRelease(swapchain: info.id, fenceValue: _fenceValue),
      );
      _image = null;
    }
  }

  bool _disposed = false;

  /// Gives the images back, once: the driver and the session ending both
  /// ask.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final device = _device;
    if (device != null) {
      for (final texture in _imported.values) {
        device.releaseTexture(texture);
      }
      final own = _own;
      if (own != null) device.releaseTexture(own);
    }
    _fence?.dispose();
    _imported.clear();
    _own = null;
    _fence = null;
    _runtime.destroySwapchain(OpenXrSwapchainRef(swapchain: info.id));
  }

  /// The format the runtime is asked for, for a device drawing in
  /// [device], or null where [offered] has nothing the frame's bytes fit.
  ///
  /// **The sRGB twin first.** The frame a view draws is display-encoded,
  /// eight bits of sRGB in a `UNorm` texture, and a runtime reads a `UNorm`
  /// image as linear light: the same bytes in an `SRGB` image are decoded
  /// by its compositor as they should be. So the twin is asked for before
  /// the format itself, and each in red-blue order before the swapped one.
  static String? runtimeFormatFor(String device, Set<String> offered) {
    final swapped = _swapped[device];
    for (final candidate in <String?>[
      _srgb[device],
      _srgb[swapped],
      device,
      swapped,
    ]) {
      if (candidate != null && offered.contains(candidate)) return candidate;
    }
    return null;
  }

  /// [texels] in [from]'s order rewritten in [to]'s: the same bytes where
  /// the two are one order (an sRGB twin is), red and blue swapped where
  /// they differ.
  static ByteData matchOrder(ByteData texels, String from, String to) {
    if (_order(from) == _order(to)) return texels;
    final bytes = Uint8List.fromList(Uint8List.sublistView(texels));
    for (var i = 0; i + 3 < bytes.length; i += 4) {
      final red = bytes[i];
      bytes[i] = bytes[i + 2];
      bytes[i + 2] = red;
    }
    return ByteData.sublistView(bytes);
  }

  /// `rgba` or `bgra` for an eight-bit format, the name itself otherwise.
  static String _order(String format) => format.startsWith('b8g8r8a8')
      ? 'bgra'
      : format.startsWith('r8g8b8a8')
      ? 'rgba'
      : format;

  static final Map<String, String> _swapped = <String, String>{
    TextureFormat.r8g8b8a8UNormInt.name: TextureFormat.b8g8r8a8UNormInt.name,
    TextureFormat.b8g8r8a8UNormInt.name: TextureFormat.r8g8b8a8UNormInt.name,
  };

  static final Map<String, String> _srgb = <String, String>{
    TextureFormat.r8g8b8a8UNormInt.name:
        TextureFormat.r8g8b8a8UNormIntSRGB.name,
    TextureFormat.b8g8r8a8UNormInt.name:
        TextureFormat.b8g8r8a8UNormIntSRGB.name,
  };
}
