// What crosses between the render thread and the Dart scene
// (dart/lib/src/frame_bridge.dart mirrors these structures). Swift calls
// nothing of flutter3d_wgpu: its csrc is linked into the app for Dart.
#include <stdint.h>

/* One of the drawable's colour textures, with its depth texture. */
typedef struct F3dImmersiveTexture {
  void *color;  /* id<MTLTexture> */
  void *depth;  /* id<MTLTexture>, or NULL */
  uint32_t width;
  uint32_t height;
  uint32_t layers;
  uint32_t color_srgb; /* 1 for bgra8Unorm_srgb */
} F3dImmersiveTexture;

/* One eye: its pose in the space's origin and its projection, both
 * column-major, and where in the textures it draws. */
typedef struct F3dImmersiveView {
  float origin_from_view[16];
  float projection[16];
  uint32_t texture;
  uint32_t slice;
} F3dImmersiveView;

/* What one frame draws: at most two textures and two views, which is what
 * a headset has. */
typedef struct F3dImmersiveFrame {
  uint64_t index;
  float near_plane;
  float far_plane;
  uint32_t view_count;
  uint32_t texture_count;
  F3dImmersiveTexture textures[2];
  F3dImmersiveView views[2];
} F3dImmersiveFrame;

/* The Dart scene's listener: posts the frame to its isolate and returns. */
typedef void (*F3dImmersiveDraw)(F3dImmersiveFrame *frame);
