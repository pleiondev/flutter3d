/// [OpenXrRuntime] over the shim in `csrc/`: the OpenXR loader through
/// dart:ffi.
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter3d_app/flutter3d_app.dart'
    show XrFieldOfView, XrSpace, XrView;
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show RigidPose;
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show NativeHandle, TextureFormat;
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show XrControl, XrControlReading, XrHand;
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import '../openxr_runtime.dart';
import 'openxr_bindings.dart';

/// The swapchain formats the shim names, by `TextureFormat.name`.
final Map<String, int> _formatBits = <String, int>{
  TextureFormat.r8g8b8a8UNormInt.name: f3dXrFormatRgba8,
  TextureFormat.r8g8b8a8UNormIntSRGB.name: f3dXrFormatRgba8Srgb,
  TextureFormat.b8g8r8a8UNormInt.name: f3dXrFormatBgra8,
  TextureFormat.b8g8r8a8UNormIntSRGB.name: f3dXrFormatBgra8Srgb,
};

/// The OpenXR loader of this platform, through the package's shim.
///
/// **Every image goes in by copy.** The shim's graphics binding is a
/// Vulkan device the runtime makes for itself, which no backend of the
/// engine draws on, so [imageHandle] hands out nothing and each frame is
/// written into the runtime's image ([writeImage]): 2K's copy through host
/// memory. A backend that draws on the runtime's own device is what the
/// zero-copy half of `OpenXrSwapchain` waits for.
///
/// `xrWaitFrame` blocks for the headset's pace, so the shim calls it on a
/// thread of its own and [waitFrame] completes when that thread says so.
final class NativeOpenXrRuntime extends OpenXrRuntime {
  /// A runtime over the platform's loader; [loaderPath] names another.
  NativeOpenXrRuntime({this.loaderPath});

  /// The loader's file, or null for the platform's own.
  final String? loaderPath;

  Pointer<F3dXr> _xr = nullptr;
  OpenXrSystemInfo? _system;
  NativeCallable<Void Function(Int32)>? _ready;
  Completer<int>? _waiting;
  Pointer<Uint8> _staging = nullptr;
  int _stagingLength = 0;
  Pointer<Uint16> _depthTexels = nullptr;
  int _depthTexelCount = 0;

  Pointer<F3dXr> get _live {
    final xr = _xr;
    if (xr == nullptr) throw StateError('the OpenXR runtime is not open');
    return xr;
  }

  OpenXrException _failure(String call, int result) {
    final last = _xr == nullptr
        ? call
        : f3d_xr_last_call(_xr).cast<Utf8>().toDartString();
    return OpenXrException(last.isEmpty ? call : last, result);
  }

  void _check(String call, int result) {
    if (result < 0) throw _failure(call, result);
  }

  @override
  OpenXrSystemInfo create(OpenXrOpenRequest request) {
    if (_xr != nullptr) return _system!;
    final int abi;
    try {
      abi = f3d_xr_abi_version();
    } on Object catch (error, stack) {
      Error.throwWithStackTrace(
        OpenXrException(
          'f3d_xr_create',
          OpenXrException.runtimeUnavailable,
          detail: 'the OpenXR shim was not built for this platform: $error',
        ),
        stack,
      );
    }
    if (abi != openXrAbiVersion) {
      throw OpenXrException(
        'f3d_xr_abi_version',
        OpenXrException.runtimeUnavailable,
        detail: 'the shim is ABI $abi, these bindings $openXrAbiVersion',
      );
    }
    final path = loaderPath;
    final pathPointer = path == null ? nullptr : path.toNativeUtf8();
    try {
      _xr = f3d_xr_create(pathPointer.cast());
    } finally {
      if (pathPointer != nullptr) malloc.free(pathPointer);
    }
    if (_xr == nullptr) {
      throw const OpenXrException(
        'f3d_xr_create',
        OpenXrException.runtimeUnavailable,
        detail: 'there is no OpenXR loader or no Vulkan on this machine',
      );
    }
    final names = request.extensions.toList();
    final name = request.applicationName.toNativeUtf8();
    final list = malloc<Pointer<Char>>(names.isEmpty ? 1 : names.length);
    final out = calloc<F3dXrSystem>();
    try {
      for (var i = 0; i < names.length; i++) {
        list[i] = names[i].toNativeUtf8().cast();
      }
      final result = f3d_xr_open(
        _xr,
        name.cast(),
        request.applicationVersion,
        list,
        names.length,
        out,
      );
      if (result < 0) {
        final failure = _failure('xrCreateInstance', result);
        f3d_xr_destroy(_xr);
        _xr = nullptr;
        throw failure;
      }
      final enabled = <String>{
        for (final extension in names)
          if (_enabled(extension)) extension,
      };
      return _system = _systemOf(out.ref, enabled, sessionFacts: false);
    } finally {
      for (var i = 0; i < names.length; i++) {
        malloc.free(list[i]);
      }
      malloc
        ..free(list)
        ..free(name);
      calloc.free(out);
    }
  }

