import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:path/path.dart' as p;

import 'backend.dart';
import 'golden_scene.dart';
import 'golden_scenes.dart';
import 'golden_store.dart';
import 'png.dart';

/// Renders one [GoldenScene] and compares it against a stored reference.
///
/// Runs inside the app rather than under `flutter test`, because the test runner
/// is headless and every pixel here comes from a real Metal device. That is not
/// an inconvenience to work around — it is the point. The shader bundle format
/// is tied to the Flutter version, so the failure this guards against is an SDK
/// update quietly changing what the GPU produces, and only the GPU can show it.
///
/// Driven by `FLUTTER3D_GOLDEN=<name>` in the environment, with
/// `FLUTTER3D_GOLDEN_UPDATE=true` to record instead of compare and
/// `FLUTTER3D_GOLDEN_DIR` naming the reference directory. The process exits 0 on
/// a match and 1 on a mismatch, so `tool/golden.sh` can launch the built
/// application once per scene and read the code. The same three names still work
/// as `--dart-define`s for a run driven by hand, but the environment is what the
/// harness uses, because a define is a compile-time input and seventy-nine
/// of them are seventy-nine builds.
final class GoldenRunner {
  GoldenRunner._(this.scene, {required this.update, required this.directory})
    : _say = printLine,
      _exit = finish;

  /// A runner for [scene] that says its verdict through [say] and ends
  /// through [exit] rather than printing and leaving the process, so a test
  /// can read what a frame settles.
  @visibleForTesting
  GoldenRunner.forTest(
    this.scene, {
    this.update = false,
    this.directory = '',
    required this._say,
    required this._exit,
  });

  /// The scene this run draws, picked by `FLUTTER3D_GOLDEN`.
  final GoldenScene scene;

  /// Whether the capture is recorded as the reference rather than compared to
  /// it.
  final bool update;

  /// Where the reference images live, from `FLUTTER3D_GOLDEN_DIR`; empty in a
  /// browser, where they come over HTTP.
  final String directory;

  /// The occlusion method this run draws with — `C2`, `C3`. None unless
  /// `FLUTTER3D_GOLDEN_OCCLUSION` (or `?occlusion=` in a browser) names one;
  /// with one named, every mesh is marked an occluder and the run compares
  /// against the ordinary references, since occlusion must move no pixel.
  /// Recording with it set would record what it was meant to be checked
  /// against, so an update run ignores it.
  OcclusionMode get occlusion => update
      ? OcclusionMode.none
      : switch (occlusionOverride) {
          'software' => OcclusionMode.software,
          'hiZ' => OcclusionMode.hiZ,
          _ => OcclusionMode.none,
        };

  /// Fraction of pixels allowed to differ beyond [channelTolerance].
  ///
  /// **Zero**, and it was not always. It stood at 0.002 — 345 pixels of this
  /// frame — on the argument that MSAA resolve order and the driver's own
  /// floating-point choices move a handful of edge pixels between runs. The
  /// measurement says otherwise: every scene has reported *0 of 172800*
  /// differing since the composite became a node, so the slack was never
  /// absorbing driver noise. It was absorbing changes, and it absorbed a real
  /// shader change for two commits before anybody read a count.
  ///
  /// What the driver's noise actually moves is [channelTolerance], not this.
  /// `surface-buffer` regularly reports a worst channel of 3 while differing in
  /// no pixels at all — a value under the channel limit is not a differing
  /// pixel, so the count stays zero and the run stays honest. That is the knob
  /// that pays for hardware variance, and it stays where it is.
  static const double pixelTolerance = 0.0;

  /// How far one channel may move before a pixel counts as different.
  ///
  /// This is where driver variance is paid for, and why [pixelTolerance] does
  /// not have to. Eight is comfortably above the worst any scene has shown
  /// (three, on the surface buffer) and far below anything a person would call
  /// a change in the picture.
  static const int channelTolerance = 8;

  int _seen = 0;
  bool _done = false;
  Timer? _pump;

  final void Function(String line) _say;
  final Never Function(int code) _exit;

