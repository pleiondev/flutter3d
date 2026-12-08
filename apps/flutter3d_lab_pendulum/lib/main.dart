// Not a fixed step: `portableStepExempt` in
// tool/structure/repository.dart says why for this file.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// `edu-04`, the pendulum lab: the experiment `assets/pendulum.f3d.experiment`
/// describes, swinging in a [Flutter3dView] on the profile the document
/// names, with a clock the student moves and a `WidgetSurface` panel in the
/// scene reached by a real tap through [Raycaster] (raycast → `uvAt` →
/// `dispatchAtUv`).
///
/// **The document is the experiment.** The string's length, its bounds,
/// the angle the bob is let go from, the probes that read the angle and
/// the period, and the scenario's steps with the period each expects are
/// read from `pendulum.f3d.experiment` (`flutter3d_education`'s
/// [ExperimentDocument]); the lab draws them and measures against them.
///
/// **Time moves when the student moves it.** The view's clock is a
/// `TimeSource.manual()` ([ManualTime]): while the swing runs the lab hands
/// it the display's time at the speed the slider says, and while it is
/// paused "Step" hands it one fixed step. The loop's step stays fixed, so a
/// slowed run swings exactly as a full one.
///
/// Its own application, not a mode of the crypt's `main.dart`: nothing here
/// is a level, a genre or a save — it is a demonstration, run with
///
///     flutter run -d chrome
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_education/flutter3d_education.dart';

import 'src/experiment_card.dart';
import 'src/lab_clock_controls.dart';
import 'src/lab_loading_screen.dart';
import 'src/lab_theme.dart';
import 'src/pendulum_lab_controls.dart';
import 'src/pendulum_lab_panel.dart';
import 'src/pendulum_rig.dart';

void main() {
  runApp(const _PendulumLabDemoApp());
}

class _PendulumLabDemoApp extends StatelessWidget {
  const _PendulumLabDemoApp();

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'edu-04: pendulum lab',
      debugShowCheckedModeBanner: false,
      home: PendulumLabScreen(),
    );
  }
}

/// The lab: the scene, the readings over it, the experiment's steps and
/// the clock.
class PendulumLabScreen extends StatefulWidget {
  /// A lab drawing with [device] and running [experiment].
  const PendulumLabScreen({
    super.key,
    this.device = const DeviceSettings(),
    this.experiment,
  });

  /// Where the experiment is read from when none is handed in.
  static const String experimentAsset = 'assets/pendulum.f3d.experiment';

  /// The device the view draws with: its own by default, a test's in a test.
  final DeviceSettings device;

  /// The experiment to run; null reads [experimentAsset].
  final ExperimentDocument? experiment;

  @override
  State<PendulumLabScreen> createState() => _PendulumLabScreenState();
}

class _PendulumLabScreenState extends State<PendulumLabScreen> {
  // A getter, not a `static final` — a shared `Vector3` instance is mutable,
  // and `tool/structure.dart`'s own rule against that is not theoretical: the
  // first caller that scaled or normalized this in place would corrupt it
  // for every frame after.
  static Vector3 get _pivot => Vector3(0.0, 2.0, 0.0);

  /// The view's clock: time reaches the lab only when it is handed here.
  final ManualTime _clock = ManualTime();

  /// How fast time runs while the swing runs, one of
  /// [LabClockControls.speeds].
  final ValueNotifier<double> _speed = ValueNotifier<double>(1.0);

  /// Whether the swing runs: paused by the student, or from the start when
  /// the system asks for reduced motion ([PendulumLabControls]).
  final ValueNotifier<bool> _running = ValueNotifier<bool>(true);

  /// The scenario step the card shows.
  final ValueNotifier<int> _step = ValueNotifier<int>(0);

  /// The view's focus, out of the tab order: the scene's keys are the
  /// length slider's ([PendulumLabControls]), and the view reads none.
  final FocusNode _viewFocus = FocusNode(
    debugLabel: 'pendulum view',
    skipTraversal: true,
  );

  final Raycaster _raycaster = Raycaster();
  final Scene _scene = Scene();

  ExperimentDocument? _experiment;
  Object? _readError;
  ValueNotifier<double>? _length;

  Flutter3dEngine? _engine;
  PendulumRig? _rig;
  MeshNode? _bob;
  MeshNode? _string;
  WidgetSurface? _panel;

  /// When the last frame the lab handed time for began, to hand the next
  /// the display's time since.
  Duration? _lastFrame;

  @override
  void initState() {
    super.initState();
    _scene.add(
      LightNode(
        type: LightType.point,
        intensity: 8.0 * LightNode.legacyUnit,
        name: 'sun',
      )..setPositionFrom(Vector3(1.0, 4.0, -3.0)),
    );
    unawaited(_read());
  }