  bool _enabled(String extension) {
    final name = extension.toNativeUtf8();
    try {
      return f3d_xr_extension_enabled(_xr, name.cast()) != 0;
    } finally {
      malloc.free(name);
    }
  }

  OpenXrSystemInfo _systemOf(
    F3dXrSystem system,
    Set<String> enabled, {
    required bool sessionFacts,
  }) {
    final base = _system;
    return OpenXrSystemInfo(
      runtimeName: base?.runtimeName ?? _text(system.runtime_name, 128),
      runtimeVersion: base?.runtimeVersion ?? _text(system.runtime_version, 32),
      systemName: base?.systemName ?? _text(system.system_name, 256),
      extensions: enabled,
      views:
          base?.views ??
          <OpenXrViewSize>[
            for (var i = 0; i < system.view_count; i++)
              OpenXrViewSize(
                recommendedWidth: system.recommended_width[i],
                recommendedHeight: system.recommended_height[i],
                maxWidth: system.max_width[i],
                maxHeight: system.max_height[i],
              ),
          ],
      blendModes:
          base?.blendModes ??
          <OpenXrBlendMode>{
            for (final mode in OpenXrBlendMode.values)
              if (system.blend_modes & (1 << mode.code) != 0) mode,
          },
      handTracking: base?.handTracking ?? system.hand_tracking != 0,
      environmentDepth:
          base?.environmentDepth ?? f3d_xr_depth_supported(_xr) != 0,
      swapchainFormats: sessionFacts
          ? <String>{
              for (final MapEntry(key: name, value: bit) in _formatBits.entries)
                if (system.formats & bit != 0) name,
            }
          : const <String>{},
      spaces: sessionFacts
          ? <XrSpace>{
              for (final (i, space) in XrSpace.values.indexed)
                if (system.spaces & (1 << i) != 0) space,
            }
          : const <XrSpace>{},
      refreshRates: sessionFacts
          ? <double>[
              for (var i = 0; i < system.refresh_rate_count; i++)
                system.refresh_rates[i],
            ]
          : const <double>[],
    );
  }

  static String _text(Array<Uint8> bytes, int length) {
    final codes = <int>[];
    for (var i = 0; i < length && bytes[i] != 0; i++) {
      codes.add(bytes[i]);
    }
    return String.fromCharCodes(codes);
  }

  @override
  OpenXrSystemInfo createSession(OpenXrSessionCreate create) {
    final space = XrSpace.values.indexOf(create.space);
    if (space < 0) {
      throw OpenXrException(
        'xrCreateReferenceSpace',
        OpenXrException.referenceSpaceUnsupported,
        detail: 'the shim names no ${create.space.name} space',
      );
    }
    final facts = calloc<F3dXrSystem>();
    try {
      _check(
        'xrCreateSession',
        f3d_xr_create_session(
          _live,
          space,
          create.blendMode.code,
          create.hands ? 1 : 0,
          create.passthrough ? 1 : 0,
          create.refreshRate ?? 0.0,
          facts,
        ),
      );
      if (create.environmentDepth) _startDepth();
      return _system = _systemOf(
        facts.ref,
        _system!.extensions,
        sessionFacts: true,
      );
    } finally {
      calloc.free(facts);
    }
  }

