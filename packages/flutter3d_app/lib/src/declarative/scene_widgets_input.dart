// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

part of 'scene_widgets.dart';

/// A camera that orbits a point, turned by a drag and moved in by a pinch
/// or a scroll — the camera a model viewer, a product page or a lab bench
/// wants, in one widget.
///
///     Scene3D(children: <Widget>[
///       const OrbitCamera3D(distance: 4.0),
///       const Light3D.sun(),
///       Model3D(source: 'assets_src/robot.glb'),
///     ])
///
/// **A camera like [Camera3D]**: the camera built last is the one drawn
/// through, and gestures turn the [OrbitCamera3D] built last. [distance],
/// [yaw] and [pitch] are where it starts; the person moves it from there, and
/// a rebuild with other numbers does not put it back. [target] is applied on
/// every build where it changed, so a game may follow something with it.
///
/// **Turned by one finger or the mouse**: a horizontal drag swings round the
/// target, a vertical one tilts, short of the poles. **Moved in and out** by
/// a pinch or a scroll wheel, between [minDistance] and [maxDistance]. A
/// fling keeps turning and slows by [damping] per second; null stops dead
/// on release. Through `OrbitController` underneath.
///
/// **It keeps a view that draws on request drawing while it moves**
/// ([holdsFrames]): from the moment a drag or a pinch starts until the
/// fingers lift, and on through a fling until it slows below a pixel a
/// second, the view draws and steps every refresh; a scroll of the wheel
/// asks for one frame. Under `FrameDemand.continuous` this changes nothing.
///
/// **Moved by the application through [controller]**: framed on a model,
/// flown to a part, sent back to the start, turned on a turntable, held
/// still against the hand ([OrbitCamera3DController]). The angles it may
/// turn to are [minPitch], [maxPitch], [minYaw] and [maxYaw], applied on
/// every build to the hand and the controller alike; with [pans] a
/// two-finger drag slides the target across the view.
///
/// Only a [Scene3D] hands it gestures; under `SceneWidgets.mount` it is a
/// camera at its starting place.
final class OrbitCamera3D extends Spatial3D {
  /// An orbit five metres from the origin, a little above level, with the
  /// default limits, speeds and damping, unless said otherwise.
  const OrbitCamera3D({
    super.key,
    this.target,
    this.distance = 5.0,
    this.yaw = 0.0,
    this.pitch = 0.35,
    this.minDistance = 0.5,
    this.maxDistance = 100.0,
    this.turnSpeed = 0.008,
    this.zoomSpeed = 0.002,
    this.damping = 6.0,
    this.projection = const PerspectiveProjection(),
    this.holdsFrames = true,
    this.controller,
    this.minPitch,
    this.maxPitch,
    this.minYaw,
    this.maxYaw,
    this.pans = false,
    super.children,
  });

  /// What the application moves the camera with, besides the hand; null
  /// leaves it to the hand alone. Attached while this widget is built with
  /// it, and let go when the widget goes or is given another.
  final OrbitCamera3DController? controller;

  /// The lowest the camera tilts, in radians; null is just short of
  /// straight up from below. Nought or a little above keeps the underside
  /// of a car, or the inside of a floor, out of view.
  final double? minPitch;

  /// The highest the camera tilts, in radians; null is just short of
  /// straight down from above.
  final double? maxPitch;

  /// The least yaw the camera turns to, in radians; null for no limit.
  /// With either yaw limit set the turn no longer wraps round.
  final double? minYaw;

  /// The greatest yaw the camera turns to, in radians; null for no limit.
  final double? maxYaw;

  /// Whether a drag of two fingers slides the target across the view as
  /// well as the pinch moving the camera in. False by default: a product
  /// viewer whose model must stay in the middle wants the pinch alone.
  final bool pans;

  /// The point orbited, a place in the world; the world's origin if null.
  final Vector3? target;

  /// How far from [target] the camera starts, in metres.
  final double distance;

  /// Where round [target] the camera starts, in radians about world Y:
  /// nought looks down −Z from +Z.
  final double yaw;

  /// How high above [target] the camera starts, in radians: nought is level.
  final double pitch;

  /// The closest a pinch or a scroll brings the camera, in metres.
  final double minDistance;

