/// A crowd on a hillside: the fourth genre, drawn.
///
///     flutter run -d macos
///
/// A match: your camp in the near corner, a bot's in the far one, both digging
/// the same hillside for the same finishing line. Drag a rectangle to pick out
/// workers, click the ground to send the ones you picked — which takes *them*
/// off their work, the way an order does, and leaves everybody else digging.
/// Drag with the right button to push the view, and use the scroll wheel to
/// pull it back.
///
/// **The primary drag had to be given up to get a selection.** It pushed the
/// view until this screen could pick anybody out, and a rectangle is the only
/// gesture a crowd game can be played with; the view moved to the button that
/// was doing nothing. That is why the controls are written across the bottom of
/// the screen — see `controlsHint`.
///
/// **Units are picked out by a ray, halls by the picking pass, and the split is
/// forced.** `Renderer.pickPixel` answers with the node that was drawn, and the
/// whole crowd is one instanced batch — it can say a unit was clicked and never
/// which one. So `UnitSelection` in the game package tests the ray against each
/// unit's radius, and the pass keeps the buildings, where a silhouette is a
/// better answer than the box around a hall.
///
/// **The map is drawn through your eyes, not the simulation's.** Ground nobody
/// of yours has been to is under fog, ground you have left is dim, and the
/// other side's crowd is drawn only where you can see it. Hovering asks the
/// renderer what is actually under the pointer — by pixel, not by bounding box
/// — and lights it.
///
/// **The match is played on a fixed step and written down as it goes.** A
/// frame's worth of real time is spent in whole sixtieths and the leftover is
/// kept for the next one, so a slow frame is a frame that ran three steps rather
/// than one long one — which is the difference between a crowd that keeps
/// walking at the same speed on any display and one that walks faster on a fast
/// machine. The run itself is a `RunSession`: it resumes the saved match on
/// launch, writes it down every few seconds, and forgets it once somebody has
/// won. See `src/run.dart`.
///
/// Nothing here decides anything about the simulation: it steps, the bridge
/// reads it, and the camera watches — which is the arrangement every game in
/// this repository has, seen at the one scale where a thousand of something is
/// ordinary. The bot is not an exception to that: it writes the same orders
/// through the same handles as the click above, one thought every half second.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_audio/flutter3d_audio.dart'
    show AudioDeviceException, AudioListener, Speakers, openSpeakers;
import 'package:flutter3d_game/flutter3d_game.dart'
    show Accommodations, GameQuality, SaveFile, SettingsFile;
import 'package:flutter3d_game_kit/world.dart' show GrassField;
import 'package:flutter3d_game_strategy/flutter3d_game_strategy.dart';
import 'package:flutter3d_game_ui/access.dart' show Spoken, SpokenEvents;
import 'package:flutter3d_game_ui/settings.dart' show PlayerSettings;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show preparePhysics;
import 'package:flutter3d_sim/flutter3d_sim.dart' show EngineLoop, EntityKinds;
import 'package:vector_math/vector_math.dart' as vm;

import 'src/backend.dart';
import 'src/command.dart';
import 'src/effects.dart';
import 'src/hud.dart';
import 'src/hud_readout.dart';
import 'src/level_document.dart';
import 'src/looks.dart';
import 'src/map_world.dart';
import 'src/match_demo_file.dart';
import 'src/match_recording.dart';
import 'src/objective.dart';
import 'src/options.dart';
import 'src/pointing.dart';
import 'src/run.dart';
import 'src/sound.dart';
import 'src/staging.dart';

/// Which build wrote a `.f3drun` — see the other three demos' own identical
/// constant for why this is free text rather than a package version read at
/// runtime.
const String _buildStamp = String.fromEnvironment(
  'FLUTTER3D_BUILD_STAMP',
  defaultValue: 'dev',
);

/// How the map is drawn.
///
/// **The shadows reach as far as the camera does.** The engine's default fits
/// its cascades to the first sixty metres from the eye, which is the right
/// answer for a chase camera and the wrong one for a map camera hanging fifty
/// metres up: everything on screen lies past that, falls through to the last
/// cascade fitted round the whole map, and a castle's shadow comes out as a
/// staircase of half-metre blocks. Fitted to the furthest the view pulls back
/// and split closer to evenly, every cascade lands on ground somebody can see.
const RenderSettings _settings = RenderSettings(
  shadows: ShadowSettings(
    cascades: kShadowCascades,
    resolution: kShadowResolution,
    viewDistance: 130.0,
    cascadeSplit: 0.45,
  ),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The run's physics, chosen once, as the other games choose it. **This
  // game never asked**, and natively nothing needs asking: the core is a
  // library already there. In a browser it is a module to fetch, and the
  // map's pond and its elements are core worlds — so the site's map failed
  // to load with "the physics core is not loaded" behind an empty frame.
  await preparePhysics();
  runApp(const StrategyDemo());
}

/// The application.
class StrategyDemo extends StatelessWidget {
  /// Builds it, drawing through [device] when one is handed in and through
  /// the platform's own otherwise, and keeping the match in [storage] (the
  /// platform's own when null). [options] are what the settings file in
  /// [storage] says when null.
  const StrategyDemo({super.key, this.device, this.storage, this.options});

  /// A device for the view to borrow instead of opening one: what a test
  /// with no GPU hands in.
  final GraphicsDevice? device;

