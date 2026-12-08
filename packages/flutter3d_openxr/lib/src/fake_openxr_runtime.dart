/// An OpenXR runtime for tests: the loader's calls answered in OpenXR's
/// order, with nothing behind them, and every call kept for a test to read.
library;

import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter3d_app/flutter3d_app.dart'
    show XrFieldOfView, XrSpace, XrView;
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show RigidPose;
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show NativeHandle, NativeHandleKind, TextureFormat;
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import 'openxr_extensions.dart';
import 'openxr_runtime.dart';

/// A swapchain the fake runtime made, and what was done with it.
final class FakeOpenXrSwapchain {
  FakeOpenXrSwapchain._(this.id, this.create, this.imageCount);

  /// Its id.
  final int id;

  /// What it was made as.
  final OpenXrSwapchainCreate create;

  /// How many images it rings through.
  final int imageCount;

  /// How many times an image was acquired.
  int acquired = 0;

  /// How many times one was released, and the fence value each release
  /// was handed.
  final List<int> releases = <int>[];

  /// The image acquired and not released, or null.
  int? held;

  /// The bytes last written into [layer] of [image], or null for a layer
  /// nothing was written into.
  Uint8List? writtenAt(int image, int layer) => _written[(image, layer)];

  /// Every layer written so far, as [FakeOpenXrLayer]s.
  Iterable<FakeOpenXrLayer> get writtenLayers => <FakeOpenXrLayer>[
    for (final (image, layer) in _written.keys)
      FakeOpenXrLayer(
        image: image,
        layer: layer,
        bytes: _written[(image, layer)]!,
      ),
  ];

  final Map<(int, int), Uint8List> _written = <(int, int), Uint8List>{};

  /// Whether it was destroyed.
  bool destroyed = false;

  int _next = 0;
}

/// An [OpenXrRuntime] with no headset: [OpenXrSession]'s logic, tested.
///
/// **OpenXR's state machine, scripted.** Creating the session queues
/// `IDLE` and `READY`; beginning it queues `SYNCHRONIZED`, `VISIBLE` and
/// `FOCUSED`; asking to exit queues `STOPPING`; ending it queues `IDLE` and
/// `EXITING`, as a real runtime does. [push] adds any other event (a
/// system menu's `VISIBLE`, a headset taken off). Frame `n` is [frameAt]'s,
/// shown at 100 s plus `n` periods of 1/90 s by default. Every call lands
/// in [calls], in order, so a test reads the order OpenXR asks for.
final class FakeOpenXrRuntime extends OpenXrRuntime {
  /// A runtime describing [system], whose frames [frameAt] makes.
  FakeOpenXrRuntime({
    OpenXrSystemInfo? system,
    OpenXrFrameData Function(int index)? frameAt,
    this.zeroCopyImages = false,
    this.failOpen,
    this.depthAt,
  }) : system = system ?? quest(),
       frameAt = frameAt ?? standardFrame;

  /// The room's depth acquired for frame `index`, or null for a frame with
  /// no newer image: handed in the frame only to a session that started
  /// the depth (`OpenXrSessionCreate.environmentDepth`), as a runtime
  /// whose provider never started has none.
  final OpenXrDepthImage? Function(int index)? depthAt;

  /// What [create] answers.
  final OpenXrSystemInfo system;

  /// What frame `index` is.
  final OpenXrFrameData Function(int index) frameAt;

  /// Whether [imageHandle] hands out an Android hardware buffer for each
  /// image, as a runtime port with a zero-copy path would.
  final bool zeroCopyImages;

  /// When set, [create] throws it: no runtime, no headset.
  final OpenXrException? failOpen;

  /// Every call, by its OpenXR name, in order.
  final List<String> calls = <String>[];

  /// What [create] was asked.
  OpenXrOpenRequest? opened;

  /// What [createSession] was asked.
  OpenXrSessionCreate? created;

  /// Every frame ended, in order.
  final List<OpenXrFrameEnd> ended = <OpenXrFrameEnd>[];

  /// Every swapchain made, by id.
  final List<FakeOpenXrSwapchain> swapchains = <FakeOpenXrSwapchain>[];

  /// Every pulse played.
  final List<OpenXrVibration> vibrations = <OpenXrVibration>[];

  final Queue<OpenXrEvent> _events = Queue<OpenXrEvent>();
  bool _begun = false;
  int _frames = 0;

  /// Whether [dispose] has run.
  bool get isDisposed => _destroyed;
  bool _destroyed = false;

  /// How many frames [waitFrame] has handed out.
  int get framesWaited => _frames;

