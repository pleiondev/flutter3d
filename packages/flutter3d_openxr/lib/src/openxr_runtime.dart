// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The OpenXR loader as the session sees it: one call for each step of
/// OpenXR's own lifecycle, in the engine's types.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_app/flutter3d_app.dart'
    show XrFieldOfView, XrSpace, XrView;
import 'package:flutter3d_core/flutter3d_core.dart' show EnvironmentDepth;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show CapabilityException, RigidPose;
import 'package:flutter3d_hardware/flutter3d_hardware.dart' show NativeHandle;
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show XrControl, XrControlReading, XrHand;

import 'native/native_runtime.dart';

/// What an OpenXR runtime composes the projection over: OpenXR's
/// `XrEnvironmentBlendMode`.
///
/// **Open.** A runtime extension may name another (a vendor's passthrough
/// mode), so this is a class with constants.
final class OpenXrBlendMode {
  const OpenXrBlendMode._(this.name, this.code);

  /// The scene alone, the room hidden: a VR headset's mode.
  static const OpenXrBlendMode opaque = OpenXrBlendMode._('opaque', 1);

  /// The scene added to the room's light, black being clear: an optical
  /// see-through display.
  static const OpenXrBlendMode additive = OpenXrBlendMode._('additive', 2);

  /// The scene over the room by its alpha: a headset's cameras behind it.
  static const OpenXrBlendMode alphaBlend = OpenXrBlendMode._('alphaBlend', 3);

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<OpenXrBlendMode> values = <OpenXrBlendMode>[
    opaque,
    additive,
    alphaBlend,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static OpenXrBlendMode? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The value OpenXR numbers [code], or null for one this version does not
  /// know.
  static OpenXrBlendMode? byCode(int code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }

  /// The stable name, and the wire name. Never renamed within a major.
  final String name;

  /// OpenXR's number for it.
  final int code;

  /// Whether the room shows through: what immersive AR needs.
  bool get showsRoom => this != opaque;

  @override
  String toString() => 'OpenXrBlendMode.$name';
}

/// What a session asks the loader for before anything else:
/// `xrCreateInstance` and `xrGetSystem`.
final class OpenXrOpenRequest {
  /// An instance for [applicationName], enabling those of [extensions] the
  /// runtime has.
  const OpenXrOpenRequest({
    required this.applicationName,
    this.applicationVersion = 1,
    this.extensions = const <String>{},
  });

  /// The name the runtime shows for the app.
  final String applicationName;

  /// The app's own version number.
  final int applicationVersion;

  /// The extensions asked for, enabled where the runtime lists them.
  final Set<String> extensions;
}

/// The size of one view's image a runtime recommends:
/// `XrViewConfigurationView`.
final class OpenXrViewSize {
  /// [recommendedWidth] × [recommendedHeight], at most [maxWidth] ×
  /// [maxHeight].
  const OpenXrViewSize({
    required this.recommendedWidth,
    required this.recommendedHeight,
    int? maxWidth,
    int? maxHeight,
  }) : maxWidth = maxWidth ?? recommendedWidth,
       maxHeight = maxHeight ?? recommendedHeight;

  /// Pixels across the runtime would like.
  final int recommendedWidth;

  /// Pixels down the runtime would like.
  final int recommendedHeight;

  /// The most it takes across.
  final int maxWidth;

