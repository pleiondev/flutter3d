/// WebXR as an [XrSession]: the browser's frames, poses, input, hit tests,
/// anchors and planes in the engine's words, and the engine's picture
/// copied into the browser's layer.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart' show EnvironmentDepth;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show RigidPose, UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show XrControl, XrControlReading, XrPlane, XrPoseSources;
import 'package:flutter3d_webgl/flutter3d_webgl.dart' show WebGlXrCanvas;
import 'package:flutter3d_webgpu/flutter3d_webgpu_web.dart' show WebGpuXrCanvas;
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;
import 'package:web/web.dart' as web;

import 'web_xr_words.dart';
import 'xr_anchor.dart';
import 'xr_hit_test.dart';
import 'xr_session.dart';
import 'xr_swapchain.dart';

// The browser's objects, as far as this session reads them. Written here
// rather than taken from `package:web`, which has WebXR's core and hands
// but not its hit tests, anchors or planes, and so that a test's stand-in
// is any object with these names.

extension type _System._(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> isSessionSupported(String mode);
  external JSPromise<_Session> requestSession(String mode, JSObject init);
}

extension type _Session._(JSObject _) implements JSObject {
  external JSPromise<JSObject> requestReferenceSpace(String type);
  external int requestAnimationFrame(JSFunction callback);
  external void updateRenderState(JSObject state);
  external JSPromise<JSAny?> end();
  external JSObject get inputSources;
  external JSArray<JSString>? get enabledFeatures;
  external String? get visibilityState;
  external JSPromise<_HitTestSource> requestHitTestSource(JSObject options);
  external void addEventListener(String type, JSFunction listener);
  external String? get depthUsage;
  external String? get depthDataFormat;
}

extension type _Frame._(JSObject _) implements JSObject {
  external _ViewerPose? getViewerPose(JSObject space);
  external _Pose? getPose(JSObject space, JSObject base);
  external JSArray<_HitResult> getHitTestResults(_HitTestSource source);
  external JSPromise<_Anchor> createAnchor(JSObject pose, JSObject space);
  external _Pose? getJointPose(JSObject joint, JSObject base);
  external JSObject? get detectedPlanes;
  external _DepthInformation? getDepthInformation(_View view);
}

extension type _DepthInformation._(JSObject _) implements JSObject {
  external int get width;
  external int get height;
  external double get rawValueToMeters;
  external JSArrayBuffer get data;
  external _Transform get normDepthBufferFromNormView;
}

extension type _Pose._(JSObject _) implements JSObject {
  external _Transform get transform;
}

extension type _ViewerPose._(JSObject _) implements _Pose {
  external JSArray<_View> get views;
}

extension type _View._(JSObject _) implements JSObject {
  external JSFloat32Array get projectionMatrix;
  external _Transform get transform;
}

extension type _Transform._(JSObject _) implements JSObject {
  external _Point get position;
  external _Point get orientation;
  external JSFloat32Array get matrix;
}

extension type _Point._(JSObject _) implements JSObject {
  external double get x;
  external double get y;
  external double get z;
  external double get w;
}

extension type _InputSource._(JSObject _) implements JSObject {
  external String get handedness;
  external JSObject get targetRaySpace;
  external JSObject? get gripSpace;
  external _Gamepad? get gamepad;
  external JSObject? get hand;
  external JSArray<JSString> get profiles;
}

extension type _Gamepad._(JSObject _) implements JSObject {
  external JSArray<_Button> get buttons;
  external JSArray<JSNumber> get axes;
  external String get mapping;
  external JSArray<_Actuator>? get hapticActuators;
}

extension type _Button._(JSObject _) implements JSObject {
  external bool get pressed;
  external bool get touched;
  external double get value;
}

extension type _Actuator._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> pulse(double value, double duration);
}

extension type _HitTestSource._(JSObject _) implements JSObject {
  external void cancel();
}

extension type _HitResult._(JSObject _) implements JSObject {
  external _Pose? getPose(JSObject base);
}

extension type _Anchor._(JSObject _) implements JSObject {
  external JSObject get anchorSpace;
}

extension type _Plane._(JSObject _) implements JSObject {
  external JSObject get planeSpace;
  external JSArray<_Point> get polygon;
  external String? get orientation;
  external double get lastChangedTime;
}

extension type _Layer._(JSObject _) implements JSObject {
  external web.WebGLFramebuffer? get framebuffer;
  external int get framebufferWidth;
  external int get framebufferHeight;
  external _Viewport? getViewport(_View view);
}

extension type _Viewport._(JSObject _) implements JSObject {
  external int get x;
  external int get y;
  external int get width;
  external int get height;
}

/// The items of an array-like browser object (`XRInputSourceArray`, a
/// frozen array), in order.
List<T> _items<T extends JSAny?>(JSObject list) => <T>[
  for (var i = 0; i < list.getProperty<JSNumber>('length'.toJS).toDartInt; i++)
    list.getProperty<T>(i.toJS),
];

