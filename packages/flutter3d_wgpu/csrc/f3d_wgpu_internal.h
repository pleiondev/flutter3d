/*
 * What the sidecar's two C files share: the structures behind the opaque
 * handles of f3d_wgpu.h, and the helpers both call. Not part of the ABI;
 * the Dart side never sees it.
 */
#ifndef F3D_WGPU_INTERNAL_H_
#define F3D_WGPU_INTERNAL_H_

#include <stddef.h>
#include <stdint.h>

#include "f3d_wgpu.h"
#include "webgpu/webgpu.h"
#include "webgpu/wgpu.h"

#define F3D_WGPU_MAX_BINDINGS 16u
/* Bind groups a kernel keeps; the least recently used goes first. */
#define F3D_WGPU_GROUPS 8u
/* Staging buffers kept for readback between reads. */
#define F3D_WGPU_STAGING 8u

typedef struct Staging {
  WGPUBuffer buffer;
  uint64_t size;
} Staging;

struct F3dWgpu {
  WGPUInstance instance;
  WGPUAdapter adapter;
  WGPUDevice device;
  WGPUQueue queue;
  /* F3D_WGPU_BACKEND_*, and whether the adapter is a CPU one. */
  uint32_t backend;
  int fallback;
  char name[256];
  char error[1024];
  /* Set once wgpu says the device is gone, with its words; [closing] set
   * by f3d_wgpu_close, so the callbacks its releases cancel tell nothing. */
  int lost;
  int closing;
  char lost_message[512];
  /* Every resource's id, never reused: what a kept bind group is keyed
   * by, so a buffer freed and another made at its address never matches. */
  uint64_t next_id;
  uint64_t tick;
  /* Every live kernel, so a released buffer leaves no group behind. */
  F3dWgpuKernel *kernels;
  Staging staging[F3D_WGPU_STAGING];
};

struct F3dWgpuBuffer {
  F3dWgpu *gpu;
  WGPUBuffer buffer;
  uint64_t size;
  uint64_t id;
};

struct F3dWgpuTexture {
  F3dWgpu *gpu;
  WGPUTexture texture;
  WGPUTextureView view;
  uint32_t width;
  uint32_t height;
  uint64_t id;
  /* The WGPUTextureFormat, and its bytes a texel (ABI 7). */
  uint32_t format;
  uint32_t texel;
};

/* An image of the drawing half; the surfaces draw one onto a window. */
struct F3dWgpuImage {
  F3dWgpu *gpu;
  WGPUTexture texture;
  uint32_t format;
  uint32_t width;
  uint32_t height;
  uint32_t depth_or_layers;
};

struct F3dWgpuQuerySet {
  F3dWgpu *gpu;
  WGPUQuerySet set;
  uint32_t type;
  uint32_t count;
};

typedef struct Scope {
  int done;
  int failed;
  char message[512];
} Scope;

WGPUStringView f3d_wgpu_view_of(const char *s);
void f3d_wgpu_copy_message(char *out, size_t capacity, WGPUStringView message);
void f3d_wgpu_push_scope(F3dWgpu *gpu);
/* Whether anything since the matching push failed validation, the message
 * kept in [scope]. */
int f3d_wgpu_pop_failed(F3dWgpu *gpu, Scope *scope);
/* Maps [staging] for reading and waits; 1 when it is mapped. */
int f3d_wgpu_map_wait(F3dWgpu *gpu, WGPUBuffer staging, uint64_t size);
/* Finishes [encoder], recorded inside a scope pushed before it, and pops
 * that scope; submits the commands only when nothing in them failed
 * validation, since wgpu-native ends the process on a submit it refuses.
 * Releases the encoder either way; 1 when submitted. */
int f3d_wgpu_submit_scoped(F3dWgpu *gpu, WGPUCommandEncoder encoder, Scope *scope);
/* A full-screen triangle sampling binding 0 through the sampler at binding
 * 1, row nought at the top: what a surface draws a frame with (a target
 * draws with the same triangle in a module of its own, which can decode
 * sRGB and write a depth). */
extern const char *const f3d_wgpu_blit_wgsl;
/* What a buffer of [size] bytes is allocated as: at least 16, in fours. */
uint64_t f3d_wgpu_padded(uint64_t size);

#endif /* F3D_WGPU_INTERNAL_H_ */
