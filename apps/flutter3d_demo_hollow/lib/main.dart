// Not a fixed step: `portableStepExempt and repeatableStepExempt` in
// tool/structure/repository.dart says why for this file.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Cobble Hollow: a stone-age valley on the physics core.
///
///     flutter run -d macos
///
/// A river runs over a plateau and falls into a lagoon, a quarry waits for
/// a crane, and a volcano in the corner sets the village alight now and
/// then. Everything in it is the physics core's: the river and the lava are
/// shallow liquids, the fires the core's heat, the car and the crane its
/// vehicle and multibody.
///
/// The keys write an [InputState] and the valley's step reads only that, so
/// a run is its tape: F5 writes the run so far to a `.f3drun`, F9 plays the
/// saved one back from its start and checks it against its own checkpoints.
/// V takes the eye off the car and turns it round the falls, where the
/// river drops off the plateau as one sheet; V again brings it back.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_audio/flutter3d_audio.dart';
import 'package:flutter3d_effects/flutter3d_effects.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show
        ActionBinding,
        ActionInput,
        ActionMap,
        AxisComposite,
        Bindings,
        DemoFile,
        DemoRecording,
        DemoReplay,
        GameEffect,
        Accommodations,
        InputSource,
        replayDemoOnLoop;
import 'package:flutter3d_game_ui/settings.dart' show PlayerSettings;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show NativeWorld, preparePhysics, usePhysics;
import 'package:flutter3d_post/flutter3d_post.dart' show ShockwaveAddon;
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show
        Divergence,
        EngineLoop,
        EventDivergence,
        GameAction,
        InputState,
        ReplayException,
        Snapshot,
        StateDigest;

import 'src/eye.dart';
import 'src/looks.dart';
import 'src/show.dart';
import 'src/sound.dart';
import 'src/staging.dart';

/// Which build wrote a `.f3drun`: whatever the release passes in, `dev`
/// otherwise — the convention every demo here keeps.
const String _buildStamp = String.fromEnvironment(
  'FLUTTER3D_BUILD_STAMP',
  defaultValue: 'dev',
);

/// What each key asks of the valley, as an action map over
/// [HollowActions.set]. Held keys hold an action; the others are pressed once
/// and read by the next step. The crane's neck and swing are axes, each on
/// two keys.
ActionMap hollowControls() {
  InputSource key(LogicalKeyboardKey key) => InputSource.key(key.keyId);
  return ActionMap(
    actions: HollowActions.set,
    buttons: Bindings(<InputSource, GameAction>{
      key(LogicalKeyboardKey.keyW): GameAction.moveForward,
      key(LogicalKeyboardKey.keyS): GameAction.moveBack,
      key(LogicalKeyboardKey.keyA): GameAction.moveLeft,
      key(LogicalKeyboardKey.keyD): GameAction.moveRight,
      key(LogicalKeyboardKey.space): HollowActions.brake,
      key(LogicalKeyboardKey.keyE): HollowActions.act,
      key(LogicalKeyboardKey.keyR): HollowActions.rightUp,
      key(LogicalKeyboardKey.keyC): HollowActions.crane,
      key(LogicalKeyboardKey.keyG): HollowActions.grab,
    }),
    axes: <ActionBinding>[
      AxisComposite(
        HollowActions.lift,
        negative: key(LogicalKeyboardKey.keyK),
        positive: key(LogicalKeyboardKey.keyI),
      ),
      AxisComposite(
        HollowActions.swing,
        negative: key(LogicalKeyboardKey.keyL),
        positive: key(LogicalKeyboardKey.keyJ),
      ),
    ],
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await preparePhysics();
  runApp(const HollowApp());
}

/// The application: one screen.
class HollowApp extends StatelessWidget {
  /// The valley, drawn through [device] when one is handed in and through
  /// the platform's own otherwise; [onEngine] is told the engine the view
  /// made, once.
  ///
  /// [show] says what the valley shows and sounds beyond the run itself:
  /// every part off a phone and none on one, unless told.
  const HollowApp({
    super.key,
    this.device,
    this.onEngine,
    this.show,
    this.onRun,
  });

  /// A device for the view to borrow instead of opening one: what a test
  /// with no GPU hands in.
  final GraphicsDevice? device;

  /// Told the engine once the view has made it, before the valley is built.
  final void Function(Flutter3dEngine engine)? onEngine;

  /// Told the run and the loop it is installed in, once the valley is
  /// built: what a test records a run from and plays one back into.
  final void Function(HollowRun run, EngineLoop loop)? onRun;

  /// The show's parts; null for what the player's quality preset allows
  /// ([HollowShowSettings.forQuality]), read once their settings are.
  final HollowShowSettings? show;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Cobble Hollow',
    debugShowCheckedModeBanner: false,
    home: _HollowScreen(
      device: device,
      onEngine: onEngine,
      onRun: onRun,
      show: show,
    ),
  );
}

