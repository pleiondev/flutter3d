import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:vector_math/vector_math.dart';

/// An assembly pulled apart so its parts can be seen: each part slides away
/// from the middle along the line from the middle to it.
///
/// **A part moves by its own offset from the centre, scaled.** At [factor]
/// zero every part is where the model put it; at one, each part's centre is
/// twice as far from the assembly's centre as it was. Parts far out move
/// further than parts near the middle, which is what keeps them from passing
/// through each other on the way: the order along every ray from the centre
/// is kept.
///
/// **The positions it started from are the ones it returns to.** They are
/// read when the view is built, and every [factor] is applied to those, never
/// to where the last frame left the part — so a slider dragged back and forth
/// a thousand times ends exactly where it began, which an accumulated offset
/// does not. A part moved by something else while exploded has that move
/// overwritten at the next [factor]; [rebase] reads the positions afresh.
///
/// A part whose centre sits on the assembly's centre has no direction to go
/// and stays put.
final class ExplodedView {
  /// An exploded view of [parts], which default to [assembly]'s children,
  /// about [center], which defaults to the centre of [assembly]'s bounds.
  ExplodedView(this.assembly, {List<SceneNode>? parts, Vector3? center})
    : parts = List<SceneNode>.unmodifiable(parts ?? assembly.children),
      _pinned = center == null ? null : Vector3.copy(center) {
    rebase();
  }

  /// The node whose parts are moved.
  final SceneNode assembly;

  /// The nodes that move, each by its own offset.
  final List<SceneNode> parts;

  final Vector3? _pinned;
  final List<Vector3> _base = <Vector3>[];
  final List<Vector3> _step = <Vector3>[];
  double _factor = 0.0;

  /// How far apart the parts are, a factor: zero assembled, one with every
  /// part twice as far from the centre as it was. Negative values are
  /// refused; there is no sensible picture of an assembly pulled inside out.
  double get factor => _factor;

  set factor(double value) {
    if (value < 0 || !value.isFinite) {
      throw ArgumentError.value(
        value,
        'factor',
        'must be finite and not negative',
      );
    }
    _factor = value;
    for (var i = 0; i < parts.length; i++) {
      parts[i].setPositionFrom(_base[i] + _step[i] * value);
    }
  }

  /// Where the parts are pushed away from, in scene space.
  Vector3 get center => Vector3.copy(_centre);
  late Vector3 _centre;

  /// How far [part] has been moved at the current [factor], in its parent's
  /// space; zero for a node that is not one of [parts].
  Vector3 offsetOf(SceneNode part) {
    final index = parts.indexOf(part);
    return index < 0 ? Vector3.zero() : _step[index] * _factor;
  }

  /// Puts every part back where it was read from.
  void restore() => factor = 0.0;

  /// Puts the parts back, then reads their positions and the centre again,
  /// for a model that was edited or reloaded while the view was held.
  void rebase() {
    if (_base.isNotEmpty) restore();
    _base.clear();
    _step.clear();
    _centre = _pinned == null
        ? _boundsCentre(assembly) ?? assembly.readScenePosition()
        : Vector3.copy(_pinned);
    for (final part in parts) {
      _base.add(part.readPosition());
      final partCentre = _boundsCentre(part) ?? part.readScenePosition();
      final away = partCentre - _centre;
      // The scene-space offset, carried into the space the part's position is
      // written in. Through the parent's inverse as a direction: a parent
      // scaled by a half moves its child half as far for the same number,
      // so the number has to double for the picture to move the same.
      final parent = part.parent;
      _step.add(
        parent == null ? away : parent.inverseSceneMatrix.rotated3(away),
      );
    }
    _factor = 0.0;
  }

  static Vector3? _boundsCentre(SceneNode node) {
    final bounds = node.subtreeBounds;
    if (bounds == null) return null;
    return (bounds.min + bounds.max)..scale(0.5);
  }
}