/// The values a set-like or map-like browser object (`XRPlaneSet`,
/// `XRHand`) holds, with their keys, through its `forEach`.
List<(JSAny?, JSAny?)> _entries(JSObject collection) {
  final found = <(JSAny?, JSAny?)>[];
  collection.callMethod<JSAny?>(
    'forEach'.toJS,
    ((JSAny? value, JSAny? key) => found.add((value, key))).toJS,
  );
  return found;
}

RigidPose _pose(_Transform transform) {
  final p = transform.position;
  final q = transform.orientation;
  return RigidPose(
    position: Vector3(p.x, p.y, p.z),
    orientation: Quaternion(q.x, q.y, q.z, q.w),
  );
}

JSObject _point(double x, double y, double z, double w) =>
    <String, double>{'x': x, 'y': y, 'z': z, 'w': w}.jsify()! as JSObject;

/// Makes a browser object by the constructor [name] the page has
/// (`XRWebGLLayer`, `XRRay`, `XRRigidTransform`).
JSObject _construct(String name, List<JSAny?> arguments) => globalContext
    .getProperty<JSFunction>(name.toJS)
    .callAsConstructorVarArgs<JSObject>(arguments);

/// A ray asked of the room, waiting for its source and then its frame.
final class _PendingHit {
  _PendingHit(this.request);

  final XrHitTestRequest request;
  final Completer<List<XrHit>> answer = Completer<List<XrHit>>();
  _HitTestSource? source;
}

/// An anchor asked for, waiting for a frame to be made in.
final class _PendingAnchor {
  _PendingAnchor(this.request);

  final XrAnchorRequest request;
  final Completer<XrAnchor> answer = Completer<XrAnchor>();
}

/// A browser's XR runtime (WebXR) as an [XrSession]: immersive VR in a
/// headset's browser, immersive AR on a phone's, an inline view in a page.
///
/// **Begun from a tap.** A browser starts an immersive session only inside
/// a user's gesture, so an application calls [begin] from the button's
/// `onPressed`; the view's `start` then takes the session already granted.
/// A session [start]ed without [begin] asks the browser at once, which an
/// inline session needs no gesture for.
///
/// **The picture is copied into the browser's layer.** The engine draws
/// each frame's views into the swapchain's image as for any runtime; when
/// the image is handed back, its views are copied side by side into a
/// canvas (the `WebGlXrCanvas` or `WebGpuXrCanvas` extension, found
/// through any wrapper; a read back through host memory on a device with
/// neither), uploaded into this session's own
/// XR-compatible WebGL2 context, and blitted into each view's viewport of
/// the `XRWebGLLayer` in the browser's next animation frame, which is the
/// only place WebXR lets a page draw. So a frame is shown in the browser's
/// frame after the one whose poses it was drawn from: one frame late, the
/// cost of a page whose frames Flutter paces and not the headset.
///
/// **What it gives**: the views with their poses and angles, the head,
/// each controller's grip and aim and each hand's joints on the tape,
/// controls from an `xr-standard` gamepad (and a tap, as the trigger),
/// [hitTest], [placeAnchor] where the browser has anchors (kept between
/// sessions where it persists them), planes, and haptics where a gamepad
/// has an actuator, and the room's depth from the first view where the
/// browser grants `depth-sensing` on the CPU. What it does not give yet it
/// refuses by name before the browser is asked: light estimation, scene
/// meshes, eye gaze, quad and cylinder layers.
final class WebXrSession extends XrSession {
  /// A session over the browser's `navigator.xr`, or over [system] when a
  /// test hands a stand-in for it.
  WebXrSession({Object? system}) : _system = system as JSObject?;

  final JSObject? _system;

  /// Whether this page can ask for a WebXR session at all: a browser with
  /// `navigator.xr`, in a secure context.
  static bool get isAvailable => _navigatorXr() != null;

  static JSObject? _navigatorXr() => globalContext
      .getProperty<JSObject?>('navigator'.toJS)
      ?.getProperty<JSObject?>('xr'.toJS);

  /// What the browser says it can do: the modes it supports, and for each
  /// immersive one the features a session in it may be granted (asked for
  /// as optional, granted or not when the session starts).
  static Future<Set<XrCapability>> query({Object? system}) async {
    final xr = (system as JSObject?) ?? _navigatorXr();
    if (xr == null) return const <XrCapability>{};
    final found = <XrCapability>{XrCapability.inline};
    for (final mode in <XrCapability>[
      XrCapability.immersiveVr,
      XrCapability.immersiveAr,
    ]) {
      try {
        final supported = await (xr as _System)
            .isSessionSupported(webXrMode(mode)!)
            .toDart;
        if (supported.toDart) {
          found
            ..add(mode)
            ..addAll(
              webXrFeatureCapabilities(ar: mode == XrCapability.immersiveAr),
            );
        }
      } on Object {
        // A browser that throws for a mode does not support it.
      }
    }
    return found;
  }

  @override
  String get runtimeName => 'WebXR';

  Set<XrCapability> _capabilities = const <XrCapability>{};

  /// What the session has: before it starts, what [query] last found; once
  /// it has, its mode and the features the browser granted.
  @override
  Set<XrCapability> get capabilities => _capabilities;

  XrSessionState _state = XrSessionState.idle;
  final StreamController<XrSessionState> _states =
      StreamController<XrSessionState>.broadcast(sync: true);

