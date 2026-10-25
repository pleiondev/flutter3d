import 'package:flutter3d/flutter3d.dart' show Quaternion, Vector3;

/// One frame's root motion, as [RootMotion.callback] hands it over.
///
/// A final class rather than a bare vector, so what a later minor takes
/// from the clip as well (the clip itself, the root's yaw once rotation is
/// extracted) arrives as a member and no callback written today breaks.
final class RootMotionDelta {
  /// The root moved by [translation] and turned by [rotation] over
  /// [seconds] of the frame.
  RootMotionDelta({
    required this.translation,
    Quaternion? rotation,
    required this.seconds,
  }) : rotation = rotation ?? Quaternion.identity();

  /// The root's travel, in the space the widget's own position is in — its
  /// parent's.
  final Vector3 translation;

  /// The root's turn over the frame, in the same space. The identity until
  /// root rotation is taken out of a clip; travel alone is taken today.
  final Quaternion rotation;

  /// The frame's seconds the travel was taken over, before the widget's
  /// speed: travel over seconds is the speed the model walks at on screen.
  final double seconds;
}

/// What a `Model3D` does with the ground its clip covers — root motion, the
/// walk cycle that moves the model rather than dragging its root across the
/// floor by itself.
///
/// * [off], the default: the clip plays as it was authored, and a root that
///   travels in it travels in the picture.
/// * [RootMotion.moveNode]: the model walks. The root's travel along the
///   floor is taken out of the pose and the model is moved by it instead,
///   under where the widget placed it, so a rebuild with the same position
///   leaves it where it walked to.
/// * [RootMotion.callback]: the travel is handed over each frame and the
///   model stays where it stands, for an application that moves something
///   else — a body, a camera, a marker on a map — by it.
///
/// **The same delta the game layer reads.** With an animation graph it is
/// `AnimationGraph.rootDelta`, the one `flutter3d_game`'s character
/// controller sweeps by; with a clip it is `AnimationPlayer.rootMotionDelta`,
/// which reads the travel an extracted clip saved under `rootMotionExtra`
/// (a clip with none hands over nothing).
///
/// A final class with const values rather than an enum, so a policy added in
/// a minor release does not break a `switch` written against 1.0.
final class RootMotion {
  const RootMotion._off() : joint = null, onDelta = null, moves = false;

  /// The model is moved by its root's travel. [joint] names the root, as the
  /// file names its node; null takes the shallowest node a clip moves.
  const RootMotion.moveNode({this.joint}) : onDelta = null, moves = true;

  /// [onDelta] is handed a [RootMotionDelta] each frame the model advances
  /// and its root travels, in the space the widget's own position is in —
  /// its parent's — and the model stays put. [joint] is as for
  /// [RootMotion.moveNode].
  const RootMotion.callback(
    void Function(RootMotionDelta delta) this.onDelta, {
    this.joint,
  }) : moves = false;

  /// The clip plays as authored; nothing is taken out or handed over.
  static const RootMotion off = RootMotion._off();

  /// The node whose travel is taken, by its name in the file; null for the
  /// shallowest node a clip has a translation track for.
  final String? joint;

  /// Where the travel goes, for [RootMotion.callback]; null otherwise.
  final void Function(RootMotionDelta delta)? onDelta;

  /// Whether the model itself is moved: [RootMotion.moveNode].
  final bool moves;

  /// Whether any root motion is taken at all: anything but [off].
  bool get isOn => moves || onDelta != null;

  @override
  String toString() => switch (this) {
    RootMotion(moves: true) => 'RootMotion.moveNode(${joint ?? 'auto'})',
    RootMotion(onDelta: _?) => 'RootMotion.callback(${joint ?? 'auto'})',
    _ => 'RootMotion.off',
  };
}
