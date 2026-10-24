/// A read-only player for an `edu-00` lesson document.
///
///     flutter run -d macos
///     flutter run -d chrome --dart-define=level=assets/levels/tour.json
///
/// **Not a copy of `flutter3d_game`'s example.** That seed puts a walking body
/// in a level; this puts a camera that only ever stands where an `edu_step`
/// says to, moved by two buttons rather than by WASD. There is no
/// `CollisionWorld` here at all — nothing in this screen ever collides with
/// anything, so building one would be state nothing reads.
///
/// `edu-02`'s own honest-scope line: this plays a step's `at`/`yaw` and its
/// `visible`/`hidden` lists (through `flutter3d_stereo`'s
/// `applyLessonStepTo`, the one lesson player for a flat screen and a
/// holder) and renders `widget_surface` annotations through the same
/// pipeline the dungeon's terminal (`wg-02`) already proved. It does not
/// draw an `edu_clip_plane` and does not read `bindings`/`edu_data_source`:
/// each is a separate, later step.
///
/// **The questions of an experiment**, with
/// `--dart-define=experiment=assets/levels/pendulum.f3d.experiment`: the
/// `check` of each `f3d.experiment` step is asked on the lesson step of the
/// same name, in place of the `check` the level carries. Every answer goes
/// to the screen's `onAnswered`, which a host wires to a gradebook.
///
/// **Beside a laboratory run elsewhere**, with
/// `--dart-define=observe=wss://relay.example/?code=K7Q2&owner=…`, it joins
/// that party on the relay's observer path and shows over the lesson what
/// the laboratory's probes read, as the laboratory publishes them. It draws
/// the readings, not the laboratory's bodies: a published pose names an
/// entity of the laboratory's world, not a node of the lesson's level.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_education/experiment.dart'
    show CheckAttempt, CheckSession, ExperimentDocument;
import 'package:flutter3d_education/lesson.dart';
import 'package:flutter3d_net/flutter3d_net.dart' show PeerWire, observeParty;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter3d_stereo/flutter3d_stereo.dart' show LessonPlayer;
import 'package:flutter_bloc/flutter_bloc.dart';

import 'src/lesson_loading_screen.dart';
import 'src/lesson_observer.dart';
import 'src/lesson_theme.dart';
import 'src/lesson_view.dart';
import 'src/observed_readings.dart';

/// The lesson this build opens, as a bundled asset path.
///
/// Chosen at build time with `--dart-define=level=`; nothing reads the
/// page's URL, so a build opens the one lesson it was built for. No
/// same-origin check is needed either way: `rootBundle.loadString` only
/// ever reads a path bundled into this build, never a URL, so a `level`
/// naming something outside `assets/levels/` fails to load rather than
/// fetching anything.
const String kLevel = String.fromEnvironment(
  'level',
  defaultValue: 'assets/levels/tour.json',
);

/// The experiment whose questions this build asks, as a bundled asset
/// path; empty, the default, asks the `check` the level's steps carry.
const String kExperiment = String.fromEnvironment('experiment');

/// The laboratory this build watches beside the lesson, if any: a relay
/// with the party's code and the owner's token as its query,
/// `wss://relay.example/?code=K7Q2&owner=…` ([ObservedLab.parse]). Empty,
/// the default, watches nothing.
const String kObserve = String.fromEnvironment('observe');

void main() => runApp(const LessonViewerApp());

/// The viewer as an application: [LessonScreen] in a bare [MaterialApp].
class LessonViewerApp extends StatelessWidget {
  /// The viewer on [kLevel], watching [kObserve] when it names a laboratory.
  const LessonViewerApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'A lesson',
    debugShowCheckedModeBanner: false,
    home: LessonScreen(observe: watching(ObservedLab.parse(kObserve))),
  );
}

