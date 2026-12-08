// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

import 'camera_node.dart';
import 'projection.dart';
import 'scene_node.dart';

/// Turntable controls: orbit a node around a target point.
///
/// Drives a [SceneNode] rather than a camera, so the same controller can swing a
/// light or a probe around a model: the orbit is a placement policy, not a
/// property of a lens.
///
/// Holds no Flutter types; the gesture bridge lives in the app layer.
final class OrbitController {
  /// An orbit placing [node] [distance] metres from [target] (the origin when
  /// null) at [yaw] and [pitch] radians, applied at once.
  ///
  /// [minPitch], [maxPitch], [minYaw] and [maxYaw] bound what [rotate],
  /// [animateTo] and [frameBounds] may turn the view to; the angles given
  /// here are placed as they are.
  OrbitController(
    this.node, {
    Vector3? target,
    this.distance = 3.0,
    this.yaw = 0.0,
    this.pitch = 0.35,
    this.minDistance = 0.05,
    this.maxDistance = 1e5,
    this.minPitch = -_kMaxPitch,
    this.maxPitch = _kMaxPitch,
    this.minYaw,
    this.maxYaw,
    this.framingFieldOfView = math.pi / 4,
  }) : target = target ?? Vector3.zero(),
       orthoHeight = 2.0 * distance * math.tan(framingFieldOfView * 0.5) {
    apply();
  }

  /// The node the controller places, usually a camera.
  SceneNode node;

  /// Point being orbited, in world space.
  final Vector3 target;

  /// From [target] to the camera, in metres.
  double distance;

  /// Rotation about the world Y axis.
  /// In radians.
  double yaw;

  /// Elevation. Clamped just short of the poles, because looking straight down
  /// makes the up vector ambiguous and the view snaps.
  double pitch;

  /// The closest the camera may come to [target].
  ///
  /// Not final: [frameBounds] lowers it when asked to frame something smaller
  /// than it — see there for why a fixed floor made a small model
  /// unframeable.
  double minDistance;

  /// The farthest the camera may go from [target], in metres.
  double maxDistance;

  /// The vertical angle the two lenses are kept in step through.
  ///
  /// A perspective camera shows a target-height of `2·distance·tan(fovY/2)`, and
  /// [orthoHeight] is held at that same value — so switching a viewport from
  /// one lens to the other leaves the model the size it already was, which is
  /// the whole point of having both.
  final double framingFieldOfView;

  /// The world height an orthographic lens shows, in the units the scene is in.
  ///
  /// **Its own number rather than derived from [distance] when it is asked
  /// for.** An orthographic picture does not depend on where along the view
  /// axis the camera stands, and it must not: a caller that walks the camera
  /// back to clear some geometry off the near plane would otherwise find the
  /// model had shrunk. So [zoom] moves both this and [distance] together, and
  /// nothing else does.
  double orthoHeight;

  static const double _kMaxPitch = math.pi / 2 - 0.01;

  /// The lowest [pitch] the view turns to, in radians; just short of
  /// straight up from below by default.
  ///
  /// **For a viewer that must not show what is under the model** — a car's
  /// underside, the inside of a floor — set it to nought or a little above.
  /// Kept within the poles whatever it is set to, for the reason [pitch]
  /// gives.
  double minPitch;

  /// The highest [pitch] the view turns to, in radians; just short of
  /// straight down from above by default, and never past it.
  double maxPitch;

  /// The least [yaw] the view turns to, in radians, or null for none.
  ///
  /// With either yaw limit set the turn no longer wraps: [animateTo] goes
  /// the direct way to a yaw within the limits rather than the short way
  /// round the circle, which could cross out of them.
  double? minYaw;

  /// The greatest [yaw] the view turns to, in radians, or null for none.
  double? maxYaw;

  double _clampPitch(double value) => value.clamp(
    math.max(minPitch, -_kMaxPitch),
    math.min(maxPitch, _kMaxPitch),
  );

  double _clampYaw(double value) =>
      value.clamp(minYaw ?? double.negativeInfinity, maxYaw ?? double.infinity);

