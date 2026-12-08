// Not a fixed step: `portableStepExempt and repeatableStepExempt` in
// tool/structure/repository.dart says why for this file.
// ignore_for_file: flutter3d_lints/step_reads_no_clock

/// A first-person sandbox of blocks.
///
///     flutter run -d macos
///
/// **The game `flutter3d_voxel` is for.** Rolling hills drawn from a seed,
/// in sixty-four metres square of chunks: walk them, dig the block you look
/// at, put one from the hotbar against the face you look at, and quit — the
/// next launch finds the world as it was left, because what is kept is the
/// seed and the edits, never the blocks.
///
/// What it exercises, each through the package rather than beside it:
///
/// * **Meshes** — every chunk is a node a material, and an edit draws again
///   only the chunks whose faces it moved (`ChunkMeshes`).
/// * **Collision** — the body is a `CharacterController` in a
///   `CollisionWorld` the chunks' greedy boxes are in, attached to the run's
///   physics: the native core where it starts, the Dart reference with
///   `--dart-define=FLUTTER3D_PHYSICS=dart`.
/// * **Navigation** — the navigation mesh is baked again where each edit
///   lands, and the HUD says whether the body could still walk back to where
///   it started: wall yourself in and it says no.
/// * **Saves** — the world, the body, the hotbar and the hour, as a
///   `Snapshot`, a few seconds after the last edit and when the window goes.
/// * **The sky** — the air's own, over a day of twenty minutes, with stars
///   at night; see `Daylight` in `flutter3d_game_kit/world.dart`.
/// * **Photo mode** — P stops the world and hands over a camera; see
///   `photo_mode.dart`.
///
/// * **Replays** — every step reads its input, so the play is recorded as
///   it happens: F5 keeps the run so far as a `.f3drun` — the tape, the
///   loop's journal, each step's events, checkpoints of the whole state and
///   where the body and the falling blocks went — and F9 plays the last one
///   kept back from its start and says whether it went where it went.
/// * **Streamed worlds** — F6 writes the world beside the save as cells of
///   a `WorldCellGrid`, each with its tile of ground and the edits standing
///   in it, the files `writeLevelCells` writes; see `world_cells.dart`.
///
/// W A S D walk, space jumps, shift runs, drag to look. A click digs, a
/// right click places — or Q and E — and 1 to 5 or the wheel pick a block.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_effects/flutter3d_effects.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show Accommodations, DemoFile, DemoReplay, DesktopInput;
import 'package:flutter3d_game_physics/elements.dart' show DaylightOnWater;
import 'package:flutter3d_game_ui/settings.dart' show PlayerSettings;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show physicsFallbackReason, preparePhysics, usePhysics;
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show EngineLoop, InputState, ReplayException;

import 'src/block_surfaces.dart';
import 'src/chunk_meshes.dart';
import 'src/elements.dart';
import 'src/palette.dart';
import 'src/photo_mode.dart';
import 'src/runs.dart';
import 'src/staging.dart';
import 'src/world_cells.dart';

/// What this build calls itself in a run file.
const String _buildStamp = String.fromEnvironment(
  'FLUTTER3D_BUILD_STAMP',
  defaultValue: 'dev',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The run's physics, chosen once: the core, which the browser fetches as
  // WebAssembly, or the reference where it will not start.
  await preparePhysics();
  // The world as it was left, read before the first frame so the window
  // comes up on the right world.
  final storage = defaultStorage('flutter3d_demo_sandbox');
  final saved = await storage.read(sandboxSaveName);
  runApp(SandboxApp(storage: storage, saved: saved));
}

/// The application: one screen.
class SandboxApp extends StatelessWidget {
  /// The sandbox, in a window of its own, over the world [saved] in
  /// [storage], drawn with [device] when one is given.
  const SandboxApp({super.key, required this.storage, this.saved, this.device});

  /// Where the world is kept.
  final Storage storage;

  /// The world as it was left, or null for a new one.
  final String? saved;

