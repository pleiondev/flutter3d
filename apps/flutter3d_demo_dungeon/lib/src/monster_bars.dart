/// A health bar over every monster the player has hurt and can see.
///
/// **Drawn over the view by this game, not by `ActorHud`.** `ActorHud` and
/// `ActorHealthBar` are pinned through `Anchored3D`, which lives among the
/// widgets of a `Scene3D`; this game draws its crypt through a
/// `Flutter3dView` of its own and has no `Scene3D` to put one in. So the
/// bars are placed the way `Anchored3D` places a child — the point
/// projected through the camera drawn with (`projectPoint`), hidden behind
/// the eye and behind a wall — and drawn in the HUD theme's colours with
/// the bar's own semantics.
///
/// Reads the actors and changes none of them.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart' show CameraNode, projectPoint;
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart'
    show Flutter3dGameLocalizations, GameUiTheme;
import 'package:flutter3d_sim/flutter3d_sim.dart' show Actor;
import 'package:vector_math/vector_math.dart' show Vector3;

/// One bar: where its foot stands on the glass, how full it is, and whose
/// it is.
typedef MonsterBar = ({Offset at, double fraction, int ordinal});

/// The bars of [actors] seen through [camera] in a view of [size] logical
/// pixels: one over each monster alive, hurt, within [reach] metres and in
/// front of the eye, unless [blocked] says a wall stands between.
List<MonsterBar> monsterBarsIn(
  Iterable<Actor> actors,
  CameraNode camera,
  Size size, {
  required bool Function(Vector3 eye, Vector3 at) blocked,
  double reach = 24.0,
}) {
  if (size.isEmpty) return const <MonsterBar>[];
  final eye = camera.readScenePosition();
  final project = camera.viewProjection(size.width / size.height);
  return <MonsterBar>[
    for (final actor in actors)
      if ((actor.health, actor.body) case (final health?, final body?))
        if (health.isAlive && health.current < health.maximum)
          if (body.position.clone()..y += body.halfExtents.y + _over
              case final top)
            if (top.distanceTo(eye) <= reach && !blocked(eye, top))
              if (projectPoint(
                    project,
                    top,
                    width: size.width,
                    height: size.height,
                  )
                  case final seen?)
                if (seen.x >= 0.0 &&
                    seen.x <= size.width &&
                    seen.y >= 0.0 &&
                    seen.y <= size.height)
                  (
                    at: Offset(seen.x, seen.y),
                    fraction: (health.current / health.maximum).clamp(0.0, 1.0),
                    ordinal: actor.ordinal,
                  ),
  ];
}

/// How far over the top of a monster's body its bar stands, metres.
const double _over = 0.25;

/// [bars] drawn over the game, each a filled share of a track.
final class MonsterBars extends StatelessWidget {
  /// Draws [bars], each [width] by [height] logical pixels, lifted [lift]
  /// pixels above the point it stands on.
  const MonsterBars({
    super.key,
    required this.bars,
    this.width = 40.0,
    this.height = 5.0,
    this.lift = 8.0,
  });

  /// What to draw: see [monsterBarsIn].
  final List<MonsterBar> bars;

  /// Each bar's width, logical pixels.
  final double width;

  /// Each bar's height, logical pixels.
  final double height;

  /// How far above its point a bar's bottom edge sits, logical pixels.
  final double lift;

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) return const SizedBox.shrink();
    final theme = GameUiTheme.of(context);
    final label = Flutter3dGameLocalizations.of(context).health;
    return IgnorePointer(
      child: Stack(
        children: <Widget>[
          for (final bar in bars)
            Positioned(
              key: ValueKey<int>(bar.ordinal),
              left: bar.at.dx - width / 2,
              top: bar.at.dy - lift - height,
              width: width,
              height: height,
              child: Semantics(
                container: true,
                label: label,
                value: '${(bar.fraction * 100).round()}%',
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.panel,
                    borderRadius: BorderRadius.circular(height / 2),
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: bar.fraction,
                      heightFactor: 1.0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.accent,
                          borderRadius: BorderRadius.circular(height / 2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