  @override
  XrSessionState get state => _state;

  @override
  Stream<XrSessionState> get states => _states.stream;

  void _move(XrSessionState state) {
    if (_state == state) return;
    _state = state;
    _states.add(state);
  }

  Future<void>? _begun;
  XrSessionRequest? _request;
  _Session? _session;
  JSObject? _space;
  XrSpace _spaceName = XrSpace.local;
  final Map<XrSpace, JSObject> _spaces = <XrSpace, JSObject>{};
  web.WebGL2RenderingContext? _gl;
  _Layer? _layer;
  web.WebGLTexture? _picture;
  web.WebGLFramebuffer? _readBuffer;
  int _pictureWidth = 0;
  int _pictureHeight = 0;
  int _pictureViews = 0;
  int _viewCount = 0;
  int _index = 0;
  double? _lastSeconds;
  XrFrame? _latest;
  Completer<XrFrame>? _waiting;
  final Set<JSObject> _selecting = <JSObject>{};
  final List<_PendingHit> _hits = <_PendingHit>[];
  final List<_PendingAnchor> _anchors = <_PendingAnchor>[];
  final Map<JSObject, String> _planeIds = <JSObject, String>{};
  final Map<String, double> _planeChanged = <String, double>{};
  int _planesMade = 0;
  int _anchorsMade = 0;

  /// How many of the browser's frames have had a picture blitted into the
  /// layer: what a test reads to see the engine's picture reached it.
  int get framesShown => _framesShown;
  int _framesShown = 0;

  /// Asks the browser for the session [request] describes, now: call it
  /// from the `onPressed` of the button that enters XR, since a browser
  /// grants an immersive session only inside a user's gesture. [start]
  /// then takes this session. Throws the refusal [start] would.
  Future<void> begin(XrSessionRequest request) => _begun ??= _open(request);

  @override
  Future<void> start(XrSessionRequest request) {
    final begun = _begun;
    if (begun != null) {
      if (request.mode != _request!.mode) {
        return Future<void>.error(
          StateError(
            'the session was begun as ${_request!.mode.name} and is started '
            'as ${request.mode.name}',
          ),
        );
      }
      return begun;
    }
    return begin(request);
  }

  /// Requests the browser's session before anything is awaited, so the
  /// request is still inside the gesture that called [begin].
  Future<void> _open(XrSessionRequest request) async {
    _request = request;
    final mode = webXrMode(request.mode);
    if (mode == null) throw refusal(request.mode);
    for (final capability in request.required) {
      final asked =
          capability == request.mode ||
          webXrFeature(capability) != null ||
          capability == XrCapability.haptics ||
          (capability == XrCapability.passthrough &&
              request.mode == XrCapability.immersiveAr);
      if (!asked) {
        throw UnsupportedCapabilityException(
          capability,
          backend: runtimeName,
          reason: 'this WebXR session does not give it yet',
        );
      }
    }
    final xr = _system ?? _navigatorXr();
    if (xr == null) {
      throw UnsupportedCapabilityException(
        request.mode,
        backend: runtimeName,
        reason: 'this browser has no navigator.xr, or the page is not secure',
      );
    }
    final spaceFeature = webXrSpaceFeature(request.space);
    final init =
        <String, Object>{
              'requiredFeatures': <String>[
                for (final capability in request.required)
                  ?webXrFeature(capability),
              ],
              'optionalFeatures': <String>[
                ?spaceFeature,
                for (final capability in request.optional)
                  ?webXrFeature(capability),
              ],
              if (request.required.contains(XrCapability.depthOcclusion) ||
                  request.optional.contains(XrCapability.depthOcclusion))
                'depthSensing': webXrDepthSensing(),
            }.jsify()!
            as JSObject;
    final asked = (xr as _System).requestSession(mode, init);
    final _Session session;
    try {
      session = await asked.toDart;
    } on Object catch (error) {
      _refuse(error, request);
    }
    _session = session;
    _capabilities = webXrGranted(request.mode, <String>[
      for (final feature in session.enabledFeatures?.toDart ?? <JSString>[])
        feature.toDart,
      // A browser without `enabledFeatures` granted what it was required
      // to, or it would have refused.
      if (session.enabledFeatures == null)
        for (final capability in request.required) ?webXrFeature(capability),
    ]);
    _listen(session);
    _move(XrSessionState.ready);
    _space = await _referenceSpace(session, request.space);
    if (_capabilities.contains(XrCapability.hitTest)) {
      _spaces[XrSpace.viewer] ??= await session
          .requestReferenceSpace('viewer')
          .toDart;
    }
    _makeLayer(session);
    session.requestAnimationFrame(_onFrame.toJS);
  }

  /// The space the frames are in: [asked], or `local-floor` and then
  /// `local` where the browser will not give it.
  Future<JSObject> _referenceSpace(_Session session, XrSpace asked) async {
    for (final space in <XrSpace>{asked, XrSpace.localFloor, XrSpace.local}) {
      try {
        final found = await session
            .requestReferenceSpace(webXrReferenceSpace(space))
            .toDart;
        _spaceName = space;
        _spaces[space] = found;
        return found;
      } on Object {
        continue;
      }
    }
    // `viewer` is every session's.
    _spaceName = XrSpace.viewer;
    return _spaces[XrSpace.viewer] = await session
        .requestReferenceSpace('viewer')
        .toDart;
  }

