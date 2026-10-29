/// River Sortie: a jet up a river that never ends, a Flame game drawn in 3D.
///
///     flutter run -d macos
///
/// A homage to River Raid, which Carol Shaw wrote for the Atari 2600 in 1982:
/// the river narrows and splits round islands, tankers and helicopters
/// cross it, jets cut over it, the tank runs dry unless the jet flies low
/// over a depot, and a bridge ends every stretch and has to be shot down
/// to pass. Lose a jet and the next starts past the last bridge brought
/// down. The river is the same every run, as it was on the cartridge,
/// because it is laid out by a seeded generator rather than drawn by hand.
///
/// **Flame runs the game, flutter3d draws it.** `lib/src/river_game.dart` is
/// an ordinary Flame game: components, hitboxes, `onCollisionStart`, a
/// keyboard handler, Flame's own joystick and button on a phone, and a HUD
/// Flame paints. It owns its 3D world through `HasFlutter3d`: the river, the
/// lens, the haze and the camera chasing the jet. Every component that moves
/// is an `Object3dComponent` from `flame_flutter3d`, which writes its Flame
/// position into a scene node each frame; `Flutter3dFlameWidget` puts the 3D
/// layer under Flame's and runs both from Flame's clock. This file hands it
/// the game.
library;

import 'dart:async';

import 'package:flame_flutter3d/flame_flutter3d.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart' show RenderSettings, Renderer;
import 'package:flutter3d_game/flutter3d_game.dart'
    show Accommodations, GameEffect, Storage;
import 'package:flutter3d_game_ui/settings.dart'
    show PlayerSettings, SettingsSection;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show preparePhysics;

import 'src/looks_section.dart';
import 'src/river_game.dart';
import 'src/river_water.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The core the hits' fires burn in: its library on a desktop or a phone,
  // its module in a browser.
  await preparePhysics();
  runApp(const RiverApp());
}

/// Whether [platform] gets Flame's stick and fire button: a phone or a tablet,
/// which has no keys to fly with. A desktop and a browser keep the keys.
bool hasTouchControls(TargetPlatform platform) =>
    platform == TargetPlatform.android || platform == TargetPlatform.iOS;

/// The game as an application: [RiverScreen] in a [MaterialApp].
class RiverApp extends StatelessWidget {
  /// The application; it takes nothing.
  const RiverApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    title: 'River Sortie',
    debugShowCheckedModeBanner: false,
    home: RiverScreen(),
  );
}

/// The game's one screen: the river in a Flame widget, the craft models and
/// the sprites loaded.
class RiverScreen extends StatefulWidget {
  /// The screen, which makes its own [RiverGame]; a test hands it a device
  /// in [existing] and the player's settings in [storage].
  const RiverScreen({super.key, this.existing, this.storage});

  /// A device and renderer the game draws on instead of opening the
  /// platform's own: what a test with no GPU hands in.
  final BorrowedRenderer? existing;

  /// Where the player's settings are kept; the platform's own when null.
  final Storage? storage;

  @override
  State<RiverScreen> createState() => _RiverScreenState();
}

class _RiverScreenState extends State<RiverScreen> {
  /// Starts on the level `--dart-define=RIVER_LEVEL=n` names, counting from
  /// one, so a later level can be looked at without flying up to it.
  ///
  /// The heavier looks (contrails, shockwaves, canyon mist) are the
  /// player's: [RiverLooks.chosen] from their settings, asked every frame,
  /// so they follow the settings once read, every change in the panel, and
  /// the preset on auto as the frames bring it down.
  late final RiverGame _game = RiverGame(models: true, billboards: true)
    ..startOnLevel(
      const int.fromEnvironment('RIVER_LEVEL', defaultValue: 1) - 1,
    )
    ..chooseLooks = () => RiverLooks.chosen(_player.settings, _player.quality);

  /// The river's own water, drawn over the game's plane once there is a
  /// renderer: running down the valley, parting round the hulls, and
  /// spilling over a weir under every bridge. Less of it on a phone.
  late final RiverWaterLayer _water = RiverWaterLayer(
    // The player's preset: light on a phone unless they picked high.
    light: !_player.quality.row.fullElements,
  );

  /// A phone or a tablet has no keys, so it gets Flame's stick and trigger.
  /// What the player chose, and the panel they choose it in: the quality
  /// preset, their colour vision, high contrast and captions, and the
  /// river's looks. The Flame host times the frames for the preset's
  /// controller, so auto steps down on a device too slow for the top row.
  late final PlayerSettings _player = PlayerSettings(
    appName: 'flutter3d_demo_river',
    storage: widget.storage,
    phone: hasTouchControls(defaultTargetPlatform),
    table: RiverLooks.qualityTable,
    onChanged: () {
      if (mounted) setState(() {});
    },
  );

  /// The river as this player sees it; the host draws it at the row their
  /// preset's controller chose.
  RenderSettings _drawn() => _player.drawn(_game.renderSettings());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _player.useSystem(Accommodations.of(context));
  }

  @override
  void initState() {
    super.initState();
    unawaited(_player.load());
    if (hasTouchControls(defaultTargetPlatform)) _game.addTouchControls();
    _game.add(_water);
    // A hit's ring asks the player's preset, and reduced motion with it.
    _game.shockwavesAllowed = () =>
        _player.quality.allows(GameEffect.shockwave);
    // Taking off is the player's first key, touch or button, and a browser
    // lets a page make a sound only after one.
    _game.onFirstFlight = () => unawaited(_game.sound.open());
    // `--dart-define=RIVER_HITBOXES=true` draws every hitbox in the scene,
    // round the craft it belongs to.
    _game.debugHitboxes3d = const bool.fromEnvironment('RIVER_HITBOXES');
  }

  @override
  void dispose() {
    unawaited(_game.sound.close());
    // Its worlds and meshes go before the device they are drawn on.
    _water.close();
    // The world lives with the game, not the widget: it goes here.
    _game.close3d();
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
          existing: widget.existing,
          settings: _drawn,
          // The same controller until the preset changes, which rebuilds
          // this with the new one.
          quality: _player.quality.adaptive,
          onCreated: (Renderer renderer) => _player.useDevice(renderer.device),
        ),
        ..._player.overlays(
          extra: const <SettingsSection>[RiverLooksSection()],
        ),
      ],
    ),
  );
}
