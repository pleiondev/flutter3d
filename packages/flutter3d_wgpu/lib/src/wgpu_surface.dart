/// A window the wgpu drawing device shows its frames in — since 1.0.0-rc.4.
///
/// **No `dart:ffi` here**, so the barrel exports it to the browser too,
/// where no device makes a surface and asking for one is refused.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// The native handle of a window, as its windowing system gives it: what a
/// [WgpuSurface] is made over.
///
/// Addresses are plain integers, so the type exists on every platform; what
/// they point at is the windowing system's and is never read on the Dart
/// side.
///
/// **An abstract final hierarchy, opened by a minor.** A windowing system
/// wgpu learns to draw into is a kind added here; a switch over the kinds
/// keeps a default.
abstract final class WgpuWindowHandle {
  /// For the kinds below.
  const WgpuWindowHandle();

  /// A `CAMetalLayer` at [layer], the backing layer of a macOS or iOS view.
  const factory WgpuWindowHandle.metalLayer(int layer) = WgpuMetalLayer;

  /// An Xlib `Window` [window] on the `Display` at [display].
  const factory WgpuWindowHandle.xlib({
    required int display,
    required int window,
  }) = WgpuXlibWindow;

  /// A Wayland `wl_surface` at [surface] on the `wl_display` at
  /// [display].
  const factory WgpuWindowHandle.wayland({
    required int display,
    required int surface,
  }) = WgpuWaylandSurface;

  /// A Win32 `HWND` [hwnd] of the module [hinstance].
  const factory WgpuWindowHandle.win32({
    required int hinstance,
    required int hwnd,
  }) = WgpuWin32Window;
}

/// A `CAMetalLayer`: how a window is drawn into on macOS and iOS.
final class WgpuMetalLayer extends WgpuWindowHandle {
  /// The layer at address [layer].
  const WgpuMetalLayer(this.layer);

  /// The `CAMetalLayer *`, as an address.
  final int layer;
}

/// An Xlib window: how a window is drawn into under X11.
final class WgpuXlibWindow extends WgpuWindowHandle {
  /// The window [window] on the display at [display].
  const WgpuXlibWindow({required this.display, required this.window});

  /// The `Display *`, as an address.
  final int display;

  /// The X `Window` id.
  final int window;
}

/// A Wayland surface: how a window is drawn into under Wayland.
final class WgpuWaylandSurface extends WgpuWindowHandle {
  /// The surface at [surface] on the display at [display].
  const WgpuWaylandSurface({required this.display, required this.surface});

  /// The `wl_display *`, as an address.
  final int display;

  /// The `wl_surface *`, as an address.
  final int surface;
}

/// A Win32 window: how a window is drawn into on Windows.
final class WgpuWin32Window extends WgpuWindowHandle {
  /// The window [hwnd] of the module [hinstance].
  const WgpuWin32Window({required this.hinstance, required this.hwnd});

  /// The `HINSTANCE`, as an address.
  final int hinstance;

  /// The `HWND`, as an address.
  final int hwnd;
}

/// A window's drawable on the wgpu drawing device: a frame the device drew
/// is shown in it by [present].
///
/// **The frame is drawn onto the window, not copied.** [present] samples
/// the frame texture over the surface's own texture with a full-screen
/// triangle, so a frame of another size — the one in flight while the
/// window is resized — is stretched rather than refused, and the surface's
/// format is a display one whatever the frame's is. Nothing goes through
/// host memory.
///
/// **Made by the device, never by an application.** `createSurface` hands
/// one out; the drawing device implements it in the library that holds its
/// images, which is why this is an interface rather than a final class.
abstract interface class WgpuSurface {
  /// The size the surface is configured to, in pixels.
  int get width;

  /// See [width].
  int get height;

  /// Whether the surface waits for the display's refresh before showing a
  /// frame: what it was made with.
  bool get usesVsync;

  /// Configures the surface to [width] by [height] pixels, both above
  /// nought: what a window's resize calls with its new framebuffer size.
  ///
  /// Throws a [DeviceResourceException] saying why when wgpu cannot
  /// configure it.
  void resize(int width, int height);

  /// Shows [frame], a sampled single-sample colour texture of the device,
  /// in the window. True when it was shown; false when the surface had no
  /// texture to give this time (the window hidden or the display slow, or
  /// the window resized under it, in which case the surface configures
  /// itself again at the size it had before the next frame).
  ///
  /// Throws an [ArgumentError] for a texture of another device or one that
  /// cannot be sampled, a [DeviceResourceException] when the draw is
  /// refused, and a [StateError] after [dispose].
  bool present(TextureHandle frame);

  /// Lets go of the surface. The window is the caller's; it stays.
  void dispose();
}