  /// The most it takes down.
  final int maxHeight;
}

/// What an opened runtime is and has: the instance's properties, the
/// system's, and the extensions enabled.
final class OpenXrSystemInfo {
  /// A runtime called [runtimeName] driving [systemName].
  OpenXrSystemInfo({
    required this.runtimeName,
    required this.systemName,
    required Set<String> extensions,
    required List<OpenXrViewSize> views,
    required Set<OpenXrBlendMode> blendModes,
    required Set<String> swapchainFormats,
    this.runtimeVersion = '',
    this.handTracking = false,
    this.environmentDepth = false,
    Set<XrSpace>? spaces,
    List<double> refreshRates = const <double>[],
  }) : extensions = Set<String>.unmodifiable(extensions),
       views = List<OpenXrViewSize>.unmodifiable(views),
       blendModes = Set<OpenXrBlendMode>.unmodifiable(blendModes),
       swapchainFormats = Set<String>.unmodifiable(swapchainFormats),
       spaces = Set<XrSpace>.unmodifiable(
         spaces ??
             const <XrSpace>{
               XrSpace.viewer,
               XrSpace.local,
               XrSpace.localFloor,
               XrSpace.stage,
             },
       ),
       refreshRates = List<double>.unmodifiable(refreshRates);

  /// `XrInstanceProperties.runtimeName`: `Oculus`, `SteamVR/OpenXR`.
  final String runtimeName;

  /// The runtime's version, as it writes it.
  final String runtimeVersion;

  /// `XrSystemProperties.systemName`: `Meta Quest 3`.
  final String systemName;

  /// The extensions enabled on the instance: those asked for that the
  /// runtime has.
  final Set<String> extensions;

  /// One per view of the primary stereo configuration, left eye first.
  final List<OpenXrViewSize> views;

  /// What the runtime composes over (`xrEnumerateEnvironmentBlendModes`).
  final Set<OpenXrBlendMode> blendModes;

  /// The image formats the runtime's swapchains take, by
  /// `TextureFormat.name` (`r8g8b8a8UNormInt`, `b8g8r8a8UNormInt`): those of
  /// `xrEnumerateSwapchainFormats` the engine has a name for.
  final Set<String> swapchainFormats;

  /// Whether the system tracks hands (`XrSystemHandTrackingPropertiesEXT`).
  final bool handTracking;

  /// Whether the system measures the room's depth
  /// (`XrSystemEnvironmentDepthPropertiesMETA.supportsEnvironmentDepth`,
  /// asked where `XR_META_environment_depth` is enabled).
  final bool environmentDepth;

  /// The reference spaces it makes (`xrEnumerateReferenceSpaces`).
  final Set<XrSpace> spaces;

  /// The display's refresh rates, hertz, where the runtime lists them
  /// (`XR_FB_display_refresh_rate`); empty where it does not.
  final List<double> refreshRates;
}

/// How a session is made: `xrCreateSession` and the spaces, actions and
/// features beside it.
final class OpenXrSessionCreate {
  /// A session whose poses are in [space], composing over [blendMode].
  const OpenXrSessionCreate({
    required this.space,
    this.blendMode = OpenXrBlendMode.opaque,
    this.hands = false,
    this.passthrough = false,
    this.refreshRate,
    this.environmentDepth = false,
  });

  /// Whether to start the room's depth (`XR_META_environment_depth`: its
  /// provider and swapchain), so each frame carries the latest image
  /// ([OpenXrFrameData.depth]).
  final bool environmentDepth;

  /// The reference space the frames are located in.
  final XrSpace space;

  /// What the projection is composed over.
  final OpenXrBlendMode blendMode;

  /// Whether to track hands (`xrCreateHandTrackerEXT`, both hands).
  final bool hands;

  /// Whether to start the cameras' passthrough layer (`XR_FB_passthrough`)
  /// under an opaque blend mode.
  final bool passthrough;

  /// The refresh rate to ask the display for, hertz; null for the
  /// runtime's own.
  final double? refreshRate;
}

/// An event from `xrPollEvent`, in the shape the session reads.
///
/// **Open.** A runtime extension's events arrive as [OpenXrEventKind]s the
/// session passes over.
final class OpenXrEvent {
  /// An event of [kind]; [state] for a session state change.
  const OpenXrEvent(this.kind, {this.state, this.refreshRate});

  /// The session moved to OpenXR's [state] (`XrSessionState`, as a number).
  const OpenXrEvent.state(int state)
    : this(OpenXrEventKind.sessionStateChanged, state: state);