  bool get _yawLimited => minYaw != null || maxYaw != null;

  /// Radians per pixel of drag.
  double rotateSensitivity = 0.008;

  /// Turns the orbit by a drag of [deltaYaw] and [deltaPitch] pixels, scaled
  /// by [rotateSensitivity], with the pitch clamped to [minPitch]..[maxPitch]
  /// and the yaw to [minYaw]..[maxYaw]. Cancels a turn that is still
  /// playing.
  void rotate(double deltaYaw, double deltaPitch) {
    // A hand on the mouse outranks a turn that is still playing: an animation
    // that kept running would drag the view out from under the drag.
    _turnLength = 0.0;
    yaw = _clampYaw(yaw - deltaYaw * rotateSensitivity);
    pitch = _clampPitch(pitch + deltaPitch * rotateSensitivity);
    apply();
  }

  /// Multiplicative zoom: [factor] below 1 moves closer.
  ///
  /// Multiplicative rather than additive so a step feels the same whether the
  /// camera is a centimetre or a kilometre out.
  void zoom(double factor) {
    // The wheel outranks a distance still travelling, as a drag outranks a
    // turn; the turn itself plays on.
    _movesDistance = false;
    final before = distance;
    distance = (distance * factor).clamp(minDistance, maxDistance);
    // By what the distance actually moved rather than by [factor], so that a
    // wheel spun into the near clamp stops making the orthographic picture
    // larger — otherwise the two lenses come out of step by exactly the amount
    // the clamp refused, and a viewport switched to orthographic afterwards
    // shows a model of the wrong size.
    orthoHeight *= before == 0.0 ? 1.0 : distance / before;
    apply();
  }

  /// Slides the target across the view plane, in pixels.
  ///
  /// Scaled by distance so a drag moves the same apparent amount regardless of
  /// how far out the camera is.
  void pan(double deltaX, double deltaY, {double viewportHeight = 600.0}) {
    _movesTarget = false;
    final scale = distance / math.max(viewportHeight, 1.0) * 2.0;
    final right = Vector3(math.cos(yaw), 0.0, -math.sin(yaw));
    final up = _upVector();
    target
      ..addScaled(right, -deltaX * scale)
      ..addScaled(up, deltaY * scale);
    apply();
  }

  /// Places the camera so [bounds] fills the view.
  ///
  /// Uses the bounding sphere rather than the box so the framing holds at any
  /// orbit angle instead of only the one it was computed at.
  void frameBounds(
    Aabb3 bounds, {
    double fieldOfView = math.pi / 4,
    double margin = 1.25,
  }) {
    // A framing places the target and the distance, so it ends their
    // travel; a turn plays on.
    _movesTarget = false;
    _movesDistance = false;
    yaw = _clampYaw(yaw);
    pitch = _clampPitch(pitch);
    target
      ..setFrom(bounds.min)
      ..add(bounds.max)
      ..scale(0.5);

    final extent = (bounds.max - bounds.min)..scale(0.5);
    final radius = math.max(extent.length, 1e-4);
    // **A model smaller than the closest the camera may stand cannot be
    // framed at all**, and the failure is silent: the clamp holds the camera
    // back at [minDistance] and the model comes out a speck in the middle of
    // an empty picture, with nothing anywhere saying why. A millimetre part
    // and a scan read in as metres are both this, and both are ordinary. So
    // the framing lowers its own floor to a tenth of what it is framing,
    // which is far closer than anybody orbits by hand and still far enough
    // out for the near plane `suggestedDepthRange` derives from it.
    minDistance = math.min(minDistance, radius * 0.1);
    distance = (radius / math.sin(fieldOfView * 0.5) * margin).clamp(
      minDistance,
      maxDistance,
    );
    // What the perspective camera that was just placed shows at the target's
    // own depth, rather than the sphere's diameter — which would be the tighter
    // framing and the wrong one. A sphere fitted tangentially into a frustum
    // leaves the frustum wider than the sphere by the time it reaches the
    // middle, so matching the diameter would frame the model eight per cent
    // larger in one lens than the other, and switching between them would make
    // it jump.
    orthoHeight = 2.0 * distance * math.tan(fieldOfView * 0.5);
    apply();
  }