/// Draws the valley through a [Flutter3dView] and runs it in the view's loop.
class _HollowScreen extends StatefulWidget {
  const _HollowScreen({
    required this.device,
    required this.onEngine,
    required this.show,
    required this.onRun,
  });

  final GraphicsDevice? device;
  final void Function(Flutter3dEngine engine)? onEngine;
  final HollowShowSettings? show;
  final void Function(HollowRun run, EngineLoop loop)? onRun;

  @override
  State<_HollowScreen> createState() => _HollowScreenState();
}

class _HollowScreenState extends State<_HollowScreen> {
  /// Where the sun shines along: low from the south-west, an afternoon.
  static Vector3 get _sunAlong => Vector3(0.45, -0.6, -0.65);

  final CameraNode _camera = CameraNode(name: 'eye');

  /// The valley's scene: the sky's light in the shade, and what the warm
  /// ground throws back into it — not the blue of the sky alone — and the
  /// sun.
  late final Scene _scene = Scene()
    ..ambientIntensity = 0.6 * LightNode.legacyUnit
    ..ambientColor = LinearColor(0.86, 0.88, 0.94)
    ..add(
      LightNode(name: 'sun', intensity: 2.0 * LightNode.legacyUnit)
        ..setLocalForward(_sunAlong),
    )
    ..add(_camera);

  final FocusNode _keyboard = FocusNode();

  /// The rings across the picture, among the view's plugins, unless the show
  /// was asked for without them; the preset decides each ring
  /// (`ringsAllowed`).
  late final ShockwaveAddon? _shockwaves = (widget.show?.shockwaves ?? true)
      ? ShockwaveAddon()
      : null;

  /// The player's saved choices, read once; the show is made after them, so
  /// its parts are the preset's rather than the defaults'.
  late final Future<void> _settingsRead = _player.load();

  /// The show over the run, once the run is built.
  HollowShow? _show;
  void Function()? _stopHearing;

  /// The valley, once it is built on the view's device.
  HollowRun? _run;
  Object? _error;

  /// The valley's loop: its fixed steps, phase by phase, then the frame —
  /// the view's, with the run installed into it once the run is built.
  ///
  /// **A stall is the loop's own to clamp now.** The valley's loop used to
  /// accept a thirtieth of a second of a long frame; the view's accepts a
  /// quarter and runs five steps of it at most, announcing the rest. Either
  /// way a stall in the window is not a flood in the valley, and the steps a
  /// run is recorded in are the same steps.
  EngineLoop? _loop;

  /// What the keys ask of the valley, which its step alone reads.
  final InputState _input = InputState();

  /// The keys, as [hollowControls] binds them.
  final ActionMap _controls = hollowControls();

  /// The crane's two axes from their keys.
  late final ActionInput _axes = ActionInput(state: _input, map: _controls);

  /// Bumped once a frame, after the loop has run: what the panel is rebuilt
  /// on, so the view itself is not rebuilt each frame.
  final ValueNotifier<int> _frames = ValueNotifier<int>(0);

  /// Drops every held key and axis — a lost focus never sends the key-ups.
  void _letGo() {
    _input.clear();
    _axes.letGo();
  }