/// How the screen reaches [lab]: a seat on the relay's observer path, the
/// laboratory's party's slot 0 feeding it. Null for no laboratory.
Future<PeerWire> Function()? watching(ObservedLab? lab) => switch (lab) {
  null => null,
  final lab => () async => (await observeParty(
    lab.relay,
    lab.code,
    owner: lab.owner,
    simulation: LessonObserver.viewer,
  )).wire,
};

/// `tour.json`'s own `view-caption` `widget_surface` — authored alongside the
/// level's steps, never resolved by any registry until now: `_open` (below)
/// called `LessonCubit.open` with no `widgetRegistry` at all, so the panel
/// only ever reported "this application's widget registry does not have"
/// `viewer-caption` and drew nothing. A static caption rather than one that
/// tracks the current step live: the panel sits behind the pedestal, in view
/// through most of the tour, and `ls-e-04`'s own "danger" panel — a step-local
/// warning, not a running caption — is the row a *reactive* widget_surface
/// belongs to, once one is written.
Widget _viewerCaption(BuildContext context) => const ColoredBox(
  color: LessonTheme.scrim,
  child: Center(
    child: Padding(
      padding: EdgeInsets.all(16.0),
      child: Text(
        'Обойти изделие',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: LessonTheme.text,
          fontSize: 20.0,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  ),
);

/// Every widget a `widget_surface` entity in this application's own levels
/// may name.
///
/// **The student's reduced-motion flag, carried in.** A surface is built in
/// a pipeline of its own, under a `MediaQuery` that knows the texture's size
/// and nothing of the system's settings, so a widget hosted there would
/// animate whatever the student asked for. With [reduceMotion], each one
/// reads `MediaQuery.disableAnimationsOf` as the screen around it does.
Map<String, WidgetBuilder> widgetRegistry({
  ValueListenable<bool>? reduceMotion,
}) {
  WidgetBuilder carried(WidgetBuilder build) => reduceMotion == null
      ? build
      : (BuildContext context) => ValueListenableBuilder<bool>(
          valueListenable: reduceMotion,
          builder: (BuildContext context, bool reduce, Widget? child) =>
              MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: reduce),
                child: child!,
              ),
          child: Builder(builder: build),
        );
  return <String, WidgetBuilder>{'viewer-caption': carried(_viewerCaption)};
}

/// [level]'s own `part` entities — `ls-e-00`'s removable pieces — as plain
/// boxed [MeshNode]s, named after their own entity so an `edu_step`'s
/// `visible`/`hidden` list has something to reach.
///
/// **Not [SpawnContext]/[FixtureVisuals].** That machinery is a game's own —
/// it wants a [CollisionWorld], an [ActorSystem], a [MechanismWorld] and a
/// [FixtureAppearance] this read-only viewer has none of (see this file's
/// own top doc comment: no `CollisionWorld` at all). A part is scenery with
/// a name, which is exactly what `LevelLoader.materialFrom` and a
/// [SharedMeshes] box already build for a brush — called directly here
/// rather than through the door built for a genre's own doors and lifts.
void _addParts(Level level, LoadedLevel loaded, GraphicsDevice device) {
  final meshes = SharedMeshes(device);
  for (final entity in level.entities) {
    if (entity.type != 'part') continue;
    final name = entity.name;
    if (name == null) continue;
    final materialName = entity.string('material');
    final source = materialName == null ? null : level.materials[materialName];
    final material = LevelLoader.materialFrom(
      source ?? LevelMaterial(),
      const <String, TextureHandle?>{},
      name: materialName,
    );
    final size = entity.vector('size') ?? Vector3.all(1.0);
    final node = MeshNode(
      meshes.box(size),
      material,
      name: name,
    )..setPositionFrom(entity.position.toVector3Relative(WorldPosition.origin));
    loaded.scene.add(node);
  }
}

/// Where [LessonCubit] stands: loading, ready to play, or failed.
sealed class LessonState {
  /// Shared by the three states; holds nothing.
  const LessonState();
}

