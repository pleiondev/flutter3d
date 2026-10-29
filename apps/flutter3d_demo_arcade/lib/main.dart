/// Meteor Yard: a top-down ship over a 3D yard, and all five bridges at once.
///
///     flutter run -d macos
///
/// The fifth demo game in this repository, and the smallest: one
/// self-contained app rather than a separate `flutter3d_game_arcade`
/// simulation package, the way `packages/flutter3d_game/example` and
/// `packages/flutter3d_app/example` are self-contained, just bigger. There is
/// no genre package behind this because there is no genre here to reuse — the
/// point of this app is `packages/flame_flutter3d`, wired up for real:
///
/// * **Transform** — the ship is a `FlameRigidBody` (`ShipComponent`), so
///   its 3D collider is what actually moves and the Flame position is a read
///   of that, not the other way round.
/// * **ECS** — each level's bots are `flutter3d_sim` `Actor`s under a
///   `BotBrain` stepped by a real `ActorSystem`, not animated by hand: they
///   patrol, and on the later levels chase the ship and sidestep a ram.
/// * **Physics** — the ship and the bots' colliders share one
///   `CollisionWorld`; a `CollisionBridge` on the ship reports a contact back
///   into Flame, where a head-on ram downs the bot and anything else hits
///   the ship.
///
/// Four levels, in `lib/src/levels.dart`: more bots, faster, then hunting,
/// then dodging, with fewer hits allowed. Clear every bot to move on;
/// after a loss, Enter plays the level again.
/// * **Input** — `FlameInputBridge` drives a `Bindings`/`InputState` pair,
///   the same objects `flutter3d_game`'s own `DesktopInput` would write into.
/// * **Camera** — a `CameraSyncController` keeps an orthographic flutter3d
///   camera framed on wherever Flame's own `Viewfinder` follows the ship to.
///
/// See `lib/src/arcade_game.dart`'s own doc comment for the one non-obvious
/// design call this app makes: a bot is an `ActorComponent`, never a
/// `FlameRigidBody`, because one physical collider cannot honestly be
/// both.
library;

import 'dart:async';

import 'package:flame/camera.dart' show Viewfinder;
import 'package:flame_flutter3d/flame_flutter3d.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show Accommodations, DemoFile, Storage;
import 'package:flutter3d_game_ui/settings.dart' show PlayerSettings;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show preparePhysics;

import 'src/arcade_game.dart';
import 'src/runs.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The run's physics, chosen once: the core, which the browser fetches as
  // WebAssembly, or the reference where it will not start.
  await preparePhysics();
  runApp(const ArcadeApp());
}

/// The app around the one screen: a title and no debug banner.
class ArcadeApp extends StatelessWidget {
  /// The application; a test hands it a device in [existing] and the
  /// player's settings in [storage].
  const ArcadeApp({super.key, this.existing, this.storage});

  /// A device and renderer the yard draws on instead of opening the
  /// platform's own: what a test with no GPU hands in.
  final BorrowedRenderer? existing;

  /// Where the player's settings are kept; the platform's own when null.
  final Storage? storage;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Meteor Yard',
    debugShowCheckedModeBanner: false,
    home: _ArcadeScreen(existing: existing, storage: storage),
  );
}

/// The yard, the status line over it and, on a touch device, the stick:
/// everything the game shows, in one screen.
class _ArcadeScreen extends StatefulWidget {
  const _ArcadeScreen({required this.existing, required this.storage});

  final BorrowedRenderer? existing;
  final Storage? storage;

  @override
  State<_ArcadeScreen> createState() => _ArcadeScreenState();
}

class _ArcadeScreenState extends State<_ArcadeScreen> {
  /// Starts on the level `--dart-define=ARCADE_LEVEL=n` names, counting from
  /// one, so a later level can be looked at without playing through the
  /// ones before it. Set before [ArcadeGameStaging.spawnWorld], which builds
  /// the bots of whatever level the game is on.
  ///
  /// `--dart-define=ARCADE_DRAWBRIDGES=true` raises the motorised
  /// drawbridges across the bots' lanes, where the run's physics drives a
  /// hinge (the core does; the reference has no joints). A yard with them is
  /// a simulation of its own, and its runs play back only in such a yard.
  final ArcadeGame _game =
      ArcadeGame(
          withDrawbridges:
              const bool.fromEnvironment('ARCADE_DRAWBRIDGES') &&
              ArcadeGameDrawbridges.canRaise,
        )
        ..levelIndex =
            (const int.fromEnvironment('ARCADE_LEVEL', defaultValue: 1) - 1)
                .clamp(0, arcadeLevels.length - 1);