  /// The valley's own `.f3drun`, on disk, and the run being written into it
  /// from the moment the valley opened.
  final DemoFile _runs = DemoFile(appName: 'hollow');
  DemoRecording? _recording;
  Registration? _attached;
  void Function()? _stopCheckpoints;

  /// What the window last said about the run file, beside what the valley
  /// says: a line of its own, since the valley's words are its state.
  String _told = '';

  /// The speakers, once open — or never, on a machine with no sound — and
  /// what the valley plays through them.
  Speakers? _speakers;
  HollowSound? _sound;
  final AudioListener _listener = AudioListener();

  /// What the eye follows: the car, or the falls once V is pressed.
  HollowEye _eye = HollowEye.car;

  /// Where the eye looks from: round behind the car, or round the falls, by
  /// [_yaw], up by [_pitch], [_distance] off.
  double _yaw = HollowEye.car.start.yaw,
      _pitch = HollowEye.car.start.pitch,
      _distance = HollowEye.car.start.distance;

  /// V: the eye switched between the car and the falls, from where the
  /// other one starts.
  void _switchEye() {
    _eye = _eye.next;
    final start = _eye.start;
    _yaw = start.yaw;
    _pitch = start.pitch;
    _distance = start.distance;
  }

  /// How the valley is drawn: a blue sky over it, no bloom, and the
  /// afternoon's exposure.
  static final RenderSettings _settings = RenderSettings(
    exposure: 0.7,
    bloom: const BloomSettings(enabled: false),
    sky: SkySettings(
      enabled: true,
      zenith: LinearColor(0.22, 0.42, 0.78),
      horizon: LinearColor(0.68, 0.79, 0.92),
      nadir: LinearColor(0.30, 0.32, 0.30),
    ),
  );

  /// What the player chose, and the panel they choose it in: the quality
  /// preset, their colour vision, high contrast and captions.
  late final PlayerSettings _player = PlayerSettings(
    appName: 'flutter3d_demo_hollow',
    table: HollowShowSettings.qualityTable,
    phone:
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS,
    onChanged: () {
      if (mounted) setState(() {});
    },
  );

  @override
  void initState() {
    super.initState();
    // A key held when the window went away never comes up.
    _keyboard.addListener(() {
      if (!_keyboard.hasFocus) _letGo();
    });
    unawaited(_settingsRead);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _player.useSystem(Accommodations.of(context));
  }

  /// The view's device is open: the valley is built on it, in the view's
  /// scene, and installed into the view's loop.
  void _engineReady(Flutter3dEngine engine) {
    engine.view.clearColor = LinearColor.fromSrgb(0.62, 0.76, 0.9, 1.0);
    _player.useDevice(engine.device);
    widget.onEngine?.call(engine);
    unawaited(_open(engine));
  }

