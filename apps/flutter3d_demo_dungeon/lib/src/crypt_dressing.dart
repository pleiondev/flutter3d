/// What the crypt wears on top of its looks: the lights shaped as their
/// fires, mist in its pits and corridors, probes projected onto each room's
/// walls, signs over its doors, streaks behind its rockets and rings out
/// from its blasts, sparks that land and bodies that knock as they fall.
///
/// **All of it reads the run and none of it writes to it**: the lights,
/// the probes and the mist are the scene's; the signs and the streaks are
/// nodes of their own; the rings and the knocks are decided from what a
/// step published. A tape replays to the same bytes with this on or off,
/// which `test/crypt_dressing_test.dart` checks of the crypt's own demo.
///
/// **Behind one setting and the quality preset.**
/// [CryptDressingSettings.dressing] is `auto` until the player says: on
/// where the preset draws [CryptDressingSettings.effect], which is High, so
/// on a desktop and off on a handset, whose frame has no room for a fog
/// march and area shadows, unless the player picks High there.
library;

import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter3d/flutter3d.dart'
    show
        CameraNode,
        GraphicsDevice,
        LinearColor,
        RenderMaterial,
        Renderer,
        Scene,
        SceneDepthReading,
        TextAtlas,
        VolumetricFogSettings;
import 'package:flutter3d_app/flutter3d_app.dart'
    show FlutterTextRasterizer, LoadedLevel;
import 'package:flutter3d_audio_core/flutter3d_audio_core.dart'
    show AudioScene, SoundDef;
import 'package:flutter3d_game/flutter3d_game.dart'
    show
        GameEffect,
        GameQuality,
        GameQualityTable,
        GameSettings,
        QualityLevel,
        SettingKey;
import 'package:flutter3d_game_physics/contacts.dart'
    show ContactSoundTable, ContactSounds, ContactVoice;
import 'package:flutter3d_game_shooter/flutter3d_game_shooter.dart'
    show ProjectileSystem;
import 'package:flutter3d_particles/flutter3d_particles.dart'
    show ParticleSystem, RibbonTrail, RibbonTrailNode;
import 'package:flutter3d_post/distortion.dart' show ShockwaveAddon;
import 'package:flutter3d_sim/flutter3d_sim.dart' show ContactEvent, Level;
import 'package:vector_math/vector_math.dart';

import 'blast_looks.dart';
import 'crypt_lamps.dart';
import 'crypt_rooms.dart';
import 'crypt_signs.dart';

/// The setting this game adds of its own. Footstep captions follow the
/// player's captions setting, `GameSettingKeys.captions`.
abstract final class CryptDressingSettings {
  /// Whether the crypt wears its dressing: `auto` (as the quality preset
  /// draws [effect]), `on` or `off`.
  static const SettingKey<String> dressing = SettingKey<String>(
    'dungeon.dressing',
    fallback: 'auto',
  );

  /// The dressing as a whole, on from High where the preset draws it; each
  /// costly part of it is a row of [qualityTable] of its own, and comes off
  /// by itself on auto ([partOn]). Never given up for room as a whole.
  static const GameEffect effect = GameEffect(
    'crypt.dressing',
    from: QualityLevel.high,
  );

  /// The crypt's quality table: one row for each costly part of the
  /// dressing — the rings, the mist, the lamps' area shadows, the sparks
  /// landing on the depth, the rockets' streaks and the rooms' boxed
  /// probes — so on auto a warm device gives up the rings first and the
  /// probes' boxes last, before the view lowers its row.
  static final GameQualityTable qualityTable = GameQualityTable(
    rows: GameQualityTable.standard.rows,
    effects: const <GameEffect>[
      GameEffect.shockwave,
      GameEffect.fogVolumes,
      GameEffect.areaShadows,
      GameEffect.depthCollision,
      GameEffect.ribbonTrails,
      GameEffect.boxProbes,
    ],
  );

  /// Whether [settings] draw the dressing's [part] while it is on: all of
  /// them when the player said `on`, else as [quality] draws [part], or
  /// without one, everywhere but a handset ([phone]).
  static bool partOn(
    GameSettings settings,
    GameEffect part, {
    required bool phone,
    GameQuality? quality,
  }) => switch (settings.valueOf(dressing)) {
    'on' => true,
    'off' => false,
    _ => quality?.allows(part) ?? !phone,
  };

  /// Whether [settings] dress the crypt: on `auto`, as [quality] draws
  /// [effect], or without one, everywhere but a handset ([phone]).
  static bool isOn(
    GameSettings settings, {
    required bool phone,
    GameQuality? quality,
  }) => switch (settings.valueOf(dressing)) {
    'on' => true,
    'off' => false,
    _ => quality?.allows(effect) ?? !phone,
  };
}

