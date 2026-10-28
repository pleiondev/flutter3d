/// What a rocket looks like on its way and when it lands: a streak behind it
/// as it flies, and a ring bending the air out from where it bursts.
///
/// **Read from the projectiles, never written to them.** The streaks follow
/// the rockets the step left in the air and the rings start where the step
/// burst them; neither has a step of its own, so a run is the same run with
/// them on or off, and a kill camera replaying a rocket replays its streak.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart'
    show CameraNode, LinearColor, SceneNode, projectPoint;
import 'package:flutter3d_game_shooter/flutter3d_game_shooter.dart'
    show InFlight, ProjectileSystem;
import 'package:flutter3d_particles/flutter3d_particles.dart'
    show RibbonTrailNode;
import 'package:flutter3d_post/distortion.dart' show Shockwave;
import 'package:vector_math/vector_math.dart';

/// The ring a blast at [at] sends across a picture [aspect] times as wide
/// as it is high, seen through [camera]; null when the blast is behind the
/// eye, off the picture or further than [reach] metres.
///
/// **Smaller with distance.** A ring is drawn on the picture, so one that
/// pushed as hard from forty metres as from four would be the screen
/// shaking rather than the air: its push falls as the blast moves off, and
/// past [reach] it is not worth a pass.
Shockwave? shockwaveFor(
  Vector3 at,
  CameraNode camera, {
  required double aspect,
  double reach = 30.0,
}) {
  final eye = camera.readScenePosition();
  final distance = eye.distanceTo(at);
  if (distance > reach) return null;
  final seen = projectPoint(
    camera.viewProjection(aspect),
    at,
    width: 1.0,
    height: 1.0,
  );
  if (seen == null) return null;
  // A blast just off the edge still bends what is at the edge.
  if (seen.x < -0.25 || seen.x > 1.25 || seen.y < -0.25 || seen.y > 1.25) {
    return null;
  }
  final near = (_nearest / math.max(distance, _nearest)).clamp(0.2, 1.0);
  return Shockwave(
    x: seen.x,
    y: seen.y,
    speed: 1.1 + 0.6 * near,
    durationSeconds: 0.45,
    strength: _strongest * near,
  );
}

/// How close a blast is before its ring is as strong as it gets, metres.
const double _nearest = 4.0;

/// The strongest push a ring gives, picture heights.
const double _strongest = 0.035;

/// Where each rocket in [projectiles] is, under a key that stays the same
/// for as long as it flies.
Iterable<(Object?, Vector3)> rocketsIn(ProjectileSystem projectiles) sync* {
  final entities = projectiles.entities;
  for (final rocket in entities.queryOf<InFlight>()) {
    final flying = entities.get<InFlight>(rocket);
    if (flying != null) yield (rocket, flying.position);
  }
}

/// A streak behind everything in the air: one ribbon to a rocket, left to
/// fade where it was when the rocket bursts, and kept for the next one.
final class ProjectileTrails {
  /// Trails drawn by the nodes [make] builds, as many as are flying or
  /// fading at once and no more.
  ProjectileTrails(this.make);

  /// Builds one more trail's node when every one built is in use.
  final RibbonTrailNode Function() make;

  /// The colour of a rocket's streak: its exhaust, bright enough to bloom.
  static const LinearColor exhaust = LinearColor(2.2, 1.1, 0.4, 0.9);

  final Map<Object?, RibbonTrailNode> _flying = <Object?, RibbonTrailNode>{};
  final List<RibbonTrailNode> _fading = <RibbonTrailNode>[];
  final List<RibbonTrailNode> _spare = <RibbonTrailNode>[];
  SceneNode? _parent;

  /// How many trails follow a rocket now.
  int get flying => _flying.length;

  /// How many are fading where their rocket burst.
  int get fading => _fading.length;

  /// How many nodes have been built.
  int get built => _flying.length + _fading.length + _spare.length;

  /// The trails drawn under [parent] from now on — a level's root — and
  /// every one under the last parent let go.
  void enter(SceneNode? parent) {
    for (final node in <RibbonTrailNode>[..._flying.values, ..._fading]) {
      node
        ..removeFromParent()
        ..trail.clear();
      _spare.add(node);
    }
    _flying.clear();
    _fading.clear();
    _parent = parent;
  }

  /// Each of [heads] followed by its own trail, every trail [dt] seconds
  /// older and turned to [eye], and the ones whose rocket is gone left to
  /// fade and then put by.
  void follow(Iterable<(Object?, Vector3)> heads, double dt, Vector3 eye) {
    final parent = _parent;
    if (parent == null) return;
    final seen = <Object?>{};
    for (final (key, at) in heads) {
      seen.add(key);
      final node = _flying[key] ??= _take(parent);
      node.trail.moveTo(at);
    }
    for (final key in _flying.keys.toList()) {
      if (!seen.contains(key)) _fading.add(_flying.remove(key)!);
    }
    for (final node in _flying.values) {
      node.update(dt, eye);
    }
    for (final node in _fading) {
      node.update(dt, eye);
    }
    _fading.removeWhere((node) {
      if (node.trail.count > 0) return false;
      node.removeFromParent();
      _spare.add(node);
      return true;
    });
  }

  RibbonTrailNode _take(SceneNode parent) {
    final node = _spare.isNotEmpty ? _spare.removeLast() : make();
    node.trail.clear();
    parent.add(node);
    return node;
  }
}