  /// What happened.
  final OpenXrEventKind kind;

  /// The new `XrSessionState` of a [OpenXrEventKind.sessionStateChanged].
  final int? state;

  /// The new rate of a [OpenXrEventKind.refreshRateChanged], hertz.
  final double? refreshRate;
}

/// What an [OpenXrEvent] says happened.
final class OpenXrEventKind {
  const OpenXrEventKind._(this.name);

  /// `XrEventDataSessionStateChanged`.
  static const OpenXrEventKind sessionStateChanged = OpenXrEventKind._(
    'sessionStateChanged',
  );

  /// `XrEventDataInstanceLossPending`: the runtime is going away.
  static const OpenXrEventKind instanceLossPending = OpenXrEventKind._(
    'instanceLossPending',
  );

  /// `XrEventDataInteractionProfileChanged`: a controller was picked up or
  /// put down.
  static const OpenXrEventKind interactionProfileChanged = OpenXrEventKind._(
    'interactionProfileChanged',
  );

  /// `XrEventDataReferenceSpaceChangePending`: the play area moved.
  static const OpenXrEventKind referenceSpaceChanging = OpenXrEventKind._(
    'referenceSpaceChanging',
  );

  /// `XrEventDataDisplayRefreshRateChangedFB`.
  static const OpenXrEventKind refreshRateChanged = OpenXrEventKind._(
    'refreshRateChanged',
  );

  /// An event this version has no name for.
  static const OpenXrEventKind other = OpenXrEventKind._('other');

  /// Every value this version names, in declaration order.
  static const List<OpenXrEventKind> values = <OpenXrEventKind>[
    sessionStateChanged,
    instanceLossPending,
    interactionProfileChanged,
    referenceSpaceChanging,
    refreshRateChanged,
    other,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static OpenXrEventKind? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name.
  final String name;

  @override
  String toString() => 'OpenXrEventKind.$name';
}

/// OpenXR's `XrSessionState` numbers, as [OpenXrEvent.state] carries them.
abstract final class OpenXrSessionStates {
  /// `XR_SESSION_STATE_IDLE`.
  static const int idle = 1;

  /// `XR_SESSION_STATE_READY`: `xrBeginSession` may be called.
  static const int ready = 2;

  /// `XR_SESSION_STATE_SYNCHRONIZED`: frames are paced but not shown.
  static const int synchronized = 3;

  /// `XR_SESSION_STATE_VISIBLE`.
  static const int visible = 4;

  /// `XR_SESSION_STATE_FOCUSED`.
  static const int focused = 5;

  /// `XR_SESSION_STATE_STOPPING`: `xrEndSession` must be called.
  static const int stopping = 6;

  /// `XR_SESSION_STATE_LOSS_PENDING`.
  static const int lossPending = 7;

  /// `XR_SESSION_STATE_EXITING`: the session may be destroyed.
  static const int exiting = 8;
}

/// One hand's controller or tracked hand, as one frame located it.
final class OpenXrHandData {
  /// What was found for one hand; null where it was not tracked.
  OpenXrHandData({
    this.grip,
    this.aim,
    this.profile,
    Map<XrControl, XrControlReading> controls =
        const <XrControl, XrControlReading>{},
    List<RigidPose?>? joints,
  }) : controls = Map<XrControl, XrControlReading>.unmodifiable(controls),
       joints = joints == null ? null : List<RigidPose?>.unmodifiable(joints);

  /// The grip pose, where the controller was located.
  final RigidPose? grip;

  /// The aim pose.
  final RigidPose? aim;

  /// The interaction profile's last part (`oculus-touch-v3`), or null when
  /// no controller is bound to the hand.
  final String? profile;

  /// What each control read.
  final Map<XrControl, XrControlReading> controls;