  /// Queues [event] for the next [pollEvents].
  void push(OpenXrEvent event) => _events.add(event);

  /// Queues a move to OpenXR's [state] (`OpenXrSessionStates`).
  void moveTo(int state) => push(OpenXrEvent.state(state));

  @override
  OpenXrSystemInfo create(OpenXrOpenRequest request) {
    calls.add('xrCreateInstance');
    final failure = failOpen;
    if (failure != null) throw failure;
    opened = request;
    _destroyed = false;
    return OpenXrSystemInfo(
      runtimeName: system.runtimeName,
      runtimeVersion: system.runtimeVersion,
      systemName: system.systemName,
      extensions: system.extensions.intersection(request.extensions),
      views: system.views,
      blendModes: system.blendModes,
      swapchainFormats: system.swapchainFormats,
      handTracking: system.handTracking,
      environmentDepth: system.environmentDepth,
      spaces: system.spaces,
      refreshRates: system.refreshRates,
    );
  }

  @override
  OpenXrSystemInfo createSession(OpenXrSessionCreate create) {
    calls.add('xrCreateSession');
    if (!system.spaces.contains(create.space)) {
      throw const OpenXrException(
        'xrCreateReferenceSpace',
        OpenXrException.referenceSpaceUnsupported,
      );
    }
    created = create;
    moveTo(OpenXrSessionStates.idle);
    moveTo(OpenXrSessionStates.ready);
    return system;
  }

  @override
  List<OpenXrEvent> pollEvents() {
    final events = List<OpenXrEvent>.of(_events);
    _events.clear();
    return events;
  }

  @override
  void beginSession() {
    calls.add('xrBeginSession');
    _begun = true;
    moveTo(OpenXrSessionStates.synchronized);
    moveTo(OpenXrSessionStates.visible);
    moveTo(OpenXrSessionStates.focused);
  }

  @override
  void requestExit() {
    calls.add('xrRequestExitSession');
    moveTo(OpenXrSessionStates.stopping);
  }

  @override
  void endSession() {
    calls.add('xrEndSession');
    _begun = false;
    moveTo(OpenXrSessionStates.idle);
    moveTo(OpenXrSessionStates.exiting);
  }

  @override
  Future<OpenXrFrameData> waitFrame() async {
    if (!_begun) throw StateError('xrWaitFrame before xrBeginSession');
    calls.add('xrWaitFrame');
    final index = _frames++;
    final frame = frameAt(index);
    final depth = created?.environmentDepth == true
        ? depthAt?.call(index)
        : null;
    if (depth == null) return frame;
    calls.add('xrAcquireEnvironmentDepthImageMETA');
    return OpenXrFrameData(
      displayTimeNanos: frame.displayTimeNanos,
      periodNanos: frame.periodNanos,
      views: frame.views,
      shouldRender: frame.shouldRender,
      head: frame.head,
      hands: frame.hands,
      depth: depth,
    );
  }

  @override
  void endFrame(OpenXrFrameEnd end) {
    calls.add('xrEndFrame');
    ended.add(end);
  }

  @override
  OpenXrSwapchainInfo createSwapchain(OpenXrSwapchainCreate create) {
    calls.add('xrCreateSwapchain');
    if (!system.swapchainFormats.contains(create.format)) {
      throw const OpenXrException(
        'xrCreateSwapchain',
        OpenXrException.swapchainFormatUnsupported,
      );
    }
    final swapchain = FakeOpenXrSwapchain._(swapchains.length, create, 3);
    swapchains.add(swapchain);
    return OpenXrSwapchainInfo(id: swapchain.id, imageCount: 3);
  }

  @override
  int acquireImage(OpenXrImageAcquire request) {
    final chain = swapchains[request.swapchain];
    if (chain.held != null) {
      throw const OpenXrException(
        'xrAcquireSwapchainImage',
        -1,
        detail: 'held',
      );
    }
    chain.acquired++;
    final index = chain._next;
    chain._next = (index + 1) % chain.imageCount;
    return chain.held = index;
  }

  @override
  NativeHandle? imageHandle(OpenXrImageRef image) => zeroCopyImages
      ? NativeHandle(
          NativeHandleKind.androidHardwareBuffer,
          0x1000 + image.swapchain * 16 + image.image,
        )
      : null;

  @override
  NativeHandle? swapchainFence(OpenXrSwapchainRef swapchain) => null;

