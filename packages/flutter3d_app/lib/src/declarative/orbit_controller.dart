part of 'scene_widgets.dart';

/// What a button beside an [OrbitCamera3D] moves it with: frame a model,
/// fly to a part, go back to the start, idle on a turntable, hold still.
///
///     final orbit = OrbitCamera3DController(autoRotate: true);
///     ...
///     OrbitCamera3D(controller: orbit, distance: 4.0),
///     ...
///     TextButton(
///       onPressed: () => orbit.frame(instance.root.subtreeBounds!),
///       child: const Text('Fit'),
///     ),
///
/// **The application's object, handed to one orbit at a time.** Made and
/// disposed by the state that holds it, as a `ScrollController` is; the
/// [OrbitCamera3D] it is given attaches to it while built and lets go when
/// it goes or is handed another. A move asked of a controller no orbit holds
/// throws a [StateError]: there is no camera for it to move.
///
/// **Every move is eased**, over a [Duration] that defaults to
/// [defaultDuration]; [Duration.zero] jumps. A hand on the view outranks a
/// move still playing, as `OrbitController.animateTo` says, and a drag stops
/// [isAutoRotating].
///
/// **Listenable**: it tells its listeners when [isAutoRotating] or [isEnabled]
/// changes, the drag that stopped the turntable included, so a play button
/// beside the view shows the state it is in.
final class OrbitCamera3DController extends ChangeNotifier {
  /// A controller turning nothing by itself and letting the hand move the
  /// view, unless said otherwise.
  OrbitCamera3DController({
    this._autoRotate = false,
    this._autoRotateSpeed = defaultAutoRotateSpeed,
    this._enabled = true,
  });

  /// How long a move takes when it is not told: four tenths of a second,
  /// long enough to see which way the model turned and short enough that
  /// nobody waits for it.
  static const Duration defaultDuration = Duration(milliseconds: 400);

  /// Radians a second the turntable turns by default: about one turn in
  /// sixteen seconds, the pace a product page idles at.
  static const double defaultAutoRotateSpeed = 0.4;

  _OrbitCamera3DState? _orbit;

  /// Whether an [OrbitCamera3D] holds this controller now.
  bool get isAttached => _orbit != null;

  /// Whether the view turns round its target by itself, at
  /// [autoRotateSpeed].
  ///
  /// **A drag stops it**, and listeners are told: the person took the view,
  /// and a turntable that went on would drag it out from under them. While
  /// the platform asks for less motion (`MediaQuery.disableAnimations`) it
  /// holds still, as decoration should, and turns again when the platform
  /// stops asking. While it turns it holds a view that draws on request
  /// drawing (`Flutter3dEngine.keepDrawing`).
  bool get isAutoRotating => _autoRotate;
  bool _autoRotate;
  set isAutoRotating(bool value) {
    if (value == _autoRotate) return;
    _autoRotate = value;
    _orbit?._controllerChanged();
    notifyListeners();
  }

  /// How fast [isAutoRotating] turns, in radians a second; positive turns the
  /// camera the way a drag to the left does. Within yaw limits the
  /// turntable sweeps between them (`OrbitController.autoRotateSpeed`).
  double get autoRotateSpeed => _autoRotateSpeed;
  double _autoRotateSpeed;
  set autoRotateSpeed(double value) {
    if (value == _autoRotateSpeed) return;
    _autoRotateSpeed = value;
    _orbit?._controllerChanged();
  }