  /// Sensible near and far planes for the current framing.
  ///
  /// A fixed 0.1..1000 range wastes most of the depth buffer on empty space and
  /// z-fights on small models; tying the range to the orbit distance keeps
  /// precision where the geometry actually is.
  ClipDistances suggestedDepthRange() {
    final near = math.max(distance * 0.01, 1e-4);
    // 10x the orbit distance covers the far side of anything frameBounds framed,
    // with room to zoom in. A larger multiplier only spends depth precision on
    // empty space, which is the very thing this method exists to avoid.
    final far = distance * 10.0 + 10.0;
    return ClipDistances(near: near, far: far);
  }

  Vector3 _upVector() {
    // The up direction of the orbit frame, tilted by pitch.
    final sinYaw = math.sin(yaw);
    final cosYaw = math.cos(yaw);
    final sinPitch = math.sin(pitch);
    final cosPitch = math.cos(pitch);
    return Vector3(-sinYaw * sinPitch, cosPitch, -cosYaw * sinPitch)
      ..normalize();
  }

  /// Writes the orbit state into the node's transform.
  void apply() {
    final cosPitch = math.cos(pitch);
    final offset = Vector3(
      math.sin(yaw) * cosPitch,
      math.sin(pitch),
      math.cos(yaw) * cosPitch,
    )..scale(distance);

    node.setPosition(
      target.x + offset.x,
      target.y + offset.y,
      target.z + offset.z,
    );
    node.lookAt(target);
  }

  /// Applies the framing to whichever lens [camera] is carrying.
  ///
  /// A perspective camera gets the depth range and nothing else — its size on
  /// screen is already the orbit distance's doing. An orthographic one gets
  /// [orthoHeight] as well, because for that lens the framing *is* the height
  /// and no amount of moving the camera will produce it.
  void syncProjectionDepth(CameraNode camera) {
    final projection = camera.projection;
    final range = suggestedDepthRange();
    camera.projection = switch (projection) {
      PerspectiveProjection() => projection.copyWith(
        near: range.near,
        far: range.far,
      ),
      OrthographicProjection() => projection.copyWith(
        height: orthoHeight,
        near: range.near,
        far: range.far,
      ),
      // An off-axis projection is a stereo eye or a portal, and its frustum is
      // the thing on the other side of the window rather than anything an
      // orbit has an opinion about.
      _ => projection,
    };
  }

  /// Where a turn in progress began and where it is going.
  ///
  /// A length of zero is the resting state, which is why nothing here is
  /// nullable: [update] on a controller nobody asked to turn has one number to
  /// look at.
  double _fromYaw = 0.0;
  double _fromPitch = 0.0;
  double _turnYaw = 0.0;
  double _turnPitch = 0.0;
  double _turnAt = 0.0;
  double _turnLength = 0.0;

  /// Where the target and the distance travel from and by, when the turn
  /// carries them; [pan] and [zoom] each let go of their own.
  final Vector3 _fromTarget = Vector3.zero();
  final Vector3 _moveTarget = Vector3.zero();
  bool _movesTarget = false;
  double _fromDistance = 0.0;
  double _moveDistance = 0.0;
  bool _movesDistance = false;

  /// Whether a turn asked for by [animateTo] is still playing.
  bool get isTurning => _turnLength > 0.0;

  /// Where the orbit stands now, as a value: [target], [distance], [yaw]
  /// and [pitch] — since 1.0.0-rc.3. What a saved view keeps and what
  /// [animateTo] or an application's orbit flies back to.
  OrbitPose get pose =>
      OrbitPose(target: target, distance: distance, yaw: yaw, pitch: pitch);