  /// What the browser's refusal of the session, [error], is in the engine's
  /// words: a missing gesture by name, anything else as the mode or the
  /// first required feature refused.
  Never _refuse(Object error, XrSessionRequest request) {
    // A DOMException reads as its name first, in every compiler.
    if ('$error'.contains('SecurityError')) {
      throw StateError(
        'the browser starts an immersive session only inside a user\'s '
        'gesture: call WebXrSession.begin from the onPressed of the button '
        'that enters XR ($error)',
      );
    }
    final missing = request.required.firstWhere(
      (capability) => webXrFeature(capability) != null,
      orElse: () => request.mode,
    );
    throw UnsupportedCapabilityException(
      missing,
      backend: runtimeName,
      reason: 'the browser refused the session: $error',
    );
  }

  void _listen(_Session session) {
    session
      ..addEventListener(
        'end',
        ((JSAny? _) {
          _move(XrSessionState.ended);
          _fail(StateError('the session ended'));
        }).toJS,
      )
      ..addEventListener(
        'visibilitychange',
        ((JSAny? _) => _move(_visibility(session))).toJS,
      )
      ..addEventListener(
        'selectstart',
        ((JSObject event) {
          _selecting.add(event.getProperty<JSObject>('inputSource'.toJS));
        }).toJS,
      )
      ..addEventListener(
        'selectend',
        ((JSObject event) {
          _selecting.remove(event.getProperty<JSObject>('inputSource'.toJS));
        }).toJS,
      );
  }

  static XrSessionState _visibility(_Session session) =>
      switch (session.visibilityState) {
        'visible-blurred' || 'hidden' => XrSessionState.visible,
        _ => XrSessionState.focused,
      };

  /// This session's own WebGL2 context, made XR-compatible as it is made,
  /// and the layer the browser shows, over it.
  void _makeLayer(_Session session) {
    final canvas =
        web.document.createElement('canvas') as web.HTMLCanvasElement;
    final gl = _gl =
        canvas.getContext(
              'webgl2',
              <String, bool>{
                'xrCompatible': true,
                'antialias': false,
                'alpha': true,
                'premultipliedAlpha': true,
                'depth': false,
              }.jsify(),
            )!
            as web.WebGL2RenderingContext;
    // Not antialiased: the layer is a blit target, and a blit into a
    // multisampled framebuffer is INVALID_OPERATION.
    final layer = _layer =
        _construct('XRWebGLLayer', <JSAny?>[
              session,
              gl,
              <String, bool>{
                'antialias': false,
                'alpha': true,
                'depth': false,
                'ignoreDepthValues': true,
              }.jsify(),
            ])
            as _Layer;
    session.updateRenderState(
      <String, Object?>{}.jsify()! as JSObject
        ..setProperty('baseLayer'.toJS, layer),
    );
  }

  @override
  Future<XrFrame> waitFrame() {
    if (!_state.draws && _state != XrSessionState.ready) {
      return Future<XrFrame>.error(
        StateError('the session is ${_state.name}: no frames to wait for'),
      );
    }
    final latest = _latest;
    if (latest != null) {
      _latest = null;
      return Future<XrFrame>.value(latest);
    }
    return (_waiting ??= Completer<XrFrame>()).future;
  }

  void _fail(Object error) {
    final stack = StackTrace.current;
    final waiting = _waiting;
    _waiting = null;
    if (waiting != null && !waiting.isCompleted) {
      waiting.completeError(error, stack);
    }
    for (final hit in _hits) {
      hit.source?.cancel();
      if (!hit.answer.isCompleted) hit.answer.completeError(error, stack);
    }
    _hits.clear();
    for (final anchor in _anchors) {
      if (!anchor.answer.isCompleted) anchor.answer.completeError(error, stack);
    }
    _anchors.clear();
  }

  /// The room's depth from each view, on a session granted `depth-sensing`
  /// on the CPU; empty otherwise. A phone has one view; a headset's browser
  /// measures each eye, and each eye is hidden by its own (since
  /// 1.0.0-rc.3). A view the browser has no depth for this frame is left
  /// out.
  List<EnvironmentDepth> _depths(
    _Frame frame,
    _Session session,
    List<_View> views,
  ) {
    if (views.isEmpty ||
        !_capabilities.contains(XrCapability.depthOcclusion) ||
        session.depthUsage != 'cpu-optimized') {
      return const <EnvironmentDepth>[];
    }
    return <EnvironmentDepth>[
      for (final (i, view) in views.indexed) ?_depth(frame, session, view, i),
    ];
  }