  /// The farthest it takes it, in metres.
  final double maxDistance;

  /// Radians turned per logical pixel dragged.
  final double turnSpeed;

  /// How much a scroll of one logical pixel moves in or out, as a fraction
  /// of the distance: the default moves a wheel's click (about 100 px) a
  /// fifth of the way.
  final double zoomSpeed;

  /// How fast a fling slows, per second: its speed falls by `e^−damping`
  /// each second. Null stops the camera when the finger lifts.
  final double? damping;

  /// How the view is projected onto the frame: perspective or orthographic.
  final Projection projection;

  /// Whether the orbit holds a view that draws on request
  /// (`FrameDemand.onRequest`) drawing and stepping every refresh while a
  /// finger drags or pinches it and while a fling spins
  /// (`Flutter3dEngine.keepDrawing`). True by default, for a model viewer
  /// that sleeps between touches.
  ///
  /// **False is for an application that holds the view itself**, or wants
  /// no stepping at all: each turn, pinch and scroll then only asks for a
  /// frame (`Flutter3dEngine.requestFrame`), so the camera follows the
  /// finger but a fling does not spin on under `onRequest`.
  final bool holdsFrames;

  @override
  State<OrbitCamera3D> createState() => _OrbitCamera3DState();
}

/// What a [Scene3D] drives with its gestures.
abstract interface class _Orbit {
  /// Whether the hand moves it now: false while its controller says so.
  bool get takesHand;

  /// Whether a drag of two fingers slides its target ([OrbitCamera3D.pans]).
  bool get pans;

  /// A drag or a pinch began on it.
  void grab();

  /// The drag or pinch [grab] began ended, after any [fling].
  void letGo();

  /// A drag of [delta] logical pixels.
  void turn(Offset delta);

  /// Distance times [factor]: below one is closer.
  void zoom(double factor);

  /// A scroll of [pixels] logical pixels, positive away from the person.
  void scroll(double pixels);

  /// The finger lifted moving at [velocity] logical pixels a second.
  void fling(Offset velocity);

  /// A two-finger drag of [delta] logical pixels, sliding the target.
  void panBy(Offset delta);
}