  /// The 26 joints of `XR_EXT_hand_tracking` in its order, each null where
  /// it was not located; null when the hand was not tracked at all.
  final List<RigidPose?>? joints;
}

/// What the runtime said about one frame: `xrWaitFrame`'s state, the views
/// `xrLocateViews` placed, and the head, controllers and hands located for
/// the frame's display time.
final class OpenXrFrameData {
  /// A frame shown at [displayTimeNanos].
  OpenXrFrameData({
    required this.displayTimeNanos,
    required this.periodNanos,
    required List<XrView> views,
    this.shouldRender = true,
    this.head,
    Map<XrHand, OpenXrHandData> hands = const <XrHand, OpenXrHandData>{},
    this.depth,
  }) : views = List<XrView>.unmodifiable(views),
       hands = Map<XrHand, OpenXrHandData>.unmodifiable(hands);

  /// `XrFrameState.predictedDisplayTime`, nanoseconds on the runtime's
  /// clock: what `xrEndFrame` is handed back.
  final int displayTimeNanos;

  /// `XrFrameState.predictedDisplayPeriod`, nanoseconds.
  final int periodNanos;

  /// `XrFrameState.shouldRender`.
  final bool shouldRender;

  /// The views, left eye first, in the session's space.
  final List<XrView> views;

  /// The viewer's pose in the session's space, where it was located.
  final RigidPose? head;

  /// The left and right hands, where anything of them was found.
  final Map<XrHand, OpenXrHandData> hands;

  /// The room's depth acquired for this frame
  /// (`xrAcquireEnvironmentDepthImageMETA`), or null where the session did
  /// not start it or no newer image was ready: the runtime measures at its
  /// own rate, slower than the display's.
  final OpenXrDepthImage? depth;
}

/// One view of an [OpenXrDepthImage]: where the depth camera stood, how
/// wide it saw, and what it measured.
final class OpenXrDepthView {
  /// [texels] seen from [pose] through [fieldOfView].
  OpenXrDepthView({
    required this.pose,
    required this.fieldOfView,
    required this.texels,
  });

  /// `XrEnvironmentDepthImageViewMETA.pose`, in the session's space.
  final RigidPose pose;

  /// `XrEnvironmentDepthImageViewMETA.fov`.
  final XrFieldOfView fieldOfView;

  /// The layer's depths as the runtime stores them: unsigned 16-bit
  /// normalised window depths of a projection through [fieldOfView]
  /// between the image's near and far planes, row-major.
  final Uint16List texels;
}

/// The room's depth as an OpenXR runtime hands it out
/// (`XrEnvironmentDepthImageMETA`): one 16-bit layer per eye, the planes of
/// the projection that wrote them, and each layer's view.
///
/// **What the occlusion pass reads is made here** ([toEnvironmentDepths]):
/// each texel back to metres along its view's axis, and each layer placed
/// on its eye by the angles of both, so the runtime's own projection never
/// reaches the renderer.
final class OpenXrDepthImage {
  /// [views], each [width] × [height], written between [nearZ] and [farZ]
  /// metres.
  OpenXrDepthImage({
    required this.width,
    required this.height,
    required this.nearZ,
    required this.farZ,
    required List<OpenXrDepthView> views,
    this.rowsFromTop = false,
  }) : views = List<OpenXrDepthView>.unmodifiable(views) {
    for (final view in this.views) {
      if (view.texels.length != width * height) {
        throw ArgumentError(
          'a depth layer of ${width}x$height holds ${width * height} texels, '
          'not ${view.texels.length}',
        );
      }
    }
  }

  /// Texels across a layer.
  final int width;

  /// Texels down a layer.
  final int height;

  /// The near plane, metres.
  final double nearZ;

  /// The far plane, metres; infinity for a projection with none, which is
  /// what Meta's runtime hands out.
  final double farZ;

  /// One per eye, the left first.
  final List<OpenXrDepthView> views;

