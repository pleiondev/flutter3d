/// What the valley shows and sounds off a phone, read from its run: a ring
/// across the picture as the volcano wakes and with each bomb it throws,
/// glowing ribbons behind the bombs, and the car's stone rollers heard
/// knocking down, rumbling along and grinding when they slide.
///
/// **Read, never written.** Every input here is something the run already
/// has — the volcano's clock, its bombs' bodies, the rollers' state — and
/// nothing goes back: the rings are the picture's, the ribbons scene nodes
/// no body knows of, the cues voices. A run recorded with the show on
/// replays with it off, byte for byte.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show GameEffect, GameQuality, GameQualityTable;
import 'package:flutter3d_game_physics/contacts.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart'
    show RibbonTrail, RibbonTrailNode;
import 'package:flutter3d_physics/flutter3d_physics.dart' show ContactPhase;
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart'
    show NativeWheelState;
import 'package:flutter3d_post/flutter3d_post.dart'
    show Shockwave, ShockwaveAddon;
import 'package:flutter3d_sim/flutter3d_sim.dart' show ContactEvent;

import 'car.dart' show rollerRadius;
import 'staging.dart';

/// Which of the show's parts the valley is drawn and heard with.
final class HollowShowSettings {
  /// The parts: [shockwaves] as the volcano wakes and throws, [ribbons]
  /// behind its bombs, [wheelSounds] from the car's rollers.
  const HollowShowSettings({
    this.shockwaves = true,
    this.ribbons = true,
    this.wheelSounds = true,
  });

  /// None of them: the valley as a phone draws it.
  static const HollowShowSettings off = HollowShowSettings(
    shockwaves: false,
    ribbons: false,
    wheelSounds: false,
  );

  /// Every part on a desktop or in a browser, none on a phone: a ring is a
  /// full-screen pass, and a ribbon a mesh rewritten every frame.
  static HollowShowSettings defaultFor({required bool phone}) =>
      phone ? off : const HollowShowSettings();

  /// The parts [quality] allows: the rings as [GameEffect.shockwave], the
  /// ribbons as [GameEffect.ribbonTrails], the rollers' sounds as
  /// [wheelSoundsEffect].
  static HollowShowSettings forQuality(GameQuality quality) =>
      HollowShowSettings(
        shockwaves: quality.allows(GameEffect.shockwave),
        ribbons: quality.allows(GameEffect.ribbonTrails),
        wheelSounds: quality.allows(wheelSoundsEffect),
      );

  /// The rollers heard knocking, rumbling and grinding: a row of the
  /// quality preset, from Medium. Voices with no pass of their own, so the
  /// last row auto gives up.
  static const GameEffect wheelSoundsEffect = GameEffect(
    'hollow.wheelSounds',
    cost: 0.001,
  );

  /// The valley's quality table: a row for each part of the show, so on
  /// auto a warm device gives up the rings, then the ribbons, then the
  /// rollers' sounds, before the view lowers its row.
  static final GameQualityTable qualityTable = GameQualityTable(
    rows: GameQualityTable.standard.rows,
    effects: const <GameEffect>[
      GameEffect.shockwave,
      GameEffect.ribbonTrails,
      wheelSoundsEffect,
    ],
  );

  /// A ring across the picture as an eruption begins and with each bomb.
  final bool shockwaves;

  /// A ribbon of glowing rock behind each bomb in the air.
  final bool ribbons;

  /// The rollers heard through the standard contact sounds.
  final bool wheelSounds;
}

/// Where [point] falls on the picture [camera] draws at [aspect], as
/// fractions of its width and height from the top left, or null for a point
/// behind the eye.
({double x, double y})? onPicture(
  CameraNode camera,
  Vector3 point,
  double aspect,
) {
  final clip = camera
      .viewProjection(aspect)
      .transformed(Vector4(point.x, point.y, point.z, 1.0));
  if (clip.w <= 1e-6) return null;
  return (x: 0.5 + 0.5 * clip.x / clip.w, y: 0.5 - 0.5 * clip.y / clip.w);
}