  /// Swings the view round to [yaw] and [pitch] over [seconds], and carries
  /// the orbit to [target] at [distance] on the same ease.
  ///
  /// **What the orientation gizmo clicks into.** A view that jumps to −X leaves
  /// the person to work out which way the model just turned; a quarter of a
  /// second of travel shows them, and it is short enough that nobody waits for
  /// it. Driving it from the caller's clock rather than a timer of its own is
  /// what keeps this file free of `dart:async` and lets a test step it by hand.
  ///
  /// The yaw takes the short way round: asked to go from just under a half turn
  /// to just over one, it crosses the seam rather than unwinding the long way,
  /// which is the difference between a nudge and a full spin of the model.
  /// With [minYaw] or [maxYaw] set it goes the direct way instead, to a yaw
  /// within them; the pitch lands within [minPitch]..[maxPitch].
  ///
  /// **A fly-to is the same call** with [target] and [distance]: a part
  /// picked in a model, a site on a map. Both move on the turn's ease, so the
  /// view leaves and arrives as one movement; [distance] is clamped to
  /// [minDistance]..[maxDistance], and [orthoHeight] follows it as [zoom]
  /// keeps it. A drag cancels the whole travel; a [pan] cancels the target's
  /// part and a [zoom] the distance's.
  void animateTo({
    double? yaw,
    double? pitch,
    Vector3? target,
    double? distance,
    double seconds = 0.25,
  }) {
    final double wantYaw = _clampYaw(yaw ?? this.yaw);
    final double wantPitch = _clampPitch(pitch ?? this.pitch);
    final double wantDistance = (distance ?? this.distance).clamp(
      minDistance,
      maxDistance,
    );
    if (seconds <= 0.0) {
      _turnLength = 0.0;
      _movesTarget = false;
      _movesDistance = false;
      this.yaw = wantYaw;
      this.pitch = wantPitch;
      if (target != null) this.target.setFrom(target);
      _placeDistance(wantDistance);
      apply();
      return;
    }
    _fromYaw = this.yaw;
    _fromPitch = this.pitch;
    final turn = wantYaw - this.yaw;
    _turnYaw = _yawLimited ? turn : math.atan2(math.sin(turn), math.cos(turn));
    _turnPitch = wantPitch - this.pitch;
    _movesTarget = target != null;
    _fromTarget.setFrom(this.target);
    if (target != null) _moveTarget.setFrom(target - this.target);
    _movesDistance = distance != null;
    _fromDistance = this.distance;
    _moveDistance = wantDistance - this.distance;
    _turnAt = 0.0;
    _turnLength = seconds;
  }

  /// Sets [distance] to [value], keeping [orthoHeight] in step as [zoom]
  /// does.
  void _placeDistance(double value) {
    final before = distance;
    distance = value;
    orthoHeight *= before == 0.0 ? 1.0 : distance / before;
  }

  /// Radians a second the view turns round [target] by itself, about world
  /// Y; nought, the default, holds it still.
  ///
  /// **The turntable a product page idles on.** [update] advances it while
  /// no [animateTo] is playing, so a fly-to is never pulled sideways by it.
  /// Positive turns the camera the way a drag to the left does. With
  /// [minYaw] or [maxYaw] set the turn swings back at a limit rather than
  /// stopping there: the sign of this flips, and the view sweeps between
  /// the two. Nothing here stops it on a drag; the caller that hands the
  /// view a hand decides that.
  double autoRotateSpeed = 0.0;

  /// Whether [update] still has something to move: a turn playing, or
  /// [autoRotateSpeed] turning the view.
  bool get isMoving => isTurning || autoRotateSpeed != 0.0;

