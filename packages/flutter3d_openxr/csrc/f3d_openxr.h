/* The OpenXR loader, flattened for dart:ffi: one call per step of OpenXR's
 * lifecycle, plain structs in and out, every handle kept on this side.
 *
 * `lib/src/native/openxr_bindings.dart` binds these by name. The loader and
 * Vulkan are opened at run time (`f3d_xr_create`), so this library links
 * against neither and builds on every target with only the headers; on a
 * machine with no loader it opens, says so, and the session refuses.
 *
 * Results are `XrResult`s: zero or positive is success, negative a failure,
 * with the OpenXR function that returned it in `f3d_xr_last_call`.
 */
#ifndef F3D_OPENXR_H
#define F3D_OPENXR_H

#include <stdint.h>

#ifdef _WIN32
#define F3D_XR_EXPORT __declspec(dllexport)
#else
#define F3D_XR_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* Raised when a struct below changes shape; the Dart side checks it. */
#define F3D_XR_ABI_VERSION 1

/* The controls, in `XrControl.values` order. */
#define F3D_XR_CONTROLS 11
/* `XR_HAND_JOINT_COUNT_EXT`. */
#define F3D_XR_JOINTS 26
#define F3D_XR_MAX_VIEWS 2
#define F3D_XR_MAX_RATES 16

/* Swapchain formats, as bits of `F3dXrSystem.formats` and the values
 * `f3d_xr_create_swapchain` takes. */
#define F3D_XR_FORMAT_RGBA8 1
#define F3D_XR_FORMAT_RGBA8_SRGB 2
#define F3D_XR_FORMAT_BGRA8 4
#define F3D_XR_FORMAT_BGRA8_SRGB 8

/* Reference spaces, as bits of `F3dXrSystem.spaces` and, as their bit's
 * index, the values `f3d_xr_create_session` takes: `XrSpace.values`. */
#define F3D_XR_SPACE_VIEWER 0
#define F3D_XR_SPACE_LOCAL 1
#define F3D_XR_SPACE_LOCAL_FLOOR 2
#define F3D_XR_SPACE_STAGE 3
#define F3D_XR_SPACE_UNBOUNDED 4

/* Events from `f3d_xr_poll_event`, as `OpenXrEventKind.values` orders them. */
#define F3D_XR_EVENT_STATE 0
#define F3D_XR_EVENT_INSTANCE_LOSS 1
#define F3D_XR_EVENT_PROFILE 2
#define F3D_XR_EVENT_SPACE 3
#define F3D_XR_EVENT_RATE 4
#define F3D_XR_EVENT_OTHER 5

/* Layers for `f3d_xr_end_frame`. */
#define F3D_XR_LAYER_PROJECTION 0
#define F3D_XR_LAYER_QUAD 1
#define F3D_XR_LAYER_CYLINDER 2
#define F3D_XR_LAYER_PASSTHROUGH 3

typedef struct F3dXr F3dXr;

/* A pose: position, then orientation as x, y, z, w; `valid` when both
 * were located. */
typedef struct {
  float px, py, pz;
  float qx, qy, qz, qw;
  int32_t valid;
} F3dXrPose;

/* `XrFovf`, radians. */
typedef struct {
  float left, right, up, down;
} F3dXrFov;

/* One control's reading. */
typedef struct {
  int32_t pressed;
  int32_t touched;
  float value;
  float x, y;
} F3dXrControl;

typedef struct {
  F3dXrPose grip;
  F3dXrPose aim;
  /* The interaction profile's last part, empty with no controller. */
  char profile[64];
  F3dXrControl controls[F3D_XR_CONTROLS];
  /* Whether the hand tracker located the hand this frame. */
  int32_t tracked;
  F3dXrPose joints[F3D_XR_JOINTS];
} F3dXrHand;

typedef struct {
  int64_t display_time;
  int64_t period;
  int32_t should_render;
  int32_t view_count;
  F3dXrPose view_poses[F3D_XR_MAX_VIEWS];
  F3dXrFov view_fovs[F3D_XR_MAX_VIEWS];
  F3dXrPose head;
  F3dXrHand hands[2];
} F3dXrFrame;

typedef struct {
  char runtime_name[128];
  char runtime_version[32];
  char system_name[256];
  int32_t view_count;
  uint32_t recommended_width[F3D_XR_MAX_VIEWS];
  uint32_t recommended_height[F3D_XR_MAX_VIEWS];
  uint32_t max_width[F3D_XR_MAX_VIEWS];
  uint32_t max_height[F3D_XR_MAX_VIEWS];
  /* Bit `1 << XrEnvironmentBlendMode` for each mode offered. */
  int32_t blend_modes;
  int32_t formats;
  int32_t hand_tracking;
  int32_t spaces;
  int32_t refresh_rate_count;
  float refresh_rates[F3D_XR_MAX_RATES];
} F3dXrSystem;

typedef struct {
  int32_t kind;
  int32_t swapchain;
  int32_t space;
  /* Each view's rectangle, a projection's. */
  int32_t width, height;
  /* A quad's or a cylinder's. */
  F3dXrPose pose;
  float size_x, size_y;
  float radius, central_angle;
  int32_t view_count;
  F3dXrPose view_poses[F3D_XR_MAX_VIEWS];
  F3dXrFov view_fovs[F3D_XR_MAX_VIEWS];
} F3dXrLayer;

/* The room's depth acquired for a frame (`XR_META_environment_depth`): each
 * layer's size, the planes of the projection that wrote it, and each
 * layer's view. The texels go into the caller's buffer, layer after layer,
 * rows tightly packed as the image stores them. */