  /// The room's depth from [view], the frame's view [index]; null on a frame
  /// the browser has none for.
  EnvironmentDepth? _depth(
    _Frame frame,
    _Session session,
    _View view,
    int index,
  ) {
    final _DepthInformation? found;
    try {
      found = frame.getDepthInformation(view);
    } on Object {
      // Not active this frame, or the view is not this frame's: no depth.
      return null;
    }
    if (found == null || found.width < 1 || found.height < 1) return null;
    final buffer = found.data.toDart;
    final count = found.width * found.height;
    final List<num> raw = switch (session.depthDataFormat) {
      'float32' => Float32List.view(buffer, 0, count),
      _ => Uint16List.view(buffer, 0, count),
    };
    return EnvironmentDepth(
      width: found.width,
      height: found.height,
      view: index,
      distances: webXrDepthMeters(raw, found.rawValueToMeters),
      fromView: webXrDepthFromView(
        found.normDepthBufferFromNormView.matrix.toDart,
      ),
    );
  }

  /// The browser's animation frame: the next one asked for first, the frame
  /// read, what waited on it answered, and the newest picture shown.
  void _onFrame(JSNumber time, JSObject frameObject) {
    final session = _session;
    final space = _space;
    if (session == null || space == null || _state == XrSessionState.ended) {
      return;
    }
    session.requestAnimationFrame(_onFrame.toJS);
    final frame = frameObject as _Frame;
    final viewer = frame.getViewerPose(space);
    if (viewer == null) return;
    if (_state == XrSessionState.ready) _move(_visibility(session));
    final views = viewer.views.toDart;
    _show(views);
    _answerHits(frame, space);
    _makeAnchors(frame, space);
    final seconds = time.toDartDouble / 1000.0;
    final last = _lastSeconds;
    _lastSeconds = seconds;
    final period = last == null || seconds <= last ? 1 / 60 : seconds - last;
    _viewCount = views.length;
    final (planes, lost) = _planes(frame, space);
    final depths = _depths(frame, session, views);
    final read = XrFrame(
      index: _index++,
      predictedDisplaySeconds: seconds,
      predictedDisplayPeriodSeconds: period,
      space: _spaceName,
      views: <XrView>[
        for (final (i, view) in views.indexed)
          XrView(
            index: i,
            pose: _pose(view.transform),
            fieldOfView: webXrFieldOfView(view.projectionMatrix.toDart),
          ),
      ],
      poses: _poses(frame, space, viewer),
      inputs: _inputs(),
      planes: planes,
      lostPlanes: lost,
      depth: depths.isEmpty ? null : depths.first,
      depths: depths,
    );
    final waiting = _waiting;
    if (waiting != null) {
      _waiting = null;
      waiting.complete(read);
    } else {
      _latest = read;
    }
  }

  Map<String, RigidPose> _poses(_Frame frame, JSObject space, _Pose viewer) {
    final poses = <String, RigidPose>{
      XrPoseSources.head: _pose(viewer.transform),
    };
    for (final source in _items<_InputSource>(_session!.inputSources)) {
      final hand = webXrHand(source.handedness);
      if (frame.getPose(source.targetRaySpace, space) case final aim?) {
        poses[XrPoseSources.aim(hand)] = _pose(aim.transform);
      }
      if (source.gripSpace case final grip?) {
        if (frame.getPose(grip, space) case final held?) {
          poses[XrPoseSources.grip(hand)] = _pose(held.transform);
        }
      }
      if (source.hand case final joints?) {
        for (final (jointSpace, name) in _entries(joints)) {
          final joint = webXrJoint((name! as JSString).toDart);
          if (joint == null) continue;
          if (frame.getJointPose(jointSpace! as JSObject, space)
              case final at?) {
            poses[XrPoseSources.joint(hand, joint)] = _pose(at.transform);
          }
        }
      }
    }
    return poses;
  }

  List<XrInputSource> _inputs() => <XrInputSource>[
    for (final source in _items<_InputSource>(_session!.inputSources))
      _input(source),
  ];

  XrInputSource _input(_InputSource source) {
    final hand = webXrHand(source.handedness);
    final isHand = source.hand != null;
    final selecting = _selecting.contains(source);
    final gamepad = source.gamepad;
    final controls = gamepad == null
        ? <XrControl, XrControlReading>{}
        : webXrControls(
            hand: hand,
            mapping: gamepad.mapping,
            buttons: <WebXrButton>[
              for (final button in gamepad.buttons.toDart)
                (
                  pressed: button.pressed,
                  touched: button.touched,
                  value: button.value,
                ),
            ],
            axes: <double>[
              for (final axis in gamepad.axes.toDart) axis.toDartDouble,
            ],
          );
    // A tap on a phone's screen and a hand's pinch have no gamepad, or
    // one that says less than the select events: either one is held while
    // the browser says it is selecting.
    final primary = isHand ? XrControl.pinch : XrControl.trigger;
    final held = controls.remove(XrControl.trigger);
    controls[primary] = XrControlReading(
      pressed: selecting || (held?.pressed ?? false),
      touched: selecting || (held?.touched ?? false),
      value: selecting ? 1.0 : held?.value ?? 0.0,
    );
    return XrInputSource(
      hand: hand,
      profiles: <String>[
        for (final profile in source.profiles.toDart) profile.toDart,
      ],
      controls: controls,
      isHand: isHand,
    );
  }

