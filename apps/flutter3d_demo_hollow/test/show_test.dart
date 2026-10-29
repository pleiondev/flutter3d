/// The valley's show: the rollers heard, the rings placed and timed, the
/// ribbons handed out and let go, and the whole of it mounted on a device
/// with no GPU.
///
///     flutter test test/show_test.dart
library;

import 'package:flutter/material.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_hollow/main.dart';
import 'package:flutter3d_demo_hollow/src/show.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show GameEffect, GameQuality, QualityPreset;
import 'package:flutter3d_game_physics/contacts.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_post/flutter3d_post.dart'
    show ShockwaveAddon, shockwaveStepName;
import 'package:flutter_test/flutter_test.dart';

const double _dt = 1.0 / 60.0;

/// A roller standing on flat ground ([touching]) under [force] newtons,
/// turning at [spin] radians a second and sliding sideways at [lateral].
NativeWheelState _wheel({
  bool touching = true,
  double force = 900.0,
  double spin = 0.0,
  double lateral = 0.0,
}) => NativeWheelState(
  touching: touching,
  length: 0.3,
  steer: 0.0,
  rotation: 0.0,
  angularVelocity: spin,
  center: Vector3(1.0, 0.42, 2.0),
  normal: Vector3(0.0, 1.0, 0.0),
  force: force,
  lateral: lateral,
  skid: 0.0,
);

GraphicsDevice _cpuDevice() => CpuDevice(
  width: 96,
  height: 54,
  shaders: CpuShaderLibrary(<String, CpuStage>{
    ...builtinCpuShaders(),
    'Liquid': cpuUnlitStage,
  }),
  // The rings' stage, from its material source.
  materialCompiler: materialLanguageCompiler,
);