class _OrbitCamera3DState extends _SpatialState<OrbitCamera3D, CameraNode>
    implements _Orbit, _Animated {
  late OrbitController _orbit;
  Vector3? _target;

  /// What a fling still turns by, in logical pixels a second.
  Offset _spin = Offset.zero;

  /// The floor a framing of something small lowered [_orbit]'s
  /// `minDistance` to, kept across builds so the widget's own floor does
  /// not push the camera back out; null until a framing needs one.
  double? _framedFloor;

  @override
  CameraNode createNode(_Scene3DScope scope) {
    final camera = CameraNode(projection: widget.projection);
    _target = widget.target?.clone();
    final scene = scope.host.scene;
    _orbit = OrbitController(
      camera,
      target: scene.toScene(_world(widget.target)),
      distance: widget.distance,
      yaw: widget.yaw,
      pitch: widget.pitch,
      minDistance: widget.minDistance,
      maxDistance: widget.maxDistance,
    )..rotateSensitivity = widget.turnSpeed;
    final host = scope.host;
    host.cameras.add(camera);
    host.animated.add(this);
    host.orbits.add(this);
    if (host.orbits.length == 1) host.gesturesChanged();
    // The point orbited is in the scene's space, which a shift moves under
    // it: it moves by the shift, as the camera node does, so a fling
    // between builds turns round the same place in the world.
    _shifts = scene.onOriginShift((OriginShifted shift) {
      _orbit.target.add(
        Vector3(
          shift.from.x - shift.to.x,
          shift.from.y - shift.to.y,
          shift.from.z - shift.to.z,
        ),
      );
    });
    return camera;
  }

  Registration? _shifts;

  static WorldPosition _world(Vector3? target) => switch (target) {
    final t? => WorldPosition(t.x, t.y, t.z),
    null => WorldPosition.origin,
  };

  /// The controller this orbit holds now.
  OrbitCamera3DController? _controller;

  @override
  void apply(CameraNode node, _Scene3DScope scope) {
    node.projection = widget.projection;
    final floor = switch (_framedFloor) {
      final framed? => math.min(framed, widget.minDistance),
      null => widget.minDistance,
    };
    _orbit
      ..minDistance = floor
      ..maxDistance = widget.maxDistance
      ..minPitch = widget.minPitch ?? -_poles
      ..maxPitch = widget.maxPitch ?? _poles
      ..minYaw = widget.minYaw
      ..maxYaw = widget.maxYaw
      ..rotateSensitivity = widget.turnSpeed;
    // A target is a value: the same point in a new `Vector3` is no change,
    // and a turn of the person's is not undone by a rebuild.
    final target = widget.target;
    final same = target == null ? _target == null : target == _target;
    if (!same) {
      _target = target?.clone();
      scope.host.scene.toScene(_world(target), _orbit.target);
    }
    _orbit
      ..distance = _orbit.distance.clamp(floor, widget.maxDistance)
      ..pitch = _orbit.pitch.clamp(_orbit.minPitch, _orbit.maxPitch)
      ..yaw = _orbit.yaw.clamp(
        widget.minYaw ?? double.negativeInfinity,
        widget.maxYaw ?? double.infinity,
      );
    _orbit.apply();
    if (!identical(_controller, widget.controller)) {
      _controller?._detach(this);
      _controller = widget.controller?.._attach(this);
    }
    // A fling with no damping left would never stop, and a hold the widget
    // no longer wants is let go.
    if (widget.damping == null) _spin = Offset.zero;
    _syncTurntable();
  }

  /// `OrbitController`'s own pitch limit, just short of the poles.
  static const double _poles = math.pi / 2 - 0.01;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduce motion turned on or off: the turntable holds or turns again.
    if (_node != null) _syncTurntable();
  }

  /// The controller's turntable handed to the orbit, held still while the
  /// platform asks for less motion; then the frames held to match.
  void _syncTurntable() {
    final controller = _controller;
    final turning =
        mounted &&
        controller != null &&
        controller.isAutoRotating &&
        !_reduceMotion(context);
    // The orbit flips the sign at a yaw limit: kept, so a sweep under way
    // is not sent back the other way by a rebuild.
    final speed = controller?.autoRotateSpeed ?? 0.0;
    _orbit.autoRotateSpeed = !turning
        ? 0.0
        : _orbit.autoRotateSpeed < 0.0
        ? -speed
        : speed;
    _followMotion();
  }

  /// Told by the controller that its turntable or its hold changed.
  void _controllerChanged() {
    if (!mounted) return;
    _syncTurntable();
    _moved();
  }

  /// Whether a drag or a pinch is on the orbit now.
  bool _grabbed = false;

  /// The orbit's hold on the view while it is grabbed or spinning.
  final _FrameHold _hold = _FrameHold();

  /// Holds the view while the orbit moves by the person's hand, by its own
  /// fling, by a move asked of the controller or on the turntable, when
  /// [OrbitCamera3D.holdsFrames] says so; lets go otherwise.
  void _followMotion() => _hold.follow(
    _scope?.host.engine,
    moving:
        mounted &&
        widget.holdsFrames &&
        (_grabbed || _spin != Offset.zero || _orbit.isMoving),
  );

  /// The camera moved once: a frame shows it, under a view that draws on
  /// request and is not held already.
  void _moved() => _scope?.host.engine?.requestFrame();

  @override
  bool get takesHand => _controller?.isEnabled ?? true;

  @override
  bool get pans => widget.pans;

  @override
  void grab() {
    _grabbed = true;
    // The person took the view: the turntable stops, and says so.
    _controller?._grabbed();
    _followMotion();
  }

  @override
  void letGo() {
    _grabbed = false;
    _followMotion();
  }

  @override
  void turn(Offset delta) {
    _spin = Offset.zero;
    _orbit.rotate(delta.dx, delta.dy);
    _moved();
  }

  @override
  void zoom(double factor) {
    _orbit.zoom(factor);
    _moved();
  }

  @override
  void scroll(double pixels) {
    _orbit.zoom(math.exp(pixels * widget.zoomSpeed));
    _moved();
  }

  @override
  void fling(Offset velocity) {
    if (widget.damping != null) _spin = velocity;
  }

  @override
  void panBy(Offset delta) {
    _orbit.pan(
      delta.dx,
      delta.dy,
      viewportHeight: _scope?.host.viewSize?.height ?? 600.0,
    );
    _moved();
  }

  /// [OrbitCamera3DController.frame]: the bounding sphere of [bounds]
  /// filling the view from where the camera looks now.
  void frame(
    Aabb3 bounds, {
    required double margin,
    required Duration duration,
  }) {
    final center = (bounds.min + bounds.max)..scale(0.5);
    final radius = math.max(
      ((bounds.max - bounds.min)..scale(0.5)).length,
      1e-4,
    );
    final fieldOfView = switch (widget.projection) {
      final PerspectiveProjection p => p.fieldOfView,
      _ => _orbit.framingFieldOfView,
    };
    // A model smaller than the floor would come out a speck: the floor
    // drops to a tenth of it, as `OrbitController.frameBounds` drops it.
    final floor = math.min(_orbit.minDistance, radius * 0.1);
    _framedFloor = floor;
    _orbit.minDistance = floor;
    _travel(
      target: center,
      distance: radius / math.sin(fieldOfView * 0.5) * margin,
      duration: duration,
    );
  }

  /// [OrbitCamera3DController.flyTo], [target] a place in the world.
  void flyTo({
    required WorldPosition? target,
    required double? distance,
    required double? yaw,
    required double? pitch,
    required Duration duration,
  }) => _travel(
    target: target == null ? null : _scope!.host.scene.toScene(target),
    distance: distance,
    yaw: yaw,
    pitch: pitch,
    duration: duration,
  );

  /// [OrbitCamera3DController.flyToPose], [pose] in the scene's space.
  void flyToPose(OrbitPose pose, Duration duration) => _travel(
    target: pose.target,
    distance: pose.distance,
    yaw: pose.yaw,
    pitch: pose.pitch,
    duration: duration,
  );

  /// [OrbitCamera3DController.reset]: back to the widget's own start.
  void reset(Duration duration) => _travel(
    target: _inScene(widget.target ?? Vector3.zero()),
    distance: widget.distance,
    yaw: widget.yaw,
    pitch: widget.pitch,
    duration: duration,
  );

  /// One eased move, [target] in the scene's space, held drawn until it
  /// lands.
  void _travel({
    Vector3? target,
    double? distance,
    double? yaw,
    double? pitch,
    required Duration duration,
  }) {
    _spin = Offset.zero;
    _orbit.animateTo(
      target: target,
      distance: distance,
      yaw: yaw,
      pitch: pitch,
      seconds: duration.inMicroseconds / Duration.microsecondsPerSecond,
    );
    _followMotion();
    _moved();
  }

  @override
  void advance(double seconds) {
    if (_orbit.isMoving) _orbit.update(seconds);
    final damping = widget.damping;
    if (damping != null && _spin != Offset.zero) {
      _orbit.rotate(_spin.dx * seconds, _spin.dy * seconds);
      _spin *= math.exp(-damping * seconds);
      // Below a pixel a second the turn is no longer seen.
      if (_spin.distanceSquared < 1.0) _spin = Offset.zero;
    }
    _followMotion();
  }

  @override
  void dispose() {
    _hold.release();
    _shifts?.cancel();
    _controller?._detach(this);
    final host = _scope?.host;
    if (host != null) {
      host.cameras.remove(_node);
      host.animated.remove(this);
      host.orbits.remove(this);
      if (host.orbits.isEmpty) host.gesturesChanged();
    }
    super.dispose();
  }
}