  /// A device the view borrows instead of opening the platform's own: the
  /// software one, in a test.
  final GraphicsDevice? device;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Voxel Sandbox',
    debugShowCheckedModeBanner: false,
    home: SandboxScreen(storage: storage, saved: saved, device: device),
  );
}

/// The saved world in a `Flutter3dView`, which opens the device and steps
/// the loop; the blocks and the elements are laid into its engine.
class SandboxScreen extends StatefulWidget {
  /// The one screen, over the world [saved] in [storage], drawn with
  /// [device] when one is given.
  const SandboxScreen({
    super.key,
    required this.storage,
    this.saved,
    this.device,
  });

  /// Where the world is kept.
  final Storage storage;

  /// The world as it was left, or null for a new one.
  final String? saved;

  /// A device the view borrows instead of opening the platform's own.
  final GraphicsDevice? device;

  @override
  State<SandboxScreen> createState() => _SandboxScreenState();
}

/// The frame's exposure, below the renderer's default: with the block
/// pictures on, a sunlit top at the default rolled off to nearly white, its
/// picture and the shade in its corners gone with it.
const double _exposure = 1.1;

/// The sun's shadows at twice the renderer's default tile. Every edge in a
/// world of blocks is a long straight one, and the sun crosses them at a
/// slant, so at the default a step's shadow came out as a saw of texels
/// along the sand.
const ShadowSettings _shadows = ShadowSettings(resolution: 2048);

class _SandboxScreenState extends State<SandboxScreen> {
  late final Storage _storage = widget.storage;

  /// The world as it was left, or a new one: before the device opens, so
  /// the window comes up on the right world.
  late final SandboxRun _run = SandboxRun.fromSaved(
    widget.saved,
    backend: usePhysics(),
  );

  final CameraNode _camera = CameraNode(name: 'eye');

  /// Nearly nothing shows this: the sky is drawn wherever no block stands.
  /// It is what is behind the first frames, before the world has loaded.
  static final LinearColor _clear = LinearColor.fromSrgb(0.55, 0.72, 0.9, 1.0);

  /// The sun and the moon, moved along the day by [Daylight.light] every
  /// frame. The sun first: the renderer shadows the first one that asks.
  final LightNode _sun = LightNode(name: 'sun');
  final LightNode _moon = LightNode(name: 'moon');

  /// The world the blocks are laid in. The ambient's colour is the sky's:
  /// the renderer takes it from the physical sky, so it is blue at noon and
  /// dark at midnight with no tint typed for either.
  late final Scene _scene = Scene()
    ..ambientIntensity = 0.35 * LightNode.legacyUnit
    ..add(_sun)
    ..add(_moon)
    ..add(_camera);

  /// P stops the world and hands the player a camera.
  final PhotoMode _photo = sandboxPhotoMode();

  final InputState _input = InputState();
  late final DesktopInput _keys = DesktopInput(
    state: _input,
    actions: sandboxActionMap(),
  );
  final FocusNode _keyboard = FocusNode();

  /// Saves when the window is hidden or goes, whatever is waiting.
  late final AppLifecycleListener _lifecycle;

  /// What a drag turned the eye by since the last step, handed to the loop,
  /// which spreads it over the frame's steps.
  final Vector2 _drag = Vector2.zero();

  /// The engine the view made, once the device is open.
  Flutter3dEngine? _engine;

  /// The run being recorded, and the last one kept. Begun once the elements
  /// are up, since the state it starts from holds them.
  SandboxRuns? _runs;

  /// What the last keep or replay came to, for the status.
  String _said = 'F5 keeps the run · F9 plays the last one back';

