/// The window system over GLFW, through `window_bindings.dart`.
library;

import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart'
    show WgpuMetalLayer, WgpuWindowHandle;

import 'window.dart';
import 'window_bindings.dart' as c;
import 'window_events.dart';

/// Why a refusal's text was cut, and where.
const int _errorCapacity = 1024;

/// Events read from a window in one poll, at most; the rest wait for the
/// next.
const int _pollCapacity = 256;

/// The platform's windowing through GLFW: macOS today, where the build hook
/// links GLFW in.
///
/// **One at a time, for the process.** GLFW is process-wide, and on macOS it
/// runs on the main thread, which starting it borrows from the Dart VM until
/// [dispose] gives it back. A program that ends without disposing gets it
/// back from a finalizer when its isolates end.
final class GlfwWindowSystem extends WindowSystem implements Finalizable {
  /// The windowing, started.
  ///
  /// Throws [WindowUnavailableException] saying why where it cannot start:
  /// a build without the window library, a library of another ABI, or a
  /// platform whose windowing would not start (no display).
  factory GlfwWindowSystem() {
    if (_running) {
      throw StateError(
        'GLFW is already running in this process: dispose the first '
        'GlfwWindowSystem before starting another',
      );
    }
    final int abi;
    try {
      abi = c.f3d_window_abi_version();
    } on ArgumentError catch (_, stack) {
      Error.throwWithStackTrace(
        const WindowUnavailableException(
          'there is no window library in this build: GLFW was not linked '
          'for this target (only macOS has it so far), or could not be '
          'fetched when the build hook ran',
        ),
        stack,
      );
    }
    if (abi != c.windowAbiVersion) {
      throw WindowUnavailableException(
        'the window library speaks ABI $abi and this build '
        '${c.windowAbiVersion}',
      );
    }
    final error = calloc<Uint8>(_errorCapacity);
    try {
      if (c.f3d_window_init(error, _errorCapacity) == 0) {
        throw WindowUnavailableException(
          'the platform\'s windowing would not start: ${_text(error)}',
        );
      }
    } finally {
      calloc.free(error);
    }
    _running = true;
    final system = GlfwWindowSystem._();
    _release.attach(system, nullptr, detach: system);
    return system;
  }

  GlfwWindowSystem._();

  static bool _running = false;

  static final NativeFinalizer _release = NativeFinalizer(
    c.windowReleaseAddress,
  );

  bool _disposed = false;
  final Set<_GlfwWindow> _windows = <_GlfwWindow>{};

  final Pointer<Int32> _slots = calloc<Int32>(c.gamepadSlots);
  final Pointer<Float> _axes = calloc<Float>(c.gamepadSlots * c.gamepadAxes);
  final Pointer<Uint8> _buttons = calloc<Uint8>(
    c.gamepadSlots * c.gamepadButtons,
  );

  void _checkLive() {
    if (_disposed) throw StateError('the GLFW window system was disposed');
  }

  @override
  NativeWindow createWindow(WindowSettings settings) {
    _checkLive();
    final title = settings.title.toNativeUtf8();
    final error = calloc<Uint8>(_errorCapacity);
    try {
      final pointer = c.f3d_window_create(
        settings.width,
        settings.height,
        title.cast(),
        settings.isAlwaysOnTop ? c.windowOnTop : 0,
        error,
        _errorCapacity,
      );
      if (pointer == nullptr) {
        throw WindowUnavailableException('no window was made: ${_text(error)}');
      }
      final window = _GlfwWindow(this, pointer);
      if (window.handle case WgpuMetalLayer(layer: 0)) {
        window.dispose();
        throw const WindowUnavailableException(
          'the window has no native surface a GPU can draw into on this '
          'platform',
        );
      }
      _windows.add(window);
      return window;
    } finally {
      calloc
        ..free(title)
        ..free(error);
    }
  }

  @override
  List<GamepadState> gamepads() {
    _checkLive();
    final count = c.f3d_window_gamepads(_slots, _axes, _buttons);
    return <GamepadState>[
      for (var i = 0; i < count; i++)
        GamepadState(
          slot: _slots[i],
          axes: <double>[
            for (var a = 0; a < c.gamepadAxes; a++)
              _axes[i * c.gamepadAxes + a],
          ],
          buttons: <bool>[
            for (var b = 0; b < c.gamepadButtons; b++)
              _buttons[i * c.gamepadButtons + b] != 0,
          ],
        ),
    ];
  }