/// The crypt's dressing for the level that is up, put on and taken off.
final class CryptDressing {
  /// Dressing drawn on [device] beside [particles], whose sparks it lets
  /// land; [shockwaves] is the addon the game installs.
  CryptDressing({
    required this.device,
    required this.particles,
    ShockwaveAddon? shockwaves,
    ContactSounds? contacts,
  }) : shockwaves = shockwaves ?? ShockwaveAddon(),
       contacts = contacts ?? ContactSounds(table: cryptContacts);

  /// What every material the crypt's bodies are made of sounds like when
  /// it meets another: the engine's table, and a dull knock for a body of
  /// no material — a monster's corpse — so a ragdoll is heard landing.
  static final ContactSoundTable cryptContacts = ContactSoundTable(
    materials: ContactSoundTable.standard.materials,
    pairs: ContactSoundTable.standard.pairs,
    fallback: const ContactVoice(impact: ContactSoundTable.softImpact),
  );

  /// Where the streaks and signs are uploaded.
  final GraphicsDevice device;

  /// The game's particles, whose sparks land while the dressing is on.
  final ParticleSystem particles;

  /// The rings spawned at the blasts: the plugin the game installs.
  final ShockwaveAddon shockwaves;

  /// The knocks, scrapes and rolls of bodies meeting.
  final ContactSounds contacts;

  /// The rockets' streaks.
  late final ProjectileTrails trails = ProjectileTrails(
    () => RibbonTrailNode(
      device: device,
      trail: RibbonTrail(
        lifetimeSeconds: 0.35,
        width: 0.14,
        spacing: 0.25,
        color: ProjectileTrails.exhaust,
      ),
      material: _exhaust,
      name: 'rocket trail',
    ),
  );

  static final RenderMaterial _exhaust = RibbonTrail.material(
    additive: true,
    name: 'rocket exhaust',
  );

  /// Whether the dressing is on.
  bool get isOn => _on;
  bool _on = false;

  // Which parts' quality rows are drawn while the dressing is on; every one
  // until [use] says.
  bool Function(GameEffect effect) _allows = _every;
  static bool _every(GameEffect effect) => true;
  // The mist and the streaks as they are now, each put on or taken off by
  // itself.
  final Set<GameEffect> _drawn = <GameEffect>{};
  Renderer? _renderer;

  LoadedLevel? _loaded;
  CryptLamps? _lamps;
  List<CryptRoom> _rooms = const <CryptRoom>[];
  CryptMist? _mist;
  CryptSigns? _signs;
  int _signsFor = 0;
  SceneDepthReading? _depth;
  Locale _locale = const Locale('en');

  /// The rooms of the level up, found when it arrived.
  List<CryptRoom> get rooms => _rooms;

  /// The level's mist, once it has arrived.
  CryptMist? get mist => _mist;

  /// The level's lamps, once it has arrived.
  CryptLamps? get lamps => _lamps;

  /// The level's signs, once they are drawn.
  CryptSigns? get signs => _signs;

  /// The sounds to load before the first knock: every one the contact
  /// table can play.
  List<SoundDef> get sounds => contacts.table.all;

  /// [loaded], in [level]'s words and starting on the floor at
  /// [levelFloor], dressed now if the dressing is on.
  ///
  /// The last level's dressing goes with it: its scene is gone.
  void enter(Level level, LoadedLevel loaded, {required double levelFloor}) {
    _undress();
    _signs?.remove();
    _signs = null;
    _signsFor++;
    _loaded = loaded;
    _lamps = CryptLamps(level, loaded.scene);
    final probes = <Vector3>[
      for (final probe in loaded.probes) probe.readPosition(),
    ];
    _rooms = roomsAround(loaded.collision, probes);
    _mist = CryptMist(
      <CryptRoom>[..._rooms, ...passagesBetween(loaded.collision, _rooms)],
      color: level.fogColor,
      levelFloor: levelFloor,
    );
    contacts.silence();
    if (_on) _dress();
  }

  /// Draws, while the dressing is on, the parts whose rows [allows]: the
  /// mist as [GameEffect.fogVolumes], the lamps' shapes and shadows as
  /// [GameEffect.areaShadows], the rooms' boxes as [GameEffect.boxProbes],
  /// the sparks landing as [GameEffect.depthCollision] and the streaks as
  /// [GameEffect.ribbonTrails]; the others come off until it allows them
  /// again. The rings are the game's to ask before each one.
  void use(bool Function(GameEffect effect) allows) {
    _allows = allows;
    if (_on) _apply();
  }

  /// Whether the sparks land: the dressing on, and its
  /// [GameEffect.depthCollision] row drawn.
  bool get lands => _on && _allows(GameEffect.depthCollision);

  /// The dressing put on or taken off; [renderer] is where the sparks read
  /// the depth from.
  void turn({required bool on, Renderer? renderer}) {
    _renderer = renderer ?? _renderer;
    if (on == _on) return;
    _on = on;
    if (on) {
      _dress();
    } else {
      particles.sceneDepth = null;
      _depth?.close();
      _depth = null;
      _undress();
    }
  }

