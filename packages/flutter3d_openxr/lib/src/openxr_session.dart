// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_reads_no_clock

/// An [XrSession] over OpenXR: Meta Quest, Android XR and Pico headsets on
/// Android, SteamVR on the desktop.
library;

import 'dart:async';

import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_core/flutter3d_core.dart' show EnvironmentDepth;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show RigidPose, UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show XrHand, XrHandJoint, XrPoseSources;

import 'openxr_extensions.dart';
import 'openxr_runtime.dart';
import 'openxr_swapchain.dart';

/// What an [OpenXrSession] does beyond what `XrSessionRequest` asks: the
/// composition, the display's rate and how the frame reaches the runtime.
final class OpenXrSettings {
  /// The runtime's own choices, with nothing a look changes turned on.
  const OpenXrSettings({
    this.applicationName = 'flutter3d',
    this.blendMode,
    this.refreshRate,
    this.sharing,
    this.startTimeout = const Duration(seconds: 10),
    this.pollInterval = const Duration(milliseconds: 5),
  });

  /// The name the runtime shows for the app.
  final String applicationName;

  /// What the projection is composed over, or null to choose by the mode:
  /// [OpenXrBlendMode.opaque] for immersive VR; for immersive AR the
  /// runtime's alpha blend, then additive, then the passthrough layer under
  /// an opaque projection.
  final OpenXrBlendMode? blendMode;

  /// The display rate to ask for, hertz, where the runtime lets the app
  /// choose (`XR_FB_display_refresh_rate`); null for the runtime's own.
  final double? refreshRate;

  /// The sharing mode the projection's images must take, or null for zero
  /// copy where it exists (`OpenXrSwapchain.demand`).
  final SharingMode? sharing;

  /// How long [OpenXrSession.start] and [OpenXrSession.end] wait for the
  /// runtime to say the session is ready or exiting.
  final Duration startTimeout;

  /// How often the runtime's events are read while waiting for one.
  final Duration pollInterval;

  /// A copy with the given fields replaced; null leaves a field as it is, and a `clear…` flag sets a field back to null.
  OpenXrSettings copyWith({
    String? applicationName,
    OpenXrBlendMode? blendMode,
    double? refreshRate,
    SharingMode? sharing,
    Duration? startTimeout,
    Duration? pollInterval,
    bool clearBlendMode = false,
    bool clearRefreshRate = false,
    bool clearSharing = false,
  }) => OpenXrSettings(
    applicationName: applicationName ?? this.applicationName,
    blendMode: clearBlendMode ? null : blendMode ?? this.blendMode,
    refreshRate: clearRefreshRate ? null : refreshRate ?? this.refreshRate,
    sharing: clearSharing ? null : sharing ?? this.sharing,
    startTimeout: startTimeout ?? this.startTimeout,
    pollInterval: pollInterval ?? this.pollInterval,
  );

  @override
  bool operator ==(Object other) =>
      other is OpenXrSettings &&
      other.applicationName == applicationName &&
      other.blendMode == blendMode &&
      other.refreshRate == refreshRate &&
      other.sharing == sharing &&
      other.startTimeout == startTimeout &&
      other.pollInterval == pollInterval;

  @override
  int get hashCode => Object.hash(
    applicationName,
    blendMode,
    refreshRate,
    sharing,
    startTimeout,
    pollInterval,
  );
}

/// An [XrSession] over the OpenXR loader.
///
/// **OpenXR's lifecycle, said in the contract's words.** The runtime's
/// states map onto `XrSessionState` (`synchronized`, a frame loop that is
/// paced but not shown, is [XrSessionState.ready]); [start] creates the
/// session and begins it when the runtime says it is ready; [waitFrame]
/// reads the runtime's events before each frame, so a session the runtime
/// stops is ended in OpenXR's order, and turns `xrWaitFrame`'s answer and
/// the frame's locations into an [XrFrame]: the display time in seconds,
/// the eyes' poses and angles, the head, each controller's grip and aim,
/// each tracked hand's joints, every control read. [endFrame] hands the
/// projection, the panels and the passthrough back as OpenXR layers.
///
/// **Testable without a headset.** Every native call goes through an
/// [OpenXrRuntime]: [OpenXrSession.new] takes the loader's
/// (`OpenXrRuntime.native`), and a test hands a `FakeOpenXrRuntime`.
///
/// Panels are composed as quad and cylinder layers of their own: each
/// panel's texture is copied into a one-image swapchain when it changes,
/// and shown from the last copy that finished.
final class OpenXrSession extends XrSession {
  /// A session over [runtime], the loader's by default.
  OpenXrSession({
    OpenXrRuntime? runtime,
    this.settings = const OpenXrSettings(),
  }) : runtime = runtime ?? OpenXrRuntime.native();