  Future<void> _open(Flutter3dEngine engine) async {
    try {
      final device = engine.device;
      final looks = await HollowLooks.load(device);
      // A phone draws less of the water and the fire, unless its player
      // picked high.
      final light = !_player.quality.row.fullElements;
      final elements =
          await Elements.adopt(
              NativeWorld(),
              device: device,
              renderer: engine.renderer,
              scene: _scene,
              load: rootBundle.load,
              quality: ElementsQuality.of(phone: light),
              hearing: (world) => PhysicsHearing(
                world,
                fireScale: const HearingScale(
                  quiet: 500.0,
                  loud: 5e5,
                  reference: 2e4,
                ),
                fallScale: const HearingScale(
                  quiet: 50.0,
                  loud: 1e5,
                  reference: 5e3,
                ),
                splashScale: const HearingScale(
                  quiet: 20.0,
                  loud: 2e4,
                  reference: 2e3,
                ),
              ),
            )
            ..sun(
              along: _sunAlong,
              color: LinearColor(2.0, 1.9, 1.75),
              illuminance: LightNode.legacyUnit,
            );
      final run = HollowRun(
        device: device,
        scene: _scene,
        elements: elements,
        looks: looks,
        input: _input,
      );
      if (!mounted) {
        run.dispose();
        return;
      }
      final loop = engine.loop..snapshots.add(_runPartOf(run));
      run.install(loop);
      // The show reads the run as each step ends and each frame is drawn,
      // and writes nothing back.
      await _settingsRead;
      final show = HollowShow(
        settings: widget.show ?? HollowShowSettings.forQuality(_player.quality),
        device: device,
        scene: _scene,
        shockwaves: _shockwaves,
        // The preset, and reduced motion with it, asked before each ring.
        ringsAllowed: () => _player.quality.allows(GameEffect.shockwave),
      );
      _show = show;
      _stopHearing = loop.onStepEnd((summary) {
        if (!summary.resimulated) show.stepped(run, loop.stepSeconds);
      }).cancel;
      loop.resetClock();
      _loop = loop;
      _record(run, loop);
      setState(() => _run = run);
      widget.onRun?.call(run, loop);
      // A machine with no audio device plays the same valley, silent.
      final Speakers speakers;
      try {
        speakers = await openSpeakers(bank: HollowSound.bank);
      } on AudioDeviceException {
        return;
      }
      if (!mounted) {
        await speakers.close();
        return;
      }
      _speakers = speakers;
      _sound = HollowSound(speakers.scene, run.hearing, wheels: show.wheels);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  /// After the loop has stepped and before the frame is drawn: the eye
  /// follows the car, and the panel is told a frame went by.
  void _onFrame(EngineFrame frame) {
    _placeCamera();
    _showFrame(frame.seconds);
    _frames.value++;
  }

  /// The show's frame: rings and ribbons from where the camera now is.
  void _showFrame(double seconds) {
    final run = _run;
    final show = _show;
    if (run == null || show == null) return;
    final size = MediaQuery.sizeOf(context);
    show.frame(
      run,
      camera: _camera,
      aspect: size.height <= 0 ? 1.0 : size.width / size.height,
      eye: run.eye,
      dt: math.min(seconds, 0.1),
    );
  }

  void _placeCamera() {
    final car = _run?.car;
    if (car == null) return;
    final Vector3 target, eye;
    switch (_eye) {
      case HollowEye.car:
        target = car.position + Vector3(0.0, 1.0, 0.0);
        // Behind the car, turned by however far the pointer has turned it.
        final heading = math.atan2(-car.forward.z, car.forward.x) + _yaw;
        eye =
            target +
            Vector3(
                  -math.cos(heading) * math.cos(_pitch),
                  math.sin(_pitch),
                  math.sin(heading) * math.cos(_pitch),
                ) *
                _distance;
      case HollowEye.falls:
        target = fallsTarget;
        eye = orbitEye(target, yaw: _yaw, pitch: _pitch, distance: _distance);
    }
    _camera
      ..setPosition(eye.x, eye.y, eye.z)
      ..lookAt(target);
    _run?.eye.setFrom(eye);
    _listener.aimAlong(eye, target - eye);
    _sound?.update(_listener);
  }

  /// A key down presses its action and a key up lets it go; F5 and F9 are
  /// the window's own, for the run file. A repeat is neither.
  KeyEventResult _onKey(KeyEvent event) {
    if (_run == null) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      switch (event.logicalKey) {
        case LogicalKeyboardKey.f5:
          _saveRun();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.f9:
          _replay();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyV:
          _switchEye();
          return KeyEventResult.handled;
      }
    }
    final source = InputSource.key(event.logicalKey.keyId);
    final action = _controls.buttons[source];
    final routed = _axes.routes(source);
    if (action == null && !routed) return KeyEventResult.ignored;
    switch (event) {
      case KeyDownEvent():
        if (action != null) _input.press(action);
        if (routed) _axes.sourceDown(source);
      case KeyUpEvent():
        if (action != null) _input.release(action);
        if (routed) _axes.sourceUp(source);
      case _:
    }
    return KeyEventResult.handled;
  }

  /// Starts writing the run down from the state [run] is in now, through
  /// [loop]: its input, its journal and each step's events, a checkpoint
  /// every two seconds and the moving bodies' poses.
  void _record(HollowRun run, EngineLoop loop) {
    _stopRecording();
    final start = run.save();
    final recording = DemoRecording(
      physics: usePhysics(),
      level: 'hollow:valley',
      levelHash: StateDigest.of(start.toJson()).toRadixString(16),
      start: start,
      seed: 7,
      // The world's snapshot is the river's and the lava's grids as well
      // as the bodies: taken every two seconds rather than every
      // twenty-five steps.
      checkpointEvery: 120,
      simulation: hollowSimulation,
      bodies: run.poses,
    );
    _attached = recording.attach(loop);
    _stopCheckpoints = loop.onStepEnd((summary) {
      if (!summary.resimulated) recording.observe(run.save);
    }).cancel;
    _recording = recording;
  }

  void _stopRecording() {
    _stopCheckpoints?.call();
    _stopCheckpoints = null;
    _attached?.cancel();
    _attached = null;
    _recording = null;
  }

  /// F5: the run so far, written to the valley's `.f3drun`.
  Future<void> _saveRun() async {
    final recording = _recording;
    if (recording == null) return;
    final written = await _runs.write(
      recording.demo(
        buildStamp: _buildStamp,
        platform: defaultTargetPlatform.name,
      ),
    );
    if (!mounted) return;
    setState(
      () => _told = written
          ? 'Run saved: ${recording.steps} steps. F9 plays it back.'
          : 'The run could not be saved.',
    );
  }

  /// F9: the saved run played back from its start, as fast as it steps,
  /// checked against its own checkpoints; the valley is left where the run
  /// ended, and a new recording begins from there.
  Future<void> _replay() async {
    final run = _run;
    final loop = _loop;
    if (run == null || loop == null) return;
    final demo = (await _runs.read())?.demo;
    if (!mounted) return;
    if (demo == null) {
      setState(() => _told = 'There is no saved run to play back.');
      return;
    }
    _stopRecording();
    _letGo();
    String told;
    try {
      final result = replayDemoOnLoop(
        demo: demo,
        loop: loop,
        part: _runPart,
        simulation: hollowSimulation,
        // A run from before the crane's axes replays with them.
        actions: HollowActions.set,
      );
      told = switch (result) {
        DemoReplay(divergence: final Divergence d) =>
          'Played back ${result.steps} steps; it parted from the recording '
              'at step ${d.step}.',
        DemoReplay(eventDivergence: final EventDivergence e) =>
          'Played back ${result.steps} steps; its events differed at step '
              '${e.step}.',
        _ => 'Played back ${result.steps} steps, matching the recording.',
      };
    } on ReplayException catch (refused) {
      told = refused.message;
    } on FormatException catch (error) {
      told = 'The run could not be played back: ${error.message}';
    }
    _letGo();
    loop.resetClock();
    _record(run, loop);
    setState(() => _told = told);
  }

  @override
  void dispose() {
    _stopRecording();
    _stopHearing?.call();
    _show?.silence();
    _keyboard.dispose();
    _frames.dispose();
    _sound?.stop();
    unawaited(_speakers?.close());
    // The device and the renderer are the view's, and go with it.
    _run?.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF14161A),
    body: Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Flutter3dView(
          scene: _scene,
          camera: _camera,
          device: DeviceSettings(device: widget.device),
          // No origin shift: the valley is a few hundred metres across, and
          // a recorded run moves no body the run did not.
          loop: LoopSettings(input: _input, originShift: null),
          plugins: PluginSettings(plugins: <Flutter3dPlugin>[?_shockwaves]),
          view: ViewSettings(
            settings: _player.drawn(_settings),
            quality: _player.quality.adaptive,
            placeholder: const ColoredBox(color: Color(0xFF14161A)),
          ),
          focusNode: _keyboard,
          autofocus: true,
          onKeyEvent: _onKey,
          onCreated: _engineReady,
          onFrame: _onFrame,
        ),
        // **Above the view, not around it.** A browser build draws into a
        // platform view, and a platform view takes every pointer event over
        // it; a transparent layer on top is an ordinary Flutter widget
        // again, and a press on it hands the view its keyboard back.
        Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (PointerDownEvent _) => _keyboard.requestFocus(),
          onPointerMove: (PointerMoveEvent event) {
            _yaw -= event.delta.dx * 0.006;
            _pitch = (_pitch + event.delta.dy * 0.004).clamp(0.08, 1.4);
          },
          onPointerSignal: (PointerSignalEvent event) {
            if (event is! PointerScrollEvent) return;
            _distance = (_distance * math.exp(event.scrollDelta.dy * 0.001))
                .clamp(5.0, 120.0);
          },
        ),
        ...switch ((_error, _run)) {
          (final Object error, _) => <Widget>[
            DidNotStart(
              error,
              background: const Color(0xFF14161A),
              foreground: const Color(0xFFFF8A80),
            ),
          ],
          (_, null) => const <Widget>[
            ColoredBox(
              color: Color(0xFF14161A),
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
          (_, final HollowRun run) => <Widget>[
            Positioned(
              left: 16,
              top: 16,
              child: SafeArea(
                child: IgnorePointer(
                  child: DefaultTextStyle(
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      shadows: <Shadow>[Shadow(blurRadius: 4)],
                    ),
                    child: ListenableBuilder(
                      listenable: _frames,
                      builder: (BuildContext context, Widget? _) =>
                          _Panel(run: run, told: _told),
                    ),
                  ),
                ),
              ),
            ),
          ],
        },
        ..._player.overlays(opening: _letGo),
      ],
    ),
  );
}