  /// Where the run is saved; null is the platform's own folder.
  final Storage? storage;

  /// What the match is played for and drawn with, or null to read the
  /// settings file.
  final StrategyOptions? options;

  @override
  Widget build(BuildContext context) => MaterialApp(
    // What a browser tab shows. Without it the web build's tab was blank,
    // while the three other games each named themselves.
    title: 'Strategy',
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      backgroundColor: const Color(0xFF10131A),
      body: _Map(device: device, storage: storage, options: options),
    ),
  );
}

class _Map extends StatefulWidget {
  const _Map({
    required this.device,
    required this.storage,
    required this.options,
  });

  final GraphicsDevice? device;
  final Storage? storage;
  final StrategyOptions? options;

  @override
  State<_Map> createState() => _MapState();
}

class _MapState extends State<_Map> with SingleTickerProviderStateMixin {
  /// How long the match runs between one autosave and the next, in seconds.
  ///
  /// **A match has no checkpoints to hang a save on**, which is what makes this
  /// a clock rather than an event: the other genres write the run down at a door
  /// or a start line, and the only comparable moment here is the end, which is
  /// exactly when a save must *not* be written. Five seconds is a few hundred
  /// steps — cheap against a step over a crowd of hundreds, and short enough
  /// that a launch after a crash resumes somewhere a player recognises.
  static const double _saveEvery = 5.0;

  /// How far a pointer may travel and still have been a click, in pixels.
  ///
  /// Without it every click is a rectangle a pixel wide, which selects nobody
  /// and, worse, is indistinguishable from the click that was meant to send the
  /// squad somewhere.
  static const double _slop = 4.0;

  /// The engine the view made: its device, renderer and loop. Null until the
  /// device is open.
  Flutter3dEngine? _engine;
  Staged? _staged;

  /// The water, the fires and the thrown stones over the map: a world of
  /// the physics core's, stepped with the match. Made with each match, from
  /// its map, before anything of a save is put back into it — the world a
  /// replay of this match makes again.
  MapWorld? _world;

  /// That world drawn and heard, once there is a renderer to draw it
  /// through. It only reads the world, so a run drawn and a run not drawn
  /// are the same run.
  MapEffects? _effects;

  /// What the effects sound like, and the speakers they play through; null
  /// while they open, or on a machine with none.
  Speakers? _speakers;
  StrategySound? _sound;
  final AudioListener _listener = AudioListener();

  /// What this run is played for and drawn with, read before the first map
  /// is staged and kept for the run.
  StrategyOptions _options = const StrategyOptions();

  /// The grass over the match up, when the looks draw it.
  GrassField? _grass;

  /// The mist in its valley, when the looks draw it.
  List<FogVolumeNode> _mist = const <FogVolumeNode>[];

  /// The ridge's rules in the loop, while the match up is played for it.
  ObjectiveRules? _rules;

  /// The stakes round the ridge, tinted by its rules; null for a match
  /// played for the pile alone.
  RidgeMarker? _marker;

  /// Real seconds since the view opened, which only the stakes' pulse reads.
  double _clock = 0.0;

  /// Whom the player has picked out, and the one door their orders go through.
  ///
  /// **State on the widget, because a selection is not a fact about the
  /// match.** Nothing in the simulation knows or should know which six of six
  /// hundred workers somebody has a rectangle round; it is the same kind of
  /// thing as where the camera is pointing. Built in [_place] because it needs
  /// the simulation the document made, and rebuilt whenever a new one is.
  CommandPost? _command;

  /// The corners of the rectangle being dragged, in widget coordinates, or null
  /// when nothing is being dragged.
  Offset? _bandFrom;
  Offset? _bandTo;

  /// Whether the drag under way is pushing the view rather than selecting.
  bool _panning = false;

  /// The scene, and the one thing in it that belongs to the view rather than
  /// to any particular match: a sun does not come out of the document.
  ///
  /// And a sky to fill the side the sun is not on. The engine's own ambient
  /// is a token six per cent, which leaves every face turned from the sun
  /// and every shadow on the grass pitch black: a castle's north wall reads
  /// as a hole, a rock as half a rock. A cool fill at about a sixth of the
  /// sun is what an open hillside under a blue sky actually gets.
  late final Scene _scene = Scene(name: 'map')
    ..ambientIntensity = 0.55 * LightNode.legacyUnit
    ..ambientColor = LinearColor(0.78, 0.86, 1.0)
    ..add(
      LightNode(
        type: LightType.directional,
        color: LinearColor(1.0, 0.96, 0.88),
        intensity: 3.2 * LightNode.legacyUnit,
        name: 'sun',
      )..lookAt(vm.Vector3(0.35, -1.0, 0.5)),
    );
  late final CameraNode _camera = _scene.add(CameraNode(name: 'camera'));

  /// Bumped once a frame, after the loop has run: what the readout and the
  /// rectangle are rebuilt on, so the view itself is not rebuilt each frame.
  final ValueNotifier<int> _frames = ValueNotifier<int>(0);
  final Raycaster _ray = Raycaster();
  Size _surface = const Size(1280, 720);

  /// The run: which map is up, how it is going, and where it is written down.
  StrategyRun? _run;

  /// `rp-01`/`rp-04`: this game's own `.f3drun` files, on disk — the other
  /// three demos' `DemoFile`, mirrored in shape and not in type: see
  /// `MatchDemoFile`'s own doc comment for why `OrderTape` gets a reader of
  /// its own rather than reusing theirs.
  MatchDemoFile? _demos;

