/// The shim's C functions and structs, as `csrc/f3d_openxr.h` declares
/// them.
///
/// A library of its own, built by the hook, and missing where the hook
/// could not build it (iOS, or a build with no network for the SDK): then
/// every call here throws, which [NativeOpenXrRuntime] turns into its
/// refusal.
// The C names, kept.
// ignore_for_file: non_constant_identifier_names
@DefaultAsset('package:flutter3d_openxr/src/native/openxr_bindings.dart')
library;

import 'dart:ffi';

import 'native_runtime.dart' show NativeOpenXrRuntime;

/// `F3D_XR_ABI_VERSION` this file was written against.
const int openXrAbiVersion = 1;

/// The C `F3dXr`: the loader, the instance, the session and the Vulkan
/// device the runtime made.
final class F3dXr extends Opaque {}

/// `F3dXrPose`: a position, an orientation, and whether both were located.
final class F3dXrPose extends Struct {
  /// Position, x.
  @Float()
  external double px;

  /// Position, y.
  @Float()
  external double py;

  /// Position, z.
  @Float()
  external double pz;

  /// Orientation, x.
  @Float()
  external double qx;

  /// Orientation, y.
  @Float()
  external double qy;

  /// Orientation, z.
  @Float()
  external double qz;

  /// Orientation, w.
  @Float()
  external double qw;

  /// Non-zero when the position and the orientation were both located.
  @Int32()
  external int valid;
}

/// `F3dXrFov`: OpenXR's `XrFovf`, radians.
final class F3dXrFov extends Struct {
  /// To the left edge, negative.
  @Float()
  external double left;

  /// To the right edge.
  @Float()
  external double right;

  /// To the top edge.
  @Float()
  external double up;

  /// To the bottom edge, negative.
  @Float()
  external double down;
}

/// `F3dXrControl`: one control's reading.
final class F3dXrControl extends Struct {
  /// Non-zero when pressed.
  @Int32()
  external int pressed;

  /// Non-zero when touched.
  @Int32()
  external int touched;

  /// How far it is pulled, nought to one.
  @Float()
  external double value;

  /// A stick's or a pad's first axis.
  @Float()
  external double x;

  /// Its second axis.
  @Float()
  external double y;
}

/// `F3dXrHand`: one hand's controller and tracked joints.
final class F3dXrHand extends Struct {
  /// The grip pose.
  external F3dXrPose grip;

  /// The aim pose.
  external F3dXrPose aim;

  /// The interaction profile's last part, NUL-terminated; empty with no
  /// controller.
  @Array(64)
  external Array<Uint8> profile;

  /// The controls, in `XrControl.values` order.
  @Array(11)
  external Array<F3dXrControl> controls;

  /// Non-zero when the hand tracker located the hand.
  @Int32()
  external int tracked;

  /// The 26 joints, in `XR_EXT_hand_tracking`'s order.
  @Array(26)
  external Array<F3dXrPose> joints;
}

/// `F3dXrFrame`: one frame, waited for and located.
final class F3dXrFrame extends Struct {
  /// `predictedDisplayTime`, nanoseconds.
  @Int64()
  external int display_time;

  /// `predictedDisplayPeriod`, nanoseconds.
  @Int64()
  external int period;

  /// Non-zero when the runtime will show the frame.
  @Int32()
  external int should_render;

  /// How many of [view_poses] and [view_fovs] are set.
  @Int32()
  external int view_count;

  /// Each eye's pose.
  @Array(2)
  external Array<F3dXrPose> view_poses;

  /// Each eye's angles.
  @Array(2)
  external Array<F3dXrFov> view_fovs;

  /// The viewer's pose.
  external F3dXrPose head;

  /// The left hand, then the right.
  @Array(2)
  external Array<F3dXrHand> hands;
}

/// `F3dXrSystem`: what an opened runtime is and has.
final class F3dXrSystem extends Struct {
  /// `XrInstanceProperties.runtimeName`, NUL-terminated.
  @Array(128)
  external Array<Uint8> runtime_name;

  /// The runtime's version, `major.minor.patch`.
  @Array(32)
  external Array<Uint8> runtime_version;

  /// `XrSystemProperties.systemName`.
  @Array(256)
  external Array<Uint8> system_name;

  /// How many views the stereo configuration has.
  @Int32()
  external int view_count;

  /// Each view's recommended width.
  @Array(2)
  external Array<Uint32> recommended_width;

  /// Each view's recommended height.
  @Array(2)
  external Array<Uint32> recommended_height;

  /// Each view's largest width.
  @Array(2)
  external Array<Uint32> max_width;

  /// Each view's largest height.
  @Array(2)
  external Array<Uint32> max_height;

  /// Bit `1 << XrEnvironmentBlendMode` for each mode offered.
  @Int32()
  external int blend_modes;

  /// `F3D_XR_FORMAT_*` bits, filled by `f3d_xr_create_session`.
  @Int32()
  external int formats;

  /// Non-zero when the system tracks hands.
  @Int32()
  external int hand_tracking;

  /// Bit `1 << i` for `XrSpace.values[i]`, filled by
  /// `f3d_xr_create_session`.
  @Int32()
  external int spaces;