  /// Advances a turn by [seconds] of wall clock, or else [autoRotateSpeed].
  /// Does nothing when neither moves, so a viewport can call it every frame
  /// without asking first.
  ///
  /// A view that draws only on request steps nothing between requests, so
  /// a caller driving this from one holds it drawing
  /// (`Flutter3dEngine.keepDrawing` in `flutter3d_app`) from [animateTo]
  /// until [isMoving] is false.
  void update(double seconds) {
    if (_turnLength <= 0.0) {
      if (autoRotateSpeed != 0.0) _autoRotate(seconds);
      return;
    }
    _turnAt += seconds;
    final double t = (_turnAt / _turnLength).clamp(0.0, 1.0);
    // Smoothstep, so the view leaves and arrives at rest. A linear turn stops
    // dead at the end, and the eye reads that as the picture having been
    // yanked rather than moved.
    final double eased = t * t * (3.0 - 2.0 * t);
    yaw = _fromYaw + _turnYaw * eased;
    pitch = _clampPitch(_fromPitch + _turnPitch * eased);
    if (_movesTarget) {
      target
        ..setFrom(_fromTarget)
        ..addScaled(_moveTarget, eased);
    }
    if (_movesDistance) _placeDistance(_fromDistance + _moveDistance * eased);
    if (t >= 1.0) {
      _turnLength = 0.0;
      _movesTarget = false;
      _movesDistance = false;
    }
    apply();
  }

  /// One step of [autoRotateSpeed], swinging back at a yaw limit.
  void _autoRotate(double seconds) {
    final next = yaw + autoRotateSpeed * seconds;
    final clamped = _clampYaw(next);
    // Past a limit the sweep turns round; a limit already sat on with the
    // speed pointing out turns it round at once rather than never moving.
    if (clamped != next) autoRotateSpeed = -autoRotateSpeed;
    yaw = clamped;
    apply();
  }
}

/// A near and a far clip plane, as distances from the camera: what
/// [OrbitController.suggestedDepthRange] answers.
final class ClipDistances {
  /// The planes [near] and [far].
  const ClipDistances({required this.near, required this.far});

  /// The distance to the near clip plane, in metres.
  final double near;

  /// The distance to the far clip plane, in metres.
  final double far;

  @override
  bool operator ==(Object other) =>
      other is ClipDistances && other.near == near && other.far == far;

  @override
  int get hashCode => Object.hash(near, far);

  @override
  String toString() => 'ClipDistances($near, $far)';
}

/// Where an orbit stands: the point it turns round, how far off, and the two
/// angles — what [OrbitController.pose] answers, since 1.0.0-rc.3.
///
/// **The one value a saved view, a navigation cube and an orbit widget
/// pass between them.** A bookmark keeps one, a cube's face answers one
/// from the pose it starts at, and an orbit flies to one, whichever layer
/// holds the orbit; none of them has to hand out its controller. [target]
/// is in the scene's space, as [OrbitController.target] is.
///
/// A value: compared with `==`, and its [target] is its own copy.
final class OrbitPose {
  /// An orbit round [target] from [distance] metres, at [yaw] and [pitch]
  /// radians.
  OrbitPose({
    required Vector3 target,
    required this.distance,
    required this.yaw,
    required this.pitch,
  }) : _target = Vector3.copy(target);

  final Vector3 _target;

  /// The point orbited, in the scene's space; a copy each read.
  Vector3 get target => _target.clone();

  /// From [target] to the camera, in metres.
  final double distance;

  /// The turn about the world's vertical axis, in radians, as
  /// [OrbitController.yaw] measures it.
  final double yaw;

  /// The elevation, in radians, as [OrbitController.pitch] measures it.
  final double pitch;

  /// This pose with whatever is given in place of its own.
  OrbitPose copyWith({
    Vector3? target,
    double? distance,
    double? yaw,
    double? pitch,
  }) => OrbitPose(
    target: target ?? _target,
    distance: distance ?? this.distance,
    yaw: yaw ?? this.yaw,
    pitch: pitch ?? this.pitch,
  );

  @override
  bool operator ==(Object other) =>
      other is OrbitPose &&
      other._target == _target &&
      other.distance == distance &&
      other.yaw == yaw &&
      other.pitch == pitch;

  @override
  int get hashCode =>
      Object.hash(_target.x, _target.y, _target.z, distance, yaw, pitch);

  @override
  String toString() =>
      'OrbitPose(target: $_target, distance: $distance, yaw: $yaw, '
      'pitch: $pitch)';
}