  /// Whether the first row is the top of the view. False by default: the
  /// extension defines the image through OpenGL's projection, whose first
  /// row is the bottom.
  final bool rowsFromTop;

  /// The metres along the view axis a stored [texel] stands for: infinity
  /// for the far plane (nothing measured nearer), as `EnvironmentDepth`
  /// says nothing there occludes.
  double metersOf(int texel) {
    final window = texel / 65535.0;
    if (window >= 1.0) return double.infinity;
    final ndc = window * 2.0 - 1.0;
    if (farZ.isInfinite) return 2.0 * nearZ / (1.0 - ndc);
    return 2.0 * nearZ * farZ / (farZ + nearZ - ndc * (farZ - nearZ));
  }

  /// Each layer as the depth the occlusion pass hides [eyes] by, one per
  /// eye: in metres, for the view of the same index, placed on it by the
  /// two fields of view (`EnvironmentDepth.fromView`).
  ///
  /// **The angles alone place it.** The depth camera's pose is the eye's
  /// within millimetres and a frame or two, so a layer is taken as seen
  /// from its eye, and only a field wider or narrower than the eye's, or
  /// off its axis, moves where a pixel reads. A layer with no eye of its
  /// index is left out.
  List<EnvironmentDepth> toEnvironmentDepths(List<XrView> eyes) =>
      <EnvironmentDepth>[
        for (final (i, layer) in views.indexed)
          if (i < eyes.length)
            EnvironmentDepth(
              width: width,
              height: height,
              view: eyes[i].index,
              distances: Float32List.fromList(<double>[
                for (final texel in layer.texels) metersOf(texel),
              ]),
              fromView: _placement(eyes[i].fieldOfView, layer.fieldOfView),
            ),
      ];

  /// The two affine rows taking [eye]'s u and v, nought to one from its top
  /// left, to the layer's of [depth]: through the tangents of both fields.
  Float32List _placement(XrFieldOfView eye, XrFieldOfView depth) {
    final eL = math.tan(eye.left);
    final eR = math.tan(eye.right);
    final eU = math.tan(eye.up);
    final eD = math.tan(eye.down);
    final dL = math.tan(depth.left);
    final dR = math.tan(depth.right);
    final dU = math.tan(depth.up);
    final dD = math.tan(depth.down);
    final a = (eR - eL) / (dR - dL);
    final c = (eL - dL) / (dR - dL);
    final e = (eU - eD) / (dU - dD);
    final f = (dU - eU) / (dU - dD);
    return Float32List.fromList(<double>[
      a,
      0.0,
      c,
      0.0,
      if (rowsFromTop) ...<double>[e, f] else ...<double>[-e, 1.0 - f],
    ]);
  }
}

/// What `xrCreateSwapchain` is asked for.
final class OpenXrSwapchainCreate {
  /// Images of [width] × [height] with [arraySize] layers in [format].
  const OpenXrSwapchainCreate({
    required this.width,
    required this.height,
    required this.format,
    this.arraySize = 1,
  });

  /// Pixels across.
  final int width;

  /// Pixels down.
  final int height;

  /// Layers: one per view for a projection, one for a panel.
  final int arraySize;

  /// The format, by `TextureFormat.name`; one of
  /// [OpenXrSystemInfo.swapchainFormats].
  final String format;
}

/// A swapchain the runtime made: its id for the calls that follow and how
/// many images it rings through.
final class OpenXrSwapchainInfo {
  /// Swapchain [id] of [imageCount] images.
  const OpenXrSwapchainInfo({required this.id, required this.imageCount});

  /// The runtime port's own id for it.
  final int id;