  /// The match being written down: its start — a `StrategySimulation`
  /// snapshot rather than a `StrategyMatch` one, see `test/demo_test.dart`'s
  /// own doc comment for why — its order tape, hung on
  /// `StrategySimulation.orders` directly because this genre records orders
  /// rather than input, its checkpoints, and where the crowd stood. Null once
  /// written.
  MatchRecording? _recording;

  /// Starts writing the match down, from the state the crowd is in now.
  ///
  /// **Now, which is before a resumed match is put back.** `onLevelBuilt`
  /// fires from inside `StrategyRun.open`, and `RunSession.load` only calls
  /// `restoreInto` once `open` returns — the platformer's own `_beginDemo`
  /// names the same gap for the same reason, and it stands here too: a match
  /// resumed from a save begins its demo at the map's opening crowd rather
  /// than at the crowd the save actually held.
  ///
  /// Attached to [_loop], so the file carries the loop's journal and each
  /// step's event digest beside the orders, as every other demo's does.
  void _beginDemo(String asset, String levelHash, Staged staged) {
    _recording?.detach();
    _recording = MatchRecording(
      level: asset,
      levelHash: levelHash,
      simulation: staged.simulation,
    )..attach(_loop);
  }

  /// Writes the match down once it is over, either way.
  ///
  /// Called from [_keep], which already reads [StrategyRun.isOver] once a
  /// frame for the save it clears — a second read here costs nothing and
  /// keeps this file the one place besides that one that has to agree with
  /// `RunSession` about when a match has ended.
  void _endDemo(Staged staged) {
    final recording = _recording;
    _recording = null;
    if (recording == null) {
      staged.simulation.orders.recorder = null;
      return;
    }
    recording.stop(staged.simulation);
    _demos?.write(
      recording.recorded(
        buildStamp: _buildStamp,
        platform: defaultTargetPlatform.name,
      ),
    );
  }

  /// The match's step, installed into [_loop]: it steps whichever match
  /// [_place] last handed it, and adds the map's entity kinds to the
  /// engine's.
  final StrategyPlugin _plugin = StrategyPlugin(kinds: strategyKinds);

  /// The engine's frame: the fixed steps phase by phase, then the frame's —
  /// the loop the view made, with [_plugin] and [_spoken] installed in it and
  /// stepped at [strategyWorld]. It exists once the device is open, and
  /// everything that reads it (a match staged, a demo begun) comes after.
  ///
  /// **The step order a recorded match was written in, phase by phase.**
  /// What one step of the old hand-written loop did, in order, is what the
  /// phases now run:
  ///
  /// 1. `input` — the near camp restocked ([CommandPost.restock]), asked
  ///    before the step so the order is in the queue the step drains;
  /// 2. `physics` — `strategy.step`, the plugin's: the bots, then the
  ///    simulation, and the map's world hanging on its `afterStep`;
  /// 3. `publish` — the recording's checkpoint and poses, then the selection
  ///    pruned of the fallen.
  ///
  /// Nothing else runs inside a step, so a tape recorded before the move
  /// replays to the same bits after it. The loop is handed no input: this
  /// genre records orders, and an `InputState` nobody writes is the loop's
  /// own business.
  ///
  /// **Two of what it offers are deliberately not read here.** `alpha` is
  /// for a picture that draws between two simulated states; the crowd is one
  /// instanced batch written from where everybody is *now*, and blending
  /// would mean the batch keeping each unit's previous transform as well — a
  /// second buffer of a thousand matrices, for a unit a few pixels across.
  /// `lostSteps` belongs in a frame overlay this demo does not have.
  ///
  /// The longest real frame it accepts is the loop's own default, a quarter
  /// of a second: a frame longer than that is not a slow frame — it is a
  /// window being dragged, a lid being shut, or a debugger sitting on a
  /// breakpoint — and handing the whole of it to a fixed step asks for a
  /// minute of simulation at once, which arrives as the entire crowd
  /// teleporting.
  EngineLoop get _loop => _engine!.loop;

  /// The plugins the view installs into its loop, built once so a rebuild
  /// hands the view the same ones.
  late final PluginSettings _plugins = PluginSettings(
    plugins: <Flutter3dPlugin>[_plugin, _spoken],
    registries: <PluginRegistry>[EntityKinds()],
  );

  /// How a match ends, said to a screen reader: a view plugin on the bus's
  /// frame channel, so a match played with it and without it is the same
  /// match step for step.
  late final SpokenEvents _spoken = SpokenEvents(<Spoken<BusEvent>>[
    Spoken<MatchDecided>(
      (MatchDecided decided) => switch (decided.winner) {
        null => 'The match is drawn.',
        viewerSide => 'You won the match.',
        _ => 'You lost the match.',
      },
    ),
  ], captions: _player.captions);

  /// What the player chose, kept beside the saved match and drawn: the
  /// quality preset, their colour vision, high contrast and captions, and
  /// the panel they choose them in.
  late final PlayerSettings _player = PlayerSettings(
    appName: 'flutter3d_demo_strategy',
    storage: widget.storage,
    table: strategyQualityTable,
    phone:
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS,
    onIssue: printIssue,
    onChanged: () {
      if (mounted) setState(() {});
    },
  );

