## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.
- **A scene in a window of its own, in plain Dart.** `runWindowed` opens a
  window, the wgpu drawing device, the renderer, a fixed-step `EngineLoop`
  and its `InputState`, and runs them until the window is closed; then it
  lets go of everything and returns, so `dart run` ends cleanly. No
  Flutter anywhere in the graph, which `tool/structure.dart` holds the
  package and its example to.
- **The window is GLFW's, through `dart:ffi`.** The build hook fetches GLFW
  3.4's macOS release, checks its sha256 and links it into
  `csrc/f3d_window.c`, whose callbacks queue the window's events as records
  that `GlfwWindowSystem` polls: keys, mouse buttons, the cursor, the
  scroll, a resize, a close, focus, and every gamepad with a standard
  mapping. On macOS the window's view is backed by a `CAMetalLayer`, and
  every windowing call runs on the process's main thread, which the
  library borrows from the waiting Dart VM and gives back.
- **`WindowInput` writes it into the engine's one input model**: WASD and
  the arrows move, shift runs, space jumps, the mouse turns the look while
  the cursor is captured, a gamepad's left stick moves past a rescaled dead
  zone and its right stick turns the look by the frame's time. Losing
  focus lets go of what the window pressed, and only that.
- **The window comes to the front and draws while it is seen.** A window
  opened from a terminal is ordered above the other applications' windows,
  again once the activation lands, so `--on-top` is no longer needed to
  see it; while it is wholly covered or minimised (`NativeWindow.isVisible`)
  the loop steps without drawing instead of waiting on the surface.
  `NativeWindow.resize` resizes it as dragging its corner would.
- **The borrowed main thread holds against a stray signal.** A SIGUSR2
  sent to the process while a window is open is passed to the handler
  before or dropped, instead of stopping the main thread serving; a main
  thread that does not answer in five seconds is a refusal, not a hang.
  Why the thread is borrowed, and what was weighed against it, is in the
  README.
- **No window, no GPU: a refusal that says why.** A build without GLFW (any
  target but macOS so far), a platform whose windowing will not start, or
  a window with no surface throws `WindowUnavailableException`; a machine
  with no adapter throws the device's `DeviceUnavailableException`; in
  each case nothing is left open.
- **A key is bound by `KeyCode`, the table a Flutter view shares.**
  `WindowInput.keys` and `runWindowed(keys:)` take `KeyCode` numbers, and
  `WindowKeyEvent.code` crosses the GLFW number `key` holds into it, so a
  binding table written for `flutter3d_game`'s `DesktopInput` binds the same
  keys in a window. `WindowKey` stays GLFW's numbering, for the raw event.