/// The tasks, and what the player can do.
class _Panel extends StatelessWidget {
  const _Panel({required this.run, required this.told});

  final HollowRun run;

  /// What the window said about the run file.
  final String told;

  @override
  Widget build(BuildContext context) {
    final burning = run.village.burning;
    final volcano = run.volcano;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          'Cobble Hollow',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          'Stone for the builder: ${run.stones.delivered} of 3 '
          '(the crane at the quarry lifts them onto the car)',
        ),
        Text(
          burning == 0
              ? (volcano.erupting
                    ? 'The volcano is throwing fire at the village!'
                    : 'The volcano sleeps — '
                          '${volcano.untilNext.round()} s')
              : '$burning ${burning == 1 ? 'hut burns' : 'huts burn'}: '
                    'fill the barrel at the water, E to throw it',
        ),
        Text(
          run.idol.home
              ? "The elder's idol is home."
              : run.idol.carried
              ? "The elder's idol rides on the car: bring it to the village, "
                    'E to set it down'
              : "The elder's idol lies on the lagoon's floor: drive in by "
                    'the south bank, E to lift it',
        ),
        Text('Barrel ${run.car.water.round()} kg'),
        if (run.said.isNotEmpty)
          Text(run.said, style: const TextStyle(color: Color(0xFFFFE0A0))),
        if (told.isNotEmpty)
          Text(told, style: const TextStyle(color: Color(0xFFB8E0FF))),
        const SizedBox(height: 6),
        const Text(
          'WASD drive · Space brake · E act · C crane · R right the car · '
          'drag to look · V the falls · F5 save run · F9 play it back',
          style: TextStyle(color: Color(0xFFB8C2CF), fontSize: 12),
        ),
      ],
    );
  }
}

/// The valley's run as one part of the loop's snapshots, by id: what a replay
/// restores a run file's start into and digests its checkpoints from
/// (`replayDemoOnLoop`), and what every rewind of the loop covers.
const String _runPart = 'hollow.run';

/// [run]'s own save and restore as the loop's part [_runPart].
SnapshotPart _runPartOf(HollowRun run) => SnapshotPart.of(
  id: _runPart,
  capture: () => run.save().data,
  restore: (context) {
    final data = context.data;
    if (data is Map) run.restore(Snapshot(data.cast<String, Object?>()));
  },
);