  /// How many of [refresh_rates] are set.
  @Int32()
  external int refresh_rate_count;

  /// The display's rates, hertz.
  @Array(16)
  external Array<Float> refresh_rates;
}

/// `F3dXrLayer`: one layer for `f3d_xr_end_frame`.
final class F3dXrLayer extends Struct {
  /// An `f3dXrLayer*` constant.
  @Int32()
  external int kind;

  /// The swapchain's id, or −1 for a layer with none.
  @Int32()
  external int swapchain;

  /// Unused: every layer is in the session's space.
  @Int32()
  external int space;

  /// Each view's rectangle width, a projection's.
  @Int32()
  external int width;

  /// Each view's rectangle height, a projection's.
  @Int32()
  external int height;

  /// A quad's or a cylinder's pose.
  external F3dXrPose pose;

  /// A quad's width, metres.
  @Float()
  external double size_x;

  /// A quad's or a cylinder's height, metres.
  @Float()
  external double size_y;

  /// A cylinder's radius, metres.
  @Float()
  external double radius;

  /// A cylinder's angle, radians.
  @Float()
  external double central_angle;

  /// How many of [view_poses] and [view_fovs] are set.
  @Int32()
  external int view_count;

  /// Each view's pose, as it was drawn.
  @Array(2)
  external Array<F3dXrPose> view_poses;

  /// Each view's angles, as it was drawn.
  @Array(2)
  external Array<F3dXrFov> view_fovs;
}

/// `F3dXrDepth`: the room's depth acquired for a frame, without its texels.
final class F3dXrDepth extends Struct {
  /// Texels across a layer.
  @Int32()
  external int width;

  /// Texels down a layer.
  @Int32()
  external int height;

  /// How many of [view_poses] and [view_fovs] are set: one per layer.
  @Int32()
  external int view_count;

  /// The projection's near plane, metres.
  @Float()
  external double near_z;

  /// Its far plane, metres; infinity for none.
  @Float()
  external double far_z;

  /// Each layer's depth camera pose.
  @Array(2)
  external Array<F3dXrPose> view_poses;

  /// Each layer's angles.
  @Array(2)
  external Array<F3dXrFov> view_fovs;
}

/// Swapchain formats, as `F3D_XR_FORMAT_*` numbers them.
const int f3dXrFormatRgba8 = 1;

/// `F3D_XR_FORMAT_RGBA8_SRGB`.
const int f3dXrFormatRgba8Srgb = 2;

/// `F3D_XR_FORMAT_BGRA8`.
const int f3dXrFormatBgra8 = 4;

/// `F3D_XR_FORMAT_BGRA8_SRGB`.
const int f3dXrFormatBgra8Srgb = 8;

/// Layer kinds, as `F3D_XR_LAYER_*` numbers them.
const int f3dXrLayerProjection = 0;

/// `F3D_XR_LAYER_QUAD`.
const int f3dXrLayerQuad = 1;

/// `F3D_XR_LAYER_CYLINDER`.
const int f3dXrLayerCylinder = 2;

/// `F3D_XR_LAYER_PASSTHROUGH`.
const int f3dXrLayerPassthrough = 3;

/// The `F3D_XR_ABI_VERSION` the library was built with, to compare with
/// [openXrAbiVersion].
@Native<Int32 Function()>(isLeaf: true)
external int f3d_xr_abi_version();

/// The loader and Vulkan opened, or `nullptr` when either is missing;
/// [loaderPath] names the loader, `nullptr` for the platform's own.
@Native<Pointer<F3dXr> Function(Pointer<Char>)>()
external Pointer<F3dXr> f3d_xr_create(Pointer<Char> loaderPath);

/// The OpenXR function the last failure came from.
@Native<Pointer<Char> Function(Pointer<F3dXr>)>()
external Pointer<Char> f3d_xr_last_call(Pointer<F3dXr> xr);

/// `xrCreateInstance` with those of [extensions] the runtime lists, the
/// system and its Vulkan device, described into [out].
@Native<
  Int32 Function(
    Pointer<F3dXr>,
    Pointer<Char>,
    Uint32,
    Pointer<Pointer<Char>>,
    Int32,
    Pointer<F3dXrSystem>,
  )
>()
external int f3d_xr_open(
  Pointer<F3dXr> xr,
  Pointer<Char> appName,
  int appVersion,
  Pointer<Pointer<Char>> extensions,
  int count,
  Pointer<F3dXrSystem> out,
);

/// Non-zero when [name] was enabled.
@Native<Int32 Function(Pointer<F3dXr>, Pointer<Char>)>()
external int f3d_xr_extension_enabled(Pointer<F3dXr> xr, Pointer<Char> name);

/// `xrCreateSession`, the session's facts into [facts], the space, the
/// actions, the hands, the passthrough and the refresh rate.
@Native<
  Int32 Function(
    Pointer<F3dXr>,
    Int32,
    Int32,
    Int32,
    Int32,
    Float,
    Pointer<F3dXrSystem>,
  )