  /// Adds this screen's own systems to [_loop], around the plugin's step.
  void _systems() {
    _loop
      // The near camp has no policy behind it, and a hall makes nothing it was
      // not asked for, so without this the player's side would open with the
      // crowd the document gave it and never gain another while the far camps
      // grew.
      ..addSystem(
        'strategy_demo.restock',
        LoopPhase.input,
        (_) => _command?.restock(),
      )
      ..addSystem('strategy_demo.record', LoopPhase.publish, (_) {
        final Staged? staged = _staged;
        if (staged != null) _recording?.observe(staged.simulation);
      })
      // After the record, and before the picture and the readout: a squad the
      // player is holding may have lost somebody to the step that just ran,
      // and both the count on the screen and the next order given would
      // otherwise be about a crowd one larger than the one on the map. Cheap —
      // it walks the crowd only while something is selected.
      ..addSystem(
        'strategy_demo.prune',
        LoopPhase.publish,
        (_) => _command?.prune(),
        settings: const SystemSettings(after: <String>['strategy_demo.record']),
      )
      // Once the steps have run and never between two of them: a save taken
      // mid-frame would describe a match half a frame old, and the outcome the
      // session republishes has to be the one the last step decided.
      ..addSystem('strategy_demo.session', LoopPhase.animate, (context) {
        final StrategyRun? run = _run;
        final Staged? staged = _staged;
        if (run == null || staged == null) return;
        run.observe();
        // The simulated time this frame accepted, which the steps ran.
        _keep(run, staged, context.dt);
      })
      ..addSystem(
        'strategy_demo.visuals',
        LoopPhase.animate,
        (_) => _staged?.visuals.sync(),
        settings: const SystemSettings(
          after: <String>['strategy_demo.session'],
        ),
      )
      // The camera eases in real time — the frame's, clamped — rather than in
      // steps. The effects and the sound go with it because they read the eye
      // this frame placed: what the effects draw of the world is what this
      // frame shows of the match.
      ..addSystem('strategy_demo.camera', LoopPhase.camera, (context) {
        final Staged? staged = _staged;
        if (staged == null) return;
        final double dt = context.realDt;
        staged.camera.place(dt);
        _camera
          ..setPositionFrom(staged.camera.eye)
          ..lookAt(staged.camera.target);
        _effects?.update(dt, eye: staged.camera.eye);
        _clock += dt;
        _grass?.update(staged.camera.target);
        _marker?.show(_rules?.indicatorOf(0), seconds: _clock);
        _listener.aimAlong(
          staged.camera.eye,
          staged.camera.target - staged.camera.eye,
        );
        _sound?.update(_listener);
      });
  }

  /// Simulated seconds since the run was last written down.
  double _unsaved = 0.0;

  /// Whether a picking question is already waiting on a frame.
  bool _asking = false;

  /// The building the cursor is over, lit.
  MeshNode? _lit;

  /// What the cursor is over, by name, for the line in the corner.
  String? _under;

