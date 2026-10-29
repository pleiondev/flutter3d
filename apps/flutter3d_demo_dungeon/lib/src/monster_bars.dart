/// A health bar over every monster the player has hurt and can see.
///
/// **`ActorHealthBar`s in an `AnchorLayer3D`.** This game draws its crypt
/// through a `Flutter3dView` of its own, with no `Scene3D`, so the bars
/// stand in a layer laid over that view, given the level's scene and the
/// player's camera: each is placed, clamped and hidden behind the eye as
/// any anchored widget is. A wall hides one by the level's collision
/// world, the walls the player's shots and the monsters' sight meet, not
/// by a ray through the crypt's meshes.
///
/// Reads the actors and changes none of them.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart' show CameraNode, Scene;
import 'package:flutter3d_app/flutter3d_app.dart' show AnchorLayer3D;
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart' show ActorHealthBar;
import 'package:flutter3d_sim/flutter3d_sim.dart' show Actor;
import 'package:vector_math/vector_math.dart' show Vector3;

/// One bar: the point over its monster it stands on, in the scene's
/// space, how full it is, and whose it is.
typedef MonsterBar = ({Vector3 top, double fraction, int ordinal});

/// The bars of [actors] seen from [eye]: one over each monster alive, hurt
/// and within [reach] metres. Whether it is in view or behind a wall is
/// the layer's to say, as the frame is drawn.
List<MonsterBar> monsterBarsIn(
  Iterable<Actor> actors,
  Vector3 eye, {
  double reach = 24.0,
}) => <MonsterBar>[
  for (final actor in actors)
    if ((actor.health, actor.body) case (final health?, final body?))
      if (health.isAlive && health.current < health.maximum)
        if (body.position.clone()..y += body.halfExtents.y + _over
            case final top)
          if (top.distanceTo(eye) <= reach)
            (
              top: top,
              fraction: (health.current / health.maximum).clamp(0.0, 1.0),
              ordinal: actor.ordinal,
            ),
];

/// How far over the top of a monster's body its bar stands, metres.
const double _over = 0.25;

/// [bars] drawn over the picture of [scene] seen through [camera], each a
/// filled share of a track, hidden where [blocked] says a wall stands
/// between the eye and the bar.
final class MonsterBars extends StatelessWidget {
  /// Draws [bars], each [width] by [height] logical pixels, lifted [lift]
  /// pixels above the point it stands on.
  const MonsterBars({
    super.key,
    required this.scene,
    required this.camera,
    required this.bars,
    required this.blocked,
    this.width = 40.0,
    this.height = 5.0,
    this.lift = 8.0,
  });

  /// The level drawn under the bars.
  final Scene scene;

  /// The camera the level is drawn through.
  final CameraNode camera;

  /// What to draw: see [monsterBarsIn].
  final List<MonsterBar> bars;

  /// Whether a wall stands between the eye and a bar's point, both in the
  /// scene's space.
  final bool Function(Vector3 eye, Vector3 at) blocked;

  /// Each bar's width, logical pixels.
  final double width;

  /// Each bar's height, logical pixels.
  final double height;

  /// How far above its point a bar's bottom edge sits, logical pixels.
  final double lift;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnchorLayer3D(
      scene: scene,
      camera: camera,
      occluded: (probe) => blocked(probe.eye, probe.point),
      children: <Widget>[
        for (final bar in bars)
          ActorHealthBar(
            key: ValueKey<int>(bar.ordinal),
            position: scene.toWorld(bar.top),
            fraction: bar.fraction,
            width: width,
            height: height,
            lift: lift,
            // A monster off the view has no bar, as it had none before
            // there was a layer to keep one at the edge.
            clamp: false,
          ),
      ],
    ),
  );
}