void main() {
  test('the show is what the quality preset allows', () {
    // Mutation: build the show from the platform again, ignoring the preset,
    // and a desktop at Low still throws rings and trails ribbons.
    List<bool> at(QualityPreset preset) {
      final show = HollowShowSettings.forQuality(GameQuality(preset: preset));
      return <bool>[show.shockwaves, show.ribbons, show.wheelSounds];
    }

    expect(at(QualityPreset.high), <bool>[true, true, true]);
    expect(at(QualityPreset.medium), <bool>[true, true, true]);
    expect(at(QualityPreset.low), <bool>[false, false, false]);
  });

  test('each part is a row of its own, the rings given up first', () {
    // Mutation: leave the valley on the standard table, and a warm device
    // gives up a fog volume the valley never draws before its rings.
    expect(HollowShowSettings.qualityTable.effects, <GameEffect>[
      GameEffect.shockwave,
      GameEffect.ribbonTrails,
      HollowShowSettings.wheelSoundsEffect,
    ]);
    final quality = GameQuality(table: HollowShowSettings.qualityTable)
      ..adaptive.recordFrame(12000, thermalPressure: 0.0)
      ..adaptive.recordFrame(12000, thermalPressure: 1.0);
    expect(quality.effectsShed, <GameEffect>[GameEffect.shockwave]);
    expect(quality.allows(GameEffect.ribbonTrails), isTrue);
  });

  group('the rollers', () {
    test('touch down once, then stay down, and are nothing in the air', () {
      // Mutation: call every touching roller a beginning — a roller
      // standing still knocks on every step.
      final touching = <bool>[];
      final first = wheelContacts(
        <NativeWheelState>[_wheel(), _wheel(touching: false)],
        touching,
        car: 7,
        dt: _dt,
      );
      expect(first.map((e) => (e.feature, e.phase)), <(int, ContactPhase)>[
        (0, ContactPhase.begin),
      ]);
      final second = wheelContacts(
        <NativeWheelState>[_wheel(), _wheel()],
        touching,
        car: 7,
        dt: _dt,
      );
      expect(second.map((e) => (e.feature, e.phase)), <(int, ContactPhase)>[
        (0, ContactPhase.persist),
        (1, ContactPhase.begin),
      ]);
      expect(second.first.impulse, closeTo(900.0 * _dt, 1e-9));
      expect(second.first.point.y, closeTo(0.0, 1e-9), reason: 'the rim');
      expect(second.first.materialA, rollerMaterial);
    });

    test('a roller that creeps rolls; one that slides grinds', () {
      // Mutation: hand the creep on as slip — every roller grinds and none
      // rumbles.
      final touching = <bool>[true];
      final creeping = wheelContacts(
        <NativeWheelState>[_wheel(lateral: 0.1)],
        touching,
        car: 7,
        dt: _dt,
      ).single;
      expect(creeping.relativeVelocity.length, 0.0);
      final sliding = wheelContacts(
        <NativeWheelState>[_wheel(lateral: 2.0)],
        touching,
        car: 7,
        dt: _dt,
      ).single;
      expect(sliding.relativeVelocity.length, closeTo(2.0, 1e-9));
      expect(sliding.relativeVelocity.dot(sliding.normal), closeTo(0.0, 1e-9));
    });

    test('are heard as stone: a knock, a rumble, a grind', () {
      // Mutation: the rollers on soil alone (no granite) — a thud, and
      // neither a rumble nor a grind.
      final sounds = ContactSounds();
      final touching = <bool>[];
      List<ContactCue> hear(NativeWheelState w, {double speed = 0.0}) =>
          sounds.step(
            wheelContacts(<NativeWheelState>[w], touching, car: 7, dt: _dt),
            _dt,
            rollingSpeed: (_) => speed,
          );
      // Each side is heard: the granite as stone, the soil as a thud.
      Set<(ContactCueKind, String)> heard(List<ContactCue> cues) =>
          <(ContactCueKind, String)>{
            for (final c in cues) (c.kind, c.sound.name),
          };
      expect(
        heard(hear(_wheel())),
        contains((ContactCueKind.impact, ContactSoundTable.stoneImpact.name)),
      );
      expect(heard(hear(_wheel(), speed: 4.0)), <(ContactCueKind, String)>{
        (ContactCueKind.roll, ContactSoundTable.rolling.name),
      });
      expect(
        heard(hear(_wheel(lateral: 1.5), speed: 4.0)),
        <(ContactCueKind, String)>{
          (ContactCueKind.scrape, ContactSoundTable.stoneScrape.name),
        },
      );
    });
  });

  group('the rings', () {
    test('start as the volcano wakes, not while it erupts', () {
      expect(woke(before: false, now: true), isTrue);
      expect(woke(before: true, now: true), isFalse);
      expect(woke(before: true, now: false), isFalse);
    });

    test('are placed where the crater falls on the picture', () {
      // Mutation: leave the y the clip space has it — the ring starts
      // mirrored top for bottom.
      final camera = CameraNode()
        ..setPosition(0.0, 0.0, 10.0)
        ..lookAt(Vector3.zero());
      final middle = onPicture(camera, Vector3.zero(), 1.0)!;
      expect(middle.x, closeTo(0.5, 1e-6));
      expect(middle.y, closeTo(0.5, 1e-6));
      final above = onPicture(camera, Vector3(0.0, 1.0, 0.0), 1.0)!;
      expect(above.y, lessThan(0.5));
      final right = onPicture(camera, Vector3(1.0, 0.0, 0.0), 1.0)!;
      expect(right.x, greaterThan(0.5));
      expect(onPicture(camera, Vector3(0.0, 0.0, 20.0), 1.0), isNull);
    });

    test('are spawned only while the quality allows them', () {
      // Mutation: drop the `ringsAllowed()` check — a player with reduced
      // motion still sees the picture ripple.
      var allowed = false;
      final addon = ShockwaveAddon();
      final show = HollowShow(
        settings: const HollowShowSettings(ribbons: false),
        device: _cpuDevice(),
        scene: Scene(),
        shockwaves: addon,
        ringsAllowed: () => allowed,
      );
      const at = (x: 0.5, y: 0.4);
      show.ring(at, erupting: true, bombs: const <int>[1]);
      expect(addon.alive, 0);
      allowed = true;
      show.ring(at, erupting: true, bombs: const <int>[2]);
      // The waking and the new bomb: the frame, not the ring, remembers
      // what was seen.
      expect(addon.alive, 2);
    });
  });

  group('the ribbons', () {
    HollowShow show() => HollowShow(
      settings: const HollowShowSettings(),
      device: _cpuDevice(),
      scene: Scene(),
    );
    final eye = Vector3(0.0, 5.0, 20.0);

    test('follow each bomb in flight, and let a landed one go', () {
      // Mutation: never let a ribbon go — after six bombs have landed, no
      // ribbon is free for the seventh.
      final s = show();
      for (var bomb = 0; bomb < 8; bomb++) {
        for (var k = 0; k < 20; k++) {
          s.follow(
            <int, ({Vector3 at, double speed})>{
              bomb: (at: Vector3(k * 0.5, 10.0 - k * 0.2, 0.0), speed: 12.0),
            },
            eye: eye,
            dt: _dt,
          );
        }
        expect(
          s.ribbons.where((r) => r.bomb == bomb),
          hasLength(1),
          reason: 'bomb $bomb has a ribbon',
        );
        expect(
          s.ribbons.firstWhere((r) => r.bomb == bomb).node.trail.isEmpty,
          isFalse,
        );
        // Landed: it lies still where it came down until its ribbon fades.
        for (var k = 0; k < 90; k++) {
          s.follow(
            <int, ({Vector3 at, double speed})>{
              bomb: (at: Vector3(10.0, 6.0, 0.0), speed: 0.0),
            },
            eye: eye,
            dt: _dt,
          );
        }
        expect(s.ribbons.where((r) => r.bomb == bomb), isEmpty);
      }
    });

    test('a bomb at rest from the start is never followed', () {
      final s = show()
        ..follow(
          <int, ({Vector3 at, double speed})>{
            3: (at: Vector3.zero(), speed: 0.5),
          },
          eye: eye,
          dt: _dt,
        );
      expect(s.ribbons.every((r) => r.bomb == null), isTrue);
    });
  });

  group('mounted', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    setUpAll(() => startPhysics(asked: 'native'));

    Future<Flutter3dEngine> open(
      WidgetTester tester,
      HollowShowSettings show,
    ) async {
      tester.view.physicalSize = const Size(96, 54);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      Flutter3dEngine? engine;
      await tester.pumpWidget(
        HollowApp(
          device: _cpuDevice(),
          show: show,
          onEngine: (e) => engine = e,
        ),
      );
      final panel = find.text('Cobble Hollow');
      for (var round = 0; round < 200 && panel.evaluate().isEmpty; round++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        panel,
        findsOneWidget,
        reason:
            'the valley never opened: '
            '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data)}',
      );
      await tester.pump(const Duration(milliseconds: 100));
      return engine!;
    }

    testWidgets('the valley opens with its ribbons and its rings', (
      WidgetTester tester,
    ) async {
      // Mutation: build the show without the settings' ribbons, or leave
      // the addon out of the view's plugins — neither is there.
      final engine = await open(tester, const HollowShowSettings());
      expect(
        engine.scene.meshes.where((m) => m.name == 'lava ribbon'),
        hasLength(6),
      );
      await engine.runtimeShaders.settled;
      expect(
        engine.runtimeShaders.statuses,
        containsPair(shockwaveStepName, null),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