  /// The loader, or a test's stand-in.
  final OpenXrRuntime runtime;

  /// What it does beyond the request.
  final OpenXrSettings settings;

  OpenXrSystemInfo? _system;
  XrSessionState _state = XrSessionState.idle;
  final StreamController<XrSessionState> _states =
      StreamController<XrSessionState>.broadcast(sync: true);
  XrSessionRequest? _request;
  OpenXrBlendMode _blendMode = OpenXrBlendMode.opaque;
  bool _passthrough = false;
  int _rawState = 0;
  bool _running = false;
  bool _created = false;
  int _frames = 0;
  final Map<int, int> _displayTimes = <int, int>{};
  List<EnvironmentDepth> _depths = const <EnvironmentDepth>[];
  final List<OpenXrSwapchain> _swapchains = <OpenXrSwapchain>[];
  final List<_PanelChain> _panels = <_PanelChain>[];

  /// The runtime, opened on the first ask: its name, its system and what
  /// it enabled.
  OpenXrSystemInfo get system => _system ??= runtime.create(
    OpenXrOpenRequest(
      applicationName: settings.applicationName,
      extensions: OpenXrExtensions.requested,
    ),
  );

  @override
  String get runtimeName => 'OpenXR (${system.runtimeName})';

  @override
  Set<XrCapability> get capabilities => _capabilities ??=
      Set<XrCapability>.unmodifiable(OpenXrExtensions.capabilitiesOf(system));
  Set<XrCapability>? _capabilities;

  @override
  XrSessionState get state => _state;

  @override
  Stream<XrSessionState> get states => _states.stream;

  /// What the projection is composed over, once started.
  OpenXrBlendMode get blendMode => _blendMode;

  /// Whether the cameras' passthrough layer is under the projection.
  bool get usesPassthrough => _passthrough;

  void _moveTo(XrSessionState state) {
    if (_state == state) return;
    _state = state;
    _states.add(state);
  }

  @override
  Future<void> start(XrSessionRequest request) async {
    requireCapabilities(request);
    _request = request;
    final ar = request.mode == XrCapability.immersiveAr;
    _blendMode = settings.blendMode ?? _blendFor(ar);
    _passthrough =
        ar &&
        !_blendMode.showsRoom &&
        system.extensions.contains(OpenXrExtensions.passthrough);
    final wants = <XrCapability>{...request.required, ...request.optional};
    final create = OpenXrSessionCreate(
      space: request.space,
      blendMode: _blendMode,
      hands:
          wants.contains(XrCapability.hands) &&
          capabilities.contains(XrCapability.hands),
      passthrough: _passthrough,
      refreshRate: settings.refreshRate,
      environmentDepth:
          wants.contains(XrCapability.depthOcclusion) &&
          capabilities.contains(XrCapability.depthOcclusion),
    );
    _created = true;
    try {
      _system = runtime.createSession(create);
    } on OpenXrException catch (e, stack) {
      final name = runtimeName;
      _created = false;
      runtime.dispose();
      _system = null;
      _capabilities = null;
      if (e.result == OpenXrException.referenceSpaceUnsupported) {
        Error.throwWithStackTrace(
          UnsupportedError('$name makes no ${request.space.name} space'),
          stack,
        );
      }
      rethrow;
    }
    await _waitFor(
      () => _running,
      'the runtime did not say the session was ready',
    );
  }