  /// Null unless `FLUTTER3D_GOLDEN` names a scene.
  static GoldenRunner? fromEnvironment() {
    // The URL wins where there is one, so a single web build can be walked
    // through every scene. Empty everywhere means this is not a golden run.
    const defined = String.fromEnvironment('FLUTTER3D_GOLDEN');
    final name = sceneOverride ?? defined;
    if (name.isEmpty) return null;

    final scene = goldenSceneNamed(name);
    if (scene == null) {
      printLine(
        'FLUTTER3D_GOLDEN: no scene named "$name". Known scenes:\n'
        '${kGoldenScenes.map((s) => '  ${s.name}').join('\n')}',
      );
      finish(2);
    }

    // The store's answer wins where it has one, as with the scene and the
    // direction: a desktop run reads all three from the process environment so
    // that one build can be launched once per scene, and falls back to the
    // define when nothing set the variable.
    final configured =
        directoryOverride ??
        const String.fromEnvironment('FLUTTER3D_GOLDEN_DIR', defaultValue: '');
    // Only where a directory means something. In a browser the references come
    // over HTTP from the server that served the page, so there is no path to
    // validate — and demanding one is how a golden run in a browser ends before
    // it renders anything.
    if (needsReferenceDirectory &&
        (configured.isEmpty || !p.isAbsolute(configured))) {
      // Not a default worth guessing at. A macOS application bundle runs with
      // its working directory set to the root of the filesystem, so a relative
      // path here resolves somewhere unwritable and the failure arrives as a
      // permission error three seconds into a render.
      printLine(
        'FLUTTER3D_GOLDEN_DIR must be an absolute path to the reference '
        'directory. tool/golden.sh passes one; a bare `flutter run` has to be '
        'given it by hand.',
      );
      finish(2);
    }

    return GoldenRunner._(
      scene,
      // The store's answer wins where it has one. A desktop run takes the
      // direction from the environment and a browser run from the URL, for the
      // same reason on both: one build has to serve 124 scenes in both
      // directions, and anything the compiler sees is another build.
      update:
          updateOverride ??
          const bool.fromEnvironment('FLUTTER3D_GOLDEN_UPDATE'),
      directory: configured,
    );
  }

  /// Which frame to grab.
  ///
  /// Late enough for the model to have loaded and for the ticker to have settled;
  /// the scene's own clip time is pinned separately, so this only has to be
  /// "after everything is ready" rather than a specific moment.
  static const int captureFrame = 90;

  /// How often [drive] asks for a frame when none is under way.
  static const Duration pumpInterval = Duration(milliseconds: 16);

  /// Draws the run's frames on a timer instead of waiting for the display to
  /// ask for them.
  ///
  /// **A golden run must not need the screen.** A desktop application draws
  /// when the display link fires, which stops with a sleeping display, and
  /// when the engine reports the application hidden — nothing of it visible —
  /// the framework turns off the frames it schedules itself. A run whose
  /// window someone had covered by working in another application drew no
  /// frame after the moment it was covered and sat there until the harness
  /// gave up on it, half an hour a scene on the software backend. A warm-up frame is the one the engine runs without waiting for
  /// vsync, so asking for one whenever the scheduler is idle draws the scene
  /// whatever the window is doing. On macOS a golden run keeps its window off
  /// every screen on purpose (`MainFlutterWindow.swift`), so whether vsync
  /// reaches it at all is the window server's business and not the run's.
  /// Measured: with the application held hidden, a run without this stopped
  /// at its fifth frame, and with it drew all ninety and passed.
  ///
  /// A visible window still gets its vsync frames as well, and that changes
  /// no picture: everything a scene moves is keyed to the frame count or
  /// pinned, never to the clock, which is also why the warm-up frame's
  /// unchanged timestamp does not matter.
  void drive() {
    _pump ??= Timer.periodic(pumpInterval, (_) {
      if (_done) {
        _pump?.cancel();
        return;
      }
      final scheduler = SchedulerBinding.instance;
      if (scheduler.schedulerPhase == SchedulerPhase.idle) {
        scheduler.scheduleWarmUpFrame();
      }
    });
  }

  /// Stops what [drive] started; a run ends by leaving the process, so only a
  /// test needs this.
  @visibleForTesting
  void stop() => _pump?.cancel();

  /// Hands the runner a drawn frame; the [captureFrame]th is compared or
  /// recorded, and every other is ignored — unless the frame met a pipeline
  /// the device refused, which ends the run there.
  void offer(GraphicsDevice device, FrameResult frame) {
    if (_done) return;
    // **A refusal fails the scene on the frame that met it.** A frame is told
    // of a refused pipeline once, on the first frame that needed it, and the
    // draws behind it are skipped from then on — so by the capture frame the
    // list is empty and the picture is simply missing whatever that pipeline
    // drew. Compared, that passed against a reference recorded the same way;
    // recorded, it wrote one. A golden is a picture of the whole scene, and a
    // frame the device declined part of is not one.
    if (frame.pipelineRefusals case [final refusal, ...]) {
      _done = true;
      _say(
        'GOLDEN ${scene.name}: FAILED — ${refusal.message}, on frame '
        '${_seen + 1}, so the scene is neither recorded nor compared.',
      );
      _exit(1);
    }
    // **A held frame is not a frame of the scene.** When the GPU is behind by
    // every frame in flight the renderer draws nothing and hands back the last
    // picture again (`FramePacing.holdWhenBehind`), and its `frameIndex` stays
    // where it was. Everything a scene moves is keyed to that index, so
    // counting the held answer as a frame made the capture the frame before
    // the one the reference shows: the wheel a step behind, the jitter and
    // the history a sample short. A browser under load holds a frame now and
    // then and an idle one hardly ever does, which is why the temporal scenes
    // missed in a full pass and passed when run alone.
    if (frame.held) return;
    ++_seen;
    // A heartbeat for the harness, which reads a log that has stopped growing
    // as a stall. Lower case and without the scene's name, so that nothing
    // reading for `GOLDEN <scene>:` mistakes it for a verdict.
    // ignore: avoid_print
    print('golden frame $_seen of $captureFrame');
    if (_seen < captureFrame) return;
    _done = true;
    unawaited(_run(device, frame));
  }

