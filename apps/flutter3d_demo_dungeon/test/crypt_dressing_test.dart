/// What the crypt wears on top of its looks, and that wearing it changes
/// nothing the run computes.
///
///     flutter test test/crypt_dressing_test.dart
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_audio_core/flutter3d_audio_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_content/shooter_sample.dart';
import 'package:flutter3d_demo_dungeon/src/blast_looks.dart';
import 'package:flutter3d_demo_dungeon/src/crypt_dressing.dart';
import 'package:flutter3d_demo_dungeon/src/crypt_lamps.dart';
import 'package:flutter3d_demo_dungeon/src/crypt_rooms.dart';
import 'package:flutter3d_demo_dungeon/src/crypt_signs.dart';
import 'package:flutter3d_demo_dungeon/src/effects.dart';
import 'package:flutter3d_demo_dungeon/src/monster_bars.dart';
import 'package:flutter3d_demo_dungeon/src/reactions.dart';
import 'package:flutter3d_demo_dungeon/src/run_cubit.dart';
import 'package:flutter3d_demo_dungeon/src/staging.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show
        Accommodations,
        GameEffect,
        GameQuality,
        GameSettingKeys,
        GameSettings,
        InputState,
        RunPlaying,
        SaveFile,
        Storage;
import 'package:flutter3d_game_physics/contacts.dart' show ContactSoundTable;
import 'package:flutter3d_game_shooter/flutter3d_game_shooter.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show Actor, ActorDied, ContactEvent, EntityKind, GameEvent, Level;
import 'package:flutter_test/flutter_test.dart';

import 'heard_events.dart';

const double _dt = 1.0 / 60.0;

Level _level(String name) => Level.fromJson(
  jsonDecode(File('assets/levels/$name.json').readAsStringSync())
      as Map<String, Object?>,
);