  /// Starts the room's depth and makes the buffer its texels come back in:
  /// both layers of one image.
  void _startDepth() {
    final width = calloc<Int32>();
    final height = calloc<Int32>();
    try {
      _check(
        'xrCreateEnvironmentDepthProviderMETA',
        f3d_xr_depth_start(_live, width, height),
      );
      _depthTexelCount = width.value * height.value * 2;
      _depthTexels = malloc<Uint16>(_depthTexelCount);
    } finally {
      calloc
        ..free(width)
        ..free(height);
    }
  }

  /// The depth image for [displayTimeNanos], or null where the depth was
  /// not started or no newer image was ready.
  OpenXrDepthImage? _acquireDepth(int displayTimeNanos) {
    final texels = _depthTexels;
    if (texels == nullptr) return null;
    final out = calloc<F3dXrDepth>();
    try {
      final result = f3d_xr_depth_acquire(
        _live,
        displayTimeNanos,
        out,
        texels,
        _depthTexelCount,
      );
      _check('xrAcquireEnvironmentDepthImageMETA', result);
      if (result == 0) return null;
      return depthOf(out.ref, texels.asTypedList(_depthTexelCount));
    } finally {
      calloc.free(out);
    }
  }

  /// The image [depth] describes, its layers cut from [texels], which
  /// holds them one after the other.
  static OpenXrDepthImage depthOf(F3dXrDepth depth, Uint16List texels) {
    final layer = depth.width * depth.height;
    return OpenXrDepthImage(
      width: depth.width,
      height: depth.height,
      nearZ: depth.near_z,
      farZ: depth.far_z,
      views: <OpenXrDepthView>[
        for (var i = 0; i < depth.view_count && i < 2; i++)
          OpenXrDepthView(
            pose: _pose(depth.view_poses[i])!,
            fieldOfView: XrFieldOfView(
              left: depth.view_fovs[i].left,
              right: depth.view_fovs[i].right,
              up: depth.view_fovs[i].up,
              down: depth.view_fovs[i].down,
            ),
            texels: Uint16List.fromList(
              texels.sublist(i * layer, (i + 1) * layer),
            ),
          ),
      ],
    );
  }

  @override
  List<OpenXrEvent> pollEvents() {
    final kind = calloc<Int32>();
    final state = calloc<Int32>();
    final rate = calloc<Float>();
    try {
      final events = <OpenXrEvent>[];
      while (true) {
        final result = f3d_xr_poll_event(_live, kind, state, rate);
        _check('xrPollEvent', result);
        if (result == 0) return events;
        final kinds = OpenXrEventKind.values;
        final which = kind.value >= 0 && kind.value < kinds.length
            ? kinds[kind.value]
            : OpenXrEventKind.other;
        events.add(
          OpenXrEvent(
            which,
            state: which == OpenXrEventKind.sessionStateChanged
                ? state.value
                : null,
            refreshRate: which == OpenXrEventKind.refreshRateChanged
                ? rate.value
                : null,
          ),
        );
      }
    } finally {
      calloc
        ..free(kind)
        ..free(state)
        ..free(rate);
    }
  }

  @override
  void beginSession() => _check('xrBeginSession', f3d_xr_begin_session(_live));

  @override
  void requestExit() =>
      _check('xrRequestExitSession', f3d_xr_request_exit(_live));

  @override
  void endSession() => _check('xrEndSession', f3d_xr_end_session(_live));

