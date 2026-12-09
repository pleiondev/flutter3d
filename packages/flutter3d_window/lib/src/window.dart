/// A window and the system that makes windows, as the loop in
/// `runWindowed` meets them: the GLFW one, or a test's.
///
/// **No `dart:ffi` here.** `GlfwWindowSystem` is the implementation; a
/// test hands `runWindowed` a system of its own, so what the loop does when
/// there is no window, or no GPU behind it, is checked without either.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart' show WgpuWindowHandle;

import 'window_events.dart';

/// No window could be had, and why: this build has no window library (no
/// GLFW for the target, or none could be fetched), the platform's windowing
/// would not start (no display), or the system made no window.
final class WindowUnavailableException extends ResourceException {
  /// The refusal, saying why in [message].
  const WindowUnavailableException(this.message, {this.cause});

  @override
  final String message;

  @override
  final Object? cause;

  @override
  String toString() => cause == null
      ? 'WindowUnavailableException: $message'
      : 'WindowUnavailableException: $message (caused by $cause)';
}

/// What a window is made with.
final class WindowSettings {
  /// A window titled [title], [width] by [height] screen coordinates.
  const WindowSettings({
    this.title = 'flutter3d',
    this.width = 1280,
    this.height = 720,
    this.isAlwaysOnTop = false,
  });

  /// The title bar's text.
  final String title;

  /// The window's width in screen coordinates (points on macOS), which the
  /// framebuffer multiplies by the display's scale.
  final int width;

  /// The window's height in screen coordinates.
  final int height;

  /// Whether the window stays above every window that does not, focused or
  /// not. A new window is brought in front of the others anyway; this keeps
  /// it there when another is raised over it, as a window wholly covered
  /// is not drawn (see [NativeWindow.isVisible]) — for a script that takes
  /// the window's picture while the user works on.
  final bool isAlwaysOnTop;

  @override
  bool operator ==(Object other) =>
      other is WindowSettings &&
      other.title == title &&
      other.width == width &&
      other.height == height &&
      other.isAlwaysOnTop == isAlwaysOnTop;

  @override
  int get hashCode => Object.hash(title, width, height, isAlwaysOnTop);

  /// A copy with the fields given replaced.
  WindowSettings copyWith({
    String? title,
    int? width,
    int? height,
    bool? isAlwaysOnTop,
  }) => WindowSettings(
    title: title ?? this.title,
    width: width ?? this.width,
    height: height ?? this.height,
    isAlwaysOnTop: isAlwaysOnTop ?? this.isAlwaysOnTop,
  );
}

/// What makes windows: the platform's windowing, started once.
abstract base class WindowSystem {
  /// For a window system: GLFW's, or a test's.
  WindowSystem();

  /// A window as [settings] says, shown and focused.
  ///
  /// Throws [WindowUnavailableException] saying why where there is none.
  NativeWindow createWindow(WindowSettings settings);

  /// Every connected gamepad with a standard mapping, as it stands now.
  List<GamepadState> gamepads();

  /// Ends the windowing; every window must be disposed first. The system
  /// opens no more windows.
  void dispose();
}

/// A window the GPU draws into.
abstract base class NativeWindow {
  /// For a window of a [WindowSystem].
  NativeWindow();

  /// The native handle a GPU surface is made over.
  WgpuWindowHandle get handle;

  /// The framebuffer's width in pixels: the size a frame is drawn at.
  int get framebufferWidth;

  /// The framebuffer's height in pixels.
  int get framebufferHeight;

  /// Whether some of the window is on screen: shown, not minimised, and
  /// not wholly covered by other windows. The system gives a window that
  /// is not nothing to draw into, so the loop skips drawing while this is
  /// false and goes on stepping.
  bool get isVisible;

  /// Resizes the window's content area to [width] by [height] screen
  /// coordinates, as the user dragging its corner would: the
  /// framebuffer's new size arrives as a [WindowResizeEvent] at the next
  /// [poll].
  void resize(int width, int height);

  /// Whether the user, or [requestClose], asked it to close.
  bool get isCloseRequested;

  /// Asks the window to close: the loop that runs it ends after this
  /// frame.
  void requestClose();

  /// Whether the cursor is hidden and held in the window, reporting
  /// movement without bounds: how a camera is turned by the mouse.
  bool get isCursorCaptured;

  /// See [isCursorCaptured].
  set isCursorCaptured(bool captured);

  /// The window's title.
  set title(String title);

  /// Turns the windowing system's events over and answers what happened
  /// to this window since the last poll, oldest first.
  List<WindowEvent> poll();

  /// Closes the window.
  void dispose();
}
