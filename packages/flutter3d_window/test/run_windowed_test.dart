/// What `runWindowed` does where there is no window or no GPU: refuses,
/// saying why, and leaves nothing open — without opening either.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart' show WgpuWindowHandle;
import 'package:flutter3d_window/flutter3d_window.dart';
import 'package:test/test.dart';

/// A window system that makes [_Window]s, or refuses with [refusal].
final class _Windows extends WindowSystem {
  _Windows({this.refusal});

  final String? refusal;
  final List<_Window> opened = <_Window>[];
  bool disposed = false;

  @override
  NativeWindow createWindow(WindowSettings settings) {
    final why = refusal;
    if (why != null) throw WindowUnavailableException(why);
    final window = _Window();
    opened.add(window);
    return window;
  }

  @override
  List<GamepadState> gamepads() => const <GamepadState>[];

  @override
  void dispose() => disposed = true;
}

final class _Window extends NativeWindow {
  bool disposed = false;

  @override
  WgpuWindowHandle get handle => const WgpuWindowHandle.metalLayer(1);

  @override
  int get framebufferWidth => 64;

  @override
  int get framebufferHeight => 48;

  @override
  bool get isVisible => true;

  @override
  void resize(int width, int height) {}

  @override
  bool get isCloseRequested => false;

  @override
  void requestClose() {}

  @override
  bool isCursorCaptured = false;

  @override
  set title(String title) {}

  @override
  List<WindowEvent> poll() => const <WindowEvent>[];

  @override
  void dispose() => disposed = true;
}

void main() {
  test('no window: the refusal says why, and nothing more is opened', () async {
    // Mutation: open the device before the window, or swallow the refusal,
    // and a machine with no display opens a GPU for nothing or hangs.
    var devices = 0;
    var setUps = 0;
    final windows = _Windows(
      refusal: 'the platform\'s windowing would not start: no display',
    );
    await expectLater(
      runWindowed(
        setup: (_) => setUps++,
        windowSystem: () => windows,
        openDevice: (_) async {
          devices++;
          throw StateError('not reached');
        },
      ),
      throwsA(
        isA<WindowUnavailableException>().having(
          (e) => e.message,
          'message',
          contains('no display'),
        ),
      ),
    );
    expect(devices, 0);
    expect(setUps, 0);
    expect(windows.disposed, isTrue, reason: 'the windowing is ended');
  });

  test('a system that cannot start is the refusal itself', () async {
    // Mutation: catch the system's own refusal and go on, and the loop
    // runs against a window system that is not there.
    await expectLater(
      runWindowed(
        setup: (_) {},
        windowSystem: () => throw const WindowUnavailableException(
          'there is no window library in this build',
        ),
      ),
      throwsA(isA<WindowUnavailableException>()),
    );
  });

  test('no GPU: the device\'s refusal, and the window is closed', () async {
    // Mutation: leave the window open when the device refuses, and the
    // program ends with a window nobody draws and a main thread never
    // given back.
    var setUps = 0;
    final windows = _Windows();
    DeviceRequest? asked;
    await expectLater(
      runWindowed(
        setup: (_) => setUps++,
        windowSystem: () => windows,
        openDevice: (request) async {
          asked = request;
          throw const DeviceUnavailableException(
            'wgpu-native found no adapter on metal on this machine',
            backend: 'wgpu',
          );
        },
      ),
      throwsA(
        isA<DeviceUnavailableException>().having(
          (e) => e.message,
          'message',
          contains('found no adapter'),
        ),
      ),
    );
    expect((asked?.width, asked?.height), (64, 48), reason: 'the framebuffer');
    expect(setUps, 0);
    expect(windows.opened.single.disposed, isTrue);
    expect(windows.disposed, isTrue);
  });

  test('a device that is not wgpu\'s cannot show the window', () async {
    // Mutation: present through a device that has no surface, and the
    // frames go nowhere without a word.
    final windows = _Windows();
    final fake = FakeBackend();
    await expectLater(
      runWindowed(
        setup: (_) {},
        windowSystem: () => windows,
        openDevice: (_) async => fake,
      ),
      throwsA(
        isA<DeviceUnavailableException>().having(
          (e) => e.message,
          'message',
          contains('not the wgpu drawing device'),
        ),
      ),
    );
    expect(windows.opened.single.disposed, isTrue);
    expect(windows.disposed, isTrue);
  });
}