/// The lesson is still being read and built; the screen shows its loading
/// screen.
final class LessonLoading extends LessonState {
  /// The state the cubit starts in.
  const LessonLoading();
}

/// The lesson is built: a scene with the camera in it, and the player that
/// walks its steps.
final class LessonReady extends LessonState {
  /// A ready lesson; [nodes] is empty for a level that names no parts.
  const LessonReady(
    this.scene,
    this.camera,
    this.player, {
    this.widgetSurfaces,
    this.nodes = const <String, SceneNode>{},
    this.checks,
  });

  /// The level's scene, with [camera] already added to it.
  final Scene scene;

  /// The eye every step moves; the same node the screen handed to
  /// [LessonCubit.open].
  final CameraNode camera;

  /// The steps of the level's first `edu_sequence`, in order; empty when it
  /// names none.
  final LessonPlayer player;

  /// The `widget_surface` panels the level placed, drawn each frame; the
  /// cubit disposes of them when it closes.
  final WidgetSurfaceVisuals? widgetSurfaces;

  /// Every fixture the level placed, by the name its own entity carries —
  /// what a step's `visible`/`hidden` list reaches through
  /// `applyLessonStepTo`.
  final Map<String, SceneNode> nodes;

  /// The questions the steps ask: an experiment's when one was opened
  /// beside the level, or null for the `check` each step carries.
  final CheckSession? checks;
}

/// The lesson could not be opened; the screen says why.
final class LessonFailed extends LessonState {
  /// A failure carrying what was thrown.
  const LessonFailed(this.error);

  /// What reading or building the level threw: a missing asset, JSON that
  /// does not parse, or a level the loader refused.
  final Object error;
}

/// Reads [kLevel] (or [asset], for a test) and builds a [LessonPlayer] for
/// its first `edu_sequence` — an empty one when the document names none, the
/// same "no lesson, no steps" answer `orderedSteps` already gives rather
/// than a thrown error, since a level with no sequence is a level this
/// screen can still show, just with nothing for its buttons to do.
class LessonCubit extends Cubit<LessonState> {
  /// A cubit in [LessonLoading] until [open] is called.
  LessonCubit() : super(const LessonLoading());

  /// Reads [asset] on [device], builds its scene around [camera] with the
  /// level's widget surfaces resolved through [widgetRegistry], and emits
  /// [LessonReady]; anything thrown on the way is emitted as
  /// [LessonFailed]. Emits nothing once the cubit is closed.
  ///
  /// With [experiment], the asset of an `f3d.experiment`, the lesson asks
  /// that experiment's questions on the steps of the same names.
  Future<void> open(
    GraphicsDevice device, {
    required CameraNode camera,
    String asset = kLevel,
    String experiment = kExperiment,
    Map<String, WidgetBuilder> widgetRegistry = const <String, WidgetBuilder>{},
  }) async {
    try {
      final level = Level.fromJson(
        jsonDecode(await rootBundle.loadString(asset)) as Map<String, Object?>,
      );
      // Every type the document names is accepted and none is given a
      // meaning here: a viewer plays steps, it does not run the entities.
      final loaded = await LevelLoader().build(
        level,
        device: device,
        registry: EntityRegistry(<EntityKind>[
          for (final type
              in level.entities.map((EntityDef e) => e.type).toSet())
            OpenKind(type),
        ]),
      );
      _addParts(level, loaded, device);

      String? sequenceName;
      for (final entity in level.entities) {
        if (entity.type == 'edu_sequence') {
          sequenceName = entity.name;
          break;
        }
      }
      final steps = sequenceName == null
          ? const <EntityDef>[]
          : orderedSteps(level, sequenceName);
      final checks = experiment.isEmpty
          ? null
          : CheckSession.forExperiment(
              ExperimentDocument.parse(
                await rootBundle.loadString(experiment),
              ),
            );

      final widgetSurfaces = WidgetSurfaceVisuals(
        loaded.scene,
        device: device,
        registry: widgetRegistry,
      );
      for (final entity in level.entities) {
        widgetSurfaces.add(entity);
      }

      // `ls-e-00`'s own nodes map: every fixture the level placed, by the
      // name its own entity carries — `applyLessonStepTo`'s own doc
      // comment names this split (the engine says what a step means, an
      // application says which node that name resolves to). Built *after*
      // `widgetSurfaces` rather than before: a `widget_surface`'s own
      // `MeshNode` (`ls-e-04`'s own "danger" panel, or any annotation a step
      // wants to show only while it is current) is added to the scene by
      // that loop, and a snapshot taken before it ran would leave a step's
      // `visible`/`hidden` list naming that panel a silent no-op — `nodes[
      // name]?.visible = visible` finding no entry rather than the surface
      // it meant.
      final nodes = <String, SceneNode>{
        for (final mesh in loaded.scene.meshes) ?mesh.name: mesh,
      };

      // The screen went while the level was loading: nobody will show these
      // surfaces, and a closed cubit cannot be handed them.
      if (isClosed) {
        widgetSurfaces.dispose();
        return;
      }
      emit(
        LessonReady(
          loaded.scene..add(camera),
          camera,
          LessonPlayer(steps),
          widgetSurfaces: widgetSurfaces,
          nodes: nodes,
          checks: checks,
        ),
      );
    } catch (error) {
      if (!isClosed) emit(LessonFailed(error));
    }
  }