  /// The run's steps on the view's [loop], and the window's own after
  /// them — the day's light, the chunks drawn again, the save. Stopped
  /// while a photo is taken.
  void _install(EngineLoop loop) {
    _run.install(loop, _input);
    loop
      ..addSystem('sandbox.daylight', LoopPhase.animate, (_) {
        _run.day.light(sun: _sun, moon: _moon);
        if (_run.elements case final elements?) {
          _run.day.lightWater(elements.elements);
        }
      })
      ..addSystem('sandbox.chunks', LoopPhase.render, (_) {
        final stale = _run.takeStaleSurfaces();
        if (stale.isNotEmpty) _meshes?.refresh(stale);
      })
      ..addSystem('sandbox.save', LoopPhase.ui, (frame) {
        if (!_run.unsaved) return;
        _sinceEdit += frame.realDt;
        if (_sinceEdit > 3.0) _save();
      });
  }

  /// Seconds since the last edit was saved, counting only while one is
  /// waiting: a save a few seconds after building stops, not one a block.
  double _sinceEdit = 0.0;

  /// Where a press went down and with which buttons, to tell a click from
  /// a drag.
  ({Offset at, int buttons})? _down;
  double _dragged = 0.0;

  /// The chunks drawn, once the blocks' pictures are read.
  ChunkMeshes? _meshes;
  Object? _error;