  @override
  void initState() {
    super.initState();
    _demos = MatchDemoFile(
      appName: 'flutter3d_demo_strategy',
      onIssue: printIssue,
    );
    unawaited(_player.load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _player.useSystem(Accommodations.of(context));
  }

  /// The device is open and the view has made its engine: this screen's
  /// systems go into its loop, and the run is opened in its scene.
  void _engineReady(Flutter3dEngine engine) {
    _engine = engine;
    _player.useDevice(engine.device);
    _systems();
    unawaited(_open(engine));
  }

  /// Opens the run played in the view's scene, and the speakers it is heard
  /// through.
  ///
  /// **The map is not read here**: reading it is `StrategyRun.open`'s job, so
  /// that the same sequence which reads it can also resume the match that was
  /// saved from it. The device is the view's, open before this is called,
  /// because a session asks for one while it loads; the view frees it.
  Future<void> _open(Flutter3dEngine engine) async {
    final StrategyOptions options = widget.options ?? await _readOptions();
    if (!mounted) return;
    _options = options;
    if (options.looks.mist) {
      _viewSettings.value = _viewSettings.value.copyWith(
        volumetricFog: mistFog,
      );
    }
    final run = StrategyRun(
      firstLevel: mapAsset,
      objectives: options.objectives,
      looks: options.looks,
      saves: SaveFile(
        appName: 'flutter3d_demo_strategy',
        storage: widget.storage,
        slot: options.saveSlot,
      ),
      openDevice: () async => engine.device,
      onLevelBuilt: (String asset, String levelHash, Staged staged) {
        _place(staged);
        _beginDemo(asset, levelHash, staged);
      },
    );
    _run = run;
    // A machine with no audio device plays the same map, silent.
    final speakers = openSpeakers(bank: StrategySound.bank)
        .then<Speakers?>((Speakers it) => it)
        .onError<AudioDeviceException>(
          (AudioDeviceException _, StackTrace _) => null,
        );
    // Resumes the saved match if there is one, and starts a fresh one if there
    // is not. Either way the map is whole before anything is put back into it.
    await run.begin();
    if (!mounted) {
      unawaited(speakers.then((Speakers? it) => it?.close()));
      return;
    }
    unawaited(_listen(speakers));
    setState(() {});
  }

  /// The options the settings file holds, with the looks the player's
  /// quality preset draws for `auto`; the defaults when there is no file.
  Future<StrategyOptions> _readOptions() async {
    final settings = await SettingsFile(
      appName: 'flutter3d_demo_strategy',
      storage: widget.storage,
      onIssue: printIssue,
    ).read();
    final phone =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    return StrategyOptions.from(
      settings,
      platform: defaultTargetPlatform,
      // Only the preset is read here: no look of the map moves the picture.
      quality: GameQuality.of(
        settings,
        const Accommodations(),
        phone: phone,
        table: strategyQualityTable,
      ),
    );
  }

  /// Draws the world of the match that is up, through [renderer], in place
  /// of whatever drew the last one.
  ///
  /// A match opened after the first — the next one, once this is won —
  /// comes with a world of its own, and is drawn once its view is open; the
  /// match is stepped meanwhile, and only the picture waits.
  Future<void> _draw(Renderer renderer) async {
    final Staged? staged = _staged;
    final MapWorld? world = _world;
    if (staged == null || world == null) return;
    final effects = await MapEffects.open(
      device: renderer.device,
      scene: _scene,
      renderer: renderer,
      world: world,
      staged: staged,
      sunAlong: _sunAlong,
      sunLight: vm.Vector3(1.0, 0.96, 0.88)..scale(3.2),
      fullElements: _player.quality.row.fullElements,
    );
    if (!mounted || !identical(world, _world)) {
      effects.dispose();
      return;
    }
    _effects?.dispose();
    _effects = effects;
    final Speakers? speakers = _speakers;
    _sound?.stop();
    _sound = speakers == null
        ? null
        : StrategySound(speakers.scene, effects.hearing);
  }

  /// Which way the sunlight falls: where the sun above is pointed, fresh
  /// each time so that nobody normalising or scaling it moves the sun.
  static vm.Vector3 get _sunAlong => vm.Vector3(0.35, -1.0, 0.5)..normalize();

  /// Takes the speakers the effects are heard through once they open, after
  /// the first frame rather than before it: a machine with no sound plays
  /// the same map.
  Future<void> _listen(Future<Speakers?> opening) async {
    final speakers = await opening;
    if (!mounted) {
      await speakers?.close();
      return;
    }
    _speakers = speakers;
    final MapEffects? effects = _effects;
    if (speakers != null && effects != null) {
      _sound = StrategySound(speakers.scene, effects.hearing);
    }
  }

  /// Takes a staged match and gives the screen its half of it.
  ///
  /// Called from inside `StrategyRun.open`, before the session restores
  /// anything — the visuals and the command post are part of "the level is
  /// whole", and a snapshot arrives after that.
  void _place(Staged staged) {
    staged.visuals.addTo(_scene);
    _staged = staged;
    // The last match's world goes with it, and this one's is made from its
    // map: the world a replay of this match will make again.
    _sound?.stop();
    _sound = null;
    _effects?.dispose();
    _effects = null;
    _world?.dispose();
    _world = mapWorldOf(staged.simulation);
    if (_engine case final Flutter3dEngine engine) {
      unawaited(_draw(engine.renderer));
    }
    _command = CommandPost(simulation: staged.simulation, side: viewerSide);
    _showObjectives(staged);
    _showLooks(staged);
    // **The match the loop steps.** Without this the screen ran every phase
    // over a hillside where nobody moved: the plugin was installed and had
    // nothing to step, and only a test mounting the game could see it.
    _plugin.simulation = staged.match;
  }

  /// The ridge's rules and stakes for [staged], in place of the last match's,
  /// when it is played for the ridge; neither when it is not.
  ///
  /// **The rules go into the loop, the stakes into the scene, and neither
  /// into the match.** The book raises its rules in the loop's publish phase
  /// from probes reading the match's counts, and writes only the loop's own
  /// world; the stakes read its indicator once a frame.
  void _showObjectives(Staged staged) {
    _rules?.dispose();
    _rules = null;
    final InstancedMeshNode? old = _marker?.node;
    if (old != null) _scene.remove(old);
    _marker = null;
    final HoldObjectives? objectives = HoldObjectives.of(staged.simulation);
    final Flutter3dEngine? engine = _engine;
    if (objectives == null || engine == null) return;
    _rules = ObjectiveRules.install(_loop, objectives, viewer: viewerSide);
    final marker = RidgeMarker.build(
      engine.device,
      staged.simulation,
      objectives.objectives.first,
    );
    _scene.add(marker.node);
    _marker = marker;
  }

  /// The grass and the mist over [staged], in place of the last match's,
  /// as far as the looks draw them. Neither reads anything but the map.
  void _showLooks(Staged staged) {
    final SceneNode? lawn = _grass?.node;
    if (lawn != null) _scene.remove(lawn);
    _grass = null;
    for (final FogVolumeNode volume in _mist) {
      _scene.remove(volume);
    }
    _mist = const <FogVolumeNode>[];
    final StrategyLooks looks = _options.looks;
    final Flutter3dEngine? engine = _engine;
    final Rgba8Image? splat = staged.splat;
    if (looks.grass && splat != null && engine != null) {
      final GrassField grass = grassOver(
        engine.device,
        ground: staged.simulation.ground,
        splat: splat,
        waterLevel: staged.visuals.waterLevel,
      );
      _scene.add(grass.node);
      _grass = grass;
    }
    if (looks.mist) {
      _mist = valleyMist(mapAWater, staged.simulation.ground);
      _mist.forEach(_scene.add);
    }
  }

  /// After every frame the view drew: the readout, the rectangle and the
  /// lit building are rebuilt on [_frames], over a view that is not.
  void _afterFrame(EngineFrame _) {
    _frames.value++;
    _outlineSelection();
  }

  /// What the view draws with: the map's settings, and the selection
  /// outlined.
  final ValueNotifier<RenderSettings> _viewSettings =
      ValueNotifier<RenderSettings>(_settings);

  /// Outlines the units the player has picked out, as the instances the
  /// last sync drew them as (`RenderSettings.highlightedInstances`).
  ///
  /// **Asked again after every frame, and handed on only when it changed.**
  /// A unit's slot in its batch moves whenever somebody ahead of it in the
  /// crowd walks out of sight or falls, so the instances of a selection are a
  /// fact about the last sync; the view is rebuilt only on the frames they
  /// differ, which for a squad walking in the open is none of them.
  void _outlineSelection() {
    final Staged? staged = _staged;
    final CommandPost? command = _command;
    final List<InstanceRef> outlined = staged == null || command == null
        ? const <InstanceRef>[]
        : staged.visuals.instancesOf(command.selected);
    if (listEquals(outlined, _viewSettings.value.highlightedInstances)) return;
    _viewSettings.value = _viewSettings.value.copyWith(
      highlightedInstances: outlined,
    );
  }

  /// Writes the run down every [_saveEvery] seconds, and lets it go when it
  /// ends.
  ///
  /// **The ending is the session's business, not this file's.** `advance` is
  /// what clears the save on a finished match — and it does nothing twice, so a
  /// match that stays won for every frame afterwards is written off once. Left
  /// to a widget, the same three lines would run sixty times a second and the
  /// save would be deleted again on every one of them.
  ///
  /// `RunSession.save` refuses a finished run of its own accord, so the clock
  /// below needs no guard against writing one down at the finishing line.
  ///
  /// **The demo is written off here too, for the same reason.** `_endDemo`
  /// only ever writes once — its recorder is null on every call after the
  /// first — so reading [StrategyRun.isOver] a second time, already read for
  /// [run.advance], costs nothing and keeps the two files agreeing about the
  /// one frame a match actually ends on.
  void _keep(StrategyRun run, Staged staged, double seconds) {
    if (run.isOver) {
      _endDemo(staged);
      unawaited(run.advance());
      return;
    }
    _unsaved += seconds;
    if (_unsaved < _saveEvery) return;
    _unsaved = 0.0;
    run.save();
  }

  /// Aims [_ray] through a point on the widget, and hands back the world ray.
  ///
  /// The unprojecting is the engine's — `Raycaster.setFromScreen` knows about
  /// the Y flip and the aspect ratio, which are exactly the two things that get
  /// silently reversed when a game writes them out again. What comes back is
  /// handed down as an origin and a direction, which is the seam every genre
  /// here uses for pointing and what keeps `UnitSelection` testable with no camera.
  ///
  /// **The two vectors are the caster's own and are overwritten by the next
  /// aim.** A raycaster keeps one ray so that pointing costs no allocation, so
  /// a caller that wants to hold on to an answer past the next call has to copy
  /// it. Nobody here does: every reader below uses what it is given before
  /// aiming again.
  ({vm.Vector3 origin, vm.Vector3 direction}) _aim(Offset at) {
    _ray.setFromScreen(
      _camera,
      at.dx,
      at.dy,
      width: _surface.width,
      height: _surface.height,
    );
    return (origin: _ray.ray.origin, direction: _ray.ray.direction);
  }

  /// Where a point on the widget lands on the map, or null for a click that
  /// meets no ground.
  vm.Vector3? _ground(Offset at, Staged staged) {
    final ray = _aim(at);
    return groundUnder(
      ray.origin,
      ray.direction,
      planeY: staged.camera.focus.y,
    );
  }

  /// A click: pick out a worker, or send the ones already picked.
  void _tap(Offset at) {
    final staged = _staged;
    final command = _command;
    if (staged == null || command == null) return;

    final ray = _aim(at);
    switch (command.unitUnder(ray.origin, ray.direction)) {
      // One of ours: it becomes the selection, replacing whatever was picked.
      case final StrategyUnit unit when unit.side == viewerSide:
        setState(() => command.select(unit));

      // Theirs. **This is where an attack order goes, and there is not one to
      // give.** `orders.dart` says why in as many words: a unit has no target,
      // no reach and no health, so an `AttackOrder` written today would be a
      // document with nowhere to be carried out. Doing nothing is the honest
      // answer — in particular the selection is left standing, because a click
      // that cannot be obeyed must not disband the squad the player gathered.
      case StrategyUnit _:
        break;

      // Empty ground: an order, for the picked units and nobody else.
      case null:
        final vm.Vector3? goal = _ground(at, staged);
        if (goal != null) command.orderTo(goal);
    }
  }

  /// A rectangle: everybody of ours standing inside it, on the ground.
  ///
  /// Both corners are projected onto the same flat plane, which is what makes
  /// this a rectangle in the world rather than a frustum — see `groundUnder`
  /// for what that costs on a hillside and why it is paid.
  void _band(Offset from, Offset to) {
    final staged = _staged;
    final command = _command;
    if (staged == null || command == null) return;

    final vm.Vector3? corner = _ground(from, staged);
    final vm.Vector3? opposite = _ground(to, staged);
    if (corner == null || opposite == null) return;
    setState(() => command.selectWithin(corner, opposite));
  }

  /// Says what the cursor is over: a unit by ray, anything else by pixel.
  ///
  /// **The crowd is asked first, and it has to be.** A batch is picked as the
  /// batch, so the pass would answer "the crowd" for a cursor over any worker
  /// on the map and could never name one. The ray can, and it is also the
  /// cheaper question — no frame is drawn to answer it.
  ///
  /// The other side's workers are named only where this side can see them. The
  /// map is already drawn through side [viewerSide]'s eyes, and a readout that
  /// named a unit standing under the fog would be a line of text handing the
  /// player what the picture is careful not to show.
  void _sight(Offset at) {
    final staged = _staged;
    final command = _command;
    if (staged == null || command == null) return;

    final ray = _aim(at);
    final StrategyUnit? unit = command.unitUnder(ray.origin, ray.direction);
    final bool seen =
        unit != null &&
        (unit.side == viewerSide ||
            staged.simulation.fog.sees(
              viewerSide,
              unit.position.x,
              unit.position.z,
            ));
    if (seen) {
      setState(() {
        _light(null);
        _under = unit.side == viewerSide ? 'worker' : 'their worker';
      });
      return;
    }
    _hover(at);
  }

  /// Asks the next frame what is drawn under the cursor, and lights it.
  ///
  /// **The first place a game in this repository uses the picking pass.** A ray
  /// against bounds — which is what every other genre here points with, and
  /// what the click below still uses to find a spot of ground — answers "which
  /// box did I point at", and a box is a metre wider than the hall in it. The
  /// pass draws the scene again with each mesh writing its own number and reads
  /// the one pixel back, so the answer is the silhouette: the corner of a hall
  /// stops being the hall exactly where it looks like it does.
  ///
  /// One question at a time. The pass costs a scene's worth of draws on the
  /// frame it runs, and a pointer that moves sixty times a second would
  /// otherwise queue sixty of them — the cursor would be answered about where
  /// it used to be, more slowly, for ever.
  void _hover(Offset at) {
    final Renderer? renderer = _engine?.renderer;
    if (renderer == null || _asking) return;
    _asking = true;
    renderer
        .pick(PickRequest(at.dx / _surface.width, at.dy / _surface.height))
        .then(
          (PickResult? picked) {
            if (!mounted) return;
            final MeshNode? node = picked?.node;
            setState(() {
              _asking = false;
              _light(node);
              _under = _nameOf(picked) ?? node?.name;
            });
          },
          // A pick belongs to a frame, and a frame can fail — see `pickPixel`.
          // Nothing about the game depends on the answer, so a question that
          // cannot be answered is one nothing was under.
          onError: (Object _, StackTrace _) {
            if (!mounted) return;
            setState(() {
              _asking = false;
              _light(null);
              _under = null;
            });
          },
        );
  }

  /// What [picked] names when it is a unit: the instance the pass found,
  /// turned into the unit the last sync drew there — a worker, a soldier, a
  /// ram, theirs or ours — or null when it is not one.
  ///
  /// **The pass now says which copy of a batch was drawn under the pixel**
  /// (`PickResult.instanceIndex`), so a unit the ray's radius test missed —
  /// the soldier's raised spear, a ram's long body — is still named by its
  /// silhouette. The other side's are only drawn where this side can see
  /// them, so naming what was drawn names nothing the fog hides.
  String? _nameOf(PickResult? picked) {
    final Staged? staged = _staged;
    final int? index = picked?.instanceIndex;
    if (staged == null || picked == null || index == null) return null;
    final StrategyUnit? unit = staged.visuals.unitAt(picked.node, index);
    if (unit == null) return null;
    final String kind = unit.type.name == UnitType.tank.name
        ? 'ram'
        : unit.type.name;
    return unit.side == viewerSide ? kind : 'their $kind';
  }

  /// Lights [node] if it is a building, and puts out whatever was lit.
  ///
  /// Buildings only. A batch is picked as the batch by the engine's own
  /// account, so lighting what the cursor found over the crowd would light
  /// every unit on the map — and over the fog it would light the fog.
  ///
  /// **What the cursor is over is set by the caller, not here.** The two used to
  /// be one method, and the early return below — which skips the work when the
  /// same thing is still lit — skipped the name with it: moving the cursor from
  /// one thing that is not a building to another left the readout naming the
  /// first for as long as the pointer stayed off the halls.
  void _light(MeshNode? node) {
    final staged = _staged;
    if (staged == null) return;
    final MeshNode? wanted = staged.visuals.buildings.contains(node)
        ? node
        : null;
    if (identical(wanted, _lit)) return;
    _lit?.material.emissive = LinearColor.black;
    _lit = wanted;
    wanted?.material.emissive = LinearColor(0.30, 0.26, 0.10);
  }

  @override
  void dispose() {
    _player.dispose();
    _rules?.dispose();
    _sound?.stop();
    unawaited(_speakers?.close());
    _effects?.dispose();
    _world?.dispose();
    _frames.dispose();
    _viewSettings.dispose();
    // The device and the renderer are the view's, and go with it.
    super.dispose();
  }

  /// A button went down: a drag starts, and which kind it is is decided now.
  ///
  /// **Decided on the button rather than settled by a gesture arena.** A
  /// `GestureDetector` is not told which button dragged it, so a screen that
  /// wanted a rectangle on one button and a pan on another could not be built
  /// out of one; a `Listener` sees the buttons and competes with nobody.
  void _down(PointerDownEvent event) {
    _panning = event.buttons != kPrimaryButton;
    // No corners for a drag that is moving the view. They would draw a
    // rectangle of no size in the corner of the screen for as long as the
    // player pushed the map about.
    if (_panning) return;
    _bandFrom = event.localPosition;
    _bandTo = event.localPosition;
  }

  /// The pointer moved with a button held: push the view, or stretch the
  /// rectangle.
  void _drag(PointerMoveEvent event, Staged staged) {
    if (_panning) {
      staged.camera.pan(-event.delta.dx * 0.12, -event.delta.dy * 0.12);
      return;
    }
    if (_bandFrom == null) return;
    setState(() => _bandTo = event.localPosition);
  }

  /// The button came up: a click, or the rectangle it turned out to be.
  void _up() {
    final Offset? from = _bandFrom;
    final Offset? to = _bandTo;
    setState(() {
      _bandFrom = null;
      _bandTo = null;
    });
    if (from == null || to == null || _panning) return;
    if ((to - from).distance <= _slop) {
      _tap(to);
    } else {
      _band(from, to);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: <Widget>[
      Positioned.fill(
        child: ValueListenableBuilder<RenderSettings>(
          valueListenable: _viewSettings,
          builder: (BuildContext context, RenderSettings _, Widget? _) =>
              _view(),
        ),
      ),
      // **Above the view, not around it.** A browser build draws into a
      // platform view, and a platform view takes every pointer event over
      // it; a transparent layer on top is an ordinary Flutter widget again.
      Positioned.fill(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            _surface = constraints.biggest;
            return _pointer(
              ListenableBuilder(
                listenable: _frames,
                builder: (BuildContext context, Widget? _) => _overlay(),
              ),
            );
          },
        ),
      ),
      // The looks a player needs and the quality preset: what this game
      // reads of the shared panel. It has no keys to rebind, no pad and no
      // volumes of its own to set.
      ..._player.overlays(),
    ],
  );