  OpenXrBlendMode _blendFor(bool ar) {
    if (!ar) return OpenXrBlendMode.opaque;
    for (final mode in <OpenXrBlendMode>[
      OpenXrBlendMode.alphaBlend,
      OpenXrBlendMode.additive,
    ]) {
      if (system.blendModes.contains(mode)) return mode;
    }
    return OpenXrBlendMode.opaque;
  }

  /// Reads the runtime's events until [done], for at most
  /// `settings.startTimeout`.
  Future<void> _waitFor(bool Function() done, String why) async {
    final watch = Stopwatch()..start();
    _pump();
    while (!done()) {
      if (_state == XrSessionState.lost || _state == XrSessionState.ended) {
        return;
      }
      if (watch.elapsed > settings.startTimeout) {
        throw TimeoutException('$runtimeName: $why', settings.startTimeout);
      }
      await Future<void>.delayed(settings.pollInterval);
      _pump();
    }
  }

  /// Reads the runtime's events and keeps OpenXR's order: begin on ready,
  /// end on stopping, destroy on exiting.
  ///
  /// Reads again until the queue is empty: answering one event (ending a
  /// stopped session) can be what makes the runtime post the next.
  void _pump() {
    while (_created) {
      final events = runtime.pollEvents();
      if (events.isEmpty) return;
      for (final event in events) {
        switch (event.kind) {
          case OpenXrEventKind.sessionStateChanged:
            _onState(event.state ?? 0);
          case OpenXrEventKind.instanceLossPending:
            _lose();
          default:
            break;
        }
        if (!_created) return;
      }
    }
  }

  void _onState(int raw) {
    _rawState = raw;
    switch (raw) {
      case OpenXrSessionStates.ready:
        runtime.beginSession();
        _running = true;
        _moveTo(XrSessionState.ready);
      case OpenXrSessionStates.synchronized:
        _moveTo(XrSessionState.ready);
      case OpenXrSessionStates.visible:
        _moveTo(XrSessionState.visible);
      case OpenXrSessionStates.focused:
        _moveTo(XrSessionState.focused);
      case OpenXrSessionStates.stopping:
        _moveTo(XrSessionState.stopping);
        if (_running) {
          _running = false;
          runtime.endSession();
        }
      case OpenXrSessionStates.lossPending:
        _lose();
      case OpenXrSessionStates.exiting:
        _destroy();
        _moveTo(XrSessionState.ended);
      default:
        break;
    }
  }

  void _lose() {
    _running = false;
    _destroy();
    _moveTo(XrSessionState.lost);
  }

  void _destroy() {
    if (!_created) return;
    _created = false;
    _depths = const <EnvironmentDepth>[];
    for (final chain in _panels) {
      chain.dispose();
    }
    _panels.clear();
    for (final swapchain in List<OpenXrSwapchain>.of(_swapchains)) {
      swapchain.dispose();
    }
    _swapchains.clear();
    runtime.dispose();
  }

  /// OpenXR's own state, as its number (`OpenXrSessionStates`): what
  /// [state] folds `synchronized` into.
  int get openXrState => _rawState;

  @override
  Future<XrFrame> waitFrame() async {
    _pump();
    if (!_running) {
      throw StateError('the session is ${_state.name}: no frames to wait for');
    }
    final data = await runtime.waitFrame();
    final request = _request!;
    final index = _frames++;
    _displayTimes[index] = data.displayTimeNanos;
    // The room is measured slower than the display shows it: a frame with
    // no newer image keeps the last, so occlusion does not blink out on the
    // frames between.
    if (data.depth case final depth?) {
      _depths = depth.toEnvironmentDepths(data.views);
    }
    return XrFrame(
      index: index,
      predictedDisplaySeconds: data.displayTimeNanos / 1e9,
      predictedDisplayPeriodSeconds: data.periodNanos / 1e9,
      shouldRender: data.shouldRender,
      space: request.space,
      views: data.views,
      poses: posesOf(data),
      inputs: inputsOf(data),
      depth: _depths.isEmpty ? null : _depths.first,
      depths: _depths,
    );
  }

