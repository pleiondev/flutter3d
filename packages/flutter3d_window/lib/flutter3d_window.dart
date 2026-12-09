/// A flutter3d scene in a window of its own, in plain Dart: run with
/// `dart run`, no Flutter in the program.
///
/// **The window is GLFW's, through `dart:ffi`.** Its build hook fetches a
/// pinned GLFW release, checks its sha256 and links it into a small C
/// library (`csrc/f3d_window.c`) that turns GLFW's callbacks into records
/// Dart polls, so nothing calls into Dart from the windowing system. On
/// macOS the window's view is backed by a `CAMetalLayer`, and every
/// windowing call runs on the process's main thread, which AppKit needs and
/// the Dart VM leaves waiting; the library borrows it while windows are
/// open and gives it back.
///
/// **The frame is drawn by `flutter3d_wgpu`** onto a surface over the
/// window's layer: [runWindowed] opens the device, the renderer, the
/// fixed-step loop of `flutter3d_sim` and the input, and runs them until
/// the window closes. [WindowInput] writes keys, the mouse and gamepads
/// into the loop's `InputState`.
///
/// **macOS first.** Elsewhere the hook builds no window yet and
/// [runWindowed] refuses with a [WindowUnavailableException] that says so.
library;

export 'src/glfw_window_system.dart';
export 'src/run_windowed.dart';
export 'src/window.dart';
export 'src/window_events.dart';
export 'src/window_input.dart';