  @override
  void writeImage(OpenXrImageWrite write) {
    final OpenXrImageWrite(:swapchain, :image, :layer, :texels) = write;
    final chain = swapchains[swapchain];
    if (chain.held != image) {
      throw StateError('image $image of swapchain $swapchain is not held');
    }
    chain._written[(image, layer)] = Uint8List.fromList(
      Uint8List.sublistView(texels),
    );
  }

  @override
  void releaseImage(OpenXrImageRelease release) {
    final chain = swapchains[release.swapchain];
    if (chain.held == null) {
      throw const OpenXrException(
        'xrReleaseSwapchainImage',
        -1,
        detail: 'not held',
      );
    }
    chain
      ..held = null
      ..releases.add(release.fenceValue);
  }

  @override
  void destroySwapchain(OpenXrSwapchainRef swapchain) {
    calls.add('xrDestroySwapchain');
    swapchains[swapchain.swapchain].destroyed = true;
  }

  @override
  void vibrate(OpenXrVibration vibration) {
    calls.add('xrApplyHapticFeedback');
    vibrations.add(vibration);
  }

  @override
  void dispose() {
    calls.add('xrDestroyInstance');
    _destroyed = true;
    _begun = false;
  }

  /// A standalone headset of the Quest 3 class: two views of 1680 × 1760,
  /// opaque, hands, passthrough by its layer, cylinders, 72 to 120 Hz; with
  /// [environmentDepth], the room's depth too (its extension enabled and
  /// the system measuring).
  static OpenXrSystemInfo quest({
    Set<OpenXrBlendMode> blendModes = const <OpenXrBlendMode>{
      OpenXrBlendMode.opaque,
    },
    Set<String>? extensions,
    Set<XrSpace>? spaces,
    bool environmentDepth = false,
  }) => OpenXrSystemInfo(
    runtimeName: 'Fake Oculus',
    runtimeVersion: '1.0.0',
    systemName: 'Fake Quest 3',
    extensions:
        extensions ??
        <String>{
          OpenXrExtensions.vulkan,
          OpenXrExtensions.androidCreateInstance,
          OpenXrExtensions.handTracking,
          OpenXrExtensions.passthrough,
          OpenXrExtensions.cylinderLayer,
          OpenXrExtensions.localFloor,
          OpenXrExtensions.refreshRate,
          if (environmentDepth) OpenXrExtensions.environmentDepth,
        },
    views: const <OpenXrViewSize>[
      OpenXrViewSize(recommendedWidth: 1680, recommendedHeight: 1760),
      OpenXrViewSize(recommendedWidth: 1680, recommendedHeight: 1760),
    ],
    blendModes: blendModes,
    swapchainFormats: <String>{
      TextureFormat.r8g8b8a8UNormIntSRGB.name,
      TextureFormat.b8g8r8a8UNormIntSRGB.name,
      TextureFormat.r8g8b8a8UNormInt.name,
      TextureFormat.b8g8r8a8UNormInt.name,
    },
    handTracking: true,
    environmentDepth: environmentDepth,
    spaces: spaces,
    refreshRates: const <double>[72, 90, 120],
  );

  /// Frame [index] of a headset at 90 Hz from 100 s: a head at 1.6 m
  /// looking down −z, two eyes 64 mm apart with a headset's asymmetric
  /// angles.
  static OpenXrFrameData standardFrame(int index) {
    final head = RigidPose(
      position: Vector3(0.0, 1.6, 0.0),
      orientation: Quaternion.identity(),
    );
    return OpenXrFrameData(
      displayTimeNanos: 100000000000 + index * 11111111,
      periodNanos: 11111111,
      head: head,
      views: <XrView>[
        for (final (i, x) in <(int, double)>[(0, -0.032), (1, 0.032)])
          XrView(
            index: i,
            pose: RigidPose(
              position: Vector3(x, 1.6, 0.0),
              orientation: Quaternion.identity(),
            ),
            fieldOfView: i == 0
                ? const XrFieldOfView(
                    left: -0.94,
                    right: 0.79,
                    up: 0.87,
                    down: -0.96,
                  )
                : const XrFieldOfView(
                    left: -0.79,
                    right: 0.94,
                    up: 0.87,
                    down: -0.96,
                  ),
          ),
      ],
    );
  }
}

/// One layer of a [FakeOpenXrSwapchain]'s image, with the bytes last
/// written into it.
final class FakeOpenXrLayer {
  /// [layer] of [image], holding [bytes].
  const FakeOpenXrLayer({
    required this.image,
    required this.layer,
    required this.bytes,
  });

  /// The image's index in the swapchain.
  final int image;

  /// The layer: the eye, for a projection's array image.
  final int layer;

  /// The bytes last written.
  final Uint8List bytes;
}