/// What a roller is made of, by catalogue id: granite, which knocks,
/// grinds and rumbles.
final String rollerMaterial = Materials.granite.id;

/// What a roller rolls over, by catalogue id: the valley's soil, which
/// only thuds.
final String groundMaterial = Materials.soil.id;

/// Below this sideways speed, m/s, a roller rolls rather than slides: the
/// tyre model's creep, which never stops quite at nought.
const double slideSpeed = 0.3;

/// The car's [wheels] as a step's contacts with the ground, the [car]'s
/// body against no body, one feature each: beginning where a roller
/// touches down after [touching] said it was off, persisting where it
/// stays down, nothing where it is off; [touching] is brought up to date.
/// The impulse is the spring's force over the step's [dt]; the slip is the
/// roller's sideways speed, across the ground, when it is faster than
/// [slideSpeed].
List<ContactEvent> wheelContacts(
  List<NativeWheelState> wheels,
  List<bool> touching, {
  required int car,
  required double dt,
}) {
  final events = <ContactEvent>[];
  for (var k = 0; k < wheels.length; k++) {
    final w = wheels[k];
    final was = k < touching.length && touching[k];
    if (k >= touching.length) touching.add(false);
    touching[k] = w.touching;
    if (!w.touching) continue;
    final normal = w.normal.normalized();
    final across = normal.cross(Vector3(1.0, 0.0, 0.0));
    if (across.length2 < 1e-6) across.setValues(0.0, 0.0, 1.0);
    across.normalize();
    final slide = w.lateral.abs() > slideSpeed ? w.lateral : 0.0;
    events.add(
      ContactEvent(
        bodyA: car,
        bodyB: -1,
        feature: k,
        materialA: rollerMaterial,
        materialB: groundMaterial,
        phase: was ? ContactPhase.persist : ContactPhase.begin,
        point: w.center - normal * rollerRadius,
        normal: normal,
        impulse: w.force * dt,
        relativeVelocity: across * slide,
      ),
    );
  }
  return events;
}

/// Whether the volcano began erupting between two looks at it.
bool woke({required bool before, required bool now}) => now && !before;

/// The show over a [HollowRun]: told each step what the rollers did, and
/// each frame what the camera sees.
final class HollowShow {
  /// The show [settings] ask for, drawing ribbons into [scene] on [device]
  /// and rings through [shockwaves] while [ringsAllowed] says so.
  HollowShow({
    required this.settings,
    required GraphicsDevice device,
    required Scene scene,
    this.shockwaves,
    this.ringsAllowed = _always,
  }) {
    if (!settings.ribbons) return;
    for (var k = 0; k < _ribbonCount; k++) {
      final node = RibbonTrailNode(
        device: device,
        trail: RibbonTrail(
          capacity: 48,
          lifetimeSeconds: 0.9,
          width: 0.5,
          spacing: 0.35,
          color: const LinearColor(1.0, 0.45, 0.1),
        ),
        name: 'lava ribbon',
      );
      scene.add(node);
      _ribbons.add((node: node, bomb: null));
    }
  }

  /// What is shown.
  final HollowShowSettings settings;

  /// The rings' addon, among the view's plugins, or null for none.
  final ShockwaveAddon? shockwaves;

  /// Asked before each ring: the player's quality preset, which turns
  /// rings off under reduced motion.
  final bool Function() ringsAllowed;

  static bool _always() => true;

  /// What the rollers sound like, heard step by step.
  final ContactSounds wheels = ContactSounds();

  static const int _ribbonCount = 6;
  final List<({RibbonTrailNode node, int? bomb})> _ribbons =
      <({RibbonTrailNode node, int? bomb})>[];
  final List<bool> _touching = <bool>[];
  final Set<int> _seen = <int>{};
  final Set<int> _landed = <int>{};
  bool _erupting = false;

  /// The ribbons, for a test: each node and the bomb it follows.
  List<({RibbonTrailNode node, int? bomb})> get ribbons =>
      List<({RibbonTrailNode node, int? bomb})>.unmodifiable(_ribbons);