/// A tap that landed on something in a [Scene3D]: what the ray through the
/// finger hit, and the pointer that tapped — what [Mesh3D.onTap] and
/// [Model3D.onTap] are handed.
///
/// **One object, so a minor can say more.** A minor adds what a tap carries
/// here (pressure, buttons, the device kind); hover and drag arrive through
/// callbacks of their own and never reach `onTap`.
///
/// **Yours to keep.** [hit] is a [HitResult] of its own, not a scratch the
/// next tap rewrites, and nothing here changes after the handler returns.
final class Tap3D {
  /// A tap that hit [hit] at [localPosition]; the primary button unless
  /// [buttons] says otherwise.
  const Tap3D({
    required this.hit,
    required this.localPosition,
    required this.kind,
    this.buttons = kPrimaryButton,
  });

  /// What the ray through the finger hit first: the mesh, the point and
  /// normal in the world, the distance.
  final HitResult hit;

  /// Where the tap was, in the scene widget's own logical pixels from its
  /// top-left corner.
  final Offset localPosition;

  /// What tapped: a finger, a mouse, a stylus.
  final PointerDeviceKind kind;

  /// The buttons held, as Flutter's pointer events give them
  /// ([kPrimaryButton] for a finger or a left click).
  final int buttons;

  @override
  String toString() => 'Tap3D($hit at $localPosition, $kind)';
}