  @override
  Future<void> close() {
    final current = state;
    if (current is LessonReady) current.widgetSurfaces?.dispose();
    return super.close();
  }
}

/// The viewer's one screen: a [Flutter3dView] that opens the device, the
/// lesson [kLevel] loaded into it once it has, and the lesson's controls
/// over it when it is ready.
class LessonScreen extends StatefulWidget {
  /// The screen, drawing with [device] and watching the laboratory
  /// [observe] reaches; it reads the lesson to open itself.
  const LessonScreen({
    super.key,
    this.device = const DeviceSettings(),
    this.observe,
    this.onAnswered,
  });

  /// The device the view draws with: its own by default, a test's in a test.
  final DeviceSettings device;

  /// Reaches a laboratory running elsewhere, whose readings the screen
  /// shows over the lesson ([LessonObserver]); null watches none.
  final Future<PeerWire> Function()? observe;

  /// Hears every answer a student gives to the lesson's questions: where a
  /// host reports them to a learning platform (`CheckReporter.record` of
  /// `flutter3d_education_lti`). Null hears nothing.
  final ValueChanged<CheckAttempt>? onAnswered;

  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  final CameraNode _camera = CameraNode(name: 'eye');
  final LessonCubit _lesson = LessonCubit();

  /// Keeps the one view, and the engine under it, as the lesson's controls
  /// come in around it once the lesson is ready.
  final GlobalKey _viewKey = GlobalKey(debugLabel: 'lesson view');

  /// The view's focus, out of the tab order: the scene's place in it, and
  /// its keys, are [LessonView]'s.
  final FocusNode _viewFocus = FocusNode(
    debugLabel: 'lesson engine',
    skipTraversal: true,
  );

  /// The system's reduced-motion flag, handed to the widgets the lesson's
  /// surfaces host ([widgetRegistry]), which cannot read it themselves.
  final ValueNotifier<bool> _reduceMotion = ValueNotifier<bool>(false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion.value = MediaQuery.disableAnimationsOf(context);
  }

  /// The device is open: the lesson is read and built on it, and its scene
  /// becomes the one the view draws.
  Future<void> _open(Flutter3dEngine engine) async {
    await _lesson.open(
      engine.device,
      camera: _camera,
      widgetRegistry: widgetRegistry(reduceMotion: _reduceMotion),
    );
    if (_lesson.state case LessonReady(:final scene) when mounted) {
      engine.scene = scene;
    }
  }