  /// Whether a drag, a pinch or a scroll moves the view. False leaves the
  /// camera to this controller alone, for a guided tour or a view locked
  /// while a dialog is up; the moves below work either way.
  bool get isEnabled => _enabled;
  bool _enabled;
  set isEnabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    _orbit?._controllerChanged();
    notifyListeners();
  }

  /// Where round the target the camera is now, in radians about world Y.
  double get yaw => _attached('read the yaw')._orbit.yaw;

  /// How high above the target the camera is now, in radians.
  double get pitch => _attached('read the pitch')._orbit.pitch;

  /// How far from the target the camera is now, in metres.
  double get distance => _attached('read the distance')._orbit.distance;

  /// The point orbited now, a place in the world.
  WorldPosition get target {
    final orbit = _attached('read the target');
    return orbit._scope!.host.scene.toWorld(orbit._orbit.target);
  }

  /// Whether a move asked of this controller is still playing.
  bool get isMoving => _orbit?._orbit.isTurning ?? false;

  /// Where the orbit stands now, as a value: its target in the scene's
  /// space, its distance and its two angles — since 1.0.0-rc.3.
  ///
  /// **What a saved view or a navigation cube reads**, without the
  /// controller underneath handed out: `ViewBookmark.capture(pose:
  /// controller.pose)` saves this view, `NavCubeView.poseFrom(controller
  /// .pose)` turns it to a face, and [flyToPose] flies back. The target is
  /// scene-relative, as `OrbitController.target` is; [target] answers the
  /// same point as a place in the world.
  OrbitPose get pose => _attached('read the pose')._orbit.pose;

  /// Flies the camera to [pose] — its target, distance and angles on one
  /// ease, as [flyTo] does — within the orbit's limits; since 1.0.0-rc.3.
  ///
  /// [pose] is in the scene's space, as [pose] answers it and as a
  /// bookmark keeps it: `controller.flyToPose(bookmark.pose)` puts a saved
  /// view back on an [OrbitCamera3D] or a product viewer's camera. A move
  /// eased over [duration] keeps a view that draws on request drawing until
  /// it lands; [Duration.zero] jumps.
  void flyToPose(OrbitPose pose, {Duration duration = defaultDuration}) =>
      _attached('fly to a pose').flyToPose(pose, duration);

  /// Turns and moves the camera so [bounds] fills the view, keeping the
  /// direction it looks from, within the orbit's limits.
  ///
  /// [bounds] is in the scene's own space, as `SceneNode.subtreeBounds`
  /// answers it: `controller.frame(instance.root.subtreeBounds!)` frames a
  /// loaded model. Framed by the bounding sphere, so the framing holds at
  /// any angle the person turns to after; [margin] is how much room is left
  /// round it, a factor. A model smaller than the orbit's `minDistance`
  /// lets the camera closer, as `OrbitController.frameBounds` does, so a
  /// millimetre part is never a speck.
  void frame(
    Aabb3 bounds, {
    double margin = 1.25,
    Duration duration = defaultDuration,
  }) => _attached('frame').frame(bounds, margin: margin, duration: duration);

  /// Flies the camera to look at [target], a place in the world, from
  /// [distance] metres at [yaw] and [pitch]; whatever is null stays as it
  /// is. All of it moves on one ease, so the view leaves and arrives as one
  /// movement; the distance and the angles land within the orbit's limits.
  ///
  /// [target] is a [WorldPosition], as the [target] getter answers, so
  /// `flyTo(target: controller.target)` holds the point and a place far
  /// from the scene's origin keeps its precision.
  void flyTo({
    WorldPosition? target,
    double? distance,
    double? yaw,
    double? pitch,
    Duration duration = defaultDuration,
  }) => _attached('fly').flyTo(
    target: target,
    distance: distance,
    yaw: yaw,
    pitch: pitch,
    duration: duration,
  );

  /// Flies the camera back to where its [OrbitCamera3D] says it starts: its
  /// target, distance, yaw and pitch as the widget has them now.
  void reset({Duration duration = defaultDuration}) =>
      _attached('reset').reset(duration);

  /// Slides the target across the view by [delta] logical pixels, as a
  /// two-finger drag does on an orbit that [OrbitCamera3D.pans].
  void pan(Offset delta) => _attached('pan').panBy(delta);

  _OrbitCamera3DState _attached(String what) =>
      _orbit ??
      (throw StateError(
        'OrbitCamera3DController cannot $what: no OrbitCamera3D holds it',
      ));

  void _attach(_OrbitCamera3DState orbit) {
    assert(
      _orbit == null || identical(_orbit, orbit),
      'one OrbitCamera3DController is held by one OrbitCamera3D at a time',
    );
    _orbit = orbit;
  }

  void _detach(_OrbitCamera3DState orbit) {
    if (identical(_orbit, orbit)) _orbit = null;
  }

  /// A drag took the view: the turntable stops, and listeners hear it.
  void _grabbed() => isAutoRotating = false;
}
