/// A compositor's textures the wgpu drawing device draws its frames into —
/// since 1.0.0-rc.4, experimental.
///
/// **No `dart:ffi` here**, so the barrel exports it to the browser too,
/// where no device makes a target and asking for one is refused.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// A Metal texture the program did not make, at [address]: what a
/// compositor hands out each frame, such as the colour and depth textures
/// of a CompositorServices drawable on visionOS.
///
/// The address is an `id<MTLTexture>` on the adapter's own `MTLDevice`,
/// as a plain integer, so the type exists on every platform. [format],
/// [width], [height] and [layers] must be the texture's own: wgpu sees it
/// as they say.
final class WgpuMetalTexture {
  /// The texture at [address], [width] by [height] pixels and [layers]
  /// layers of [format].
  const WgpuMetalTexture({
    required this.address,
    required this.format,
    required this.width,
    required this.height,
    this.layers = 1,
  });

  /// The `id<MTLTexture>`, as an address.
  final int address;

  /// The texture's format: `TextureFormat.b8g8r8a8UNormIntSRGB` or
  /// `b8g8r8a8UNormInt` for a colour texture, `TextureFormat.d32Float`
  /// for a depth one.
  final TextureFormat format;

  /// The texture's size, in pixels.
  final int width;

  /// See [width].
  final int height;

  /// The texture's layers: one for a 2D texture, one a view for a layered
  /// drawable (both eyes in one texture array).
  final int layers;
}

/// Draws the device's frames into textures a compositor hands out — how a
/// program with no window and no surface, such as an immersive space on
/// visionOS, shows what the device drew.
///
/// **Drawn over, not copied.** [draw] samples the frame over a layer of
/// the compositor's texture with a full-screen triangle, as a `WgpuSurface`
/// draws onto a window: a frame of another size is stretched, and a frame
/// of sRGB bytes is decoded first where the compositor's format encodes
/// again. Each texture is wrapped for the one draw, since a compositor
/// hands out new ones each frame.
///
/// **And the depth, from the frame's distances.** A compositor that
/// reprojects a frame to where the head is when it is shown needs each
/// pixel's depth. Given [draw]'s `viewDepth`, a texture whose alpha holds
/// the distance along the view axis in metres (the renderer's surface
/// buffer), the target writes the compositor's depth in reverse Z between
/// the planes the compositor was told; without one it clears it to the far
/// plane.
///
/// Made by the device, never by an application: `createCompositorTarget`
/// hands one out. Only a wgpu-native built to wrap a Metal texture can
/// draw (the visionOS build, `tool/build_wgpu_native_visionos.dart`);
/// anywhere else [draw] is refused with the reason.
abstract interface class WgpuCompositorTarget {
  /// Draws [frame], a sampled single-sample colour texture of the device,
  /// over layer [layer] of [color], and writes that layer of [depth] where
  /// one is given: from [viewDepth], a sampled single-sample texture of
  /// the device holding distances in metres in its alpha (nought where
  /// nothing was drawn), turned into reverse Z between [near] and [far]
  /// metres (one at the near plane, nought at the far one; [far] may be
  /// `double.infinity`), or, without [viewDepth], cleared to nought.
  ///
  /// The work is submitted, not waited for: [finish] waits.
  ///
  /// Throws an [ArgumentError] for a texture of another device or one that
  /// cannot be sampled, and for planes out of order; a
  /// [DeviceResourceException] when wgpu will not wrap a texture or draw;
  /// a [StateError] after [dispose].
  void draw(
    TextureHandle frame, {
    required WgpuMetalTexture color,
    WgpuMetalTexture? depth,
    int layer = 0,
    TextureHandle? viewDepth,
    double near = 0.1,
    double far = double.infinity,
  });

  /// Waits until the GPU has done everything submitted so far: what a
  /// compositor's present has to come after, since wgpu submits on a queue
  /// of its own.
  void finish();

  /// Lets go of the target. The textures were the compositor's; they stay.
  void dispose();
}