  (List<XrPlane>, List<String>) _planes(_Frame frame, JSObject space) {
    if (!_capabilities.contains(XrCapability.planes)) {
      return (const <XrPlane>[], const <String>[]);
    }
    final detected = frame.detectedPlanes;
    if (detected == null) return (const <XrPlane>[], const <String>[]);
    final changed = <XrPlane>[];
    final seen = <String>{};
    for (final (value, _) in _entries(detected)) {
      final plane = value! as _Plane;
      final id = _planeIds[plane] ??= 'webxr-plane-${++_planesMade}';
      seen.add(id);
      if (_planeChanged[id] == plane.lastChangedTime) continue;
      final at = frame.getPose(plane.planeSpace, space);
      if (at == null) continue;
      _planeChanged[id] = plane.lastChangedTime;
      final corners = plane.polygon.toDart;
      if (corners.isEmpty) continue;
      var (minX, maxX, minZ, maxZ) = (
        double.infinity,
        double.negativeInfinity,
        double.infinity,
        double.negativeInfinity,
      );
      for (final corner in corners) {
        if (corner.x < minX) minX = corner.x;
        if (corner.x > maxX) maxX = corner.x;
        if (corner.z < minZ) minZ = corner.z;
        if (corner.z > maxZ) maxZ = corner.z;
      }
      final pose = _pose(at.transform);
      final center = pose.orientation.rotated(
        Vector3((minX + maxX) / 2, 0.0, (minZ + maxZ) / 2),
      )..add(pose.position);
      changed.add(
        XrPlane(
          id: id,
          pose: RigidPose(position: center, orientation: pose.orientation),
          width: maxX - minX,
          depth: maxZ - minZ,
          orientation: webXrPlaneOrientation(plane.orientation),
        ),
      );
    }
    final lost = <String>[
      for (final id in _planeChanged.keys)
        if (!seen.contains(id)) id,
    ];
    for (final id in lost) {
      _planeChanged.remove(id);
    }
    _planeIds.removeWhere((_, id) => lost.contains(id));
    return (changed, lost);
  }

  @override
  void endFrame(XrFrameEnd end) {}

  @override
  Future<void> end() async {
    final session = _session;
    _fail(StateError('the session ended'));
    if (session != null && _state != XrSessionState.ended) {
      try {
        await session.end().toDart;
      } on Object {
        // Ended by the browser already.
      }
    }
    _move(XrSessionState.ended);
    _release();
  }

  void _release() {
    final gl = _gl;
    if (gl == null) return;
    gl
      ..deleteTexture(_picture)
      ..deleteFramebuffer(_readBuffer);
    _picture = null;
    _readBuffer = null;
  }

  /// Images of the layer's own size a view, or [request]'s before the
  /// layer exists; the views in each are copied to the browser's layer when
  /// the image is released. Refused in an inline session, which draws into
  /// the view.
  @override
  XrSwapchain createSwapchain(XrSwapchainRequest request) {
    final layer = _layer;
    if (_request?.mode == XrCapability.inline || layer == null) {
      return super.createSwapchain(request);
    }
    final views = request.views;
    final descriptor = XrSwapchainRequest(
      width: layer.framebufferWidth ~/ (_viewCount > 0 ? _viewCount : views),
      height: layer.framebufferHeight,
      views: views,
      format: request.format,
    ).descriptor;
    return _WebXrSwapchain(this, descriptor);
  }

  /// Uploads [source], a canvas holding [views] views side by side, into
  /// this session's context, upright.
  void _upload(JSObject source, int width, int height, int views) {
    final gl = _gl;
    if (gl == null) return;
    final picture = _picture ??= gl.createTexture();
    gl
      ..bindTexture(web.WebGLRenderingContext.TEXTURE_2D, picture)
      ..pixelStorei(web.WebGLRenderingContext.UNPACK_FLIP_Y_WEBGL, 1)
      ..pixelStorei(
        web.WebGLRenderingContext.UNPACK_PREMULTIPLY_ALPHA_WEBGL,
        0,
      );
    if (source.isA<JSUint8Array>()) {
      gl.texImage2D(
        web.WebGLRenderingContext.TEXTURE_2D,
        0,
        web.WebGLRenderingContext.RGBA,
        width.toJS,
        height.toJS,
        0.toJS,
        web.WebGLRenderingContext.RGBA,
        web.WebGLRenderingContext.UNSIGNED_BYTE,
        source as JSUint8Array,
      );
    } else {
      gl.texImage2D(
        web.WebGLRenderingContext.TEXTURE_2D,
        0,
        web.WebGLRenderingContext.RGBA,
        web.WebGLRenderingContext.RGBA.toJS,
        web.WebGLRenderingContext.UNSIGNED_BYTE.toJS,
        source,
      );
    }
    gl
      ..texParameteri(
        web.WebGLRenderingContext.TEXTURE_2D,
        web.WebGLRenderingContext.TEXTURE_MIN_FILTER,
        web.WebGLRenderingContext.LINEAR,
      )
      ..texParameteri(
        web.WebGLRenderingContext.TEXTURE_2D,
        web.WebGLRenderingContext.TEXTURE_MAG_FILTER,
        web.WebGLRenderingContext.LINEAR,
      )
      ..pixelStorei(web.WebGLRenderingContext.UNPACK_FLIP_Y_WEBGL, 0);
    final read = _readBuffer ??= gl.createFramebuffer();
    gl
      ..bindFramebuffer(web.WebGL2RenderingContext.READ_FRAMEBUFFER, read)
      ..framebufferTexture2D(
        web.WebGL2RenderingContext.READ_FRAMEBUFFER,
        web.WebGLRenderingContext.COLOR_ATTACHMENT0,
        web.WebGLRenderingContext.TEXTURE_2D,
        picture,
        0,
      );
    _pictureWidth = width;
    _pictureHeight = height;
    _pictureViews = views;
  }