  @override
  void dispose() {
    if (_disposed) return;
    for (final window in _windows.toList()) {
      window.dispose();
    }
    c.f3d_window_terminate();
    _release.detach(this);
    calloc
      ..free(_slots)
      ..free(_axes)
      ..free(_buttons);
    _disposed = true;
    _running = false;
  }
}

String _text(Pointer<Uint8> bytes) {
  var n = 0;
  while (n < _errorCapacity && bytes[n] != 0) {
    n++;
  }
  return utf8.decode(bytes.asTypedList(n), allowMalformed: true);
}

final class _GlfwWindow extends NativeWindow {
  _GlfwWindow(this._system, this._pointer);

  final GlfwWindowSystem _system;
  Pointer<c.F3dWindow> _pointer;
  final Pointer<c.F3dWindowEvent> _events = calloc<c.F3dWindowEvent>(
    _pollCapacity,
  );
  final Pointer<Int32> _size = calloc<Int32>(2);
  bool _captured = false;

  Pointer<c.F3dWindow> get _live {
    if (_pointer == nullptr) throw StateError('the window was disposed');
    return _pointer;
  }

  @override
  late final WgpuWindowHandle handle = () {
    final display = calloc<Uint64>();
    final window = calloc<Uint64>();
    try {
      final kind = c.f3d_window_native(_live, display, window);
      return switch (kind) {
        c.nativeMetalLayer => WgpuWindowHandle.metalLayer(window.value),
        c.nativeXlib => WgpuWindowHandle.xlib(
          display: display.value,
          window: window.value,
        ),
        c.nativeWayland => WgpuWindowHandle.wayland(
          display: display.value,
          surface: window.value,
        ),
        c.nativeWin32 => WgpuWindowHandle.win32(
          hinstance: display.value,
          hwnd: window.value,
        ),
        _ => const WgpuWindowHandle.metalLayer(0),
      };
    } finally {
      calloc
        ..free(display)
        ..free(window);
    }
  }();

  void _readSize() => c.f3d_window_framebuffer_size(_live, _size);

  @override
  int get framebufferWidth {
    _readSize();
    return _size[0];
  }

  @override
  int get framebufferHeight {
    _readSize();
    return _size[1];
  }

  @override
  bool get isVisible => c.f3d_window_is_visible(_live) != 0;

  @override
  void resize(int width, int height) =>
      c.f3d_window_set_size(_live, width, height);

  @override
  bool get isCloseRequested => c.f3d_window_should_close(_live) != 0;

  @override
  void requestClose() => c.f3d_window_set_should_close(_live, 1);

  @override
  bool get isCursorCaptured => _captured;

  @override
  set isCursorCaptured(bool captured) {
    if (captured == _captured) return;
    c.f3d_window_set_cursor_captured(_live, captured ? 1 : 0);
    _captured = captured;
  }

  @override
  set title(String title) {
    final text = title.toNativeUtf8();
    try {
      c.f3d_window_set_title(_live, text.cast());
    } finally {
      calloc.free(text);
    }
  }

  @override
  List<WindowEvent> poll() {
    final pointer = _live;
    final events = <WindowEvent>[];
    while (true) {
      final n = c.f3d_window_poll(pointer, _events, _pollCapacity);
      for (var i = 0; i < n; i++) {
        final e = _events[i];
        final event = switch (e.kind) {
          c.eventKey => WindowKeyEvent(
            e.code,
            isDown: e.action != 0,
            isRepeat: e.action == 2,
            modifiers: e.mods,
          ),
          c.eventMouseButton => WindowMouseButtonEvent(
            e.code,
            isDown: e.action != 0,
          ),
          c.eventCursor => WindowCursorEvent(e.x, e.y),
          c.eventScroll => WindowScrollEvent(e.x, e.y),
          c.eventResize => WindowResizeEvent(e.code, e.action),
          c.eventFocus => WindowFocusEvent(isFocused: e.code != 0),
          c.eventClose => const WindowCloseEvent(),
          // A kind a later library reports and this build does not know.
          _ => null,
        };
        if (event != null) events.add(event);
      }
      if (n < _pollCapacity) return events;
    }
  }

  @override
  void dispose() {
    if (_pointer == nullptr) return;
    c.f3d_window_destroy(_pointer);
    _pointer = nullptr;
    calloc
      ..free(_events)
      ..free(_size);
    _system._windows.remove(this);
  }
}