  @override
  Future<OpenXrFrameData> waitFrame() async {
    final ready = _ready ??= NativeCallable<Void Function(Int32)>.listener(
      _frameReady,
    );
    final waiting = _waiting = Completer<int>();
    _check('xrWaitFrame', f3d_xr_wait_frame(_live, ready.nativeFunction));
    final result = await waiting.future;
    _check('xrWaitFrame', result);
    final out = calloc<F3dXrFrame>();
    try {
      _check('xrLocateViews', f3d_xr_locate(_live, out));
      final frame = frameOf(out.ref);
      final depth = _acquireDepth(frame.displayTimeNanos);
      if (depth == null) return frame;
      return OpenXrFrameData(
        displayTimeNanos: frame.displayTimeNanos,
        periodNanos: frame.periodNanos,
        shouldRender: frame.shouldRender,
        views: frame.views,
        head: frame.head,
        hands: frame.hands,
        depth: depth,
      );
    } finally {
      calloc.free(out);
    }
  }

  void _frameReady(int result) {
    final waiting = _waiting;
    _waiting = null;
    waiting?.complete(result);
  }

  /// The frame [frame] describes, in the engine's types.
  static OpenXrFrameData frameOf(F3dXrFrame frame) => OpenXrFrameData(
    displayTimeNanos: frame.display_time,
    periodNanos: frame.period,
    shouldRender: frame.should_render != 0,
    views: <XrView>[
      for (var i = 0; i < frame.view_count && i < 2; i++)
        XrView(
          index: i,
          pose: _pose(frame.view_poses[i])!,
          fieldOfView: XrFieldOfView(
            left: frame.view_fovs[i].left,
            right: frame.view_fovs[i].right,
            up: frame.view_fovs[i].up,
            down: frame.view_fovs[i].down,
          ),
        ),
    ],
    head: _pose(frame.head),
    hands: <XrHand, OpenXrHandData>{
      for (final (i, hand) in <XrHand>[XrHand.left, XrHand.right].indexed)
        hand: _hand(frame.hands[i]),
    },
  );

  static OpenXrHandData _hand(F3dXrHand hand) {
    final profile = _text(hand.profile, 64);
    return OpenXrHandData(
      grip: _pose(hand.grip),
      aim: _pose(hand.aim),
      profile: profile.isEmpty ? null : profile,
      controls: <XrControl, XrControlReading>{
        for (var c = 0; c < 11 && c < XrControl.values.length; c++)
          XrControl.values[c]: XrControlReading(
            pressed: hand.controls[c].pressed != 0,
            touched: hand.controls[c].touched != 0,
            value: hand.controls[c].value,
            x: hand.controls[c].x,
            y: hand.controls[c].y,
          ),
      },
      joints: hand.tracked == 0
          ? null
          : <RigidPose?>[for (var j = 0; j < 26; j++) _pose(hand.joints[j])],
    );
  }

  static RigidPose? _pose(F3dXrPose pose) => pose.valid == 0
      ? null
      : RigidPose(
          position: Vector3(pose.px, pose.py, pose.pz),
          orientation: Quaternion(pose.qx, pose.qy, pose.qz, pose.qw),
        );

  static void _poseInto(F3dXrPose out, RigidPose pose) {
    final p = pose.position;
    final q = pose.orientation;
    out
      ..px = p.x
      ..py = p.y
      ..pz = p.z
      ..qx = q.x
      ..qy = q.y
      ..qz = q.z
      ..qw = q.w
      ..valid = 1;
  }

