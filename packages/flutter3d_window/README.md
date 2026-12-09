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
  it back when `GlfwWindowSystem.dispose` runs, or when the program ends;
  see "The main thread" below.
- **A new window comes to the front and is drawn while it is seen.** A
  program started from a terminal is not an application the user opened,
  and since macOS 14 its request to be activated is cooperative: the
  terminal does not yield, and the window used to open behind it. Wholly
  covered, it is given no drawable, so no frame was shown. The window is
  now ordered above the other applications' windows when it is made, and
  again once the activation lands (which orders it back otherwise), until
  it has been seen. While it is covered or minimised (`NativeWindow.isVisible`
  is false) `runWindowed` draws nothing and goes on stepping the loop,
  twenty times a second, rather than waiting on the surface each frame;
  it draws again as soon as some of it is on screen.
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
gamepad's sticks walk and look. `--seconds N` closes it after N seconds
and prints how many frames were shown; `--resize WxH` resizes the window
a second in (`NativeWindow.resize`, as dragging its corner) and prints
how many were shown after; `--on-top` keeps the window above the others
after it is up, for a script that takes its picture while someone works
in other windows.

```
dart run bin/main.dart --seconds 6 --resize 900x500
667 frames shown in 6.0 s, 593 of them after the resize; framebuffer 1800x1000
```

## Gamepads

Every connected pad GLFW 3.4 has a mapping for (its built-in SDL
controller database) is read each frame in the standard layout —
`WindowGamepadButton` and `WindowGamepadAxis` are GLFW's
`GLFW_GAMEPAD_*` indices — on the main thread, where GLFW's IOKit HID
manager delivers connections through the run loop that polling turns. A
pad without a mapping is not reported. `WindowInput` takes the first pad
whose left stick is off rest as the movement and adds the right stick to
the look by the frame's time; buttons press and release on their edges,
and a pad that disconnects lets go of what it held. With no pad at hand
this is checked by `test/window_input_test.dart`, not by a device.

## The main thread

AppKit makes windows on the process's main thread only. Under `dart run`
(which runs the program in a `dartvm` process of its own), `dart test`
and an executable from `dart compile exe` alike, the VM's main thread
calls `Dart_RunLoop`: it hands the main isolate to a pool thread and
waits on a condition until the isolate ends. Nothing in Dart can run
code on it — an `Isolate` is placed on whatever pool thread is free, and
no `dart run` option puts the main isolate on the main thread — and
`dispatch_get_main_queue` is never drained, as the thread is not in a run
loop.

So `f3d_window_init` borrows it: it sends the main thread a SIGUSR2,
whose handler takes the windowing's calls from a one-slot mailbox and runs
them there until `f3d_window_terminate` tells it to stop; then it returns
and the VM's wait carries on as after a spurious wakeup. The thread is
interrupted inside `pthread_cond_wait`, holding no lock, which is what
makes the handler's work safe to do. Kept, rather than replaced, after
looking at the alternatives:

- a window in a child process, drawing into an `IOSurface` the Dart side
  shares: a second binary to build, ship and sign, and every event across
  a pipe;
- an embedder of the VM's own that runs Dart on the main thread, as
  Flutter's does: the standalone SDK ships no embedding library, and
  `dart run` would no longer be how a program starts.

Where Dart already runs on the main thread (an embedder that puts it
there) nothing is borrowed. What it asks of a program, and what holds it:

- **SIGUSR2 is the library's while a window system is open.** One sent to
  the process meanwhile lands on another thread, as the serving main
  thread blocks it, and is passed to the handler installed before
  (`ProcessSignal.sigusr2.watch`, say) or dropped where there was none,
  rather than ending the process. The handler before is put back when the
  thread is given back.
- **A main thread that does not answer in five seconds** — one that
  blocks SIGUSR2, or a host whose first thread is not waiting for Dart —
  makes the start refuse with `WindowUnavailableException` saying so,
  rather than hang.
- `test/glfw_window_system_test.dart` holds it on macOS: borrowed, used,
  given back and borrowed again; a `kill -USR2` while a window is open
  changes nothing; a resize reaches the framebuffer; `runWindowed` shows
  frames before and after one.

## Platforms

macOS today. Elsewhere the hook links no GLFW yet and `runWindowed` refuses
with a `WindowUnavailableException` that says so. The surface's C side
already takes an Xlib window, a Wayland surface and an HWND
(`F3D_WGPU_WINDOW_*` in `flutter3d_wgpu`'s `csrc/f3d_wgpu.h`); what Linux
and Windows wait for is GLFW in the hook and the window's native handle.
