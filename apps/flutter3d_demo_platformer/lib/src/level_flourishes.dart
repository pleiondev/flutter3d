/// The looks of `flourishes.dart`, put up in one level's scene and kept up
/// to date frame by frame.
///
/// One object the game holds while the looks are on: [stage] when a level
/// arrives, [heard] with each step's events, [frame] once a frame with where
/// the runner and the eye were drawn, and [takeDown] when the level goes or
/// the player turns the looks off. Everything it adds hangs from the
/// level scene's root, so the studio of photo mode hides it with the level,
/// all but the scarf.
library;

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_game/flutter3d_game.dart' show GameEffect;
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart' show GameStrings;
import 'package:flutter3d_particles/flutter3d_particles.dart'
    show RibbonTrailNode;
import 'package:flutter3d_sim/flutter3d_sim.dart' show GameEvent, Level;

import 'checkpoint_signs.dart';
import 'dash_trail.dart';
import 'meadow.dart';
import 'scarf.dart';

/// One level's flourishes.
final class LevelFlourishes {
  /// The looks for [level], drawn on [device] into [scene].
  LevelFlourishes({
    required this.level,
    required this.device,
    required this.scene,
  });

  /// The level they dress.
  final Level level;

  /// Where they are drawn.
  final GraphicsDevice device;

  /// The level's scene.
  final Scene scene;

  /// The meadows, drawn.
  final List<MeadowLook> meadows = <MeadowLook>[];

  /// The checkpoint signs, once they have been drawn into the atlas.
  CheckpointSigns? signs;

  /// The streak behind a dash.
  final DashTrail dash = DashTrail();
  RibbonTrailNode? _dashNode;

  /// The runner's scarf; null until [dressRunner].
  RunnerScarf? scarf;

  bool _down = false;

  // Which looks' quality rows are drawn; every one until [use] says.
  bool Function(GameEffect effect) _allows = _every;
  static bool _every(GameEffect effect) => true;

  /// Draws the looks whose rows [allows] — the grass as
  /// [GameEffect.grass], the dash trail as [GameEffect.ribbonTrails], the
  /// scarf as [GameEffect.springBones] — and takes the others out of the
  /// scene until it allows them again.
  void use(bool Function(GameEffect effect) allows) {
    _allows = allows;
    _show(<SceneNode>[
      for (final meadow in meadows) ...meadow.nodes,
    ], allows(GameEffect.grass));
    _show(<SceneNode>[?_dashNode], allows(GameEffect.ribbonTrails));
    _show(kept, allows(GameEffect.springBones));
  }

  void _show(List<SceneNode> nodes, bool on) {
    for (final node in nodes) {
      if (on && node.parent == null) {
        scene.add(node);
      } else if (!on && node.parent != null) {
        node.removeFromParent();
      }
    }
  }

  /// Puts the meadows and the dash trail up at once, and the signs once
  /// [atlas] has drawn them in [locale] through [strings].
  Future<void> stage({
    required TextAtlas atlas,
    required GameStrings strings,
    required Locale locale,
  }) async {
    for (final patch in MeadowPatch.of(level)) {
      final look = MeadowLook.build(device, patch);
      meadows.add(look);
      look.nodes.forEach(scene.add);
    }
    _dashNode = scene.add(dash.nodeOn(device));
    use(_allows);
    final drawn = await CheckpointSigns.build(
      level: level,
      atlas: atlas,
      strings: strings,
      locale: locale,
    );
    if (_down) {
      drawn.dispose();
      return;
    }
    signs = drawn;
    drawn.nodes.forEach(scene.add);
  }

  /// Ties a scarf on a runner whose model stands from [floor] to [top] in
  /// its node's space, [width] across.
  void dressRunner({
    required double floor,
    required double top,
    required double width,
  }) {
    for (final strip in scarf?.stripsOn(device) ?? const <MeshNode>[]) {
      strip.removeFromParent();
    }
    final tied = RunnerScarf(
      neck: floor + 0.78 * (top - floor),
      bodyRadius: 0.36 * width,
    );
    scarf = tied;
    tied.stripsOn(device).forEach(scene.add);
    use(_allows);
  }

  /// One step's [events]: a dash opens the trail.
  void heard(Iterable<GameEvent> events) => dash.heard(events);

  /// A frame of [dt] seconds, with the runner node drawn as [runner], its
  /// middle at [middle], the eye at [eye] and the clock at [time].
  void frame({
    required double dt,
    required SceneNode runner,
    required Vector3 middle,
    required Vector3 eye,
    required double time,
  }) {
    if (_allows(GameEffect.grass)) {
      for (final meadow in meadows) {
        meadow.update(eye, time);
      }
    }
    if (_allows(GameEffect.ribbonTrails)) {
      dash.follow(middle, dt);
      _dashNode?.refresh(eye);
    }
    if (_allows(GameEffect.springBones)) {
      scarf?.advance(dt, runner.sceneMatrix);
    }
  }

  /// The runner was put down somewhere new: a respawn.
  void jumped() {
    dash.clear();
    scarf?.reset();
  }

  /// The scarf's strips: photo mode's studio keeps them showing.
  List<SceneNode> get kept => scarf?.stripsOn(device) ?? const <SceneNode>[];

  /// Takes everything down from the scene.
  void takeDown() {
    _down = true;
    for (final meadow in meadows) {
      for (final node in meadow.nodes) {
        node.removeFromParent();
      }
    }
    meadows.clear();
    signs?.dispose();
    signs = null;
    _dashNode?.removeFromParent();
    _dashNode = null;
    for (final strip in kept) {
      strip.removeFromParent();
    }
  }
}