  /// The tracked poses of [data] by their tape source names: the head, each
  /// controller's grip and aim, each tracked hand's joints.
  static Map<String, RigidPose> posesOf(OpenXrFrameData data) =>
      <String, RigidPose>{
        XrPoseSources.head: ?data.head,
        for (final MapEntry(key: hand, value: found) in data.hands.entries) ...{
          XrPoseSources.grip(hand): ?found.grip,
          XrPoseSources.aim(hand): ?found.aim,
          if (found.joints case final joints?)
            for (final joint in XrHandJoint.values)
              if (joint.index < joints.length)
                XrPoseSources.joint(hand, joint): ?joints[joint.index],
        },
      };

  /// The controllers and hands of [data]: one source for each hand holding
  /// a controller, one for each tracked hand.
  static List<XrInputSource> inputsOf(OpenXrFrameData data) => <XrInputSource>[
    for (final hand in <XrHand>[XrHand.left, XrHand.right])
      if (data.hands[hand] case final found?) ...<XrInputSource>[
        if (found.profile case final profile?)
          XrInputSource(
            hand: hand,
            profiles: <String>[profile],
            controls: found.controls,
          ),
        if (found.joints != null && found.profile == null)
          XrInputSource(hand: hand, isHand: true, controls: found.controls),
      ],
  ];

  @override
  void endFrame(XrFrameEnd end) {
    final displayTime = _displayTimes.remove(end.frame.index);
    if (displayTime == null) {
      throw StateError('frame ${end.frame.index} was not waited for');
    }
    final layers = <OpenXrLayerSubmit>[
      if (_passthrough && end.layers.isNotEmpty)
        const OpenXrPassthroughSubmit(),
      for (final (i, layer) in end.layers.indexed) ?_submitOf(i, layer),
    ];
    runtime.endFrame(
      OpenXrFrameEnd(
        displayTimeNanos: displayTime,
        blendMode: _blendMode,
        layers: layers,
      ),
    );
  }

  OpenXrLayerSubmit? _submitOf(int slot, XrLayer layer) {
    switch (layer) {
      case XrProjectionLayer(:final swapchain, :final views, :final space):
        if (swapchain is! OpenXrSwapchain) {
          throw ArgumentError(
            'a projection layer of $runtimeName is drawn into its own '
            'swapchain, not a ${swapchain.runtimeType}',
          );
        }
        return OpenXrProjectionSubmit(
          swapchain: swapchain.info.id,
          width: swapchain.descriptor.width,
          height: swapchain.descriptor.height,
          views: views,
          space: space,
        );
      case XrQuadLayer(:final image, :final pose, :final width, :final height):
        final chain = _panel(slot, image);
        if (chain == null) return null;
        return OpenXrQuadSubmit(
          swapchain: chain.info.id,
          pose: pose,
          width: width,
          height: height,
          space: layer.space,
        );
      case XrCylinderLayer(
        :final image,
        :final pose,
        :final radius,
        :final centralAngle,
        :final height,
      ):
        final chain = _panel(slot, image);
        if (chain == null) return null;
        return OpenXrCylinderSubmit(
          swapchain: chain.info.id,
          pose: pose,
          radius: radius,
          centralAngle: centralAngle,
          height: height,
          space: layer.space,
        );
      default:
        throw UnsupportedError('$runtimeName composes no $layer yet');
    }
  }

  /// The panel swapchain at [slot] showing [image]: copied into when the
  /// image changed, and null until a copy has finished.
  _PanelChain? _panel(int slot, TextureHandle image) {
    final device = _swapchains.isEmpty ? null : _swapchains.first.device;
    if (device == null) return null;
    while (_panels.length <= slot) {
      _panels.add(_PanelChain(this));
    }
    return _panels[slot].show(device, image);
  }

  @override
  Future<void> end() async {
    if (_state == XrSessionState.ended || _state == XrSessionState.lost) {
      return;
    }
    if (!_created) {
      _moveTo(XrSessionState.ended);
      return;
    }
    if (_running) runtime.requestExit();
    try {
      await _waitFor(
        () => !_created,
        'the runtime did not let the session exit',
      );
    } on TimeoutException {
      _running = false;
      _destroy();
    }
    _moveTo(XrSessionState.ended);
  }