  @override
  void endFrame(OpenXrFrameEnd end) {
    final count = end.layers.length;
    final layers = calloc<F3dXrLayer>(count == 0 ? 1 : count);
    try {
      for (final (i, submit) in end.layers.indexed) {
        final layer = layers[i]..swapchain = -1;
        switch (submit) {
          case OpenXrProjectionSubmit():
            layer
              ..kind = f3dXrLayerProjection
              ..swapchain = submit.swapchain
              ..width = submit.width
              ..height = submit.height
              ..view_count = submit.views.length.clamp(0, 2);
            for (var v = 0; v < layer.view_count; v++) {
              final view = submit.views[v];
              _poseInto(layer.view_poses[v], view.pose);
              layer.view_fovs[v]
                ..left = view.fieldOfView.left
                ..right = view.fieldOfView.right
                ..up = view.fieldOfView.up
                ..down = view.fieldOfView.down;
            }
          case OpenXrQuadSubmit():
            layer
              ..kind = f3dXrLayerQuad
              ..swapchain = submit.swapchain
              ..size_x = submit.width
              ..size_y = submit.height;
            _poseInto(layer.pose, submit.pose);
          case OpenXrCylinderSubmit():
            layer
              ..kind = f3dXrLayerCylinder
              ..swapchain = submit.swapchain
              ..radius = submit.radius
              ..central_angle = submit.centralAngle
              ..size_y = submit.height;
            _poseInto(layer.pose, submit.pose);
          case OpenXrPassthroughSubmit():
            layer.kind = f3dXrLayerPassthrough;
          default:
            throw UnsupportedError('the shim composes no $submit yet');
        }
      }
      _check(
        'xrEndFrame',
        f3d_xr_end_frame(
          _live,
          end.displayTimeNanos,
          end.blendMode.code,
          layers,
          count,
        ),
      );
    } finally {
      calloc.free(layers);
    }
  }

  @override
  OpenXrSwapchainInfo createSwapchain(OpenXrSwapchainCreate create) {
    final format = _formatBits[create.format];
    if (format == null) {
      throw OpenXrException(
        'xrCreateSwapchain',
        OpenXrException.swapchainFormatUnsupported,
        detail: 'the shim names no ${create.format} format',
      );
    }
    final images = calloc<Int32>();
    try {
      final id = f3d_xr_create_swapchain(
        _live,
        create.width,
        create.height,
        create.arraySize,
        format,
        images,
      );
      _check('xrCreateSwapchain', id);
      return OpenXrSwapchainInfo(id: id, imageCount: images.value);
    } finally {
      calloc.free(images);
    }
  }

  @override
  int acquireImage(OpenXrImageAcquire request) {
    final index = f3d_xr_acquire(_live, request.swapchain);
    _check('xrAcquireSwapchainImage', index);
    return index;
  }

  @override
  NativeHandle? imageHandle(OpenXrImageRef image) => null;

  @override
  NativeHandle? swapchainFence(OpenXrSwapchainRef swapchain) => null;

  @override
  void writeImage(OpenXrImageWrite write) {
    final OpenXrImageWrite(:swapchain, :image, :layer, :texels) = write;
    final length = texels.lengthInBytes;
    if (length > _stagingLength) {
      if (_staging != nullptr) malloc.free(_staging);
      _staging = malloc<Uint8>(length);
      _stagingLength = length;
    }
    _staging.asTypedList(length).setAll(0, Uint8List.sublistView(texels));
    _check(
      'f3d_xr_write',
      f3d_xr_write(_live, swapchain, image, layer, _staging, length),
    );
  }

  @override
  void releaseImage(OpenXrImageRelease release) => _check(
    'xrReleaseSwapchainImage',
    f3d_xr_release(_live, release.swapchain),
  );

  @override
  void destroySwapchain(OpenXrSwapchainRef swapchain) {
    if (_xr != nullptr) f3d_xr_destroy_swapchain(_xr, swapchain.swapchain);
  }

  @override
  void vibrate(OpenXrVibration vibration) {
    final hand = vibration.hand == XrHand.left
        ? 0
        : vibration.hand == XrHand.right
        ? 1
        : -1;
    if (hand < 0) return;
    _check(
      'xrApplyHapticFeedback',
      f3d_xr_vibrate(
        _live,
        hand,
        vibration.amplitude,
        vibration.durationNanos,
        vibration.frequency ?? 0.0,
      ),
    );
  }

  @override
  void dispose() {
    final xr = _xr;
    _xr = nullptr;
    if (xr != nullptr) f3d_xr_destroy(xr);
    _ready?.close();
    _ready = null;
    _waiting?.complete(OpenXrException.sessionLost);
    _waiting = null;
    if (_staging != nullptr) malloc.free(_staging);
    _staging = nullptr;
    _stagingLength = 0;
    if (_depthTexels != nullptr) malloc.free(_depthTexels);
    _depthTexels = nullptr;
    _depthTexelCount = 0;
  }
}