  Future<void> _read() async {
    try {
      final experiment =
          widget.experiment ??
          ExperimentDocument.parse(
            await rootBundle.loadString(PendulumLabScreen.experimentAsset),
          );
      if (!mounted) return;
      setState(() {
        _experiment = experiment;
        _length = ValueNotifier<double>(PendulumRig.startLengthOf(experiment));
      });
    } on Object catch (error) {
      if (mounted) setState(() => _readError = error);
    }
  }

  void _open(Flutter3dEngine engine) {
    final device = engine.device;
    final rig = PendulumRig.install(engine.loop, _experiment!);

    // `-Z`, not `+Z`: `WidgetSurface.yaw`'s setter always applies yaw *before*
    // the fixed `pitch = -π/2` that stands the plane up, so a panel turned to
    // face `+Z` with `yaw = π` renders upside down. Easier to stand on the
    // side the panel's default `yaw = 0.0` already faces than to fight the
    // order.
    engine.camera
      ..setPositionFrom(Vector3(0.0, 1.6, -4.2))
      ..lookAt(_pivot);

    _scene.add(
      MeshNode(
        DeviceMesh.upload(device, const SphereShape(radius: 0.06).build()),
        RenderMaterial(
          lighting: LightingModel.unlit,
          baseColor: LinearColor.fromSrgb(0.6, 0.62, 0.66, 1.0),
        ),
        name: 'pivot',
      )..setPositionFrom(_pivot),
    );
    final bob = MeshNode(
      DeviceMesh.upload(device, const SphereShape(radius: 0.16).build()),
      RenderMaterial(
        lighting: LightingModel.pbr,
        baseColor: LinearColor.fromSrgb(0.86, 0.71, 0.32, 1.0),
        roughness: 0.4,
      ),
      name: 'bob',
    );
    // The string: a unit-height cylinder, thin and unlit, stretched and
    // aimed fresh every frame in `_place`.
    final string = MeshNode(
      DeviceMesh.upload(
        device,
        const CylinderShape(
          radiusTop: 0.012,
          radiusBottom: 0.012,
          height: 1.0,
          segments: 8,
          capped: false,
        ).build(),
      ),
      RenderMaterial(
        lighting: LightingModel.unlit,
        baseColor: LinearColor.fromSrgb(0.75, 0.75, 0.72, 1.0),
      ),
      name: 'string',
    );

    // **`Transform.flip(flipX/flipY: true)` — a full 180° turn — is a local
    // workaround, not a fix.** A `WidgetSurface`'s content is rendered
    // rotated a half turn from what its geometry says (a single-axis mirror
    // left the letters backward); `doc/tooling-plan.md`'s edu-04 entry names
    // the open question.
    final panel = WidgetSurface(
      device: device,
      width: 1.8,
      height: 1.1,
      name: 'pendulum-panel',
      child: Transform.flip(
        flipX: true,
        flipY: true,
        child: PendulumLabPanel(length: _length!, onChangeLength: _setLength),
      ),
    )..setPosition(Vector3(1.6, 1.9, -1.6));
    _scene
      ..add(bob)
      ..add(string)
      ..add(panel.node);

    setState(() {
      _engine = engine;
      _rig = rig;
      _bob = bob;
      _string = string;
      _panel = panel;
    });
    _place(rig.angle);
  }

  /// The one number the lab changes, from the panel in the scene or from
  /// the keyboard and screen reader through [PendulumLabControls] alike.
  void _setLength(double value) {
    final rig = _rig;
    if (rig == null) return;
    rig.length = value;
    _length!.value = rig.length;
    _place(rig.angle);
  }

  /// Sets up a step of the experiment's scenario.
  void _setUp(ExperimentStep step) {
    final rig = _rig;
    if (rig == null) return;
    rig.apply(step);
    _length!.value = rig.length;
    _place(rig.angle);
  }

  /// One fixed step handed to the clock.
  void _stepOnce() {
    if (_engine case final engine?) _clock.advance(engine.loop.stepSeconds);
  }

