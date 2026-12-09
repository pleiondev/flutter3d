/// A scene in a window of its own, in plain Dart: the window, the device,
/// the renderer, the loop and the input, run until the window closes.
// The driver of the loop, not a step: the wall clock is read here and
// reaches a step only as the frame's length, as `EngineLoop.frame` asks.
// ignore_for_file: flutter3d_lints/step_reads_no_clock
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/engine_wgsl.dart' show webGpuEngineShaders;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';

import 'glfw_window_system.dart';
import 'window.dart';
import 'window_events.dart';
import 'window_input.dart';

/// Opens the device a window's frames are drawn on, at the size [request]
/// asks: [openWgpuDevice] unless a caller hands another.
typedef DeviceOpener = Future<GraphicsDevice> Function(DeviceRequest request);

/// The wgpu drawing device over the engine's own stages, on the platform's
/// backend: Metal on macOS.
Future<GraphicsDevice> openWgpuDevice(DeviceRequest request) =>
    WgpuDrawing.open(request: request, stages: webGpuEngineShaders);

/// Everything a windowed program has while it runs, handed to its setup:
/// the scene it fills, the camera it looks through, the loop it adds its
/// systems to, the input the window writes into.
final class WindowedApp {
  WindowedApp._({
    required this.window,
    required this.device,
    required this.renderer,
    required this.loop,
    required this.windowInput,
  });

  /// The window the frames are shown in.
  final NativeWindow window;

  /// The device the frames are drawn on.
  final GraphicsDevice device;

  /// The renderer drawing [scene] through [camera] each displayed frame.
  final Renderer renderer;

  /// The fixed-step loop: a game adds its systems here, a step system for
  /// what the simulation does and a frame system (`LoopPhase.camera`) for
  /// what follows the display.
  final EngineLoop loop;

  /// The translator of the window's keys, mouse and gamepads into [input].
  final WindowInput windowInput;

  /// What the player is asking for: the loop's input, which the window's
  /// events are written into before each frame.
  InputState get input => loop.input;

  /// What is drawn.
  final Scene scene = Scene();

  /// What it is drawn through; replaced whole if a game has its own.
  CameraNode camera = CameraNode();

  /// How it is drawn, read every frame.
  RenderSettings settings = const RenderSettings();

  /// Whether a click in the window captures the cursor, so the mouse turns
  /// the look; true by default. Escape lets it go.
  bool isCursorCapturedOnClick = true;

  /// Whether Escape closes the window when the cursor is not captured; true
  /// by default.
  bool isClosedByEscape = true;

  /// Frames drawn and shown so far.
  int get framesShown => _framesShown;
  int _framesShown = 0;

  /// Whether the cursor is captured: hidden, held in the window, and
  /// turning the look as it moves.
  bool get isCursorCaptured => window.isCursorCaptured;

  set isCursorCaptured(bool captured) {
    window.isCursorCaptured = captured;
    windowInput
      ..isCursorCaptured = captured
      ..resetCursor();
  }

  /// Closes the window after this frame, which ends [runWindowed].
  void quit() => window.requestClose();

  /// What the app does with [event] before the input sees it: capture on a
  /// click, release or close on Escape, release when focus goes.
  void _onEvent(WindowEvent event) {
    switch (event) {
      case WindowMouseButtonEvent(button: WindowMouseButton.left, isDown: true)
          when isCursorCapturedOnClick && !isCursorCaptured:
        isCursorCaptured = true;
      case WindowKeyEvent(key: WindowKey.escape, isDown: true, isRepeat: false):
        if (isCursorCaptured) {
          isCursorCaptured = false;
        } else if (isClosedByEscape) {
          quit();
        }
      case WindowFocusEvent(isFocused: false) when isCursorCaptured:
        isCursorCaptured = false;
      case WindowCloseEvent():
        quit();
      default:
        break;
    }
    windowInput.handle(event);
  }
}