  @override
  XrSwapchain createSwapchain(XrSwapchainRequest request) {
    if (!_created) {
      throw StateError('a swapchain is made once the session has started');
    }
    final asked = request.descriptor;
    // Copied into by the projection node and read back for the runtime.
    final descriptor = TextureDescriptor(
      width: asked.width,
      height: asked.height,
      format: asked.format,
      dimension: asked.dimension,
      depthOrArrayLayers: asked.depthOrArrayLayers,
      usage:
          asked.usage | TextureUsage.copySource | TextureUsage.copyDestination,
    );
    final swapchain = OpenXrSwapchain(
      runtime,
      runtime.createSwapchain(
        OpenXrSwapchainCreate(
          width: descriptor.width,
          height: descriptor.height,
          arraySize: descriptor.depthOrArrayLayers,
          format: _formatFor(descriptor.format),
        ),
      ),
      descriptor: descriptor,
      runtimeFormat: _formatFor(descriptor.format),
      demand: settings.sharing,
    );
    _swapchains.add(swapchain);
    return swapchain;
  }

  String _formatFor(TextureFormat format) {
    final chosen = OpenXrSwapchain.runtimeFormatFor(
      format.name,
      system.swapchainFormats,
    );
    if (chosen != null) return chosen;
    throw UnsupportedCapabilityException(
      XrCapability.immersiveVr,
      backend: runtimeName,
      reason:
          'its swapchains take ${system.swapchainFormats.join(', ')}, and '
          'none holds a frame drawn in ${format.name}',
    );
  }

  @override
  void vibrate(XrHaptic haptic) {
    if (!capabilities.contains(XrCapability.haptics)) {
      // `this.`: the hardware library's own `refusal` is in scope.
      throw this.refusal(XrCapability.haptics);
    }
    runtime.vibrate(
      OpenXrVibration(
        hand: haptic.hand,
        amplitude: haptic.amplitude.clamp(0.0, 1.0),
        durationNanos: haptic.duration.inMicroseconds * 1000,
        frequency: haptic.frequency,
      ),
    );
  }
}

/// A panel's own swapchain: one image, copied into from the panel's
/// texture whenever the panel draws a new one.
final class _PanelChain {
  _PanelChain(this.session);

  final OpenXrSession session;
  OpenXrSwapchainInfo? _info;
  TextureHandle? _shown;
  TextureHandle? _copying;
  bool _ready = false;

  OpenXrSwapchainInfo get info => _info!;

  /// This chain, once [image] or an earlier image has been copied in; null
  /// before the first copy finishes.
  _PanelChain? show(GraphicsDevice device, TextureHandle image) {
    if (!identical(image, _shown) && !identical(image, _copying)) {
      unawaited(_copy(device, image));
    }
    return _ready ? this : null;
  }

  Future<void> _copy(GraphicsDevice device, TextureHandle image) async {
    _copying = image;
    final runtime = session.runtime;
    final format = image.format;
    final runtimeFormat = session._formatFor(format);
    final info = _info ??= runtime.createSwapchain(
      OpenXrSwapchainCreate(
        width: image.width,
        height: image.height,
        format: runtimeFormat,
      ),
    );
    final rgba = await device.readback(image);
    if (!identical(_copying, image) || _info == null) return;
    final index = runtime.acquireImage(OpenXrImageAcquire(swapchain: info.id));
    try {
      runtime.writeImage(
        OpenXrImageWrite(
          swapchain: info.id,
          image: index,
          texels: OpenXrSwapchain.matchOrder(
            rgba,
            TextureFormat.r8g8b8a8UNormInt.name,
            runtimeFormat,
          ),
        ),
      );
    } finally {
      runtime.releaseImage(OpenXrImageRelease(swapchain: info.id));
    }
    _shown = image;
    _copying = null;
    _ready = true;
  }

  void dispose() {
    final info = _info;
    _info = null;
    if (info != null) {
      session.runtime.destroySwapchain(OpenXrSwapchainRef(swapchain: info.id));
    }
  }
}