  /// A step of [run] has ended, [dt] seconds long: what its rollers did,
  /// heard.
  void stepped(HollowRun run, double dt) {
    if (!settings.wheelSounds) return;
    final car = run.car;
    final speed = run.world.velocityOf(car.body).length;
    wheels.step(
      wheelContacts(
        run.world.wheelsOf(car.vehicle),
        _touching,
        car: car.body.raw,
        dt: dt,
      ),
      dt,
      rollingSpeed: (_) => speed,
    );
  }

  /// A frame of [run], [dt] seconds after the last, seen by [camera] at
  /// [aspect] from [eye].
  void frame(
    HollowRun run, {
    required CameraNode camera,
    required double aspect,
    required Vector3 eye,
    required double dt,
  }) {
    final volcano = run.volcano;
    final bombs = <int, ({Vector3 at, double speed})>{
      for (final b in volcano.bombs)
        b.body.raw: (
          at: run.world.localPositionOf(b.body),
          speed: run.world.velocityOf(b.body).length,
        ),
    };
    ring(
      onPicture(camera, volcano.crater, aspect),
      erupting: volcano.erupting,
      bombs: bombs.keys,
    );
    _erupting = volcano.erupting;
    _seen
      ..retainAll(bombs.keys)
      ..addAll(bombs.keys);
    if (settings.ribbons) follow(bombs, eye: eye, dt: dt);
  }

  /// The rings of a frame from the crater drawn [at] on the picture (null
  /// off it): a strong one as the volcano starts [erupting], a faint one
  /// for each of [bombs] not seen before. Nothing without the setting, the
  /// addon, or while [ringsAllowed] says no.
  void ring(
    ({double x, double y})? at, {
    required bool erupting,
    required Iterable<int> bombs,
  }) {
    final rings = shockwaves;
    if (rings == null || at == null) return;
    if (!settings.shockwaves || !ringsAllowed()) return;
    if (woke(before: _erupting, now: erupting)) {
      rings.spawn(Shockwave(x: at.x, y: at.y, strength: 0.05));
    }
    for (final id in bombs) {
      if (!_seen.contains(id)) {
        rings.spawn(Shockwave(x: at.x, y: at.y, speed: 0.9, strength: 0.015));
      }
    }
  }

  /// Below this speed, m/s, a bomb has landed: its ribbon fades and is let
  /// go, and it is never followed again.
  static const double flying = 2.0;

  /// The ribbons moved after [bombs], by body, [dt] seconds after the last
  /// frame and turned to [eye]: each flying bomb a ribbon while one is
  /// free, a landed one's ribbon left to fade and then let go.
  void follow(
    Map<int, ({Vector3 at, double speed})> bombs, {
    required Vector3 eye,
    required double dt,
  }) {
    for (var k = 0; k < _ribbons.length; k++) {
      final (:node, :bomb) = _ribbons[k];
      final now = bomb == null ? null : bombs[bomb];
      final inFlight = now != null && now.speed > flying;
      if (inFlight) node.trail.moveTo(now.at);
      node.update(dt, eye);
      if (bomb != null && !inFlight && node.trail.isEmpty) {
        _landed.add(bomb);
        _ribbons[k] = (node: node, bomb: null);
      }
    }
    _landed.retainAll(bombs.keys);
    final followed = <int?>{for (final r in _ribbons) r.bomb};
    for (final MapEntry(key: id, value: bomb) in bombs.entries) {
      if (bomb.speed <= flying ||
          followed.contains(id) ||
          _landed.contains(id)) {
        continue;
      }
      final free = _ribbons.indexWhere((r) => r.bomb == null);
      if (free < 0) break;
      final node = _ribbons[free].node..trail.clear();
      node.trail.moveTo(bomb.at);
      _ribbons[free] = (node: node, bomb: id);
    }
  }

  /// Every voice the rollers hold, stopped.
  void silence() => wheels.silence();
}