  /// The view the map is drawn in, rebuilt when its settings change.
  Widget _view() => Flutter3dView(
    scene: _scene,
    camera: _camera,
    device: DeviceSettings(
      device: widget.device,
      // A browser holds the frame to 960×540 for its fill rate; a
      // desktop draws at whatever size the view was laid out at.
      canvasSize: fixedResolution
          ? const CanvasSize.fixed(kRenderWidth, kRenderHeight)
          : const CanvasSize.layout(),
    ),
    // No origin shift: the map is a hundred and sixty metres across,
    // and a recorded match moves no body the match did not.
    loop: const LoopSettings(timing: strategyWorld, originShift: null),
    plugins: _plugins,
    view: ViewSettings(
      settings: _player.drawn(_viewSettings.value),
      quality: _player.quality.adaptive,
    ),
    onCreated: _engineReady,
    onFrame: _afterFrame,
  );

  /// The mouse over the map: the scroll that pulls the view back, the drags
  /// that push it or stretch a rectangle, the click, and the hover.
  Widget _pointer(Widget child) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerSignal: (PointerSignalEvent event) {
      if (event is PointerScrollEvent) {
        _staged?.camera.zoom(event.scrollDelta.dy * 0.05);
      }
    },
    onPointerDown: _down,
    onPointerMove: (PointerMoveEvent event) {
      if (_staged case final Staged staged) _drag(event, staged);
    },
    onPointerUp: (PointerUpEvent _) => _up(),
    // A pointer taken away mid-drag — the window losing it, a touch
    // cancelled — is not a click and is not a rectangle. Without this the
    // next press would stretch a rectangle from wherever the lost one began.
    onPointerCancel: (PointerCancelEvent _) => setState(() {
      _bandFrom = null;
      _bandTo = null;
    }),
    child: MouseRegion(
      onHover: (PointerHoverEvent event) => _sight(event.localPosition),
      onExit: (PointerExitEvent _) => setState(() {
        _light(null);
        _under = null;
      }),
      child: child,
    ),
  );

  /// What is drawn over the map: the rectangle being dragged and the
  /// readout, once a match is up.
  Widget _overlay() {
    final staged = _staged;
    final command = _command;
    if (staged == null || command == null) return const SizedBox.expand();
    return Stack(
      children: <Widget>[
        if (_bandFrom case final Offset from)
          if (_bandTo case final Offset to)
            // Drawn from the corners rather than from the units it holds:
            // the selection is decided when the button comes up, and a
            // rectangle that highlighted its catch as it went would be
            // walking the crowd on every mouse move to show an answer that
            // is not final.
            Positioned.fromRect(
              rect: Rect.fromPoints(from, to),
              child: const _Band(),
            ),
        StrategyHud(
          readout: readoutOf(
            staged.match,
            side: viewerSide,
            selected: command.count,
            under: _under,
            objective: objectiveText(staged.simulation, side: viewerSide),
            notice: _rules?.noticeOf(0),
          ),
        ),
      ],
    );
  }
}

/// The rectangle being dragged.
class _Band extends StatelessWidget {
  const _Band();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFF8FD3FF), width: 1.0),
        color: const Color(0xFF8FD3FF).withValues(alpha: 0.12),
      ),
    ),
  );
}