  /// Blits the newest picture into each of [views]' viewports of the layer.
  void _show(List<_View> views) {
    final gl = _gl;
    final layer = _layer;
    final read = _readBuffer;
    if (gl == null || layer == null || read == null || _pictureViews == 0) {
      return;
    }
    final slot = _pictureWidth ~/ _pictureViews;
    gl
      ..bindFramebuffer(web.WebGL2RenderingContext.READ_FRAMEBUFFER, read)
      ..bindFramebuffer(
        web.WebGL2RenderingContext.DRAW_FRAMEBUFFER,
        layer.framebuffer,
      )
      ..disable(web.WebGLRenderingContext.SCISSOR_TEST);
    for (final (i, view) in views.indexed) {
      if (i >= _pictureViews) break;
      final viewport = layer.getViewport(view);
      if (viewport == null) continue;
      gl.blitFramebuffer(
        i * slot,
        0,
        (i + 1) * slot,
        _pictureHeight,
        viewport.x,
        viewport.y,
        viewport.x + viewport.width,
        viewport.y + viewport.height,
        web.WebGLRenderingContext.COLOR_BUFFER_BIT,
        web.WebGLRenderingContext.LINEAR,
      );
    }
    _framesShown++;
  }

  @override
  Future<List<XrHit>> hitTest(XrHitTestRequest request) async {
    final session = _session;
    if (session == null || !_capabilities.contains(XrCapability.hitTest)) {
      throw refusal(XrCapability.hitTest);
    }
    final from = _spaces[request.space] ??= await session
        .requestReferenceSpace(webXrReferenceSpace(request.space))
        .toDart;
    final o = request.origin;
    final d = request.direction;
    final pending = _PendingHit(request);
    _hits.add(pending);
    try {
      pending.source = await session
          .requestHitTestSource(
            <String, Object?>{}.jsify()! as JSObject
              ..setProperty('space'.toJS, from)
              ..setProperty(
                'offsetRay'.toJS,
                _construct('XRRay', <JSAny?>[
                  _point(o.x, o.y, o.z, 1.0),
                  _point(d.x, d.y, d.z, 0.0),
                ]),
              ),
          )
          .toDart;
    } on Object catch (error, stack) {
      _hits.remove(pending);
      Error.throwWithStackTrace(
        UnsupportedCapabilityException(
          XrCapability.hitTest,
          backend: runtimeName,
          reason: 'the browser refused the ray: $error',
        ),
        stack,
      );
    }
    return pending.answer.future;
  }

  void _answerHits(_Frame frame, JSObject space) {
    for (final pending in List<_PendingHit>.of(_hits)) {
      final source = pending.source;
      if (source == null) continue;
      _hits.remove(pending);
      final hits = <XrHit>[
        for (final result in frame.getHitTestResults(source).toDart)
          if (result.getPose(space) case final at?)
            XrHit(pose: _pose(at.transform), space: _spaceName),
      ];
      source.cancel();
      pending.answer.complete(hits);
    }
  }

  @override
  Future<XrAnchor> placeAnchor(XrAnchorRequest request) {
    if (_session == null || !_capabilities.contains(XrCapability.anchors)) {
      return Future<XrAnchor>.error(refusal(XrCapability.anchors));
    }
    final pending = _PendingAnchor(request);
    _anchors.add(pending);
    return pending.answer.future;
  }

  void _makeAnchors(_Frame frame, JSObject space) {
    if (_anchors.isEmpty) return;
    final pending = List<_PendingAnchor>.of(_anchors);
    _anchors.clear();
    for (final asked in pending) {
      final request = asked.request;
      final at = request.pose.position;
      final turn = request.pose.orientation;
      final from = _spaces[request.space] ?? space;
      unawaited(
        frame
            .createAnchor(
              _construct('XRRigidTransform', <JSAny?>[
                _point(at.x, at.y, at.z, 1.0),
                _point(turn.x, turn.y, turn.z, turn.w),
              ]),
              from,
            )
            .toDart
            .then(
              (_Anchor anchor) async {
                final id = await _persist(anchor);
                asked.answer.complete(
                  XrAnchor(
                    id: id,
                    pose: request.pose,
                    space: _spaces.containsKey(request.space)
                        ? request.space
                        : _spaceName,
                    geo: request.geo,
                  ),
                );
              },
              onError: (Object error, StackTrace stack) =>
                  asked.answer.completeError(
                    UnsupportedCapabilityException(
                      XrCapability.anchors,
                      backend: runtimeName,
                      reason: 'the browser refused the anchor: $error',
                    ),
                    stack,
                  ),
            ),
      );
    }
  }

