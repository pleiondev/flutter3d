/// The river's heavier looks: the contrails behind the jet, the ring a hit
/// sends across the picture and the mist streamed round the jet, each on
/// only when asked for, and none of them changing how the run flies.
library;

import 'package:flame_test/flame_test.dart';
import 'package:flutter/material.dart'
    show ChoiceChip, Key, MaterialApp, Scaffold;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart'
    show CpuDevice, CpuShaderLibrary, builtinCpuShaders;
import 'package:flutter3d_demo_river/src/looks_section.dart';
import 'package:flutter3d_demo_river/src/river_game.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show
        GameEffect,
        GameQuality,
        GameSettings,
        GameSettingsController,
        MemoryStorage,
        QualityPreset,
        SettingsFile;
import 'package:flutter3d_game_ui/settings.dart'
    show SettingsPanel, SettingsSection;
import 'package:flutter3d_post/distortion.dart' show shockwaveStepName;
import 'package:flutter_test/flutter_test.dart';

/// A game with [looks], open on the software rasteriser: one that compiles
/// the material language, as an application's does, so a stage written in
/// it (the shockwave's) is built.
Future<(RiverGame, GraphicsDevice)> _newGame(RiverLooks looks) async {
  final game = await initializeGame(() => RiverGame(looks: looks));
  final device = CpuDevice(
    width: 32,
    height: 24,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
    materialCompiler: materialLanguageCompiler,
  );
  game.open3d(device);
  await game.ready();
  return (game, device);
}

Future<void> _run(RiverGame game, int steps) async {
  for (var i = 0; i < steps; i++) {
    game.update(1 / 60);
    await game.ready();
  }
}

Future<void> _takeOff(RiverGame game) async {
  game.input.press(RiverGame.fire);
  await _run(game, 2);
  game.input.release(RiverGame.fire);
}

/// The mist nodes in the scene.
List<FogVolumeNode> _mistIn(Scene scene) {
  final found = <FogVolumeNode>[];
  scene.root.traverse((SceneNode node) {
    if (node is FogVolumeNode) found.add(node);
  });
  return found;
}