  /// What the player chose, kept beside the world, and the panel they
  /// choose it in: the quality preset, their colour vision, high contrast
  /// and captions.
  late final PlayerSettings _player = PlayerSettings(
    appName: 'flutter3d_demo_sandbox',
    storage: _storage,
    phone:
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS,
    table: sandboxQualityTable,
    onChanged: () {
      if (mounted) setState(() {});
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _save, onDetach: _save);
    _run.day.light(sun: _sun, moon: _moon);
    unawaited(_player.load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _player.useSystem(Accommodations.of(context));
  }

  /// The device is open: the blocks, the elements and the run are laid into
  /// the engine.
  void _created(Flutter3dEngine engine) {
    _engine = engine;
    _player.useDevice(engine.device);
    engine.view.clearColor = _clear;
    unawaited(_lay(engine));
  }

  Future<void> _lay(Flutter3dEngine engine) async {
    try {
      final device = engine.device;
      // A picture a block face, from `assets/blocks/`.
      final surfaces = await BlockSurfaces.load(device, rootBundle);
      if (!mounted) return;
      final meshes = ChunkMeshes(
        device,
        engine.scene,
        _run.blocks,
        surfaces: surfaces,
      );
      // Water over the blocks and fire through the planks: the physics
      // core's, drawn and heard by the effects package.
      final elements = await Elements.open(
        device: device,
        renderer: engine.renderer,
        scene: engine.scene,
        load: rootBundle.load,
        quality: const ElementsQuality(
          liquid: LiquidDetail.light,
          fire: FireDetail.full,
        ),
      );
      if (!mounted) {
        elements.dispose();
        return;
      }
      _run.elements = BlockElements(
        blocks: _run.blocks,
        elements: elements,
        device: device,
        setBlock: _run.setBlock,
        surfaces: surfaces,
      );
      _install(engine.loop);
      _runs = SandboxRuns(
        loop: engine.loop,
        run: _run,
        file: DemoFile(appName: 'flutter3d_demo_sandbox'),
        buildStamp: _buildStamp,
        platform: defaultTargetPlatform.name,
      )..begin();
      setState(() => _meshes = meshes);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  /// Before the loop steps: the world is stopped while a photo is framed,
  /// the day with it — no step runs, and what the keys and the drag ask for
  /// goes to the photo camera.
  void _beforeFrame(EngineFrame frame) {
    if (_runs == null) return;
    frame.engine.loop.isPaused = _photo.isActive;
    if (_photo.isActive) _photo.fly(frame.seconds);
  }

  /// After the loop has stepped: the eye placed, and the screen built
  /// again for the status, the hotbar and the day's sky.
  void _afterFrame(EngineFrame frame) {
    _placeCamera();
    // Not while a photo is drawn: a rebuild draws a frame on the renderer
    // the tiles are drawn on — see `capturePhoto`.
    if (mounted && !_photo.isBusy) setState(() {});
  }

  /// Opens photo mode where the eye is, or closes it.
  void _togglePhoto() {
    if (_photo.isActive) {
      setState(_photo.leave);
      return;
    }
    // Whatever the hands were holding is let go, or the walk comes back
    // out of photo mode still walking.
    _input.clear();
    setState(
      () => _photo.enter(
        world: _run.physics,
        eye: _run.eye,
        target: _run.eye + _run.gaze,
        anchor: _run.walk.body.position,
      ),
    );
  }

  /// Draws the photo at [scale] times the window and saves it.
  Future<void> _takePhoto(int scale) async {
    final engine = _engine;
    if (engine == null || _photo.isBusy) return;
    final size =
        MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    setState(() => _photo.isBusy = true);
    // The frame saying so is drawn first; after it nothing redraws until the
    // picture is done.
    await SchedulerBinding.instance.endOfFrame;
    final taken = await savePhoto(
      renderer: engine.renderer,
      scene: engine.scene,
      camera: _camera,
      width: (size.width * scale).round(),
      height: (size.height * scale).round(),
      settings: _settings(filtered: false),
      filter: _photo.filter,
      clearColor: _clear,
      shelf: defaultPhotoShelf('sandbox'),
      name: 'sandbox-${DateTime.now().millisecondsSinceEpoch}.png',
    );
    if (!mounted) return;
    setState(() {
      _photo
        ..isBusy = false
        ..said = taken.saved.message;
    });
  }

  /// What every frame is drawn with: the day's sky, and in photo mode the
  /// chosen filter when [filtered], and the photo camera's exposure once its
  /// dials have been turned.
  RenderSettings _settings({bool filtered = true}) {
    final game = RenderSettings(
      exposure: _exposure,
      shadows: _shadows,
      sky: _run.day.sky,
      look: filtered && _photo.isActive
          ? _photo.look(const LookSettings())
          : const LookSettings(),
    );
    return _photo.isActive ? _photo.settings(game) : game;
  }

  /// Puts the eye on the camera, or the photo camera when one is flying.
  void _placeCamera() {
    if (_photo.isActive) {
      _photo.applyTo(_camera);
    } else {
      _camera.projection = _photo.lens;
      _run.walk.placeCamera(_camera);
    }
  }

  void _save() {
    _sinceEdit = 0.0;
    if (_run.unsaved) _run.save(_storage).ignore();
  }

  /// Keeps the run so far, and says so.
  void _keep() {
    final kept = _runs?.keep();
    setState(
      () => _said = kept == null
          ? 'Nothing to keep yet'
          : 'Kept a run of ${kept.tape.steps} steps',
    );
  }

  /// F6: the world written beside the save as a streamed world, a file a
  /// cell with its tile of ground and the edits standing in it
  /// (`world_cells.dart`), and says how many.
  Future<void> _writeCells() async {
    String said;
    try {
      final manifest = await writeSandboxCells(_run.snapshot(), _storage);
      said = 'Wrote the world as ${manifest.cells.length} cells';
    } on StorageException {
      said = 'The world\'s cells could not be written';
    }
    if (mounted) setState(() => _said = said);
  }

  /// Plays the last run kept back from its start, and says how it went.
  Future<void> _replay() async {
    final runs = _runs;
    // The world is stopped while a photo is framed; a replay would move it.
    if (runs == null || _photo.isActive) return;
    String said;
    try {
      final replay = await runs.replay();
      said = switch (replay) {
        null => 'No run kept to play back',
        DemoReplay(divergence: final d?) =>
          'Played ${replay.steps} steps; it parted at step ${d.step}',
        DemoReplay(eventDivergence: final e?) =>
          'Played ${replay.steps} steps; the events parted at step ${e.step}',
        _ => 'Played ${replay.steps} steps, every checkpoint matched',
      };
    } on ReplayException catch (refused) {
      said = 'Not replayed: ${refused.message}';
    } on FormatException catch (error) {
      said = 'Not replayed: ${error.message}';
    }
    if (!mounted) return;
    setState(() => _said = said);
  }

  void _onPointerUp(PointerUpEvent event) {
    final down = _down;
    _down = null;
    // A click in photo mode digs nothing: the world is stopped.
    if (down == null || _dragged > 6.0 || _photo.isActive) return;
    final action = down.buttons & kSecondaryMouseButton != 0
        ? SandboxActions.place
        : SandboxActions.dig;
    _input
      ..press(action)
      ..release(action);
  }

  @override
  void dispose() {
    _save();
    _lifecycle.dispose();
    _keyboard.dispose();
    unawaited(_keys.close());
    _runs?.dispose();
    _run.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (_error) {
    final Object error => DidNotStart(
      error,
      background: const Color(0xFF14161A),
      foreground: const Color(0xFFFF8A80),
    ),
    null => _game(ready: _runs != null),
  };

  /// What the keys do: photo mode's first, then flint, the bucket and the
  /// run file, then the walk's.
  KeyEventResult _onKey(KeyEvent event) {
    if (_runs == null) return KeyEventResult.ignored;
    if (event is KeyDownEvent &&
        !_photo.isBusy &&
        (event.logicalKey == LogicalKeyboardKey.keyP ||
            (_photo.isActive &&
                event.logicalKey == LogicalKeyboardKey.escape))) {
      _togglePhoto();
      return KeyEventResult.handled;
    }
    final photoSays = _photo.key(
      event,
      onCapture: (int scale) => unawaited(_takePhoto(scale)),
    );
    if (photoSays != null) {
      setState(() {});
      return photoSays;
    }
    // Flint and a bucket: the elements' own keys, past the walk's.
    if (event is KeyDownEvent) {
      // As actions, taken by the next step like a dig or a place.
      if (event.logicalKey == LogicalKeyboardKey.keyF) {
        _input
          ..press(SandboxActions.strike)
          ..release(SandboxActions.strike);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyR) {
        _input
          ..press(SandboxActions.pour)
          ..release(SandboxActions.pour);
        return KeyEventResult.handled;
      }
      // The run: kept, or played back. Not input — nothing a step
      // reads, and nothing a tape should hold.
      if (event.logicalKey == LogicalKeyboardKey.f5) {
        _keep();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.f9) {
        _replay();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.f6) {
        unawaited(_writeCells());
        return KeyEventResult.handled;
      }
    }
    return _keys.handleKeyEvent(event);
  }

  Widget _game({required bool ready}) => Scaffold(
    backgroundColor: const Color(0xFF14161A),
    body: Listener(
      onPointerDown: (PointerDownEvent event) {
        _keyboard.requestFocus();
        _down = (at: event.localPosition, buttons: event.buttons);
        _dragged = 0.0;
      },
      onPointerMove: (PointerMoveEvent event) {
        if (_down == null) return;
        _dragged += event.delta.distance;
        if (_photo.isActive) {
          _photo.turn(
            event.delta.dx,
            event.delta.dy,
            perPixel: _run.walk.lookSpeed,
          );
        } else {
          _drag.add(Vector2(event.delta.dx, event.delta.dy));
        }
      },
      onPointerUp: _onPointerUp,
      onPointerSignal: (PointerSignalEvent event) {
        if (event is! PointerScrollEvent || _photo.isActive) return;
        final by = event.scrollDelta.dy > 0 ? 1 : hotbar.length - 1;
        _input.requestSlot((_run.slot + by) % hotbar.length);
      },
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Flutter3dView(
            scene: _scene,
            camera: _camera,
            device: DeviceSettings(device: widget.device),
            view: ViewSettings(
              settings: _player.drawn(_settings()),
              quality: _player.quality.adaptive,
              // Held still while a photo's tiles are drawn on the same
              // renderer.
              frames: _photo.isBusy
                  ? FrameDemand.onRequest
                  : FrameDemand.continuous,
              placeholder: const ColoredBox(color: Color(0xFF14161A)),
            ),
            loop: LoopSettings(
              input: _input,
              drainLook: (Vector2 out) {
                out.add(_drag);
                _drag.setZero();
              },
            ),
            focusNode: _keyboard,
            autofocus: true,
            onKeyEvent: _onKey,
            onCreated: _created,
            onBeforeFrame: _beforeFrame,
            onFrame: _afterFrame,
          ),
          if (!ready)
            const Center(child: CircularProgressIndicator())
          // In photo mode the picture is the world, and the bar is all
          // that is over it.
          else if (_photo.isActive)
            PhotoBar(mode: _photo)
          else ...<Widget>[
            const IgnorePointer(child: Center(child: _Crosshair())),
            Positioned(
              left: 16,
              top: 16,
              child: SafeArea(
                child: _Status(run: _run, said: _said),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: Center(child: _Hotbar(selected: _run.slot)),
            ),
            ..._player.overlays(opening: _input.clear),
          ],
        ],
      ),
    ),
  );
}

class _Crosshair extends StatelessWidget {
  const _Crosshair();

  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 14,
    height: 14,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.fromBorderSide(
          BorderSide(color: Color(0xCCFFFFFF), width: 2),
        ),
      ),
    ),
  );
}