  /// The run being flown, from take-off, written to the game's demo file
  /// each time a level is lost or cleared: what a bug report attaches and
  /// what [replayArcadeRun] plays back.
  late final ArcadeRuns _runs = ArcadeRuns(
    _game,
    file: DemoFile(appName: 'flutter3d_demo_arcade'),
  );

  /// Looks straight down at the yard, `up` chosen so the camera's own +Z
  /// points the same way Flame's own +Y already does on screen — the two
  /// layers agree about which way is "down the page" without either one
  /// flipping an axis to match the other.
  late final CameraNode _camera =
      CameraNode(
          name: 'eye',
          projection: const OrthographicProjection(height: viewHeight),
        )
        ..setPosition(0.0, cameraHeight, 0.0)
        ..setLocalForward(Vector3(0.0, -1.0, 0.0), up: Vector3(0.0, 0.0, -1.0));

  /// **The viewfinder's zoom is set to the camera's height before the first
  /// sync.** Flowing Flame to flutter3d, [CameraSyncController] writes
  /// `1 / zoom` into the orthographic height every frame, and a viewfinder
  /// left at Flame's default zoom of one turned the yard's 22 metres into
  /// one: the ship filled the screen.
  late final CameraSyncController _cameraSync = CameraSyncController(
    camera: _camera,
    viewfinder: _game.camera.viewfinder..zoom = 1.0 / viewHeight,
    plane: ArcadeGame.cameraPlane,
    direction: SyncDirection.flameToScene,
  );

  /// Flame's own viewfinder follows the ship; the flutter3d camera then
  /// copies that onto its own plane, once a frame, in [_cameraSync.advance].
  ///
  /// **The HUD is rebuilt from here.** [Flutter3dFlameWidget] rebuilds only
  /// itself, and the HUD is its sibling, so nothing else ever redraws it.
  /// After the frame rather than now, for the reason the widget gives: this
  /// runs inside `GameWidget`'s own build.
  ///
  /// **Held inside the yard.** Following the ship to the bottom of the yard
  /// put half the window below its floor, on black. The view is
  /// [viewHeight] metres tall and as wide as the window's shape makes it;
  /// along each axis where that is smaller than the yard it follows the
  /// ship up to the edge and no further, and where it is not, it stays on
  /// the middle of the yard.
  void _onTick(double dt) {
    final Viewfinder viewfinder = _game.camera.viewfinder;
    final Vector2 window = _game.size;
    final double aspect = window.y > 0.0 ? window.x / window.y : 16.0 / 9.0;
    double held(double at, double halfView, double halfYard) =>
        halfView >= halfYard
        ? 0.0
        : at.clamp(halfView - halfYard, halfYard - halfView);
    viewfinder.position = Vector2(
      held(_game.ship.position.x, viewHeight * 0.5 * aspect, arenaHalfWidth),
      held(_game.ship.position.y, viewHeight * 0.5, arenaHalfDepth),
    );
    _cameraSync.update(dt);
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (mounted) setState(() {});
    });
  }

  /// A phone or a tablet has no keys to fly with, so it gets the on-screen
  /// stick. A desktop and a browser keep the keys and a clean screen.
  /// What the player chose, and the panel they choose it in: the quality
  /// preset, their colour vision, high contrast and captions. The Flame host
  /// times the frames for the preset's controller, so auto steps down on a
  /// device too slow for the top row.
  ///
  /// The yard has no looks of its own to switch: its drawbridges are part
  /// of the simulation, and every run is recorded with them.
  late final PlayerSettings _player = PlayerSettings(
    appName: 'flutter3d_demo_arcade',
    storage: widget.storage,
    phone:
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS,
    table: arcadeQualityTable,
    onChanged: () {
      if (mounted) setState(() {});
    },
  );

  /// The yard as this player sees it; the host draws it at the row their
  /// preset's controller chose.
  RenderSettings _drawn() => _player.drawn(arcadeRenderSettings);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _player.useSystem(Accommodations.of(context));
  }

  @override
  void initState() {
    super.initState();
    unawaited(_player.load());
    switch (defaultTargetPlatform) {
      case TargetPlatform.android || TargetPlatform.iOS:
        _game.addJoystick();
      case TargetPlatform.fuchsia ||
          TargetPlatform.linux ||
          TargetPlatform.macOS ||
          TargetPlatform.windows:
        break;
    }
  }

  @override
  void dispose() {
    _runs.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF14161A),
    body: Stack(
      children: <Widget>[
        Flutter3dFlameWidget(
          game: _game,
          camera: _camera,
          existing: widget.existing,
          settings: _drawn,
          // The same controller until the preset changes, which rebuilds
          // this with the new one.
          quality: _player.quality.adaptive,
          buildScene: (GraphicsDevice device) {
            _player.useDevice(device);
            final scene = Scene();
            _game
              ..spawnWorld(device, scene)
              ..rainMeteors();
            _runs.begin();
            // The craft models arrive a moment later and replace the
            // primitives the yard was built with; see [ArcadeGameCrafts].
            unawaited(_game.dressWithCrafts());
            return scene;
          },
          onTick: _onTick,
          // The meteors' fires draw through the 3D layer's renderer, which
          // there is only once the scene is built.
          onCreated: (Renderer renderer) => unawaited(
            _game.meteors?.drawFires(renderer, rootBundle.load) ??
                Future<void>.value(),
          ),
        ),
        // Below the status bar and any notch: a phone draws the app edge to
        // edge, and the HUD sat under the clock.
        Positioned(
          left: 16,
          top: 16,
          child: SafeArea(child: _Hud(game: _game)),
        ),
        ..._player.overlays(),
      ],
    ),
  );
}