  /// How many images it rings through.
  final int imageCount;
}

/// One layer `xrEndFrame` composes.
///
/// **Open to the engine, closed to a switch**, as `XrLayer` is: a runtime
/// port's `switch` ends with a wildcard.
abstract final class OpenXrLayerSubmit {
  const OpenXrLayerSubmit._();
}

/// `XrCompositionLayerProjection`: each view from layer `view.index` of
/// [swapchain]'s acquired image, [width] × [height] from its corner.
final class OpenXrProjectionSubmit extends OpenXrLayerSubmit {
  /// The views drawn into [swapchain].
  OpenXrProjectionSubmit({
    required this.swapchain,
    required this.width,
    required this.height,
    required List<XrView> views,
    required this.space,
  }) : views = List<XrView>.unmodifiable(views),
       super._();

  /// The swapchain's id.
  final int swapchain;

  /// Pixels across each view's rectangle.
  final int width;

  /// Pixels down.
  final int height;

  /// The views, each with the pose and angles it was drawn from.
  final List<XrView> views;

  /// The space the poses are in.
  final XrSpace space;
}

/// `XrCompositionLayerQuad` over the whole of [swapchain]'s image.
final class OpenXrQuadSubmit extends OpenXrLayerSubmit {
  /// A quad [width] by [height] meters at [pose].
  const OpenXrQuadSubmit({
    required this.swapchain,
    required this.pose,
    required this.width,
    required this.height,
    required this.space,
  }) : super._();

  /// The swapchain's id.
  final int swapchain;

  /// Its centre and turn.
  final RigidPose pose;

  /// Metres across.
  final double width;

  /// Metres up.
  final double height;

  /// The space the pose is in.
  final XrSpace space;
}

/// `XrCompositionLayerCylinderKHR` over the whole of [swapchain]'s image.
final class OpenXrCylinderSubmit extends OpenXrLayerSubmit {
  /// A band of a cylinder of [radius] around [pose].
  const OpenXrCylinderSubmit({
    required this.swapchain,
    required this.pose,
    required this.radius,
    required this.centralAngle,
    required this.height,
    required this.space,
  }) : super._();

  /// The swapchain's id.
  final int swapchain;

  /// The cylinder's centre and turn.
  final RigidPose pose;

  /// Metres from the axis.
  final double radius;

  /// Radians of the circle it covers.
  final double centralAngle;

  /// Metres tall.
  final double height;

  /// The space the pose is in.
  final XrSpace space;
}

/// `XrCompositionLayerPassthroughFB`: the cameras' picture, under
/// everything else.
final class OpenXrPassthroughSubmit extends OpenXrLayerSubmit {
  /// The passthrough layer the session started.
  const OpenXrPassthroughSubmit() : super._();
}

/// What a session hands `xrEndFrame`.
final class OpenXrFrameEnd {
  /// The frame shown at [displayTimeNanos], composed of [layers] over
  /// [blendMode].
  OpenXrFrameEnd({
    required this.displayTimeNanos,
    required this.blendMode,
    List<OpenXrLayerSubmit> layers = const <OpenXrLayerSubmit>[],
  }) : layers = List<OpenXrLayerSubmit>.unmodifiable(layers);

  /// The frame's `predictedDisplayTime`, as `xrWaitFrame` gave it.
  final int displayTimeNanos;

  /// What the layers are composed over.
  final OpenXrBlendMode blendMode;

  /// Back to front; none for a frame not drawn.
  final List<OpenXrLayerSubmit> layers;
}

/// A haptic pulse for `xrApplyHapticFeedback`.
final class OpenXrVibration {
  /// [hand]'s controller at [amplitude] for [durationNanos].
  const OpenXrVibration({
    required this.hand,
    required this.amplitude,
    required this.durationNanos,
    this.frequency,
  });

  /// Whose controller.
  final XrHand hand;

  /// From nought to one.
  final double amplitude;

  /// How long, nanoseconds.
  final int durationNanos;