  /// The surfaces' redraw that has not finished yet, or null.
  Future<void>? _ticking;

  /// `widgetSurfaces.tickAll()` redraws whichever `widget_surface` this
  /// lesson named, only on the frames its own pipeline marks dirty (`wg-00`'s
  /// own rule) — asked every frame the view draws rather than only by the
  /// step buttons, and not again while the last one is still drawing.
  void _onFrame(EngineFrame frame) {
    if (_ticking != null) return;
    if (_lesson.state case LessonReady(:final widgetSurfaces?)) {
      _ticking = widgetSurfaces.tickAll().whenComplete(() => _ticking = null);
    }
  }

  /// The device and the renderer are the view's, and go with it; the
  /// lesson's widget surfaces release their meshes and textures to that
  /// device, so `close` disposes them before it awaits anything — once a
  /// redraw still going through them has finished.
  /// The laboratory the lesson watches, once reached.
  LessonObserver? _observer;

  /// Why the laboratory could not be reached, if it could not.
  Object? _watchError;

  /// Says again that the lesson watches, until the laboratory answers.
  Timer? _joining;

  @override
  void initState() {
    super.initState();
    if (widget.observe case final observe?) unawaited(_watch(observe));
  }

  Future<void> _watch(Future<PeerWire> Function() observe) async {
    try {
      final wire = await observe();
      if (!mounted) return;
      final observer = LessonObserver(wire);
      _joining = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (observer.started) {
          timer.cancel();
        } else {
          observer.join();
        }
      });
      setState(() => _observer = observer);
    } on Object catch (error) {
      if (mounted) setState(() => _watchError = error);
    }
  }

  @override
  void dispose() {
    _joining?.cancel();
    _observer?.close();
    unawaited((_ticking ?? Future<void>.value()).whenComplete(_lesson.close));
    _viewFocus.dispose();
    _reduceMotion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = Flutter3dView(
      key: _viewKey,
      camera: _camera,
      device: widget.device,
      focusNode: _viewFocus,
      view: ViewSettings(
        placeholder: _loading(),
        errorBuilder: (context, failure) => _didNotStart(failure.error),
      ),
      onCreated: (engine) => unawaited(_open(engine)),
      onFrame: _onFrame,
    );
    return BlocBuilder<LessonCubit, LessonState>(
      bloc: _lesson,
      builder: (BuildContext context, LessonState state) => Stack(
        fit: StackFit.expand,
        children: <Widget>[
          switch (state) {
            LessonReady(
              :final camera,
              :final player,
              :final nodes,
              :final checks,
            ) =>
              LessonView(
                camera: camera,
                player: player,
                nodes: nodes,
                checks: _checksOf(player, checks),
                child: view,
              ),
            _ => view,
          },
          if (state is LessonLoading) _loading(),
          if (state case LessonFailed(:final error)) _didNotStart(error),
          if (state is LessonReady &&
              (_observer != null || _watchError != null))
            Positioned(
              top: 16.0,
              right: 16.0,
              child: switch (_observer) {
                final observer? => ObservedReadings(shown: observer.shown),
                null => Text(
                  'The lab could not be reached: $_watchError',
                  style: const TextStyle(color: LessonTheme.error),
                ),
              },
            ),
        ],
      ),
    );
  }

  /// The session the lesson's prompts answer into, made once a lesson is
  /// ready and heard by [LessonScreen.onAnswered].
  CheckSession? _checks;

  CheckSession _checksOf(LessonPlayer player, CheckSession? opened) =>
      _checks ??= () {
        final session = opened ?? CheckSession.forLesson(player.steps);
        session.onAnswer((attempt) => widget.onAnswered?.call(attempt));
        return session;
      }();

  Widget _didNotStart(Object error) => DidNotStart(
    error,
    background: LessonTheme.background,
    foreground: LessonTheme.error,
  );

  Widget _loading() => const LessonLoadingScreen();
}