/// Score, hits and the win/lose banner — read straight off [ArcadeGame],
/// and rebuilt once a frame by [_ArcadeScreenState._onTick]. Not by
/// [Flutter3dFlameWidget]: its rebuild reaches only its own subtree, and this
/// is its sibling.
class _Hud extends StatelessWidget {
  const _Hud({required this.game});

  final ArcadeGame game;

  @override
  Widget build(BuildContext context) {
    final style = const TextStyle(
      color: Colors.white,
      fontSize: 16.0,
      shadows: <Shadow>[Shadow(blurRadius: 4.0)],
    );
    final int levelNumber = game.levelIndex + 1;
    final bool touch = game.joystick != null;
    final String status = game.gameOver
        ? 'LEVEL $levelNumber LOST — ${touch ? 'tap to' : 'Enter to'} try again'
        : game.cleared
        ? 'YARD CLEARED — ${game.elapsed.toStringAsFixed(1)}s'
        : game.levelCleared
        ? 'LEVEL $levelNumber CLEARED — next one coming'
        : game.level.hunters > 0
        ? 'Ram them head on. Magenta bots hunt you. Keep out of the '
              'meteors\' shadows and their fires'
        : touch
        ? 'Ram the bots head on. Stick to fly'
        : 'Ram the bots head on. WASD / arrows to fly. Keep out of the '
              'meteors\' shadows and their fires';

    return DefaultTextStyle(
      style: style,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Level $levelNumber / ${arcadeLevels.length}'),
          Text('Time: ${game.elapsed.toStringAsFixed(1)}s'),
          Text('Hits: ${game.hits} / ${game.maxHits}'),
          Text('Bots left: ${game.bots.length}'),
          Text('Rammed: ${game.rammed}'),
          const SizedBox(height: 8.0),
          // A lost level is replayed with Enter on a keyboard, and with a
          // tap on this line where there is none.
          if (game.gameOver)
            GestureDetector(onTap: game.retry, child: Text(status))
          else
            Text(status),
        ],
      ),
    );
  }
}