/// A mouse or a stylus hovering over something in a [Scene3D] — what
/// [Mesh3D.onHover] and [Model3D.onHover] are handed.
///
/// **Enter, move, exit, per widget.** The pointer coming onto a widget's
/// surface is [Hover3DPhase.enter], each move over it after that
/// [Hover3DPhase.move], and leaving it — for another widget, for empty
/// space, or off the scene — [Hover3DPhase.exit]. A model is one widget:
/// moving from one of its parts to another is a move, with the new part in
/// [hit]. The nearest surface under the pointer answers, as a tap's does, so
/// a mesh in front that does not listen hides one behind that does.
///
/// **Never a tap.** Hover reaches `onHover` alone, as rc.2's [Tap3D] says;
/// a click is still `onTap`.
final class Hover3D {
  /// A hover in [phase] over [hit], at [localPosition], by [kind].
  const Hover3D({
    required this.phase,
    required this.hit,
    required this.localPosition,
    required this.kind,
  });

  /// Which moment of the hover this is.
  final Hover3DPhase phase;

  /// What the ray through the pointer hit: on an exit, the last hit the
  /// widget was handed, so the part it left is named.
  final HitResult hit;

  /// Where the pointer is, in the scene widget's own logical pixels.
  final Offset localPosition;

  /// What hovers: a mouse, a stylus, a trackpad.
  final PointerDeviceKind kind;

  @override
  String toString() => 'Hover3D(${phase.name}, $hit at $localPosition)';
}

/// Which moment of a [Hover3D]: an open set of values, so a minor may add
/// one without breaking a `switch` written against these.
final class Hover3DPhase {
  const Hover3DPhase._(this.name);

  /// The pointer came onto the widget's surface.
  static const Hover3DPhase enter = Hover3DPhase._('enter');

  /// The pointer moved over the widget's surface.
  static const Hover3DPhase move = Hover3DPhase._('move');

  /// The pointer left the widget's surface.
  static const Hover3DPhase exit = Hover3DPhase._('exit');

  /// Every phase there is now.
  static const List<Hover3DPhase> values = <Hover3DPhase>[enter, move, exit];

  /// The phase [values] spell [name], or null for a name none has.
  static Hover3DPhase? byName(String name) {
    for (final phase in values) {
      if (phase.name == name) return phase;
    }
    return null;
  }

  /// The phase's name, as [values] spell it.
  final String name;

  @override
  String toString() => 'Hover3DPhase.$name';
}

/// What a [Scene3D] does with its gestures beyond the defaults — today,
/// letting something in the scene take a drag before the orbit does.
///
/// **The default changes nothing**: every drag turns the [OrbitCamera3D]
/// built last, as before.
final class Scene3DGestures {
  /// The defaults, with [claimDrag] when given.
  const Scene3DGestures({this.claimDrag});

  /// Asked as a drag or a pinch starts over something in the scene, with
  /// what the ray through its first point hit, as a [Tap3D]; answers the
  /// [Drag3D] that takes the drag, or null to leave it to the orbit.
  ///
  /// **A part dragged rather than the view turned**: a slider on a model, a
  /// piece moved on a board, a door swung open. Not asked over empty space.
  final Drag3D? Function(Tap3D start)? claimDrag;
}

/// A drag something in the scene took ([Scene3DGestures.claimDrag]): told
/// each move and once at the end, and the orbit is not.
final class Drag3D {
  /// A drag told nothing unless given [onUpdate] or [onEnd].
  const Drag3D({this.onUpdate, this.onEnd});

  /// Told each time the pointer moves while the drag lasts.
  final void Function(Drag3DUpdate update)? onUpdate;

