/// The window's C functions, as `csrc/f3d_window.h` declares them.
///
/// A library of its own, built by the hook with GLFW linked in, and missing
/// where GLFW could not be had: then every call here throws, which
/// starting a `GlfwWindowSystem` turns into its refusal.
// The C names, kept.
// ignore_for_file: non_constant_identifier_names
@DefaultAsset('package:flutter3d_window/src/window_bindings.dart')
library;

import 'dart:ffi';

/// `F3D_WINDOW_ABI_VERSION` this file was written against.
const int windowAbiVersion = 2;

/// `F3D_WINDOW_EVENT_KEY`.
const int eventKey = 1;

/// `F3D_WINDOW_EVENT_MOUSE_BUTTON`.
const int eventMouseButton = 2;

/// `F3D_WINDOW_EVENT_CURSOR`.
const int eventCursor = 3;

/// `F3D_WINDOW_EVENT_SCROLL`.
const int eventScroll = 4;

/// `F3D_WINDOW_EVENT_RESIZE`.
const int eventResize = 5;

/// `F3D_WINDOW_EVENT_CLOSE`.
const int eventClose = 6;

/// `F3D_WINDOW_EVENT_FOCUS`.
const int eventFocus = 7;

/// `F3D_WINDOW_NATIVE_METAL_LAYER`: the handle is a `CAMetalLayer *`.
const int nativeMetalLayer = 1;

/// `F3D_WINDOW_NATIVE_XLIB`: a `Display *` and an X `Window`.
const int nativeXlib = 2;

/// `F3D_WINDOW_NATIVE_WAYLAND`: a `wl_display *` and a `wl_surface *`.
const int nativeWayland = 3;

/// `F3D_WINDOW_NATIVE_WIN32`: an `HINSTANCE` and an `HWND`.
const int nativeWin32 = 4;

/// `F3D_WINDOW_GAMEPAD_AXES`.
const int gamepadAxes = 6;

/// `F3D_WINDOW_GAMEPAD_BUTTONS`.
const int gamepadButtons = 15;

/// `F3D_WINDOW_GAMEPADS`.
const int gamepadSlots = 16;

/// `F3D_WINDOW_ON_TOP`: above every window that is not.
const int windowOnTop = 1;

/// The C `F3dWindow`.
final class F3dWindow extends Opaque {}

/// The C `F3dWindowEvent`: 32 bytes.
final class F3dWindowEvent extends Struct {
  /// An `F3D_WINDOW_EVENT_*`.
  @Int32()
  external int kind;

  /// The key, the button, the framebuffer's width in pixels, or focus.
  @Int32()
  external int code;

  /// Up, down or repeat; the framebuffer's height in pixels.
  @Int32()
  external int action;

  /// The modifier keys held, as GLFW's bits.
  @Int32()
  external int mods;

  /// The cursor's x in screen coordinates, or the scroll's.
  @Double()
  external double x;

  /// The cursor's y in screen coordinates, or the scroll's.
  @Double()
  external double y;
}

/// The ABI the library was built at.
@Native<Uint32 Function()>()
external int f3d_window_abi_version();

/// Starts the windowing: one, or nought with the reason in [error].
@Native<Int32 Function(Pointer<Uint8>, Uint32)>()
external int f3d_window_init(Pointer<Uint8> error, int capacity);

/// Ends the windowing and gives the main thread back.
@Native<Void Function()>()
external void f3d_window_terminate();

/// [f3d_window_terminate] in the shape a finalizer calls: the main thread
/// is given back when the isolate group ends, at the latest.
@Native<Void Function(Pointer<Void>)>()
external void f3d_window_release(Pointer<Void> unused);

/// Where [f3d_window_release] is, for a [NativeFinalizer].
Pointer<NativeFinalizerFunction> get windowReleaseAddress =>
    Native.addressOf<NativeFinalizerFunction>(f3d_window_release);

/// A window; `nullptr` with the reason in [error].
@Native<
  Pointer<F3dWindow> Function(
    Int32,
    Int32,
    Pointer<Uint8>,
    Uint32,
    Pointer<Uint8>,
    Uint32,
  )
>()
external Pointer<F3dWindow> f3d_window_create(
  int width,
  int height,
  Pointer<Uint8> title,
  int flags,
  Pointer<Uint8> error,
  int capacity,
);

/// Closes [window].
@Native<Void Function(Pointer<F3dWindow>)>()
external void f3d_window_destroy(Pointer<F3dWindow> window);

/// Pumps the events and copies at most [capacity] into [out].
@Native<Uint32 Function(Pointer<F3dWindow>, Pointer<F3dWindowEvent>, Uint32)>()
external int f3d_window_poll(
  Pointer<F3dWindow> window,
  Pointer<F3dWindowEvent> out,
  int capacity,
);

/// The framebuffer's size in pixels into [out].
@Native<Void Function(Pointer<F3dWindow>, Pointer<Int32>)>()
external void f3d_window_framebuffer_size(
  Pointer<F3dWindow> window,
  Pointer<Int32> out,
);

/// Pixels per screen coordinate.
@Native<Double Function(Pointer<F3dWindow>)>()
external double f3d_window_content_scale(Pointer<F3dWindow> window);

/// One when the window was asked to close.
@Native<Int32 Function(Pointer<F3dWindow>)>()
external int f3d_window_should_close(Pointer<F3dWindow> window);

/// Asks the window to close, or takes the request back.
@Native<Void Function(Pointer<F3dWindow>, Int32)>()
external void f3d_window_set_should_close(Pointer<F3dWindow> window, int value);

/// Captures the cursor, or lets it go.
@Native<Void Function(Pointer<F3dWindow>, Int32)>()
external void f3d_window_set_cursor_captured(
  Pointer<F3dWindow> window,
  int captured,
);

/// Retitles the window.
@Native<Void Function(Pointer<F3dWindow>, Pointer<Uint8>)>()
external void f3d_window_set_title(
  Pointer<F3dWindow> window,
  Pointer<Uint8> title,
);

/// One when some of [window] is on screen.
@Native<Int32 Function(Pointer<F3dWindow>)>()
external int f3d_window_is_visible(Pointer<F3dWindow> window);

/// Resizes [window]'s content area, in screen coordinates.
@Native<Void Function(Pointer<F3dWindow>, Int32, Int32)>()
external void f3d_window_set_size(
  Pointer<F3dWindow> window,
  int width,
  int height,
);

/// The native handle's kind, with [display] and [handle].
@Native<Uint32 Function(Pointer<F3dWindow>, Pointer<Uint64>, Pointer<Uint64>)>()
external int f3d_window_native(
  Pointer<F3dWindow> window,
  Pointer<Uint64> display,
  Pointer<Uint64> handle,
);

/// Every connected gamepad's slot, axes and buttons; how many.
@Native<Uint32 Function(Pointer<Int32>, Pointer<Float>, Pointer<Uint8>)>()
external int f3d_window_gamepads(
  Pointer<Int32> slots,
  Pointer<Float> axes,
  Pointer<Uint8> buttons,
);