>()
external int f3d_xr_create_session(
  Pointer<F3dXr> xr,
  int space,
  int blendMode,
  int hands,
  int passthrough,
  double refreshRate,
  Pointer<F3dXrSystem> facts,
);

/// One event into the outs: one when there was one, nought when none.
@Native<
  Int32 Function(Pointer<F3dXr>, Pointer<Int32>, Pointer<Int32>, Pointer<Float>)
>()
external int f3d_xr_poll_event(
  Pointer<F3dXr> xr,
  Pointer<Int32> kind,
  Pointer<Int32> state,
  Pointer<Float> rate,
);

/// `xrBeginSession`.
@Native<Int32 Function(Pointer<F3dXr>)>()
external int f3d_xr_begin_session(Pointer<F3dXr> xr);

/// `xrRequestExitSession`.
@Native<Int32 Function(Pointer<F3dXr>)>()
external int f3d_xr_request_exit(Pointer<F3dXr> xr);

/// `xrEndSession`.
@Native<Int32 Function(Pointer<F3dXr>)>()
external int f3d_xr_end_session(Pointer<F3dXr> xr);

/// Starts `xrWaitFrame` and `xrBeginFrame` on the frame thread; [ready] is
/// called from it when they return.
@Native<
  Int32 Function(Pointer<F3dXr>, Pointer<NativeFunction<Void Function(Int32)>>)
>()
external int f3d_xr_wait_frame(
  Pointer<F3dXr> xr,
  Pointer<NativeFunction<Void Function(Int32)>> ready,
);

/// The waited frame, located, into [out].
@Native<Int32 Function(Pointer<F3dXr>, Pointer<F3dXrFrame>)>()
external int f3d_xr_locate(Pointer<F3dXr> xr, Pointer<F3dXrFrame> out);

/// `xrEndFrame` with [count] [layers].
@Native<
  Int32 Function(Pointer<F3dXr>, Int64, Int32, Pointer<F3dXrLayer>, Int32)
>()
external int f3d_xr_end_frame(
  Pointer<F3dXr> xr,
  int displayTime,
  int blendMode,
  Pointer<F3dXrLayer> layers,
  int count,
);

/// `xrCreateSwapchain`: its id, or a failure; its image count into
/// [imageCount].
@Native<
  Int32 Function(Pointer<F3dXr>, Int32, Int32, Int32, Int32, Pointer<Int32>)
>()
external int f3d_xr_create_swapchain(
  Pointer<F3dXr> xr,
  int width,
  int height,
  int arraySize,
  int format,
  Pointer<Int32> imageCount,
);

/// `xrAcquireSwapchainImage` and `xrWaitSwapchainImage`: the image's index.
@Native<Int32 Function(Pointer<F3dXr>, Int32)>()
external int f3d_xr_acquire(Pointer<F3dXr> xr, int swapchain);

/// Copies [length] bytes at [texels] into one layer of one image.
@Native<
  Int32 Function(Pointer<F3dXr>, Int32, Int32, Int32, Pointer<Uint8>, Int64)
>()
external int f3d_xr_write(
  Pointer<F3dXr> xr,
  int swapchain,
  int image,
  int layer,
  Pointer<Uint8> texels,
  int length,
);

/// `xrReleaseSwapchainImage`.
@Native<Int32 Function(Pointer<F3dXr>, Int32)>()
external int f3d_xr_release(Pointer<F3dXr> xr, int swapchain);

/// `xrDestroySwapchain`, and its staging memory.
@Native<Void Function(Pointer<F3dXr>, Int32)>()
external void f3d_xr_destroy_swapchain(Pointer<F3dXr> xr, int swapchain);

/// `xrApplyHapticFeedback` on [hand] (0 left, 1 right).
@Native<Int32 Function(Pointer<F3dXr>, Int32, Float, Int64, Float)>()
external int f3d_xr_vibrate(
  Pointer<F3dXr> xr,
  int hand,
  double amplitude,
  int duration,
  double frequency,
);

/// 1 where the system measures the room's depth and its extension is on.
@Native<Int32 Function(Pointer<F3dXr>)>()
external int f3d_xr_depth_supported(Pointer<F3dXr> xr);

/// Starts the room's depth; each layer's size into [width] and [height].
@Native<Int32 Function(Pointer<F3dXr>, Pointer<Int32>, Pointer<Int32>)>()
external int f3d_xr_depth_start(
  Pointer<F3dXr> xr,
  Pointer<Int32> width,
  Pointer<Int32> height,
);

/// The depth image for [displayTime] into [out] and its texels into
/// [texels]: 1 for a newer image, 0 for none, negative on a failure.
@Native<
  Int32 Function(
    Pointer<F3dXr>,
    Int64,
    Pointer<F3dXrDepth>,
    Pointer<Uint16>,
    Int64,
  )
>()
external int f3d_xr_depth_acquire(
  Pointer<F3dXr> xr,
  int displayTime,
  Pointer<F3dXrDepth> out,
  Pointer<Uint16> texels,
  int capacity,
);

/// Destroys everything under [xr], and [xr].
@Native<Void Function(Pointer<F3dXr>)>()
external void f3d_xr_destroy(Pointer<F3dXr> xr);