  /// Hertz, or null for `XR_FREQUENCY_UNSPECIFIED`.
  final double? frequency;
}

/// What [OpenXrRuntime.acquireImage] is asked for: the next image of
/// [swapchain]. An object, as every request to the runtime is, so a later
/// minor (a wait timeout) adds a member and breaks no runtime.
final class OpenXrImageAcquire {
  /// The next image of [swapchain].
  const OpenXrImageAcquire({required this.swapchain});

  /// The swapchain's id, as [OpenXrSwapchainInfo.id] gave it.
  final int swapchain;
}

/// One image of a swapchain, as [OpenXrRuntime.imageHandle] is asked for
/// it: image [image] of [swapchain].
final class OpenXrImageRef {
  /// Image [image] of [swapchain].
  const OpenXrImageRef({required this.swapchain, required this.image});

  /// The swapchain's id.
  final int swapchain;

  /// The image's index, as [OpenXrRuntime.acquireImage] answered it.
  final int image;
}

/// A copy into a swapchain's image through host memory, as
/// [OpenXrRuntime.writeImage] takes it: [texels] into [layer] of image
/// [image] of [swapchain].
final class OpenXrImageWrite {
  /// [texels] into [layer] of image [image] of [swapchain].
  const OpenXrImageWrite({
    required this.swapchain,
    required this.image,
    this.layer = 0,
    required this.texels,
  });

  /// The swapchain's id.
  final int swapchain;

  /// The image's index, as [OpenXrRuntime.acquireImage] answered it.
  final int image;

  /// The array layer: an eye of a swapchain made with a layer per view.
  final int layer;

  /// Rows tightly packed from the top, in the swapchain's format.
  final ByteData texels;
}

/// A swapchain, as [OpenXrRuntime.swapchainFence] is asked about it and
/// [OpenXrRuntime.destroySwapchain] is told to destroy it.
final class OpenXrSwapchainRef {
  /// [swapchain].
  const OpenXrSwapchainRef({required this.swapchain});

  /// The swapchain's id.
  final int swapchain;
}

/// What [OpenXrRuntime.releaseImage] is asked to give back: the held
/// image of [swapchain], once its fence reaches [fenceValue].
final class OpenXrImageRelease {
  /// The held image of [swapchain], after [fenceValue].
  const OpenXrImageRelease({required this.swapchain, this.fenceValue = 0});

  /// The swapchain's id.
  final int swapchain;

  /// The value the fence of [OpenXrRuntime.swapchainFence] reaches before
  /// the runtime reads the image; nought where there is no fence.
  final int fenceValue;
}

/// An OpenXR call that failed, with its `XrResult`.
final class OpenXrException extends CapabilityException {
  /// [call] returned [result].
  const OpenXrException(this.call, this.result, {this.detail});

  /// The OpenXR function, `xrCreateInstance`.
  final String call;

  /// Its `XrResult`, negative for a failure.
  final int result;

  /// What the port could add.
  final String? detail;

  /// `XR_ERROR_FORM_FACTOR_UNAVAILABLE`: no headset is connected; a caller
  /// compares [result] with it to ask the person to plug one in.
  static const int formFactorUnavailable = -34;

  /// `XR_ERROR_RUNTIME_UNAVAILABLE`: no runtime is installed.
  static const int runtimeUnavailable = -51;

  /// `XR_ERROR_REFERENCE_SPACE_UNSUPPORTED`.
  static const int referenceSpaceUnsupported = -31;

  /// `XR_ERROR_SWAPCHAIN_FORMAT_UNSUPPORTED`.
  static const int swapchainFormatUnsupported = -26;

  /// `XR_ERROR_SESSION_LOST`.
  static const int sessionLost = -17;

  @override
  String get message =>
      '$call returned $result${detail == null ? '' : ' ($detail)'}';