  /// Told once when the drag ends, the finger lifted or the gesture lost;
  /// the [Drag3DEnd] says which, and how fast the finger was moving.
  final void Function(Drag3DEnd end)? onEnd;
}

/// How a [Drag3D] ended: where, how fast, and whether it was let go or lost.
///
/// A final class, so what a later minor learns about the end arrives as a
/// member and no `onEnd` written today breaks.
final class Drag3DEnd {
  /// An end at [localPosition], the pointer moving at [velocity], lost
  /// rather than let go when [canceled].
  const Drag3DEnd({
    required this.localPosition,
    required this.velocity,
    required this.canceled,
  });

  /// Where the pointer was last, in the scene widget's own logical pixels.
  final Offset localPosition;

  /// How fast it was moving as it lifted, in logical pixels a second: what
  /// a slider flings or a door swings on by. Zero when [canceled].
  final Offset velocity;

  /// Whether the gesture was lost rather than finished: the pointer
  /// cancelled by the platform, or the scene gone while the drag lasted. A
  /// drag that snaps or flings on release does neither when it is.
  final bool canceled;

  @override
  String toString() =>
      'Drag3DEnd($localPosition, at $velocity${canceled ? ', canceled' : ''})';
}

/// One move of a [Drag3D].
final class Drag3DUpdate {
  /// A move of [delta] to [localPosition].
  const Drag3DUpdate({required this.localPosition, required this.delta});

  /// Where the pointer is now, in the scene widget's own logical pixels.
  final Offset localPosition;

  /// How far it moved since the last update, in logical pixels.
  final Offset delta;

  @override
  String toString() => 'Drag3DUpdate($localPosition, by $delta)';
}

/// Who answers a pointer on a mesh: [owner] is the widget's state, so the
/// parts of one model are one hover, and [call] the handler.
typedef _Answer<T> = ({Object owner, void Function(T event) call});

/// Has [nodes] answer through [answers] with [handler] on behalf of
/// [owner], or no longer answer when it is null, telling [host] when the
/// first starts listening or the last stops.
void _answer<T>(
  _SceneHost host,
  Map<MeshNode, _Answer<T>> answers,
  Object owner,
  Iterable<MeshNode> nodes,
  void Function(T event)? handler,
) {
  final before = answers.isEmpty;
  for (final node in nodes) {
    if (handler == null) {
      answers.remove(node);
    } else {
      answers[node] = (owner: owner, call: handler);
    }
  }
  if (before != answers.isEmpty) host.gesturesChanged();
}

/// Has [nodes] answer a tap, a hover and a long press with [onTap],
/// [onHover] and [onLongPress] on behalf of [owner]; a null handler stops
/// that kind answering.
void _answerPointer(
  _SceneHost host,
  Object owner,
  Iterable<MeshNode> nodes, {
  void Function(Tap3D tap)? onTap,
  void Function(Hover3D hover)? onHover,
  void Function(Tap3D press)? onLongPress,
}) {
  _answer<Tap3D>(host, host.tappable, owner, nodes, onTap);
  _answer<Hover3D>(host, host.hoverable, owner, nodes, onHover);
  _answer<Tap3D>(host, host.longPressable, owner, nodes, onLongPress);
}