  Future<void> _run(GraphicsDevice device, FrameResult frame) async {
    try {
      // Off the handle, not off an image: the texture carries its own
      // description, so this no longer needs the frame to have been turned
      // into something Flutter can draw before it can be measured.
      final target = frame.frame;
      if (target.width != scene.width || target.height != scene.height) {
        _say(
          'GOLDEN ${scene.name}: rendered ${target.width}x${target.height}, '
          'expected ${scene.width}x${scene.height}. The golden path must fix '
          'the render size, or the result depends on the window.',
        );
        _exit(1);
      }

      final actual = await device.readback(target);

      // Before the frame is recorded or compared, because a frame the device
      // refused part of is not a picture of the scene whatever it matches. The
      // browser backends refuse without throwing, and three references were
      // recorded that way: two black WebGPU frames and an empty WebGL2 splat
      // cloud, each under a budget wide enough to pass. Impeller and the
      // software backend have nothing to report here and answer null.
      final errors = await deviceErrors(device);
      if (errors != null) {
        _say(
          'GOLDEN ${scene.name}: FAILED — the device reported errors while '
          'drawing, so the frame is neither recorded nor compared. $errors',
        );
        _exit(1);
      }

      if (update) {
        final png = await encodePng(actual, target.width, target.height);
        final path = await writeReference(directory, scene.name, png!);
        _say('GOLDEN ${scene.name}: recorded $path');
        _exit(0);
      }

      final referenceBytes = await readReference(directory, scene.name);
      if (referenceBytes == null) {
        _say(
          'GOLDEN ${scene.name}: no reference at '
          '${describe(directory, scene.name)}. Record one with '
          'tool/golden.sh --update.',
        );
        _exit(1);
      }

      final expected = await _decode(referenceBytes);
      final result = _compare(expected, actual.buffer.asUint8List());

      if (result.withinTolerance) {
        _say(
          'GOLDEN ${scene.name}: PASS '
          '(${result.differing} of ${result.total} pixels differ, worst '
          '${result.worstChannel})',
        );
        _exit(0);
      }

      // The actual frame is written beside the reference so the two can be
      // opened side by side. A number alone does not say whether the lighting
      // shifted or the model moved.
      final png = await encodePng(actual, target.width, target.height);
      final actualPath = await writeActual(directory, scene.name, png!);

      _say(
        'GOLDEN ${scene.name}: FAIL — ${result.differing} of ${result.total} '
        'pixels differ by more than $channelTolerance '
        '(${(result.fraction * 100).toStringAsFixed(3)}%, limit '
        '${(pixelTolerance * 100).toStringAsFixed(3)}%), worst channel delta '
        '${result.worstChannel}.\n'
        '  expected ${describe(directory, scene.name)}\n'
        '  actual   $actualPath',
      );
      _exit(1);
    } catch (error, stack) {
      _say('GOLDEN ${scene.name}: threw $error\n$stack');
      _exit(2);
    }
  }

  /// The reference's bytes exactly as they were written, against the frame's
  /// exactly as the target held them — `png.dart` says why neither goes
  /// through `dart:ui` any more.
  Future<Uint8List> _decode(Uint8List png) async => decodePngBytes(png);

  _Comparison _compare(Uint8List expected, Uint8List actual) {
    if (expected.length != actual.length) {
      return _Comparison(
        differing: actual.length ~/ 4,
        total: actual.length ~/ 4,
        worstChannel: 255,
      );
    }

    var differing = 0;
    var worst = 0;
    for (var i = 0; i < actual.length; i += 4) {
      var delta = 0;
      // Alpha is compared too: a pass that stopped writing it would otherwise
      // go unnoticed until something tried to composite the result.
      for (var c = 0; c < 4; c++) {
        final d = (actual[i + c] - expected[i + c]).abs();
        if (d > delta) delta = d;
      }
      if (delta > worst) worst = delta;
      if (delta > channelTolerance) differing++;
    }

    return _Comparison(
      differing: differing,
      total: actual.length ~/ 4,
      worstChannel: worst,
    );
  }
}

final class _Comparison {
  const _Comparison({
    required this.differing,
    required this.total,
    required this.worstChannel,
  });

  final int differing;
  final int total;
  final int worstChannel;

  double get fraction => total == 0 ? 0.0 : differing / total;

  bool get withinTolerance => fraction <= GoldenRunner.pixelTolerance;
}

/// Where a golden run says what happened.
///
/// `print` rather than stdout/stderr: those are `dart:io`, and this runs in a
/// browser too. `flutter run` forwards print to the console the harness reads,
/// so the desktop path is unchanged.
void printLine(String message) {
  // ignore: avoid_print
  print(message);
  // And onto the page, where a browser can show it. See golden_store_web.dart:
  // print alone does not survive a release web build.
  reportLine(message);
}