  void _dress() {
    final loaded = _loaded;
    if (loaded == null) return;
    _apply();
    if (_signs case final signs?) {
      signs.addTo(loaded.scene.root);
    } else {
      unawaited(_drawSigns(loaded));
    }
  }

  /// Each costly part on or off by its row, the dressing being on.
  void _apply() {
    final loaded = _loaded;
    if (loaded == null) return;
    bool wants(GameEffect part) => _on && _allows(part);
    _lamps?.dress(on: wants(GameEffect.areaShadows));
    boxProbes(loaded.probes, _rooms, on: wants(GameEffect.boxProbes));
    if (_turned(GameEffect.fogVolumes, wants(GameEffect.fogVolumes))) {
      _mist?.remove();
      if (wants(GameEffect.fogVolumes)) _mist?.addTo(loaded.scene.root);
    }
    if (_turned(GameEffect.ribbonTrails, wants(GameEffect.ribbonTrails))) {
      trails.enter(
        wants(GameEffect.ribbonTrails) ? loaded.scene.root : null,
      );
    }
    if (wants(GameEffect.depthCollision)) {
      _depth ??= _renderer?.createSceneDepthReading();
    } else {
      _depth?.close();
      _depth = null;
    }
    particles.sceneDepth = _depth;
  }

  // Whether [part] changed to [on], noting it.
  bool _turned(GameEffect part, bool on) =>
      on ? _drawn.add(part) : _drawn.remove(part);

  void _undress() {
    final loaded = _loaded;
    _lamps?.dress(on: false);
    if (loaded != null) boxProbes(loaded.probes, _rooms, on: false);
    _mist?.remove();
    _signs?.remove();
    trails.enter(null);
    contacts.silence();
    _drawn.clear();
  }

  /// The signs of the level up drawn once, in the app's language, and
  /// stood in its scene if it is still up and the dressing still on.
  Future<void> _drawSigns(LoadedLevel loaded) async {
    final asked = _signsFor;
    try {
      final signs = await CryptSigns.load(
        atlas: _atlas,
        level: loaded.level,
        locale: _locale,
      );
      if (asked != _signsFor) return;
      _signs = signs;
      if (_on && identical(_loaded, loaded)) signs.addTo(loaded.scene.root);
    } on Object catch (error) {
      debugPrint('signs: not drawn ($error)');
    }
  }

  late final TextAtlas _atlas = TextAtlas(
    device: device,
    rasterizer: const FlutterTextRasterizer(),
  );

  /// The signs said in [locale] from now on.
  void speak(Locale locale) {
    if (locale == _locale) return;
    _locale = locale;
    if (_signs case final signs?) unawaited(signs.relocale(locale));
  }

  /// The air the mist is marched through: on, and with no fog of its own,
  /// so the volumes are the only volumetric fog there is; off while the
  /// dressing is.
  VolumetricFogSettings get volumetricFog =>
      _on && _drawn.contains(GameEffect.fogVolumes)
      ? VolumetricFogSettings(
          enabled: true,
          density: 0.0,
          steps: 32,
          distance: 30.0,
          color: _loaded?.level.fogColor,
          ambient: const LinearColor(0.02, 0.018, 0.016),
        )
      : const VolumetricFogSettings();

  /// What a step just run looks and sounds like: a ring out from each of
  /// [projectiles]' blasts seen through [camera] in a picture [aspect]
  /// wide, unless [reduceMotion]; and [contactEvents] heard, [dt] seconds
  /// after the last step.
  void step(
    ProjectileSystem? projectiles,
    Iterable<ContactEvent> contactEvents, {
    required CameraNode camera,
    required double aspect,
    required double dt,
    required bool reduceMotion,
  }) {
    if (!_on) return;
    if (projectiles != null && !reduceMotion) {
      for (final blast in projectiles.detonations) {
        if (shockwaveFor(blast.position, camera, aspect: aspect)
            case final wave?) {
          shockwaves.spawn(wave);
        }
      }
    }
    contacts.step(contactEvents, dt);
  }

  /// Once a frame: the streaks moved after the rockets and turned to [eye],
  /// the mist nearest it shown, and the knocks heard since played on
  /// [audio].
  void frame(
    ProjectileSystem? projectiles,
    double dt, {
    required Vector3 eye,
    required AudioScene audio,
  }) {
    if (!_on) return;
    if (_drawn.contains(GameEffect.ribbonTrails)) {
      trails.follow(
        projectiles == null
            ? const Iterable<(Object?, Vector3)>.empty()
            : rocketsIn(projectiles),
        dt,
        eye,
      );
    }
    if (_drawn.contains(GameEffect.fogVolumes)) _mist?.nearest(eye);
    contacts.play(audio);
  }

  /// Everything let go, for the screen going.
  void dispose() {
    _undress();
    particles.sceneDepth = null;
    _depth?.close();
    _depth = null;
  }

  /// The scene the level up is drawn in, while one is.
  Scene? get scene => _loaded?.scene;
}