  /// The id [anchor] is kept under: the browser's persistent handle where
  /// it persists anchors, one of this session's own where it does not.
  Future<String> _persist(_Anchor anchor) async {
    if (anchor.has('requestPersistentHandle')) {
      try {
        final handle = await anchor
            .callMethod<JSPromise<JSString>>('requestPersistentHandle'.toJS)
            .toDart;
        return handle.toDart;
      } on Object {
        // Not kept; an id of this session's own.
      }
    }
    return 'webxr-anchor-${++_anchorsMade}';
  }

  /// The anchor the browser kept under [id] in an earlier session, where it
  /// persists anchors (`restorePersistentAnchor`); its pose is where it is
  /// in the browser's next frame. Refused where the browser keeps none.
  @override
  Future<XrAnchor?> restoreAnchor(String id) async {
    final session = _session;
    if (session == null ||
        !_capabilities.contains(XrCapability.anchors) ||
        !session.has('restorePersistentAnchor')) {
      throw UnsupportedCapabilityException(
        XrCapability.anchors,
        backend: runtimeName,
        reason: 'this browser keeps no anchor between sessions',
      );
    }
    final _Anchor anchor;
    try {
      anchor = await session
          .callMethod<JSPromise<_Anchor>>(
            'restorePersistentAnchor'.toJS,
            id.toJS,
          )
          .toDart;
    } on Object {
      return null;
    }
    final placed = Completer<XrAnchor?>();
    void look(JSNumber _, JSObject frame) {
      final at = (frame as _Frame).getPose(anchor.anchorSpace, _space!);
      placed.complete(
        at == null
            ? null
            : XrAnchor(id: id, pose: _pose(at.transform), space: _spaceName),
      );
    }

    session.requestAnimationFrame(look.toJS);
    return placed.future;
  }

  @override
  void vibrate(XrHaptic haptic) {
    final session = _session;
    if (session != null) {
      for (final source in _items<_InputSource>(session.inputSources)) {
        if (webXrHand(source.handedness) != haptic.hand) continue;
        final actuators = source.gamepad?.hapticActuators?.toDart;
        if (actuators == null || actuators.isEmpty) continue;
        unawaited(
          actuators.first
              .pulse(haptic.amplitude, haptic.duration.inMicroseconds / 1000.0)
              .toDart,
        );
        return;
      }
    }
    throw UnsupportedCapabilityException(
      XrCapability.haptics,
      backend: runtimeName,
      reason: 'no controller in ${haptic.hand.name} has an actuator',
    );
  }
}

/// The images a [WebXrSession] shows: an array texture of the engine's
/// device, whose views go to the browser's layer at [release].
final class _WebXrSwapchain extends XrSwapchain {
  _WebXrSwapchain(this.session, this.descriptor);

  final WebXrSession session;

  @override
  final TextureDescriptor descriptor;

  GraphicsDevice? _device;
  TextureHandle? _image;
  TextureHandle? _sideBySide;
  int _sideBySideViews = 0;
  bool _held = false;

  @override
  TextureHandle acquire(GraphicsDevice device) {
    if (_held) {
      throw StateError('an image is acquired twice without a release');
    }
    _held = true;
    _device = device;
    return _image ??= device.createTexture(descriptor);
  }

  /// Copies the image's views side by side into a 2D target, hands that to
  /// the session as a canvas (or, on a device with none, as pixels read
  /// back), and lets the image go.
  @override
  Future<void> release() async {
    if (!_held) throw StateError('an image is released that was not acquired');
    _held = false;
    final device = _device!;
    final image = _image!;
    final views = session._viewCount.clamp(1, descriptor.depthOrArrayLayers);
    final width = descriptor.width;
    final height = descriptor.height;
    if (_sideBySideViews != views) {
      if (_sideBySide case final old?) device.releaseTexture(old);
      _sideBySide = device.createTexture(
        RenderTargetDescriptor(
          width: width * views,
          height: height,
          format: descriptor.format,
        ),
      );
      _sideBySideViews = views;
    }
    final target = _sideBySide!;
    final copies = device.beginTransferPass(label: 'WebXR views side by side');
    for (var i = 0; i < views; i++) {
      copies.copyTextureToTexture(
        TextureCopyLocation(image, z: i),
        TextureCopyLocation(target, x: i * width),
        width: width,
        height: height,
      );
    }
    copies.submit();
    // By extension, not by the device's class, so a wrapped device (a
    // `ValidatingDevice`, a `MaskedDevice`) still hands over its canvas
    // instead of falling back to a readback every frame.
    final source = switch ((
      device.extension<WebGlXrCanvas>(),
      device.extension<WebGpuXrCanvas>(),
    )) {
      (final WebGlXrCanvas gl, _) => gl.canvasShowing(target),
      (_, final WebGpuXrCanvas gpu) => gpu.canvasShowing(target),
      _ => Uint8List.sublistView(await device.readback(target)).toJS,
    };
    session._upload(source, width * views, height, views);
  }

  @override
  void dispose() {
    final device = _device;
    if (device == null) return;
    if (_image case final image?) device.releaseTexture(image);
    if (_sideBySide case final target?) device.releaseTexture(target);
    _image = null;
    _sideBySide = null;
    _sideBySideViews = 0;
  }
}