  @override
  String toString() => 'OpenXrException: $message';
}

/// The OpenXR loader, one call per step of OpenXR's lifecycle.
///
/// **The seam between [OpenXrSession]'s logic and the native calls.** The
/// session reads the runtime's states, frames and images through this and
/// nothing else, so every rule it keeps (when to begin and end, what a
/// frame becomes, what is copied where) is tested against a scripted
/// runtime (`FakeOpenXrRuntime`) with no headset, and the native port
/// (`OpenXrRuntime.native`) is the C calls and nothing more.
///
/// The order a session calls these in is OpenXR's: [create]; [createSession];
/// [pollEvents] until the state is ready, then [beginSession]; each frame
/// [waitFrame] and [endFrame]; [requestExit], [endSession] once stopping,
/// and [dispose] once exiting.
abstract base class OpenXrRuntime {
  /// A runtime; a subclass is the native port or a scripted one.
  const OpenXrRuntime();

  /// The loader of this platform, through the package's native library:
  /// the one bundled with the app on Android and Windows, the system's on
  /// Linux. Opens nothing until [create]; there it throws an
  /// [OpenXrException] where the library or a runtime is missing.
  factory OpenXrRuntime.native() = NativeOpenXrRuntime;

  /// `xrCreateInstance` and `xrGetSystem` for a head-mounted display, as
  /// [request] asks. Throws an [OpenXrException] where there is no runtime
  /// or no headset.
  OpenXrSystemInfo create(OpenXrOpenRequest request);

  /// `xrCreateSession`, its reference space, its action set bound to every
  /// interaction profile the port knows, and what [create] turns on.
  ///
  /// Answers what [create] said with what only a session can ask filled in:
  /// [OpenXrSystemInfo.swapchainFormats], [OpenXrSystemInfo.spaces] and
  /// [OpenXrSystemInfo.refreshRates]. Throws an [OpenXrException] with
  /// [OpenXrException.referenceSpaceUnsupported] when the runtime makes no
  /// `create.space`.
  OpenXrSystemInfo createSession(OpenXrSessionCreate create);

  /// The events since the last call, in order.
  List<OpenXrEvent> pollEvents();

  /// `xrBeginSession` for the primary stereo configuration.
  void beginSession();

  /// `xrRequestExitSession`.
  void requestExit();

  /// `xrEndSession`.
  void endSession();

  /// `xrWaitFrame`, then `xrBeginFrame`, `xrSyncActions` and the frame's
  /// locations. Completes when the runtime is ready for the frame: its
  /// pace.
  Future<OpenXrFrameData> waitFrame();

  /// `xrEndFrame`.
  void endFrame(OpenXrFrameEnd end);

  /// `xrCreateSwapchain`.
  OpenXrSwapchainInfo createSwapchain(OpenXrSwapchainCreate create);

  /// `xrAcquireSwapchainImage` and `xrWaitSwapchainImage` on the request's
  /// swapchain: the index of the image to draw into.
  int acquireImage(OpenXrImageAcquire request);

  /// [image] as a handle a device can import, or null where the port hands
  /// no image out and the frame goes in by [writeImage].
  NativeHandle? imageHandle(OpenXrImageRef image);

  /// Writes the [write]'s texels into its layer of its image: the copy
  /// through host memory.
  void writeImage(OpenXrImageWrite write);

  /// A fence the runtime waits on before it reads [swapchain]'s images, as
  /// a handle a device can import, or null where the port has none: what
  /// orders a frame drawn in place before the runtime's composition.
  NativeHandle? swapchainFence(OpenXrSwapchainRef swapchain);

  /// `xrReleaseSwapchainImage` on the [release]'s swapchain, once the fence
  /// of [swapchainFence] has reached its fence value where there is one.
  void releaseImage(OpenXrImageRelease release);

  /// `xrDestroySwapchain` on [swapchain].
  void destroySwapchain(OpenXrSwapchainRef swapchain);

  /// `xrApplyHapticFeedback` on the hand's output action.
  void vibrate(OpenXrVibration vibration);

  /// `xrDestroySession` and `xrDestroyInstance`, and everything made under
  /// them.
  void dispose();
}