/// Opens a window, draws a scene into it with the wgpu device each
/// displayed frame, and steps a fixed-step [EngineLoop] between frames,
/// until the window is closed; then lets go of everything it opened and
/// returns, so a `main` that awaits it ends and the process exits.
///
/// [setup] fills the scene, places the camera and adds the game's systems
/// to the loop, once, before the first frame. The loop steps at [timing]'s
/// rate whatever the display's; [usesVsync] paces the frames to the
/// display.
///
/// The window's keys, mouse and gamepads are written into the loop's
/// [InputState] by a [WindowInput] before each frame: WASD and the arrows
/// move, the mouse turns the look while the cursor is captured (a click
/// captures it, Escape lets it go, and Escape again closes the window).
///
/// Throws [WindowUnavailableException] saying why when there is no window
/// to be had — a build without the window library, a machine with no
/// display — and the device's [DeviceUnavailableException] when there is
/// no GPU to draw it with; either way nothing is left open.
///
/// [keys] binds keys to actions in place of [WindowInput.defaultKeys].
///
/// [windowSystem] and [openDevice] stand in for GLFW and the wgpu device,
/// for a test of what happens without them.
Future<void> runWindowed({
  required FutureOr<void> Function(WindowedApp app) setup,
  WindowSettings window = const WindowSettings(),
  WorldTiming timing = const WorldTiming(),
  bool usesVsync = true,
  Map<int, GameAction>? keys,
  WindowSystem Function()? windowSystem,
  DeviceOpener openDevice = openWgpuDevice,
}) async {
  final system = (windowSystem ?? GlfwWindowSystem.new)();
  NativeWindow? opened;
  GraphicsDevice? device;
  WgpuSurface? surface;
  Renderer? renderer;
  try {
    final shown = opened = system.createWindow(window);
    final width = math.max(1, shown.framebufferWidth);
    final height = math.max(1, shown.framebufferHeight);
    final drawing = device = await openDevice(
      DeviceRequest(width: width, height: height, label: 'flutter3d_window'),
    );
    final screen = surface = WgpuDrawing.createSurface(
      drawing,
      shown.handle,
      width: width,
      height: height,
      usesVsync: usesVsync,
    );
    final drawer = renderer = Renderer.create(device: drawing);
    final input = InputState();
    final app = WindowedApp._(
      window: shown,
      device: drawing,
      renderer: drawer,
      loop: EngineLoop(input: input, timing: timing),
      windowInput: WindowInput(input, keys: keys),
    );
    await setup(app);
    final clock = Stopwatch()..start();
    var last = clock.elapsedMicroseconds;
    while (!shown.isCloseRequested) {
      for (final event in shown.poll()) {
        app._onEvent(event);
        if (event case WindowResizeEvent(:final width, :final height)
            when width > 0 && height > 0) {
          screen.resize(width, height);
        }
      }
      if (shown.isCloseRequested) break;
      final now = clock.elapsedMicroseconds;
      final seconds = (now - last) / Duration.microsecondsPerSecond;
      last = now;
      app.windowInput.handleGamepads(system.gamepads(), seconds);
      app.loop.frame(seconds);
      final frameWidth = shown.framebufferWidth;
      final frameHeight = shown.framebufferHeight;
      // A window wholly covered, or minimised, is given nothing to draw
      // into: asking for it anyway would wait on the surface each frame.
      final drawn = frameWidth > 0 && frameHeight > 0 && shown.isVisible;
      if (drawn) {
        final frame = drawer.render(
          width: frameWidth,
          height: frameHeight,
          scene: app.scene,
          views: <CameraView>[CameraView(camera: app.camera)],
          settings: app.settings,
        );
        if (screen.present(frame.frame)) app._framesShown++;
      }
      // The rest of the program's work — timers, streams, futures — runs
      // between frames; a window not drawn waits here rather than spinning.
      await Future<void>.delayed(
        drawn ? Duration.zero : const Duration(milliseconds: 50),
      );
    }
  } finally {
    renderer?.dispose();
    surface?.dispose();
    device?.dispose();
    opened?.dispose();
    system.dispose();
  }
}