  /// Before the loop steps: while the swing runs, the clock is handed the
  /// display's time since the last frame, at the slider's speed. A frame
  /// that comes late hands no more than a twentieth of a second.
  void _beforeFrame(EngineFrame frame) {
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final last = _lastFrame;
    _lastFrame = now;
    if (last == null || !_running.value) return;
    final seconds = ((now - last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _clock.advance(seconds * _speed.value);
  }

  /// After it: the bob and the string where the angle probe says.
  void _afterFrame(EngineFrame frame) {
    final angle = frame.engine.published.value.probe(PendulumRig.angleProbe);
    if (angle != null) _place(angle.value.single);
    if (_panel case final panel?) unawaited(panel.update());
  }

  /// Puts the bob at [theta] from the vertical on the string's length, and
  /// stretches and aims the unit-height cylinder from the pivot to it.
  void _place(double theta) {
    final bob = _bob;
    final string = _string;
    final rig = _rig;
    if (bob == null || string == null || rig == null) return;
    final pivot = _pivot;
    final length = rig.length;
    bob.setPositionFrom(
      Vector3(
        pivot.x + length * math.sin(theta),
        pivot.y - length * math.cos(theta),
        pivot.z,
      ),
    );
    final delta = bob.readPosition() - pivot;
    string
      ..setScale(1.0, math.max(delta.length, 1e-6), 1.0)
      // The cylinder's own local +Y is its long axis; this is the rotation
      // that takes that axis to wherever the bob is.
      ..setRotation(
        Quaternion.fromTwoVectors(Vector3(0.0, 1.0, 0.0), delta.normalized()),
      )
      ..setPositionFrom(pivot + delta.scaled(0.5));
  }

  /// `wg-01`'s own raycast — a real tap, through [Raycaster], landing on the
  /// panel exactly the way a player's would in a shipped level.
  bool _tapPanel(Offset local) {
    final engine = _engine;
    final panel = _panel;
    final size = context.size;
    if (engine == null || panel == null || size == null || size.isEmpty) {
      return false;
    }
    final hit = _raycaster
        .setFromScreen(
          engine.camera,
          local.dx,
          local.dy,
          width: size.width,
          height: size.height,
        )
        .intersectScene(engine.scene);
    if (hit == null || hit.node != panel.node) return false;
    final surfaceUv = panel.uvAt(hit.point);
    if (surfaceUv == null) return false;

    // `uvAt` answers in mesh-UV, and its `u` already runs the opposite way
    // from the pipeline's, so only `v` wants inverting here — found live, by
    // a person pressing the buttons, after inverting both pressed `-` for
    // `+`.
    final uv = Offset(surfaceUv.dx, 1.0 - surfaceUv.dy);

    const pointer = 9001;
    panel.pipeline
      ..announcePointer(pointer, added: true)
      ..dispatchAtUv(
        uv,
        (local) => PointerDownEvent(pointer: pointer, position: local),
      )
      ..dispatchAtUv(
        uv,
        (local) => PointerUpEvent(pointer: pointer, position: local),
      )
      ..announcePointer(pointer, added: false);
    return true;
  }

  @override
  void dispose() {
    _panel?.dispose();
    _speed.dispose();
    _running.dispose();
    _step.dispose();
    _length?.dispose();
    _viewFocus.dispose();
    super.dispose();
  }

  static String _number(ProbeReading? reading, int digits, String unit) =>
      reading == null
      ? '—'
      : '${reading.value.single.toStringAsFixed(digits)} $unit';

  @override
  Widget build(BuildContext context) {
    final readError = _readError;
    if (readError != null) {
      return DidNotStart(
        readError,
        background: LabTheme.background,
        foreground: LabTheme.error,
      );
    }
    final experiment = _experiment;
    final length = _length;
    if (experiment == null || length == null) return const LabLoadingScreen();
    final range = PendulumRig.lengthRangeOf(experiment);
    final engine = _engine;
    final style = Theme.of(
      context,
    ).textTheme.titleSmall?.copyWith(color: LabTheme.onScrim);
    return Scaffold(
      backgroundColor: LabTheme.background,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: PendulumLabControls(
              length: length,
              onChangeLength: _setLength,
              running: _running,
              minLength: range.min,
              maxLength: range.max,
              onScenePointerDown: (PointerDownEvent event) =>
                  _tapPanel(event.localPosition),
              child: Flutter3dView(
                scene: _scene,
                device: widget.device,
                time: _clock,
                focusNode: _viewFocus,
                loop: LoopSettings(
                  profile: SimulationProfile.parse(experiment.profile),
                ),
                view: ViewSettings(
                  placeholder: const LabLoadingScreen(),
                  errorBuilder: (context, failure) => DidNotStart(
                    failure.error,
                    background: LabTheme.background,
                    foreground: LabTheme.error,
                  ),
                ),
                onCreated: _open,
                onBeforeFrame: _beforeFrame,
                onFrame: _afterFrame,
              ),
            ),
          ),
          if (engine != null)
            Positioned(
              top: 16.0,
              right: 16.0,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: LabTheme.scrim,
                  borderRadius: BorderRadius.all(Radius.circular(12.0)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Profile: ${engine.loop.profile}', style: style),
                      ProbeBuilder(
                        published: engine.published,
                        probe: PendulumRig.angleProbe,
                        builder: (context, reading) => Text(
                          'Angle: ${_number(reading, 4, 'rad')}',
                          style: style,
                        ),
                      ),
                      ProbeBuilder(
                        published: engine.published,
                        probe: PendulumRig.periodProbe,
                        builder: (context, reading) => Text(
                          'Period, measured: ${_number(reading, 5, 's')}',
                          style: style,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            left: 16.0,
            bottom: 16.0,
            right: 16.0,
            child: Wrap(
              spacing: 16.0,
              runSpacing: 16.0,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: <Widget>[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420.0),
                  child: ExperimentCard(
                    experiment: experiment,
                    step: _step,
                    published: engine?.published,
                    onSetUp: _setUp,
                  ),
                ),
                LabClockControls(
                  speed: _speed,
                  running: _running,
                  onStep: _stepOnce,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