/// The gestures of a [Scene3D]: a tap, a long press and a hover cast into
/// the scene, and drags, pinches and scrolls handed to the last
/// [OrbitCamera3D] unless [Scene3DGestures.claimDrag] takes them. Built
/// around the view in every build, with no recognizer while nothing
/// answers, so the view underneath is never made again.
mixin _SceneGestures on State<Scene3D> implements _SceneHost {
  @override
  final Map<MeshNode, _Answer<Tap3D>> tappable = <MeshNode, _Answer<Tap3D>>{};

  @override
  final Map<MeshNode, _Answer<Hover3D>> hoverable =
      <MeshNode, _Answer<Hover3D>>{};

  @override
  final Map<MeshNode, _Answer<Tap3D>> longPressable =
      <MeshNode, _Answer<Tap3D>>{};

  @override
  final List<_Orbit> orbits = <_Orbit>[];

  bool _listensForTaps = false;
  bool _listensForHover = false;
  bool _listensForLongPress = false;
  bool _listensForDrags = false;
  bool _gesturesScheduled = false;
  double _lastScale = 1.0;
  int _pointers = 0;

  /// What last pressed on the scene, for a long press, whose details do
  /// not say.
  PointerDeviceKind _downKind = PointerDeviceKind.touch;

  /// The orbit a drag or a pinch began on, let go when it ends.
  _Orbit? _grabbed;

  /// The drag something in the scene claimed, while it lasts.
  Drag3D? _claimed;

  /// Where the claimed drag's pointer was last.
  Offset _claimedAt = Offset.zero;

  /// Whether the platform cancelled a pointer of the claimed drag: its end
  /// is then a loss, though the recognizer reports it as an end.
  bool _claimedCanceled = false;

  /// Tells the claimed drag it ended, and lets go of it.
  void _endClaimed({required Offset velocity, required bool canceled}) {
    final claimed = _claimed;
    if (claimed == null) return;
    _claimed = null;
    _claimedCanceled = false;
    claimed.onEnd?.call(
      Drag3DEnd(
        localPosition: _claimedAt,
        velocity: canceled ? Offset.zero : velocity,
        canceled: canceled,
      ),
    );
  }

  @override
  void dispose() {
    _endClaimed(velocity: Offset.zero, canceled: true);
    super.dispose();
  }

  /// Who the pointer hovers over now, and the last hit it was handed.
  _Answer<Hover3D>? _hovered;
  HitResult? _hoveredHit;

  CameraNode get _drawnThrough;

  /// The orbit the hand moves now: the last one built, unless its
  /// controller holds it still.
  _Orbit? get _handOrbit => switch (orbits.lastOrNull) {
    final orbit? when orbit.takesHand => orbit,
    _ => null,
  };

  @override
  void gesturesChanged() {
    if (_gesturesScheduled) return;
    _gesturesScheduled = true;
    // Told while the children build, which is inside this widget's build:
    // the recognizers change on the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _gesturesScheduled = false;
      if (!mounted) return;
      final taps = tappable.isNotEmpty;
      final hover = hoverable.isNotEmpty;
      final presses = longPressable.isNotEmpty;
      final drags = orbits.isNotEmpty;
      if (taps == _listensForTaps &&
          hover == _listensForHover &&
          presses == _listensForLongPress &&
          drags == _listensForDrags) {
        return;
      }
      setState(() {
        _listensForTaps = taps;
        _listensForHover = hover;
        _listensForLongPress = presses;
        _listensForDrags = drags;
      });
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// The nearest surface under [at], through the camera drawn through.
  ///
  /// The frame's section cuts are honoured: a tap on the half a clip plane
  /// or box takes away reaches what the cut opened, as the picture shows.
  HitResult? _cast(Offset at) {
    final size = viewSize;
    if (size == null || size.isEmpty) return null;
    final view = widget.view;
    return (Raycaster()
          ..setFromScreen(
            _drawnThrough,
            at.dx,
            at.dy,
            width: size.width,
            height: size.height,
          )
          ..clipping = (view.camera.settings ?? view.settings).clipping)
        .intersectScene(scene);
  }

  /// [at] cast and handed to whoever [answers] names for the mesh hit, as
  /// a [Tap3D]. The nearest surface answers, or nothing does: a mesh that
  /// does not listen still stands in front of one that does.
  void _point(
    Map<MeshNode, _Answer<Tap3D>> answers,
    Offset at,
    PointerDeviceKind kind,
  ) {
    final hit = _cast(at);
    final node = hit?.node;
    if (hit == null || node == null) return;
    answers[node]?.call(Tap3D(hit: hit, localPosition: at, kind: kind));
  }

  void _hover(PointerHoverEvent event) {
    final hit = _cast(event.localPosition);
    final now = switch (hit?.node) {
      final node? => hoverable[node],
      null => null,
    };
    void tell(_Answer<Hover3D> to, Hover3DPhase phase, HitResult at) => to.call(
      Hover3D(
        phase: phase,
        hit: at,
        localPosition: event.localPosition,
        kind: event.kind,
      ),
    );
    final was = _hovered;
    if (was != null && identical(was.owner, now?.owner)) {
      tell(now!, Hover3DPhase.move, hit!);
    } else {
      if (was != null && _stillAnswers(was)) {
        tell(was, Hover3DPhase.exit, _hoveredHit!);
      }
      if (now != null) tell(now, Hover3DPhase.enter, hit!);
    }
    _hovered = now;
    _hoveredHit = now == null ? null : hit;
  }

  void _hoverLeft(PointerExitEvent event) {
    final was = _hovered;
    _hovered = null;
    if (was == null || !_stillAnswers(was)) return;
    was.call(
      Hover3D(
        phase: Hover3DPhase.exit,
        hit: _hoveredHit!,
        localPosition: event.localPosition,
        kind: event.kind,
      ),
    );
    _hoveredHit = null;
  }

  /// Whether [answer]'s widget still listens: one gone, or no longer
  /// hovering, is not told it was left.
  bool _stillAnswers(_Answer<Hover3D> answer) =>
      hoverable.values.any((it) => identical(it.owner, answer.owner));

  void _scaleStart(ScaleStartDetails details) {
    _lastScale = 1.0;
    _pointers = details.pointerCount;
    _grabbed?.letGo();
    _grabbed = null;
    // A claimed drag still held never heard its end: it was lost.
    _endClaimed(velocity: Offset.zero, canceled: true);
    _claimedAt = details.localFocalPoint;
    if (widget.gestures.claimDrag case final claim?) {
      final hit = _cast(details.localFocalPoint);
      if (hit != null && hit.node != null) {
        _claimed = claim(
          Tap3D(
            hit: hit,
            localPosition: details.localFocalPoint,
            kind: details.kind ?? PointerDeviceKind.touch,
          ),
        );
        if (_claimed != null) return;
      }
    }
    _grabbed = _handOrbit?..grab();
  }

  void _scaleUpdate(ScaleUpdateDetails details) {
    if (_claimed case final claimed?) {
      _claimedAt = details.localFocalPoint;
      claimed.onUpdate?.call(
        Drag3DUpdate(
          localPosition: details.localFocalPoint,
          delta: details.focalPointDelta,
        ),
      );
      return;
    }
    final orbit = _handOrbit;
    if (orbit == null) return;
    _pointers = details.pointerCount;
    if (details.pointerCount < 2) {
      orbit.turn(details.focalPointDelta);
      return;
    }
    if (details.scale > 0.0) {
      // Fingers apart is closer: the distance shrinks by what the span grew
      // since the last update.
      orbit.zoom(_lastScale / details.scale);
      _lastScale = details.scale;
    }
    if (orbit.pans) orbit.panBy(details.focalPointDelta);
  }

  void _scaleEnd(ScaleEndDetails details) {
    if (_claimed != null) {
      _endClaimed(
        velocity: details.velocity.pixelsPerSecond,
        canceled: _claimedCanceled,
      );
      return;
    }
    final orbit = _handOrbit;
    if (orbit != null && _pointers < 2) {
      orbit.fling(details.velocity.pixelsPerSecond);
    }
    _grabbed?.letGo();
    _grabbed = null;
  }

  Widget _withGestures(Widget view) {
    final drags = _listensForDrags || widget.gestures.claimDrag != null;
    return Listener(
      onPointerDown: (PointerDownEvent event) => _downKind = event.kind,
      // Heard before the recognizer, which reports a cancelled pointer as
      // an end like any other.
      onPointerCancel: (PointerCancelEvent _) {
        if (_claimed != null) _claimedCanceled = true;
      },
      onPointerSignal: (PointerSignalEvent event) {
        if (event is PointerScrollEvent) {
          _handOrbit?.scroll(event.scrollDelta.dy);
        }
      },
      // Opaque, as the default is: a region that is not answers false from
      // its hit test, and the listener above it would hear no scroll.
      child: MouseRegion(
        onHover: _listensForHover ? _hover : null,
        onExit: _listensForHover ? _hoverLeft : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: _listensForTaps
              ? (TapUpDetails details) =>
                    _point(tappable, details.localPosition, details.kind)
              : null,
          onLongPressStart: _listensForLongPress
              ? (LongPressStartDetails details) =>
                    _point(longPressable, details.localPosition, _downKind)
              : null,
          onScaleStart: drags ? _scaleStart : null,
          onScaleUpdate: drags ? _scaleUpdate : null,
          onScaleEnd: drags ? _scaleEnd : null,
          child: view,
        ),
      ),
    );
  }
}