GraphicsDevice _device() => CpuDevice(
  width: 16,
  height: 9,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// The rooms of [name], found in its own collision world.
(Level, CollisionWorld, List<CryptRoom>) _rooms(String name) {
  final level = _level(name);
  final world = CollisionWorld();
  level.addTo(world);
  final probes = <Vector3>[
    for (final e in level.entities)
      if (e.type == 'reflection_probe')
        e.position.toVector3Relative(WorldPosition.origin),
  ];
  return (level, world, roomsAround(world, probes));
}

final class _Storage extends Storage {
  final Map<String, String> documents = <String, String>{};

  @override
  Future<String?> read(String name) async => documents[name];

  @override
  Future<void> write(String name, String contents) async {
    documents[name] = contents;
  }

  @override
  Future<void> remove(String name) async => documents.remove(name);
}

/// The crypt assembled the way the game assembles it, on a device with no
/// window, its first level up; with the rocket launcher in hand when
/// [rockets].
Future<LevelReady> _crypt({bool rockets = false, InputState? input}) async {
  final run = RunCubit(
    DungeonRun(
      firstLevel: 'assets/levels/crypt.json',
      registry: sampleRegistry(extra: const <EntityKind>[WidgetSurfaceKind()]),
      input: input ?? InputState(),
      inventory: startingInventory(),
      saves: SaveFile(appName: 'dungeon', storage: _Storage()),
      device: _device(),
    ),
  );
  await run.begin();
  // After the start, which hands the run a fresh inventory.
  if (rockets) run.inventory.arsenal.selectSlot(3);
  return (run.state as RunPlaying<LevelReady>).level;
}

/// A rasteriser that draws every run as one block, answering a turn later
/// as the platform's text engine does.
final class _Blocks extends TextRasterizer {
  @override
  Future<RasterizedText> rasterize(TextRasterRequest request) async {
    final width = 4 * request.text.length + 1;
    return RasterizedText(
      width: width,
      height: 8,
      coverage: Uint8List(width * 8)..fillRange(0, width * 8, 255),
      baseline: 6.0,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the setting', () {
    test('is on unless the game is played on a handset, until the player '
        'says', () {
      // Mutation: read `auto` as on everywhere — a phone marches the fog.
      const auto = GameSettings();
      expect(CryptDressingSettings.isOn(auto, phone: false), isTrue);
      expect(CryptDressingSettings.isOn(auto, phone: true), isFalse);
      final on = auto.withValue(CryptDressingSettings.dressing, 'on');
      final off = auto.withValue(CryptDressingSettings.dressing, 'off');
      expect(CryptDressingSettings.isOn(on, phone: true), isTrue);
      expect(CryptDressingSettings.isOn(off, phone: false), isFalse);
    });

    test('follows the quality preset on auto', () {
      // Mutation: ignore the quality on auto — Low on a desktop still
      // marches the fog, and High on a phone never does.
      const auto = GameSettings();
      const system = Accommodations();
      final unchosen = GameQuality.of(auto, system, phone: false);
      final low = GameQuality.of(
        auto.withValue(GameSettingKeys.qualityPreset, 'low'),
        system,
        phone: false,
      );
      final high = GameQuality.of(
        auto.withValue(GameSettingKeys.qualityPreset, 'high'),
        system,
        phone: true,
      );
      final phoneDefault = GameQuality.of(auto, system, phone: true);
      bool on(GameQuality quality, {required bool phone}) =>
          CryptDressingSettings.isOn(auto, phone: phone, quality: quality);
      expect(on(unchosen, phone: false), isTrue);
      expect(on(low, phone: false), isFalse);
      expect(on(high, phone: true), isTrue);
      expect(on(phoneDefault, phone: true), isFalse);
      // The player's word beats the preset.
      expect(
        CryptDressingSettings.isOn(
          auto.withValue(CryptDressingSettings.dressing, 'on'),
          phone: false,
          quality: low,
        ),
        isTrue,
      );
    });
  });

  group('the rooms', () {
    test('stop at the walls, not at the far wall of the next room', () {
      // Mutation: one ray a wall instead of the middle of seven — the first
      // room runs out through its doorway to z = -32, the crypt's far end.
      final (_, _, rooms) = _rooms('crypt');
      expect(rooms, hasLength(4));
      final first = rooms.first;
      expect(first.min.x, closeTo(-6.0, 0.05));
      expect(first.max.x, closeTo(6.0, 0.05));
      expect(first.min.z, closeTo(2.0, 0.05));
      expect(first.max.z, closeTo(14.0, 0.05));
      expect(first.floor, closeTo(0.0, 1e-6));
      expect(first.isCorridor, isFalse);
    });

    test('and the passage between two rooms is found from them', () {
      // Mutation: skip `passagesBetween` — the corridor the crypt opens
      // with has no mist.
      final (_, world, rooms) = _rooms('crypt');
      final passages = passagesBetween(world, rooms);
      expect(passages, isNotEmpty);
      final corridor = passages.first;
      expect(corridor.isCorridor, isTrue);
      expect(corridor.size.x, lessThanOrEqualTo(CryptRoom.corridorWidth));
      // Between the first room (z from 2) and the second (to z = -2).
      expect(corridor.max.z, closeTo(2.0, 0.6));
      expect(corridor.min.z, closeTo(-3.0, 0.6));
    });

    test('a room sunk below the floor the player starts on is a pit of '
        'mist', () {
      // The cistern's flooded vault stands 1.2 m below the stair.
      // Mutation: leave out the sunk-room branch — no pit mist anywhere.
      final (level, world, rooms) = _rooms('cistern');
      final mist = CryptMist(
        <CryptRoom>[...rooms, ...passagesBetween(world, rooms)],
        color: level.fogColor,
        levelFloor: 0.0,
      );
      final names = mist.volumes.map((v) => v.name).toList();
      expect(names, contains('pit mist'));
      expect(names, contains('corridor mist'));
      // The vault is found by three probes and is one vault, mist once.
      expect(names.where((n) => n == 'pit mist'), hasLength(2));
    });

    test('a probe is projected onto its own room, and back to a bare cube '
        'when the dressing goes', () {
      // Mutation: hand the box the room's centre rather than the offset
      // from the probe — every box slides by the probe's position.
      final (_, _, rooms) = _rooms('crypt');
      final probes = <ReflectionProbeNode>[
        for (final room in rooms)
          ReflectionProbeNode()..setPositionFrom(room.probe),
      ];
      boxProbes(probes, rooms, on: true);
      final box = probes.first.box!;
      expect(box.size.x, closeTo(rooms.first.size.x, 1e-9));
      final centre = probes.first.readPosition() + box.center;
      expect(centre.distanceTo(rooms.first.center), lessThan(1e-9));
      boxProbes(probes, rooms, on: false);
      expect(probes.every((p) => p.box == null), isTrue);
    });

    test('only the mist nearest the eye takes the frame\'s few places', () {
      // Mutation: skip `nearest` — the first eight attached are drawn, the
      // far end of the level's among them, and the near one is not.
      final rooms = <CryptRoom>[
        for (var i = 0; i < 12; i++)
          CryptRoom(
            probe: Vector3(i * 10.0, 1.0, 0.0),
            min: Vector3(i * 10.0 - 1.0, 0.0, -5.0),
            max: Vector3(i * 10.0 + 1.0, 3.0, 5.0),
            floor: 0.0,
            passage: true,
          ),
      ];
      final mist = CryptMist(rooms, color: LinearColor.white, levelFloor: 0.0)
        ..nearest(Vector3(115.0, 1.0, 0.0));
      final shown = <int>[
        for (var i = 0; i < mist.volumes.length; i++)
          if (mist.volumes[i].isVisible) i,
      ];
      expect(shown, hasLength(FogVolumeNode.maxDrawn));
      expect(shown, contains(11));
      expect(shown, isNot(contains(0)));
    });
  });

  group('the lamps', () {
    test('a torch is an upright tube and a lamp a disc, each with a soft '
        'shadow, and as built again when taken off', () {
      // Mutation: forget `_AsBuilt` — taking the dressing off leaves every
      // torch an area light.
      final level = _level('vaults');
      final scene = Scene();
      for (final light in level.lights) {
        scene.root.add(
          LightNode(type: LightType.point, name: light.name, castsShadow: true),
        );
      }
      final lamps = CryptLamps(level, scene)..dress(on: true);
      final torch = scene.lights.firstWhere((l) => l.name == 'landing_west');
      final lamp = scene.lights.firstWhere((l) => l.name == 'cross_lamp');
      expect(torch.type, LightType.area);
      expect(torch.areaShape, AreaLightShape.tube);
      expect(torch.shadow?.softness, closeTo(LampShape.flame.width / 2, 1e-9));
      expect(lamp.areaShape, AreaLightShape.disc);
      // The disc faces the floor: its −Z, turned, points down.
      final facing = lamp.readRotation().rotated(Vector3(0.0, 0.0, -1.0));
      expect(facing.y, closeTo(-1.0, 1e-6));
      lamps.dress(on: false);
      expect(torch.type, LightType.point);
      expect(torch.shadow, isNull);
      expect(lamp.readRotation().rotated(Vector3(0.0, 0.0, -1.0)).y, 0.0);
    });
  });

  group('the blasts', () {
    final camera = CameraNode()
      ..setPosition(0.0, 1.6, 0.0)
      ..lookAt(Vector3(0.0, 1.6, -10.0));

    test('a blast ahead rings out from where it is on the picture', () {
      // Mutation: hand the ring the blast's pixels rather than its share of
      // the picture — it starts off the screen.
      final wave = shockwaveFor(
        Vector3(0.0, 1.6, -5.0),
        camera,
        aspect: 16 / 9,
      );
      expect(wave, isNotNull);
      expect(wave!.x, closeTo(0.5, 1e-6));
      expect(wave.y, closeTo(0.5, 1e-6));
    });

    test('weaker further off, and none behind the eye or out of reach', () {
      // Mutation: drop the distance falloff — a blast at twenty metres
      // shakes the picture as hard as one at four.
      final near = shockwaveFor(Vector3(0.0, 1.6, -4.0), camera, aspect: 1.0)!;
      final far = shockwaveFor(Vector3(0.0, 1.6, -20.0), camera, aspect: 1.0)!;
      expect(far.strength, lessThan(near.strength));
      expect(shockwaveFor(Vector3(0.0, 1.6, 5.0), camera, aspect: 1.0), isNull);
      expect(
        shockwaveFor(Vector3(0.0, 1.6, -45.0), camera, aspect: 1.0),
        isNull,
      );
    });

    test('a rocket trails a streak that fades where it burst, and the '
        'streak is kept for the next', () {
      // Mutation: drop the fading list — the streak vanishes the step the
      // rocket bursts.
      final device = _device();
      final trails = ProjectileTrails(
        () => RibbonTrailNode(
          device: device,
          trail: RibbonTrail(lifetimeSeconds: 0.2, spacing: 0.1),
        ),
      );
      final root = SceneNode();
      final eye = Vector3.zero();
      final rocket = Object();
      trails.enter(root);
      for (var i = 0; i < 10; i++) {
        trails.follow(
          <(Object?, Vector3)>[(rocket, Vector3(0.0, 1.0, -i * 0.5))],
          _dt,
          eye,
        );
      }
      expect(trails.flying, 1);
      expect(root.children, hasLength(1));
      trails.follow(const <(Object?, Vector3)>[], _dt, eye);
      expect(trails.flying, 0);
      expect(trails.fading, 1, reason: 'the streak went with the rocket');
      for (var i = 0; i < 30; i++) {
        trails.follow(const <(Object?, Vector3)>[], _dt, eye);
      }
      expect(trails.fading, 0);
      expect(root.children, isEmpty);
      trails.follow(<(Object?, Vector3)>[(Object(), Vector3.zero())], _dt, eye);
      expect(trails.built, 1, reason: 'a second node for the second rocket');
    });

    test('sparks land on what the camera saw only while the game says', () {
      // Mutation: give the landing sparks the plain sparks' affectors.
      expect(
        Effects.landingSparks.affectors.whereType<ParticleDepthCollision>(),
        hasLength(1),
      );
      expect(
        Effects.impactSparks.affectors.whereType<ParticleDepthCollision>(),
        isEmpty,
      );
    });
  });

  group('the words', () {
    test('a sign over each door that wants a key, at its lintel, and one '
        'over the way out', () {
      // Mutation: leave out the half-height — the sign hangs in the middle
      // of the door, where the door hides it.
      final signs = signsFor(_level('vaults'));
      expect(signs.map((s) => s.key).toList(), <String>[
        'sign.door.brass',
        'sign.door.iron',
        'sign.exit',
      ]);
      expect(signs.first.at.y, closeTo(2.5 + 2.5 + 0.35, 1e-6));
    });

    test('said in the app\'s language, and again when it changes', () async {
      // Mutation: load the labels without adding them to `GameLabels` — the
      // signs keep their first language.
      final atlas = TextAtlas(device: _device(), rasterizer: _Blocks());
      final signs = await CryptSigns.load(
        atlas: atlas,
        level: _level('vaults'),
        locale: const Locale('ru'),
      );
      expect(signs.nodes.first.text, 'Латунный ключ');
      await signs.relocale(const Locale('en'));
      expect(signs.nodes.first.text, 'Brass key');
    });

    test('a footstep is captioned with the way it is from where the player '
        'faces', () {
      // Mutation: swap the right vector's sign — a step on the left is
      // captioned on the right.
      final eye = Vector3.zero();
      final forward = Vector3(0.0, 0.0, -1.0);
      final right = Vector3(1.0, 0.0, 0.0);
      String at(double x, double z) =>
          footstepCaptionKey(eye, forward, right, Vector3(x, 0.0, z));
      expect(at(0.0, -5.0), 'caption.footsteps.ahead');
      expect(at(0.5, 5.0), 'caption.footsteps.behind');
      expect(at(-5.0, 1.0), 'caption.footsteps.left');
      expect(at(5.0, -1.0), 'caption.footsteps.right');
      expect(
        cryptStrings.resolve('caption.footsteps.left', const Locale('ru')),
        '[Шаги слева]',
      );
    });
  });

  group('a shot', () {
    test('is captioned with the way it came from, in both languages', () {
      final eye = Vector3.zero();
      final forward = Vector3(0.0, 0.0, -1.0);
      final right = Vector3(1.0, 0.0, 0.0);
      String at(double x, double z) =>
          shotCaptionKey(eye, forward, right, Vector3(x, 0.0, z));
      expect(at(0.0, -5.0), 'caption.shot.ahead');
      expect(at(0.5, 5.0), 'caption.shot.behind');
      expect(at(-5.0, 1.0), 'caption.shot.left');
      expect(at(5.0, -1.0), 'caption.shot.right');
      expect(
        cryptStrings.resolve('caption.shot.left', const Locale('ru')),
        '[Выстрел слева]',
      );
      expect(
        cryptStrings.resolve('caption.shot.ahead', const Locale('en')),
        '[Gunshot ahead]',
      );
    });
  });

  group('the crypt dressed', () {
    test('a hurt monster in view has a bar, a whole one has none', () async {
      // Mutation: drop the `current < maximum` check — every monster in the
      // crypt wears a bar from the start.
      final level = await _crypt();
      final monster = level.staged.actors.actors.first;
      final body = monster.body!;
      final camera = CameraNode()
        ..setPositionFrom(body.position + Vector3(0.0, 0.5, 4.0))
        ..lookAt(body.position);
      List<MonsterBar> bars() =>
          monsterBarsIn(<Actor>[monster], camera.readScenePosition());
      expect(bars(), isEmpty);
      monster.health!.damage(monster.health!.maximum * 0.5);
      expect(bars(), hasLength(1));
      expect(bars().single.fraction, closeTo(0.5, 1e-9));
      expect(
        monsterBarsIn(<Actor>[monster], camera.readScenePosition(), reach: 2.0),
        isEmpty,
        reason: 'a bar out of reach',
      );
    });

    testWidgets('a hurt monster wears an ActorHealthBar over the view, and '
        'a wall of the level hides it', (tester) async {
      // Mutation: hand the layer no `occluded`, and the bar is hidden or
      // shown by a ray through meshes the crypt does not have here, not by
      // the level's walls; place it by hand, and it stands nowhere near
      // the monster.
      final level = await tester.runAsync(_crypt);
      final monster = level!.staged.actors.actors.first;
      final body = monster.body!;
      monster.health!.damage(monster.health!.maximum * 0.5);
      final camera = CameraNode()
        ..setPositionFrom(body.position + Vector3(0.0, 0.5, 4.0))
        ..lookAt(body.position);
      final scene = Scene();
      final asked = <Vector3>[];
      var wall = false;
      Widget bars() => Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 800.0,
            height: 450.0,
            child: MonsterBars(
              scene: scene,
              camera: camera,
              bars: monsterBarsIn(<Actor>[monster], camera.readScenePosition()),
              blocked: (eye, at) {
                asked.add(at);
                return wall;
              },
            ),
          ),
        ),
      );
      await tester.pumpWidget(bars());
      await tester.pump();
      final top = monsterBarsIn(<Actor>[
        monster,
      ], camera.readScenePosition()).single.top;
      expect(asked.last.distanceTo(top), lessThan(1e-6));
      final seen = projectPoint(
        camera.viewProjection(800.0 / 450.0),
        top,
        width: 800.0,
        height: 450.0,
      )!;
      // The bar's track, where the layer paints it over the view.
      final track = tester.getRect(
        find
            .ancestor(
              of: find.byType(FractionallySizedBox),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      // The 800 by 450 box sits in the middle of the 800 by 600 window.
      expect(track.bottomCenter.dx, closeTo(seen.x, 1e-6));
      expect(track.bottom, closeTo(seen.y + 75.0 - 8.0, 1e-6));
      final layer = find.byType(AnchorLayer3D);
      expect(layer, paints..rrect());

      wall = true;
      await tester.pumpWidget(bars());
      await tester.pump();
      expect(layer, isNot(paints..rrect()));
    });

    test('bodies meeting are heard, a corpse with no material too', () {
      // Mutation: the engine's table as it is, with no fallback — a
      // monster's corpse lands without a sound.
      final dressing = CryptDressing(
        device: _device(),
        particles: ParticleSystem(capacity: 8),
      )..turn(on: true);
      final backend = SilentBackend();
      final audio = AudioScene(backend: backend);
      final camera = CameraNode();
      dressing
        ..step(
          null,
          <ContactEvent>[
            ContactEvent(
              bodyA: 1,
              bodyB: 2,
              phase: ContactPhase.begin,
              point: Vector3(1.0, 0.0, 0.0),
              normal: Vector3(0.0, 1.0, 0.0),
              impulse: 20.0,
              relativeVelocity: Vector3(0.0, -4.0, 0.0),
            ),
          ],
          camera: camera,
          aspect: 1.0,
          dt: _dt,
          reduceMotion: false,
        )
        ..frame(null, _dt, eye: Vector3.zero(), audio: audio);
      // A voice starts at the mix, as every sound of the scene's does.
      audio.update(AudioListener());
      expect(
        backend.started.map((v) => v.asset),
        contains(ContactSoundTable.softImpact.asset),
      );
    });

    test('rockets streak and ring, and the run is the same run dressed or '
        'not', () async {
      // The read-only claim, measured on the shipped crypt: a rocket run
      // stepped with the dressing following every step and every frame
      // saves to the same bytes as one stepped without it.
      Future<(String, int, int)> play({required bool dressed}) async {
        final input = InputState();
        final level = await _crypt(rockets: true, input: input);
        final staged = level.staged;
        staged.player.pitch = -0.2;
        HeardEvents.of(staged);
        final dressing = CryptDressing(
          device: _device(),
          particles: ParticleSystem(capacity: 64),
        );
        dressing.enter(level.loaded.level, level.loaded, levelFloor: 0.0);
        if (dressed) dressing.turn(on: true);
        final camera = CameraNode();
        final audio = AudioScene(backend: SilentBackend());
        final eye = Vector3.zero();
        final aim = Vector3.zero();
        var streaked = 0;
        for (var i = 0; i < 90; i++) {
          input
            ..beginStep()
            ..press(ShooterActions.fire);
          staged.sim.step(_dt);
          input
            ..endStep()
            ..release(ShooterActions.fire);
          final events = HeardEvents.of(staged).take();
          // The camera where the game puts it: at the eye, down the aim.
          staged.player
            ..eye(eye)
            ..aim(aim);
          camera
            ..setPositionFrom(eye)
            ..lookAt(eye + aim);
          dressing
            ..step(
              staged.sim.projectiles,
              events.whereType<ContactEvent>(),
              camera: camera,
              aspect: 16 / 9,
              dt: _dt,
              reduceMotion: false,
            )
            ..frame(staged.sim.projectiles, _dt, eye: eye, audio: audio);
          if (dressing.trails.flying > 0) streaked++;
        }
        return (
          jsonEncode(staged.sim.save().toJson()),
          streaked,
          dressing.shockwaves.alive,
        );
      }

      final (plain, _, _) = await play(dressed: false);
      final (dressed, streaked, rings) = await play(dressed: true);
      expect(streaked, greaterThan(0), reason: 'no rocket ever streaked');
      expect(rings, greaterThan(0), reason: 'no blast ever rang out');
      expect(dressed, plain);
    });

    test('a level entered dressed has its lamps shaped and its mist laid, '
        'and both go with the dressing', () async {
      final level = await _crypt();
      final dressing = CryptDressing(
        device: _device(),
        particles: ParticleSystem(capacity: 8),
      )..turn(on: true);
      dressing.enter(level.loaded.level, level.loaded, levelFloor: 0.0);
      expect(dressing.lamps!.isOn, isTrue);
      expect(dressing.mist!.volumes.first.parent, isNotNull);
      expect(dressing.volumetricFog.enabled, isTrue);
      expect(level.loaded.probes.first.box, isNotNull);
      dressing.turn(on: false);
      expect(dressing.lamps!.isOn, isFalse);
      expect(dressing.mist!.volumes.first.parent, isNull);
      expect(dressing.volumetricFog.enabled, isFalse);
      expect(level.loaded.probes.first.box, isNull);
      // A reaction table told to land its sparks uses the landing ones.
      final reactions = Reactions()..landing = true;
      final shown = reactions.listen(
        level.staged.sim,
        level.staged.player,
        <GameEvent>[ActorDied(level.staged.actors.actors.first)],
      ).bursts;
      expect(
        shown.map((Shown s) => s.effect),
        contains(same(Effects.landingSparks)),
      );
    });

    test('a part given up comes off by itself, and goes back on', () async {
      // Mutation: turn the dressing off whole when one row is given up, and
      // a warm device loses the lamps' shapes with the mist.
      final level = await _crypt();
      final dressing = CryptDressing(
        device: _device(),
        particles: ParticleSystem(capacity: 8),
      )..turn(on: true);
      dressing.enter(level.loaded.level, level.loaded, levelFloor: 0.0);
      dressing.use((part) => part != GameEffect.fogVolumes);
      expect(dressing.mist!.volumes.first.parent, isNull);
      expect(dressing.volumetricFog.enabled, isFalse);
      expect(dressing.lamps!.isOn, isTrue);
      expect(level.loaded.probes.first.box, isNotNull);
      dressing.use((part) => part != GameEffect.areaShadows);
      expect(dressing.mist!.volumes.first.parent, isNotNull);
      expect(dressing.volumetricFog.enabled, isTrue);
      expect(dressing.lamps!.isOn, isFalse);
    });

    test('each costly part is a row of its own, the rings given up first', () {
      expect(CryptDressingSettings.qualityTable.effects, <GameEffect>[
        GameEffect.shockwave,
        GameEffect.fogVolumes,
        GameEffect.areaShadows,
        GameEffect.depthCollision,
        GameEffect.ribbonTrails,
        GameEffect.boxProbes,
      ]);
      final quality = GameQuality(table: CryptDressingSettings.qualityTable)
        ..adaptive.recordFrame(12000, thermalPressure: 0.0)
        ..adaptive.recordFrame(12000, thermalPressure: 1.0)
        ..adaptive.recordFrame(12000, thermalPressure: 1.0);
      const auto = GameSettings();
      bool on(GameEffect part) => CryptDressingSettings.partOn(
        auto,
        part,
        phone: false,
        quality: quality,
      );
      expect(on(GameEffect.shockwave), isFalse);
      expect(on(GameEffect.fogVolumes), isFalse);
      expect(on(GameEffect.areaShadows), isTrue);
      expect(
        CryptDressingSettings.isOn(auto, phone: false, quality: quality),
        isTrue,
        reason: 'the dressing stays on with two of its parts given up',
      );
      final said = auto.withValue(CryptDressingSettings.dressing, 'on');
      expect(
        CryptDressingSettings.partOn(
          said,
          GameEffect.fogVolumes,
          phone: false,
          quality: quality,
        ),
        isTrue,
        reason: 'the player said on',
      );
    });
  });
}