/// What is looked at, whether home is still reachable, and the controls.
class _Status extends StatelessWidget {
  const _Status({required this.run, required this.said});

  final SandboxRun run;

  /// What the last keep or replay came to.
  final String said;

  @override
  Widget build(BuildContext context) {
    final hit = run.target;
    final looked = hit == null
        ? 'nothing in reach'
        : '${blockKinds[run.blocks.at(hit.x, hit.y, hit.z)]?.name ?? 'a block'}'
              ' at ${hit.x}, ${hit.y}, ${hit.z}';
    final physics = physicsFallbackReason == null
        ? usePhysics().name
        : '${usePhysics().name} (the core would not start)';
    return DefaultTextStyle(
      style: const TextStyle(
        color: Colors.white,
        fontSize: 14,
        shadows: <Shadow>[Shadow(blurRadius: 4)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Looking at $looked'),
          Text(
            run.homeReachable
                ? 'The way home is open'
                : 'No way home on foot from here',
          ),
          Text('${run.blocks.editCount} blocks changed · physics: $physics'),
          Text(said),
          const SizedBox(height: 6),
          const Text(
            'WASD walk · space jumps · drag to look · click digs · '
            'right click places · 1–5 picks · F strikes flint at planks · '
            'R tips a bucket of water · P photo mode · F5 keep the run · '
            'F9 play it back · F6 write the world as cells',
            style: TextStyle(color: Color(0xFFB8C2CF), fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _Hotbar extends StatelessWidget {
  const _Hotbar({required this.selected});

  final int selected;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      for (var i = 0; i < hotbar.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: _Swatch(kind: blockKinds[hotbar[i]]!, chosen: i == selected),
        ),
    ],
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.kind, required this.chosen});

  final BlockKind kind;
  final bool chosen;

  @override
  Widget build(BuildContext context) => Container(
    width: 44,
    height: 44,
    // The block's side, the picture it is drawn with, over its colour for
    // the moment before the picture is read.
    decoration: BoxDecoration(
      color: Color.from(
        alpha: 1,
        red: kind.color.x,
        green: kind.color.y,
        blue: kind.color.z,
      ),
      image: DecorationImage(
        image: AssetImage('assets/blocks/${kind.side}.jpg'),
        fit: BoxFit.cover,
      ),
      border: Border.all(
        color: chosen ? Colors.white : const Color(0x66000000),
        width: chosen ? 3 : 1,
      ),
    ),
    alignment: Alignment.bottomCenter,
    child: Text(
      kind.name,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 9,
        shadows: <Shadow>[Shadow(blurRadius: 3)],
      ),
    ),
  );
}
