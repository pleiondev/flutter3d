# flutter3d_window

A flutter3d scene in a window of its own, in plain Dart: run with
`dart run`, no Flutter in the program.

```dart
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_window/flutter3d_window.dart';
import 'package:vector_math/vector_math.dart';

Future<void> main() => runWindowed(
  setup: (app) {
    app.scene
      ..add(
        MeshNode(
          DeviceMesh.upload(
            app.device,
            CuboidShape(size: Vector3.all(1.0)).build(),
          ),
          RenderMaterial(),
        ),
      )
      ..add(LightNode()..lookAt(Vector3(-1.0, -2.0, -1.0)));
    app.camera
      ..setPosition(0.0, 1.0, 4.0)
      ..lookAt(Vector3.zero());
  },
);
```

## What it is made of

- **The window is GLFW's, through `dart:ffi`.** The build hook
  (`hook/build.dart`, `tool/hook/glfw.dart`) fetches GLFW 3.4's release,
  checks its sha256 against the one pinned there and links it into a small
  C library, `csrc/f3d_window.c`. GLFW's callbacks write the window's events
  into a queue the window owns, and `GlfwWindowSystem` reads the queue when
  it polls, so nothing calls into Dart from the windowing system.
- **On macOS the windowing runs on the main thread.** AppKit makes and
  drives windows there and nowhere else, and the Dart VM runs the main
  isolate on a thread of its own pool while the main thread waits for it.
  The library borrows the waiting thread while windows are open and gives
  it back when `GlfwWindowSystem.dispose` runs, or when the program ends.
- **The frame is drawn by `flutter3d_wgpu`**, onto a surface over the
  window's `CAMetalLayer` (`WgpuDrawing.createSurface`): the renderer's frame
  is sampled onto the surface's texture, so nothing goes through host
  memory.
- **`runWindowed` runs the rest**: the renderer of `flutter3d_core`, the
  fixed-step `EngineLoop` of `flutter3d_sim`, and `WindowInput`, which
  writes keys, the mouse and gamepads into the loop's `InputState`. A click
  captures the cursor so the mouse turns the look; Escape lets it go, and
  Escape again closes the window. Closing it ends `runWindowed`, and with it
  the program.

## The example

```
cd example
dart run
```

A lit floor and a turning cube; WASD or the arrows walk, shift runs, space
and C rise and sink, the mouse looks around once the window is clicked. A
gamepad's sticks walk and look. `--on-top` keeps the window above the
others — a program started from a terminal is not brought to the front on
macOS, and a window wholly covered is not drawn at all — and `--seconds N`
closes it after N seconds.

## Platforms

macOS today. Elsewhere the hook links no GLFW yet and `runWindowed` refuses
with a `WindowUnavailableException` that says so. The surface's C side
already takes an Xlib window, a Wayland surface and an HWND
(`F3D_WGPU_WINDOW_*` in `flutter3d_wgpu`'s `csrc/f3d_wgpu.h`); what Linux
and Windows wait for is GLFW in the hook and the window's native handle.
