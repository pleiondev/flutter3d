/// The real window, where there is one: GLFW on the process's main thread
/// under `dart test`, as under `dart run` — borrowed, used, given back and
/// borrowed again — a resize the surface follows, and frames shown.
///
/// macOS only, as GLFW is so far; skipped where the windowing will not
/// start (no display), saying why.
// Not a step: the clock bounds how long a test waits for a real window's
// events.
// ignore_for_file: flutter3d_lints/step_reads_no_clock
@TestOn('mac-os')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show DeviceUnavailableException;
import 'package:flutter3d_window/flutter3d_window.dart';
import 'package:test/test.dart';

/// A small window kept above the others, so a test run while the user works
/// on is not covered, and so drawn.
const WindowSettings _small = WindowSettings(
  title: 'flutter3d_window test',
  width: 320,
  height: 200,
  isAlwaysOnTop: true,
);

/// The windowing, or null after skipping the test when it will not start.
GlfwWindowSystem? _start() {
  try {
    return GlfwWindowSystem();
  } on WindowUnavailableException catch (refused) {
    markTestSkipped('no window here: ${refused.message}');
    return null;
  }
}

/// Polls [window] until [found] says yes, for at most [seconds].
Future<List<WindowEvent>> _pollUntil(
  NativeWindow window,
  bool Function(List<WindowEvent> seen) found, {
  double seconds = 5.0,
}) async {
  final seen = <WindowEvent>[];
  final clock = Stopwatch()..start();
  while (clock.elapsedMilliseconds < seconds * 1000) {
    seen.addAll(window.poll());
    if (found(seen)) return seen;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return seen;
}

void main() {
  test('the main thread is borrowed, given back and borrowed again', () async {
    // Mutation: leave the main thread serving after dispose, or never
    // restore the signal's handler, and the second start hangs or is
    // refused, and the process never exits.
    for (var round = 0; round < 2; round++) {
      final system = _start();
      if (system == null) return;
      try {
        final window = system.createWindow(_small);
        expect(window.framebufferWidth, greaterThan(0));
        await _pollUntil(window, (_) => false, seconds: 0.2);
        window.dispose();
      } finally {
        system.dispose();
      }
    }
  });

  test(
    'a SIGUSR2 sent to the process while a window is open ends nothing',
    () async {
      // Mutation: serve the mailbox from whichever thread the signal lands
      // on, or leave its default, and a `kill -USR2` stops the borrowed main
      // thread serving (the next call waits for ever) or ends the process.
      final system = _start();
      if (system == null) return;
      try {
        final window = system.createWindow(_small);
        await _pollUntil(window, (_) => false, seconds: 0.2);
        expect(Process.killPid(pid, ProcessSignal.sigusr2), isTrue);
        await _pollUntil(window, (_) => false, seconds: 0.3);
        window.resize(360, 220);
        final seen = await _pollUntil(
          window,
          (events) => events.any((e) => e is WindowResizeEvent),
        );
        expect(seen.whereType<WindowResizeEvent>(), isNotEmpty);
        window.dispose();
      } finally {
        system.dispose();
      }
    },
  );

  test('a resize reaches the framebuffer and arrives as an event', () async {
    // Mutation: drop the framebuffer callback, or report the window's
    // screen size for the framebuffer's, and the surface stays at the old
    // size or draws at the wrong scale.
    final system = _start();
    if (system == null) return;
    try {
      final window = system.createWindow(_small);
      final scale = window.framebufferWidth / _small.width;
      await _pollUntil(window, (_) => false, seconds: 0.2);
      window.resize(400, 260);
      final seen = await _pollUntil(
        window,
        (events) => events.any((e) => e is WindowResizeEvent),
      );
      final resized = seen.whereType<WindowResizeEvent>().last;
      expect(resized.width, (400 * scale).round());
      expect(resized.height, (260 * scale).round());
      expect(
        (window.framebufferWidth, window.framebufferHeight),
        (resized.width, resized.height),
      );
      window.dispose();
    } finally {
      system.dispose();
    }
  });

  test('runWindowed shows frames, and goes on after a resize', () async {
    // Mutation: skip the surface's resize on the event, or present while
    // the window is covered and wait on it, and no frame is shown after
    // the resize, or the loop stalls.
    var skipped = false;
    var before = 0;
    var after = 0;
    (int, int)? framebuffer;
    try {
      await runWindowed(
        window: _small,
        // The loop yields to the event loop between frames, so timers
        // run while the window is up.
        setup: (app) {
          Timer(const Duration(milliseconds: 800), () {
            before = app.framesShown;
            app.window.resize(400, 260);
          });
          Timer(const Duration(milliseconds: 1800), () {
            after = app.framesShown - before;
            framebuffer = (
              app.window.framebufferWidth,
              app.window.framebufferHeight,
            );
            app.quit();
          });
        },
      );
    } on WindowUnavailableException catch (refused) {
      skipped = true;
      markTestSkipped('no window here: ${refused.message}');
    } on DeviceUnavailableException catch (refused) {
      skipped = true;
      markTestSkipped('no GPU here: ${refused.message}');
    }
    if (skipped) return;
    expect(before, greaterThan(0), reason: 'frames before the resize');
    expect(after, greaterThan(0), reason: 'frames after the resize');
    expect(framebuffer!.$1 / framebuffer!.$2, closeTo(400 / 260, 0.02));
  });
}