typedef struct {
  int32_t width, height;
  int32_t view_count;
  float near_z, far_z;
  F3dXrPose view_poses[F3D_XR_MAX_VIEWS];
  F3dXrFov view_fovs[F3D_XR_MAX_VIEWS];
} F3dXrDepth;

/* Called from the frame thread when `xrWaitFrame` and `xrBeginFrame`
 * returned: the result of the first that failed, or success. */
typedef void (*F3dXrFrameReady)(int32_t result);

F3D_XR_EXPORT int32_t f3d_xr_abi_version(void);

/* Opens the loader (and Vulkan) of this platform, or at [loader_path] when
 * not null. Null when either cannot be opened. */
F3D_XR_EXPORT F3dXr *f3d_xr_create(const char *loader_path);

/* The OpenXR function the last failure came from. */
F3D_XR_EXPORT const char *f3d_xr_last_call(F3dXr *xr);

/* `xrCreateInstance` with those of [extensions] the runtime lists, then
 * `xrGetSystem` for a head-mounted display and the Vulkan device it wants,
 * written into [out]. */
F3D_XR_EXPORT int32_t f3d_xr_open(F3dXr *xr, const char *app_name,
                                  uint32_t app_version,
                                  const char *const *extensions, int32_t count,
                                  F3dXrSystem *out);

/* Whether [name] was enabled by `f3d_xr_open`. */
F3D_XR_EXPORT int32_t f3d_xr_extension_enabled(F3dXr *xr, const char *name);

/* `xrCreateSession` over the Vulkan device, then what needs a session to
 * ask (the swapchain formats, the reference spaces, the refresh rates) into
 * [facts]'s fields for them, then the reference space [space] (refused with
 * `XR_ERROR_REFERENCE_SPACE_UNSUPPORTED` when it is not listed), the
 * actions, and what the flags turn on. */
F3D_XR_EXPORT int32_t f3d_xr_create_session(F3dXr *xr, int32_t space,
                                            int32_t blend_mode, int32_t hands,
                                            int32_t passthrough,
                                            float refresh_rate,
                                            F3dXrSystem *facts);

/* One event into the outs: 1 when there was one, 0 when none, negative on a
 * failure. */
F3D_XR_EXPORT int32_t f3d_xr_poll_event(F3dXr *xr, int32_t *kind,
                                        int32_t *state, float *rate);

F3D_XR_EXPORT int32_t f3d_xr_begin_session(F3dXr *xr);
F3D_XR_EXPORT int32_t f3d_xr_request_exit(F3dXr *xr);
F3D_XR_EXPORT int32_t f3d_xr_end_session(F3dXr *xr);

/* Starts `xrWaitFrame` and `xrBeginFrame` on the frame thread and returns;
 * [ready] is called when they have. */
F3D_XR_EXPORT int32_t f3d_xr_wait_frame(F3dXr *xr, F3dXrFrameReady ready);

/* The frame [ready] announced, located: the views, the head, the actions
 * synced and read, the hands. */
F3D_XR_EXPORT int32_t f3d_xr_locate(F3dXr *xr, F3dXrFrame *out);

F3D_XR_EXPORT int32_t f3d_xr_end_frame(F3dXr *xr, int64_t display_time,
                                       int32_t blend_mode,
                                       const F3dXrLayer *layers, int32_t count);

/* A swapchain's id, zero or more, or a failure; its image count into
 * [image_count]. */
F3D_XR_EXPORT int32_t f3d_xr_create_swapchain(F3dXr *xr, int32_t width,
                                              int32_t height,
                                              int32_t array_size,
                                              int32_t format,
                                              int32_t *image_count);

/* The index of the image acquired and waited for, or a failure. */
F3D_XR_EXPORT int32_t f3d_xr_acquire(F3dXr *xr, int32_t swapchain);

/* Copies [texels] (rows tightly packed, four bytes a texel) into layer
 * [layer] of image [image], and waits for the copy. */
F3D_XR_EXPORT int32_t f3d_xr_write(F3dXr *xr, int32_t swapchain, int32_t image,
                                   int32_t layer, const uint8_t *texels,
                                   int64_t length);

F3D_XR_EXPORT int32_t f3d_xr_release(F3dXr *xr, int32_t swapchain);
F3D_XR_EXPORT void f3d_xr_destroy_swapchain(F3dXr *xr, int32_t swapchain);

/* [hand] 0 left, 1 right; [frequency] 0 for the runtime's own. */
F3D_XR_EXPORT int32_t f3d_xr_vibrate(F3dXr *xr, int32_t hand, float amplitude,
                                     int64_t duration, float frequency);

/* Whether the system measures the room's depth: 1 where
 * `XR_META_environment_depth` was enabled by `f3d_xr_open` and the system's
 * properties say so, 0 otherwise. */
F3D_XR_EXPORT int32_t f3d_xr_depth_supported(F3dXr *xr);

/* Starts the room's depth on the session: its provider, its swapchain and
 * the staging memory its images are read back through. Each layer's size
 * into [width] and [height]. */
F3D_XR_EXPORT int32_t f3d_xr_depth_start(F3dXr *xr, int32_t *width,
                                         int32_t *height);

/* The depth image for [display_time] into [out], its texels (two bytes
 * each, every layer) into [texels], which holds [capacity] of them: 1 when
 * a newer image was acquired, 0 when none was ready, negative on a
 * failure. */
F3D_XR_EXPORT int32_t f3d_xr_depth_acquire(F3dXr *xr, int64_t display_time,
                                           F3dXrDepth *out, uint16_t *texels,
                                           int64_t capacity);

/* Destroys the session, the instance, the Vulkan device and [xr]. */
F3D_XR_EXPORT void f3d_xr_destroy(F3dXr *xr);

#ifdef __cplusplus
}
#endif

#endif