void main() {
  test('none of them unless asked for', () async {
    final (game, _) = await _newGame(RiverLooks.none);
    expect(RiverGame().looks, RiverLooks.none);
    expect(game.trails, isEmpty);
    expect(game.shockwaves, isNull);
    expect(game.mist.length, 0);
    expect(_mistIn(game.scene), isEmpty);
    expect(game.renderSettings().volumetricFog.enabled, isFalse);
  });

  test('the contrails follow the wingtips while the jet flies, and a new '
      'jet starts without them', () async {
    final (game, _) = await _newGame(const RiverLooks(trails: true));
    expect(game.trails, hasLength(2));
    // On the water nothing trails.
    await _run(game, 30);
    expect(game.trails.every((node) => node.trail.count == 0), isTrue);

    // Mutation: drop the `moveTo` in `_showLooks`, and nothing is laid.
    await _takeOff(game);
    await _run(game, 30);
    final at = game.jet.scenePosition;
    final head = Vector3.zero();
    for (final (i, node) in game.trails.indexed) {
      expect(node.trail.count, greaterThanOrEqualTo(2));
      node.trail.pointAt(node.trail.count - 1, head);
      final side = i == 0 ? -1.0 : 1.0;
      expect(head.x - at.x, closeTo(side * RiverGameLooks.trailSpan, 0.01));
      expect(node.parent, isNotNull);
    }

    game.crash(Crash.collision);
    await _run(game, (RiverGame.crashPause * 60).ceil() + 2);
    expect(game.trails.every((node) => node.trail.count == 0), isTrue);
  });

  test('the mist is streamed round where the jet is going, no more of it '
      'than a frame draws', () async {
    final (game, _) = await _newGame(const RiverLooks(mist: true));
    expect(game.renderSettings().volumetricFog.enabled, isTrue);
    expect(game.renderSettings().volumetricFog.density, 0.0);
    await _run(game, 4);
    final first = _mistIn(game.scene);
    expect(game.mist.length, greaterThan(0));
    expect(first, isNotEmpty);
    expect(first.length, lessThanOrEqualTo(FogVolumeNode.maxDrawn));

    // A long way up the river: the banks left behind are let go.
    // Mutation: drop the `removeFromParent` in `_dropMist`.
    await _takeOff(game);
    game.jet.position.y -= 300.0;
    await _run(game, 12);
    final later = _mistIn(game.scene);
    expect(later.length, lessThanOrEqualTo(FogVolumeNode.maxDrawn));
    for (final node in first) {
      expect(later, isNot(contains(node)));
    }
  });

  test(
    'a hit sends a ring across the picture, from where it is drawn',
    () async {
      final (game, device) = await _newGame(const RiverLooks(shockwaves: true));
      final renderer = Renderer.create(device: device);
      addTearDown(renderer.dispose);
      game.attachRenderer(renderer);
      final rings = game.shockwaves!;
      await rings.shaders!.settled;
      // Mutation: install with no run-time shaders, and the step is not
      // placed and says why.
      expect(rings.status, isNull);
      expect(
        renderer.renderSteps.nodesAt(RenderAnchor.beforePresent),
        contains(shockwaveStepName),
      );

      await _takeOff(game);
      await _run(game, 2);
      final ahead = game.targets.firstWhere(
        (target) =>
            !target.down &&
            game.projector.toScreen(target.scenePosition) != null,
      );
      expect(rings.addon.alive, 0);
      // While the preset turns rings off (reduced motion, say), a hit
      // sends none. Mutation: drop the `shockwavesAllowed()` check.
      game.shockwavesAllowed = () => false;
      game.hitTarget(ahead);
      expect(rings.addon.alive, 0);
      game.shockwavesAllowed = () => true;
      final next = game.targets.firstWhere(
        (target) =>
            !target.down &&
            game.projector.toScreen(target.scenePosition) != null,
      );
      // Mutation: drop the `_shockwaveAt` in `hitTarget`.
      game.hitTarget(next);
      expect(rings.addon.alive, 1);
    },
  );

  test('the contrails come and go with the looks while the river runs, '
      'and the mist starts and stops streaming', () async {
    final (game, _) = await _newGame(RiverLooks.none);
    await _takeOff(game);
    // Mutation: build the contrails only in `build`, as before, and a
    // preset read after the river opened never draws them.
    game.looks = const RiverLooks(trails: true);
    expect(game.trails, hasLength(2));
    expect(game.trails.every((node) => node.parent != null), isTrue);
    await _run(game, 20);
    expect(game.trails.every((node) => node.trail.count >= 2), isTrue);

    final dropped = game.trails.toList();
    // Mutation: drop the `_dropTrails` call, and the contrails stay drawn
    // after the player turned them off.
    game.looks = RiverLooks.none;
    expect(game.trails, isEmpty);
    expect(dropped.every((node) => node.parent == null), isTrue);
    await _run(game, 4);

    game.looks = const RiverLooks(mist: true);
    expect(game.renderSettings().volumetricFog.enabled, isTrue);
    await _run(game, 4);
    expect(_mistIn(game.scene), isNotEmpty);
    // Mutation: drop the `mist.clear()` in `_changeLooks`, and the banks
    // already built stay in the scene with nothing marching them.
    game.looks = RiverLooks.none;
    expect(game.mist.length, 0);
    expect(_mistIn(game.scene), isEmpty);
    expect(game.renderSettings().volumetricFog.enabled, isFalse);
    await _run(game, 4);
    expect(_mistIn(game.scene), isEmpty);
  });

  test('the shockwave step is installed the first time rings are wanted, '
      'and rings stop when they are not', () async {
    final (game, device) = await _newGame(RiverLooks.none);
    final renderer = Renderer.create(device: device);
    addTearDown(renderer.dispose);
    game.attachRenderer(renderer);
    expect(game.shockwaves, isNull);
    expect(
      renderer.renderSteps.nodesAt(RenderAnchor.beforePresent),
      isNot(contains(shockwaveStepName)),
    );

    // Mutation: make the rings only at construction, and turning them on
    // later installs nothing.
    game.looks = const RiverLooks(shockwaves: true);
    final rings = game.shockwaves!;
    await rings.shaders!.settled;
    expect(rings.status, isNull);
    expect(
      renderer.renderSteps.nodesAt(RenderAnchor.beforePresent),
      contains(shockwaveStepName),
    );

    await _takeOff(game);
    await _run(game, 2);
    TargetComponent ahead() => game.targets.firstWhere(
      (target) =>
          !target.down && game.projector.toScreen(target.scenePosition) != null,
    );
    game.hitTarget(ahead());
    expect(rings.addon.alive, 1);

    // Mutation: drop the `looks.shockwaves` check in `_shockwaveAt`, and a
    // hit still ripples the picture after the player turned rings off.
    game.looks = RiverLooks.none;
    expect(rings.addon.alive, 0);
    game.hitTarget(ahead());
    expect(rings.addon.alive, 0);
    expect(game.shockwaves, same(rings));
  });

  group('the looks a player gets', () {
    GameQuality at(QualityPreset preset, {double cameraMotion = 1.0}) =>
        GameQuality(preset: preset, cameraMotion: cameraMotion);

    test('follow the quality preset on auto', () {
      // Mutation: read a different row for any one look.
      expect(RiverLooks.forQuality(at(QualityPreset.high)), RiverLooks.full);
      expect(
        RiverLooks.forQuality(at(QualityPreset.medium)),
        const RiverLooks(trails: true, shockwaves: true),
      );
      expect(RiverLooks.forQuality(at(QualityPreset.low)), RiverLooks.none);
      // Reduced motion takes the rings away at any level.
      expect(
        RiverLooks.forQuality(at(QualityPreset.high, cameraMotion: 0.0)),
        const RiverLooks(trails: true, mist: true),
      );
    });

    test('are the switch\'s when the player sets it', () {
      final low = at(QualityPreset.low);
      final high = at(QualityPreset.high);
      expect(RiverLooks.forChoice('on', low), RiverLooks.full);
      expect(RiverLooks.forChoice('off', high), RiverLooks.none);
      expect(RiverLooks.forChoice('auto', high), RiverLooks.full);
      // A word this version does not know is auto.
      expect(RiverLooks.forChoice('sometimes', low), RiverLooks.none);

      const settings = GameSettings();
      expect(RiverSettingKeys.looks.fallback, 'auto');
      expect(RiverLooks.chosen(settings, high), RiverLooks.full);
      expect(
        RiverLooks.chosen(
          settings.withValue(RiverSettingKeys.looks, 'off'),
          high,
        ),
        RiverLooks.none,
      );
      expect(
        RiverLooks.chosen(
          settings.withValue(RiverSettingKeys.looks, 'on'),
          low,
        ),
        RiverLooks.full,
      );
    });

    test('come down with the preset on auto as slow frames are timed', () {
      final quality = at(QualityPreset.auto);
      expect(RiverLooks.forQuality(quality), RiverLooks.full);
      // Four times the budget, frame after frame, on a warm device: what a
      // phone too slow for the top row reports through the host.
      for (var i = 0; i < 120; i++) {
        quality.adaptive.recordFrame(66000, thermalPressure: 0.9);
      }
      final looks = RiverLooks.forQuality(quality);
      expect(looks.mist, isFalse, reason: 'the fog volumes go first');
      expect(looks, isNot(RiverLooks.full));
    });

    test('give up the rings, the mist and the contrails, and only those, '
        'before the picture shrinks', () {
      final quality = GameQuality(
        preset: QualityPreset.auto,
        table: RiverLooks.qualityTable,
      );
      final full = quality.adaptive.row.setting;
      // Mutation: hand the player the standard table, and the area shadows,
      // the grass and the rest the river never draws go between the mist
      // and the contrails.
      var frames = 0;
      while (RiverLooks.forQuality(quality).trails && frames < 200) {
        quality.adaptive.recordFrame(66000, thermalPressure: 0.9);
        frames++;
      }
      expect(RiverLooks.forQuality(quality), RiverLooks.none);
      expect(quality.effectsShed, const <GameEffect>[
        GameEffect.shockwave,
        GameEffect.fogVolumes,
        GameEffect.ribbonTrails,
      ]);
      expect(quality.adaptive.row.setting, full);
    });
  });

  testWidgets('the settings row lights auto until the player chooses, and '
      'writes the choice by name', (tester) async {
    final settings = GameSettingsController(
      settings: const GameSettings(),
      file: SettingsFile(appName: 'river', storage: MemoryStorage()),
      apply: (_) {},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsPanel(
            settings: settings,
            sections: const <SettingsSection>[RiverLooksSection()],
          ),
        ),
      ),
    );
    bool lit(String choice) => tester
        .widget<ChoiceChip>(find.byKey(Key('river-looks-$choice')))
        .selected;
    expect(lit('auto'), isTrue);
    expect(lit('off'), isFalse);

    // Mutation: write the chip's label rather than its word, and the
    // setting reads as auto.
    await tester.tap(find.byKey(const Key('river-looks-off')));
    await tester.pump();
    expect(settings.settings.valueOf(RiverSettingKeys.looks), 'off');
    expect(lit('off'), isTrue);
    expect(lit('auto'), isFalse);
    expect(
      RiverLooks.chosen(
        settings.settings,
        GameQuality(preset: QualityPreset.high),
      ),
      RiverLooks.none,
    );
  });

  test('the game asks for its looks every frame when told whom to ask, and '
      'follows the answer', () async {
    final (game, _) = await _newGame(RiverLooks.none);
    var chosen = RiverLooks.none;
    game.chooseLooks = () => chosen;
    await _run(game, 2);
    expect(game.trails, isEmpty);

    // Mutation: drop the `chooseLooks` call in `update`, and the settings
    // the player loads or changes never reach the river.
    chosen = const RiverLooks(trails: true, mist: true);
    await _run(game, 1);
    expect(game.looks, chosen);
    expect(game.trails, hasLength(2));
    expect(game.renderSettings().volumetricFog.enabled, isTrue);

    chosen = RiverLooks.none;
    await _run(game, 1);
    expect(game.trails, isEmpty);
    expect(game.mist.length, 0);
  });
}
