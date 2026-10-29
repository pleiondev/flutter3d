import 'package:flutter/widgets.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show Anchored3D;
import 'package:flutter3d_core/flutter3d_core.dart' show SceneNode;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition;

import '../l10n/game_localizations.dart';
import '../theme/game_ui_theme.dart';

/// A HUD widget over an actor: its name, a marker, its health.
///
/// **The game's skin over `Anchored3D`**, not a second way of pinning a
/// widget to the scene: a child of a `Scene3D`, or of an `AnchorLayer3D`
/// over a `Flutter3dView` a game drives itself, following [node] (or
/// [position], or the 3D widget it is built under) as `Anchored3D` does,
/// with the defaults a HUD wants — stood on the point and lifted [lift]
/// pixels above it, kept inside the view at the nearest edge while the
/// actor is off it ([clamp]), and hidden while a wall stands between it and
/// the eye ([occlude]).
///
/// ```dart
/// Node3D(position: monster.position, children: <Widget>[
///   ActorHud(child: Text(monster.name)),
/// ])
///
/// // Over a game's own view:
/// AnchorLayer3D(scene: scene, camera: camera, children: <Widget>[
///   ActorHud(node: monster.node, child: Text(monster.name)),
/// ])
/// ```
final class ActorHud extends StatelessWidget {
  /// [child] over [node], [position] or the 3D widget it is built under,
  /// [lift] pixels above it, clamped and occluded unless said otherwise.
  const ActorHud({
    super.key,
    this.node,
    this.position,
    required this.child,
    this.lift = 8.0,
    this.clamp = true,
    this.occlude = true,
  });

  /// The node it follows when no [position] is given; null follows the 3D
  /// widget it is built under.
  final SceneNode? node;

  /// The place in the world it follows; null follows [node].
  final WorldPosition? position;

  /// What is drawn over the actor.
  final Widget child;

  /// How far above the projected point [child]'s bottom edge sits, in
  /// logical pixels.
  final double lift;

  /// Whether [child] stays at the edge of the view when the actor leaves
  /// it.
  final bool clamp;

  /// Whether a surface between the eye and the actor hides [child].
  final bool occlude;

  @override
  Widget build(BuildContext context) => Anchored3D(
    node: node,
    position: position,
    alignment: Alignment.bottomCenter,
    offset: Offset(0.0, -lift),
    clamp: clamp,
    occlude: occlude,
    child: child,
  );
}

/// A health bar over an actor, as an [ActorHud]: a filled share of a
/// track, told to a screen reader as a percentage.
///
/// [fraction] is clamped to nought to one. The fill is [color], the theme's
/// [GameUiTheme.accent] when not given, over the theme's panel.
final class ActorHealthBar extends StatelessWidget {
  /// A bar [width] by [height] pixels showing [fraction] of its track,
  /// over [node], [position] or the 3D widget it is built under.
  const ActorHealthBar({
    super.key,
    this.node,
    this.position,
    required this.fraction,
    this.width = 40.0,
    this.height = 5.0,
    this.color,
    this.lift = 8.0,
    this.clamp = true,
    this.occlude = true,
    this.semanticsLabel,
  });

  /// See [ActorHud.node].
  final SceneNode? node;

  /// See [ActorHud.position].
  final WorldPosition? position;

  /// How much health is left, from nought to one.
  final double fraction;

  /// The bar's width, in logical pixels.
  final double width;

  /// The bar's height, in logical pixels.
  final double height;

  /// The fill's colour; null for [GameUiTheme.accent].
  final Color? color;

  /// In logical pixels; see [ActorHud.lift].
  final double lift;

  /// See [ActorHud.clamp].
  final bool clamp;

  /// See [ActorHud.occlude].
  final bool occlude;

  /// What a screen reader calls the bar; null for the localized "Health".
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = GameUiTheme.of(context);
    final share = fraction.clamp(0.0, 1.0);
    return ActorHud(
      node: node,
      position: position,
      lift: lift,
      clamp: clamp,
      occlude: occlude,
      child: Semantics(
        container: true,
        label: semanticsLabel ?? Flutter3dGameLocalizations.of(context).health,
        value: '${(share * 100).round()}%',
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: theme.panel,
            borderRadius: BorderRadius.circular(height / 2),
          ),
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: share,
            heightFactor: 1.0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color ?? theme.accent,
                borderRadius: BorderRadius.circular(height / 2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
