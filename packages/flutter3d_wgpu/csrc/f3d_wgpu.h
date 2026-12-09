/*
 * The compute sidecar's C surface: a wgpu device, buffers, RGBA8 textures,
 * kernels compiled from WGSL, and compute passes — what
 * `lib/src/wgpu_bindings.dart` binds through dart:ffi.
 *
 * Narrow on purpose. wgpu's own API is struct-heavy and moves between
 * releases; this is the subset a compute step needs, in plain integers and
 * pointers, versioned by F3D_WGPU_ABI_VERSION, so the Dart side binds a
 * dozen functions instead of webgpu.h.
 */
#ifndef F3D_WGPU_H_
#define F3D_WGPU_H_

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define F3D_WGPU_EXPORT __declspec(dllexport)
#else
#define F3D_WGPU_EXPORT __attribute__((visibility("default")))
#endif

/* Bumped whenever a signature here changes. 2: the readback that does not
 * wait (f3d_wgpu_read_begin, f3d_wgpu_read_poll). 3: the backend chosen
 * and reported (f3d_wgpu_open_on, f3d_wgpu_adapter_backend,
 * f3d_wgpu_adapter_is_fallback). 4: the request reaches the adapter and
 * a loss is told (f3d_wgpu_open_with, f3d_wgpu_lost, f3d_wgpu_lose).
 * 5: a kernel binds a uniform block (F3D_WGPU_UNIFORM), and drawing —
 * the second half of this file, after the compute half. 6: multiview
 * (f3d_wgpu_multiview_views, and a view mask after a pass's and a
 * pipeline's words). 7: images of a kernel in float formats (a format in
 * a kind's upper bits, f3d_wgpu_texture_create_as), dispatches over the
 * drawing half's views (f3d_wgpu_pass_dispatch_views), query sets and the
 * passes that write timestamps into them, and multi-draw-indirect. 8: a
 * surface over a window's native handle, configured and presented
 * (f3d_wgpu_surface_*), the last section of this file. 9: occlusion
 * queries in a render pass (f3d_wgpu_render_begin_queried,
 * f3d_wgpu_render_begin_occlusion, f3d_wgpu_render_end_occlusion), render
 * bundles recorded through the f3d_wgpu_render_* calls and replayed into a
 * pass (f3d_wgpu_bundle_*, f3d_wgpu_render_execute_bundles), and indirect
 * dispatches (f3d_wgpu_pass_dispatch_views_indirect). 10: external
 * targets, a Metal texture wrapped as an image and a frame drawn into a
 * layer of one (f3d_wgpu_image_from_metal, f3d_wgpu_target_*), the last
 * section of this file. */
#define F3D_WGPU_ABI_VERSION 10

typedef struct F3dWgpu F3dWgpu;
typedef struct F3dWgpuBuffer F3dWgpuBuffer;
typedef struct F3dWgpuTexture F3dWgpuTexture;
typedef struct F3dWgpuKernel F3dWgpuKernel;
typedef struct F3dWgpuPass F3dWgpuPass;
typedef struct F3dWgpuRead F3dWgpuRead;

/* What a kernel binding is, in binding order, group zero: the kind in the
 * low byte. A TEXTURE or an IMAGE names its texel format above it (ABI 7),
 * F3D_WGPU_KIND(F3D_WGPU_IMAGE, WGPUTextureFormat_RGBA16Float); nought
 * there is rgba8unorm, as every kind was before. */
enum {
  F3D_WGPU_STORAGE = 0,      /* var<storage, read_write> */
  F3D_WGPU_READ_ONLY = 1,    /* var<storage, read> */
  F3D_WGPU_TEXTURE = 2,      /* texture_2d<f32> */
  F3D_WGPU_IMAGE = 3,        /* texture_storage_2d<format, write> */
  F3D_WGPU_UNIFORM = 4,      /* var<uniform>, bound from a buffer */
};
#define F3D_WGPU_KIND(kind, format) ((uint32_t)(kind) | ((uint32_t)(format) << 8))

F3D_WGPU_EXPORT uint32_t f3d_wgpu_abi_version(void);

/* The graphics API under the adapter: what f3d_wgpu_open_on is asked for
 * and what f3d_wgpu_adapter_backend answers. */
enum {
  F3D_WGPU_BACKEND_DEFAULT = 0, /* asked: the platform's own, in order */
  F3D_WGPU_BACKEND_DX12 = 1,
  F3D_WGPU_BACKEND_VULKAN = 2,
  F3D_WGPU_BACKEND_METAL = 3,
  F3D_WGPU_BACKEND_GL = 4,      /* OpenGL or OpenGL ES */
  F3D_WGPU_BACKEND_OTHER = 5,   /* answered: anything else wgpu reports */
};

/* The best adapter of the platform's own backend, or NULL:
 * f3d_wgpu_open_on(F3D_WGPU_BACKEND_DEFAULT, 0). */
F3D_WGPU_EXPORT F3dWgpu *f3d_wgpu_open(void);

/* The best adapter on [backend] alone, or NULL. F3D_WGPU_BACKEND_DEFAULT
 * tries the platform's backends in order, each alone, and keeps the first
 * with an adapter: Direct3D 12 then Vulkan on Windows, Metal on Apple
 * platforms, Vulkan then OpenGL elsewhere. Never every backend at once, so
 * which one answered is a decision this file made, not wgpu's guess.
 * [fallback] set asks for the software adapter (WARP on Direct3D 12). */
F3D_WGPU_EXPORT F3dWgpu *f3d_wgpu_open_on(uint32_t backend, int fallback);

/* Which adapter to prefer where there are two: what f3d_wgpu_open_with is
 * asked for. f3d_wgpu_open_on asks for HIGH, as it always did. */
enum {
  F3D_WGPU_POWER_NONE = 0, /* the API's default */
  F3D_WGPU_POWER_LOW = 1,
  F3D_WGPU_POWER_HIGH = 2,
};

/* f3d_wgpu_open_on with a device request's other fields: [power] an
 * F3D_WGPU_POWER_*, [validation] set to switch on the API's validation
 * layer and debug labels, [label] the device's name for a GPU debugger
 * (NULL for none). */
F3D_WGPU_EXPORT F3dWgpu *f3d_wgpu_open_with(uint32_t backend, int fallback, uint32_t power,
                                            int validation, const char *label);

/* 1, with wgpu's words in [out] cut to [capacity], once the device is lost
 * — a driver reset, a device removed — and 0 while it is not. Turns the
 * device's events over once to hear it. */
F3D_WGPU_EXPORT int f3d_wgpu_lost(F3dWgpu *gpu, char *out, uint32_t capacity);

/* Destroys the device as a driver might, for a test of what a loss does:
 * f3d_wgpu_lost answers 1 afterwards. wgpu-native v29 calls no lost
 * callback for a destroy it was asked for, so this calls the sidecar's
 * own as wgpu would for a driver's loss. */
F3D_WGPU_EXPORT void f3d_wgpu_lose(F3dWgpu *gpu);

/* The backend the adapter runs on, an F3D_WGPU_BACKEND_* other than
 * DEFAULT. */
F3D_WGPU_EXPORT uint32_t f3d_wgpu_adapter_backend(const F3dWgpu *gpu);

/* 1 when the adapter is a CPU one (WARP, llvmpipe, SwiftShader). */
F3D_WGPU_EXPORT int f3d_wgpu_adapter_is_fallback(const F3dWgpu *gpu);
F3D_WGPU_EXPORT void f3d_wgpu_close(F3dWgpu *gpu);

/* The adapter's name into [out], cut to [capacity] with its NUL; returns
 * the whole name's length. */
F3D_WGPU_EXPORT uint32_t f3d_wgpu_adapter_name(const F3dWgpu *gpu, char *out, uint32_t capacity);

/* The last validation error, as text, into [out]; returns its length, zero
 * when there was none since the last call. */
F3D_WGPU_EXPORT uint32_t f3d_wgpu_take_error(F3dWgpu *gpu, char *out, uint32_t capacity);

/* A storage buffer of [size] bytes that can be copied to and from. */
F3D_WGPU_EXPORT F3dWgpuBuffer *f3d_wgpu_buffer_create(F3dWgpu *gpu, uint64_t size);
F3D_WGPU_EXPORT void f3d_wgpu_buffer_write(F3dWgpu *gpu, F3dWgpuBuffer *buffer, uint64_t offset,
                                           const void *data, uint64_t size);
/* Copies [size] bytes from [offset] into [out] once every pass submitted
 * before is done; 1 on success. */
F3D_WGPU_EXPORT int f3d_wgpu_buffer_read(F3dWgpu *gpu, F3dWgpuBuffer *buffer, uint64_t offset,
                                         void *out, uint64_t size);
/* Starts copying [size] bytes from [offset] back, after every pass
 * submitted before, without waiting: NULL when no staging buffer could be
 * made. The staging buffer comes from a pool the device keeps. */
F3D_WGPU_EXPORT F3dWgpuRead *f3d_wgpu_read_begin(F3dWgpu *gpu, F3dWgpuBuffer *buffer,
                                                 uint64_t offset, uint64_t size);
/* Turns the device's events over once, or until the read is done when
 * [wait] is set: 0 while it is in flight; 1 once its bytes are in [out]
 * (NULL to drop them) and -1 when it failed, the read freed either way. */
F3D_WGPU_EXPORT int f3d_wgpu_read_poll(F3dWgpuRead *read, void *out, int wait);
/* Lets go of the buffer and of every bind group a kernel kept for it. */
F3D_WGPU_EXPORT void f3d_wgpu_buffer_release(F3dWgpuBuffer *buffer);

/* An RGBA8 texture, sampled and copied, and a storage texture when
 * [storage] is set. */
F3D_WGPU_EXPORT F3dWgpuTexture *f3d_wgpu_texture_create(F3dWgpu *gpu, uint32_t width,
                                                        uint32_t height, int storage);
/* The same in [format], a WGPUTextureFormat of [bytes_per_texel] bytes a
 * texel (ABI 7): rgba16float, rgba32float or r32float beside rgba8unorm. */
F3D_WGPU_EXPORT F3dWgpuTexture *f3d_wgpu_texture_create_as(F3dWgpu *gpu, uint32_t width,
                                                           uint32_t height, int storage,
                                                           uint32_t format,
                                                           uint32_t bytes_per_texel);
/* Writes width × height texels, tightly packed (four bytes each for
 * f3d_wgpu_texture_create's). */
F3D_WGPU_EXPORT void f3d_wgpu_texture_write(F3dWgpu *gpu, F3dWgpuTexture *texture,
                                            const void *rgba);
/* Reads width × height texels, tightly packed; 1 on success. */
F3D_WGPU_EXPORT int f3d_wgpu_texture_read(F3dWgpu *gpu, F3dWgpuTexture *texture, void *rgba);
/* The texture's id<MTLTexture> where the backend is Metal, else NULL. */
F3D_WGPU_EXPORT void *f3d_wgpu_texture_native_metal(F3dWgpuTexture *texture);
F3D_WGPU_EXPORT void f3d_wgpu_texture_release(F3dWgpuTexture *texture);

/* A kernel from one WGSL module's [entry], its [count] bindings of [kinds].
 * NULL, with the reason in [error], when the module or the layout does not
 * validate. */
F3D_WGPU_EXPORT F3dWgpuKernel *f3d_wgpu_kernel_create(F3dWgpu *gpu, const char *wgsl,
                                                      const char *entry, const uint32_t *kinds,
                                                      uint32_t count, char *error,
                                                      uint32_t capacity);
F3D_WGPU_EXPORT void f3d_wgpu_kernel_release(F3dWgpuKernel *kernel);

/* A compute pass: dispatches recorded in order, run on submit. */
F3D_WGPU_EXPORT F3dWgpuPass *f3d_wgpu_pass_begin(F3dWgpu *gpu);
/* Dispatches [kernel] over x × y × z workgroups with [resources], one per
 * binding: an F3dWgpuBuffer (with [offsets] and [sizes], a size of zero
 * meaning to the end) or an F3dWgpuTexture. 1 on success. */
F3D_WGPU_EXPORT int f3d_wgpu_pass_dispatch(F3dWgpuPass *pass, F3dWgpuKernel *kernel,
                                           void *const *resources, const uint64_t *offsets,
                                           const uint64_t *sizes, uint32_t count, uint32_t x,
                                           uint32_t y, uint32_t z);
/* Submits the pass and frees it; 1 when nothing in it failed validation. */
F3D_WGPU_EXPORT int f3d_wgpu_pass_submit(F3dWgpuPass *pass);

/* A compute pass that writes its start into query [begin] and its end into
 * query [end] of [query_set] (0xFFFFFFFF for either: none), a set of
 * F3D_WGPU_QUERY_TIMESTAMP; f3d_wgpu_pass_begin when [query_set] is NULL
 * (ABI 7). */
typedef struct F3dWgpuQuerySet F3dWgpuQuerySet;
F3D_WGPU_EXPORT F3dWgpuPass *f3d_wgpu_pass_begin_timed(F3dWgpu *gpu, F3dWgpuQuerySet *query_set,
                                                       uint32_t begin, uint32_t end);

/* f3d_wgpu_pass_dispatch for the drawing half (ABI 7): a TEXTURE or IMAGE
 * resource is a view of an image (f3d_wgpu_image_view), not an
 * F3dWgpuTexture, and the bind group is made for this dispatch alone and
 * let go when the pass is submitted. */
F3D_WGPU_EXPORT int f3d_wgpu_pass_dispatch_views(F3dWgpuPass *pass, F3dWgpuKernel *kernel,
                                                 void *const *resources,
                                                 const uint64_t *offsets,
                                                 const uint64_t *sizes, uint32_t count,
                                                 uint32_t x, uint32_t y, uint32_t z);

/* f3d_wgpu_pass_dispatch_views over the grid the twelve bytes at [offset]
 * of [arguments] hold, read when the pass runs (ABI 9); [arguments] made
 * with F3D_WGPU_USE_INDIRECT. */
F3D_WGPU_EXPORT int f3d_wgpu_pass_dispatch_views_indirect(F3dWgpuPass *pass, F3dWgpuKernel *kernel,
                                                          void *const *resources,
                                                          const uint64_t *offsets,
                                                          const uint64_t *sizes, uint32_t count,
                                                          F3dWgpuBuffer *arguments,
                                                          uint64_t offset);

/* Waits for everything submitted. */
F3D_WGPU_EXPORT void f3d_wgpu_finish(F3dWgpu *gpu);

/* ------------------------------------------------------------------------
 * Drawing (ABI 5).
 *
 * Still narrow, and in plain integers: a format, a usage, a topology or a
 * blend factor is webgpu.h's own number (WGPUTextureFormat, WGPUTextureUsage
 * and the rest, of the release this file is built against, which is
 * pinned), handed through untouched, so this file translates nothing the
 * Dart side already decided. A descriptor with many fields — a pipeline, a
 * pass, a sampler — crosses as an array of 32-bit words in the order its
 * function's comment in f3d_wgpu_draw.c gives, a float as its bits; a
 * struct whose layout two compilers had to agree on would be the one thing
 * here that could drift. Views, samplers, shader modules and bind groups
 * are wgpu's own handles, opaque on the Dart side.
 * ---------------------------------------------------------------------- */

typedef struct F3dWgpuImage F3dWgpuImage;
typedef struct F3dWgpuPipeline F3dWgpuPipeline;
typedef struct F3dWgpuRender F3dWgpuRender;
typedef struct F3dWgpuEncoder F3dWgpuEncoder;

/* What a buffer of f3d_wgpu_buffer_create_for may be used as, combined.
 * Every one is also a copy source and destination. */
enum {
  F3D_WGPU_USE_VERTEX = 1,
  F3D_WGPU_USE_INDEX = 2,
  F3D_WGPU_USE_UNIFORM = 4,
  F3D_WGPU_USE_STORAGE = 8,
  F3D_WGPU_USE_INDIRECT = 16,
};

/* A buffer of [size] bytes for [usage], an F3D_WGPU_USE_* set. */
F3D_WGPU_EXPORT F3dWgpuBuffer *f3d_wgpu_buffer_create_for(F3dWgpu *gpu, uint64_t size,
                                                          uint32_t usage);

/* The device's limits in the order f3d_wgpu_draw.c lists them, into
 * [out], at most [count]; returns how many it wrote. */
F3D_WGPU_EXPORT uint32_t f3d_wgpu_limits(F3dWgpu *gpu, uint64_t *out, uint32_t count);

/* 1 when the device has [feature], a WGPUFeatureName. */
F3D_WGPU_EXPORT int f3d_wgpu_has_feature(F3dWgpu *gpu, uint32_t feature);

/* How many views one pass may draw (ABI 6): wgpu's maxMultiviewViewCount
 * where the device has multiview and this library was built over the
 * wgpu-native that can be told the views (F3D_WGPU_MULTIVIEW, the hook's
 * `multiview` user define); nought everywhere else. */
F3D_WGPU_EXPORT uint32_t f3d_wgpu_multiview_views(F3dWgpu *gpu);

/* An image: [dimension] a WGPUTextureDimension, [format] a
 * WGPUTextureFormat, [usage] WGPUTextureUsage bits. NULL, with the reason
 * kept for f3d_wgpu_take_error, when wgpu refuses it. */
F3D_WGPU_EXPORT F3dWgpuImage *f3d_wgpu_image_create(F3dWgpu *gpu, uint32_t dimension,
                                                    uint32_t format, uint32_t usage,
                                                    uint32_t width, uint32_t height,
                                                    uint32_t depth_or_layers, uint32_t mips,
                                                    uint32_t samples);
F3D_WGPU_EXPORT void f3d_wgpu_image_release(F3dWgpuImage *image);

/* A view of [mips] levels from [base_mip] and [layers] layers from
 * [base_layer]: [dimension] a WGPUTextureViewDimension, [aspect] a
 * WGPUTextureAspect. Released with f3d_wgpu_view_release. */
F3D_WGPU_EXPORT void *f3d_wgpu_image_view(F3dWgpuImage *image, uint32_t dimension,
                                          uint32_t aspect, uint32_t base_mip, uint32_t mips,
                                          uint32_t base_layer, uint32_t layers);
F3D_WGPU_EXPORT void f3d_wgpu_view_release(void *view);

/* Writes [size] bytes of [data], rows [bytes_per_row] apart and images
 * [rows_per_image] rows apart, into the [w] × [h] × [d] box at
 * ([x], [y], [z]) of level [mip], through the queue; 1 on success. */
F3D_WGPU_EXPORT int f3d_wgpu_image_write(F3dWgpu *gpu, F3dWgpuImage *image, uint32_t mip,
                                         uint32_t x, uint32_t y, uint32_t z, uint32_t w,
                                         uint32_t h, uint32_t d, uint32_t aspect,
                                         const void *data, uint64_t size,
                                         uint32_t bytes_per_row, uint32_t rows_per_image);

/* Reads the [w] × [h] box at ([x], [y]) of level [mip], layer [layer],
 * [bytes_per_texel] a texel, tightly packed rows from the top, once every
 * pass submitted before is done; 1 on success. */
F3D_WGPU_EXPORT int f3d_wgpu_image_read(F3dWgpu *gpu, F3dWgpuImage *image, uint32_t mip,
                                        uint32_t layer, uint32_t x, uint32_t y, uint32_t w,
                                        uint32_t h, uint32_t aspect, uint32_t bytes_per_texel,
                                        void *out);

/* The image's id<MTLTexture> where the backend is Metal, else NULL. */
F3D_WGPU_EXPORT void *f3d_wgpu_image_native_metal(F3dWgpuImage *image);

/* A sampler from [count] words: address mode u, v, w (WGPUAddressMode, or
 * WGPUNativeAddressMode_ClampToBorder where the device has the native
 * feature), mag and min filter (WGPUFilterMode), mipmap filter
 * (WGPUMipmapFilterMode), lod min and max (float bits), compare
 * (WGPUCompareFunction, 0 for none), max anisotropy, and since ABI 9 the
 * border colour (WGPUSamplerBorderColor, 0 for none). */
F3D_WGPU_EXPORT void *f3d_wgpu_sampler_create(F3dWgpu *gpu, const uint32_t *words,
                                              uint32_t count);
F3D_WGPU_EXPORT void f3d_wgpu_sampler_release(void *sampler);

/* A shader module from WGSL, or NULL with wgpu's words in [error]. */
F3D_WGPU_EXPORT void *f3d_wgpu_module_create(F3dWgpu *gpu, const char *wgsl, char *error,
                                             uint32_t capacity);
F3D_WGPU_EXPORT void f3d_wgpu_module_release(void *module);

/* A render pipeline over two modules' entry points, from [count] words
 * laid out as f3d_wgpu_draw.c's comment on it says (the bind group
 * layouts, the vertex buffers, the primitive, depth and stencil, the
 * multisample state and the colour targets); NULL with wgpu's words in
 * [error]. */
F3D_WGPU_EXPORT F3dWgpuPipeline *f3d_wgpu_pipeline_create(
    F3dWgpu *gpu, void *vertex_module, const char *vertex_entry, void *fragment_module,
    const char *fragment_entry, const uint32_t *words, uint32_t count, char *error,
    uint32_t capacity);
F3D_WGPU_EXPORT void f3d_wgpu_pipeline_release(F3dWgpuPipeline *pipeline);

/* A bind group for group [group] of [pipeline]'s layout: [count] entries,
 * [bindings][i] bound to [resources][i] — an F3dWgpuBuffer (with
 * [offsets][i] and [sizes][i], a size of nought meaning to the end), a
 * view or a sampler, as the layout declared the binding. NULL with the
 * reason kept for f3d_wgpu_take_error. */
F3D_WGPU_EXPORT void *f3d_wgpu_bind_group_create(F3dWgpuPipeline *pipeline, uint32_t group,
                                                 const uint32_t *bindings,
                                                 void *const *resources,
                                                 const uint64_t *offsets,
                                                 const uint64_t *sizes, uint32_t count);
F3D_WGPU_EXPORT void f3d_wgpu_bind_group_release(void *group);

/* A render pass into [views], from [count] words as f3d_wgpu_draw.c's
 * comment on it says (each colour attachment, then the depth attachment,
 * naming views by their index in [views]). Recorded until
 * f3d_wgpu_render_end submits it. */
F3D_WGPU_EXPORT F3dWgpuRender *f3d_wgpu_render_begin(F3dWgpu *gpu, const uint32_t *words,
                                                     uint32_t count, void *const *views,
                                                     uint32_t view_count);
F3D_WGPU_EXPORT void f3d_wgpu_render_pipeline(F3dWgpuRender *pass, F3dWgpuPipeline *pipeline);
F3D_WGPU_EXPORT void f3d_wgpu_render_bind_group(F3dWgpuRender *pass, uint32_t index, void *group,
                                                const uint32_t *dynamic_offsets,
                                                uint32_t count);
F3D_WGPU_EXPORT void f3d_wgpu_render_vertex_buffer(F3dWgpuRender *pass, uint32_t slot,
                                                   F3dWgpuBuffer *buffer, uint64_t offset,
                                                   uint64_t size);
/* [format] a WGPUIndexFormat. */
F3D_WGPU_EXPORT void f3d_wgpu_render_index_buffer(F3dWgpuRender *pass, F3dWgpuBuffer *buffer,
                                                  uint32_t format, uint64_t offset,
                                                  uint64_t size);
F3D_WGPU_EXPORT void f3d_wgpu_render_viewport(F3dWgpuRender *pass, float x, float y, float w,
                                              float h, float min_depth, float max_depth);
F3D_WGPU_EXPORT void f3d_wgpu_render_scissor(F3dWgpuRender *pass, uint32_t x, uint32_t y,
                                             uint32_t w, uint32_t h);
F3D_WGPU_EXPORT void f3d_wgpu_render_stencil_reference(F3dWgpuRender *pass,
                                                       uint32_t reference);
F3D_WGPU_EXPORT void f3d_wgpu_render_blend_constant(F3dWgpuRender *pass, double r, double g,
                                                    double b, double a);
F3D_WGPU_EXPORT void f3d_wgpu_render_draw(F3dWgpuRender *pass, uint32_t vertices,
                                          uint32_t instances, uint32_t first_vertex,
                                          uint32_t first_instance);
F3D_WGPU_EXPORT void f3d_wgpu_render_draw_indexed(F3dWgpuRender *pass, uint32_t indices,
                                                  uint32_t instances, uint32_t first_index,
                                                  int32_t base_vertex, uint32_t first_instance);
F3D_WGPU_EXPORT void f3d_wgpu_render_draw_indirect(F3dWgpuRender *pass, F3dWgpuBuffer *buffer,
                                                   uint64_t offset, int indexed);
/* Ends and submits the pass, and frees it; 1 when nothing in it failed
 * validation, the reason kept for f3d_wgpu_take_error otherwise. */
F3D_WGPU_EXPORT int f3d_wgpu_render_end(F3dWgpuRender *pass);

/* ------------------------------------------------------------------------
 * Queries and batches of draws (ABI 7).
 * ---------------------------------------------------------------------- */

/* What a query set counts. */
enum {
  F3D_WGPU_QUERY_OCCLUSION = 1,
  F3D_WGPU_QUERY_TIMESTAMP = 2,
};

/* A set of [count] queries of [type], an F3D_WGPU_QUERY_*; NULL with the
 * reason kept for f3d_wgpu_take_error (a timestamp set on a device without
 * WGPUFeatureName_TimestampQuery among them). */
F3D_WGPU_EXPORT F3dWgpuQuerySet *f3d_wgpu_query_set_create(F3dWgpu *gpu, uint32_t type,
                                                           uint32_t count);
F3D_WGPU_EXPORT void f3d_wgpu_query_set_release(F3dWgpuQuerySet *query_set);

/* The results of [count] queries from [first] into [out], once every pass
 * submitted before is done: timestamps in nanoseconds (the queue's period
 * applied), sample counts for occlusion; 1 on success. */
F3D_WGPU_EXPORT int f3d_wgpu_query_read(F3dWgpuQuerySet *query_set, uint32_t first,
                                        uint32_t count, uint64_t *out);

/* f3d_wgpu_render_begin, writing the pass's start and end into queries
 * [begin] and [end] of [query_set] (0xFFFFFFFF: none). */
F3D_WGPU_EXPORT F3dWgpuRender *f3d_wgpu_render_begin_timed(F3dWgpu *gpu, const uint32_t *words,
                                                           uint32_t count, void *const *views,
                                                           uint32_t view_count,
                                                           F3dWgpuQuerySet *query_set,
                                                           uint32_t begin, uint32_t end);

/* [count] indexed indirect draws, twenty bytes each from [offset] of
 * [buffer]; with [count_buffer], at most as many as the 32-bit value at
 * [count_offset] of it, which needs WGPUNativeFeature_MultiDrawIndirectCount. */
F3D_WGPU_EXPORT void f3d_wgpu_render_multi_draw_indirect(F3dWgpuRender *pass,
                                                         F3dWgpuBuffer *buffer, uint64_t offset,
                                                         uint32_t count,
                                                         F3dWgpuBuffer *count_buffer,
                                                         uint64_t count_offset);

/* ------------------------------------------------------------------------
 * Occlusion and bundles (ABI 9).
 * ---------------------------------------------------------------------- */

/* f3d_wgpu_render_begin_timed whose draws count their samples into
 * [occlusion], a set of F3D_WGPU_QUERY_OCCLUSION, where it is not NULL. */
F3D_WGPU_EXPORT F3dWgpuRender *f3d_wgpu_render_begin_queried(
    F3dWgpu *gpu, const uint32_t *words, uint32_t count, void *const *views, uint32_t view_count,
    F3dWgpuQuerySet *query_set, uint32_t begin, uint32_t end, F3dWgpuQuerySet *occlusion);
/* Starts counting into query [index] of the pass's occlusion set, and
 * stops; one open at a time. Nothing in a bundle. */
F3D_WGPU_EXPORT void f3d_wgpu_render_begin_occlusion(F3dWgpuRender *pass, uint32_t index);
F3D_WGPU_EXPORT void f3d_wgpu_render_end_occlusion(F3dWgpuRender *pass);

/* A bundle being recorded, for passes whose [color_count] attachments are
 * [color_formats] (WGPUTextureFormat each), whose depth attachment is
 * [depth_format] (0: none) and [samples] samples a texel; NULL with the
 * reason kept. Recorded through f3d_wgpu_render_pipeline, _bind_group,
 * _vertex_buffer, _index_buffer, _draw, _draw_indexed, _draw_indirect and
 * _multi_draw_indirect (without a count buffer, a draw at a time); the
 * viewport, scissor, stencil reference, blend constant and queries belong
 * to a pass and are ignored. Ended by f3d_wgpu_bundle_finish, never by
 * f3d_wgpu_render_end. */
F3D_WGPU_EXPORT F3dWgpuRender *f3d_wgpu_bundle_begin(F3dWgpu *gpu, const uint32_t *color_formats,
                                                     uint32_t color_count, uint32_t depth_format,
                                                     uint32_t samples, int depth_read_only,
                                                     int stencil_read_only);
/* The recorded bundle, the encoder freed either way; NULL with wgpu's
 * words kept when what it recorded does not validate. */
F3D_WGPU_EXPORT void *f3d_wgpu_bundle_finish(F3dWgpuRender *bundle);
F3D_WGPU_EXPORT void f3d_wgpu_bundle_release(void *bundle);
/* Replays [count] finished bundles into [pass]; wgpu unsets the pass's
 * pipeline and bindings afterwards. */
F3D_WGPU_EXPORT void f3d_wgpu_render_execute_bundles(F3dWgpuRender *pass, void *const *bundles,
                                                     uint32_t count);

/* Copies, recorded in order and submitted together. A location is five
 * words: the level, x, y, z (or layer) and the aspect (WGPUTextureAspect). */
F3D_WGPU_EXPORT F3dWgpuEncoder *f3d_wgpu_encoder_begin(F3dWgpu *gpu);
F3D_WGPU_EXPORT void f3d_wgpu_encoder_copy_buffer(F3dWgpuEncoder *encoder, F3dWgpuBuffer *from,
                                                  uint64_t from_offset, F3dWgpuBuffer *to,
                                                  uint64_t to_offset, uint64_t size);
F3D_WGPU_EXPORT void f3d_wgpu_encoder_clear_buffer(F3dWgpuEncoder *encoder,
                                                   F3dWgpuBuffer *buffer, uint64_t offset,
                                                   uint64_t size);
F3D_WGPU_EXPORT void f3d_wgpu_encoder_copy_image(F3dWgpuEncoder *encoder, F3dWgpuImage *from,
                                                 const uint32_t *from_location,
                                                 F3dWgpuImage *to, const uint32_t *to_location,
                                                 uint32_t w, uint32_t h, uint32_t d);
F3D_WGPU_EXPORT void f3d_wgpu_encoder_copy_buffer_to_image(
    F3dWgpuEncoder *encoder, F3dWgpuBuffer *from, uint64_t offset, uint32_t bytes_per_row,
    uint32_t rows_per_image, F3dWgpuImage *to, const uint32_t *location, uint32_t w,
    uint32_t h, uint32_t d);
F3D_WGPU_EXPORT void f3d_wgpu_encoder_copy_image_to_buffer(
    F3dWgpuEncoder *encoder, F3dWgpuImage *from, const uint32_t *location, F3dWgpuBuffer *to,
    uint64_t offset, uint32_t bytes_per_row, uint32_t rows_per_image, uint32_t w, uint32_t h,
    uint32_t d);
/* Submits what was recorded and frees the encoder; 1 when nothing in it
 * failed validation, the reason kept for f3d_wgpu_take_error otherwise. */
F3D_WGPU_EXPORT int f3d_wgpu_encoder_submit(F3dWgpuEncoder *encoder);

/* ------------------------------------------------------------------------
 * Surfaces (ABI 8): a window's drawable, made from the handle its
 * windowing system gives, configured to a size and presented a frame at a
 * time.
 * ---------------------------------------------------------------------- */

typedef struct F3dWgpuSurface F3dWgpuSurface;

/* What a window's native handle is, and what f3d_wgpu_surface_create's
 * [display] and [window] are for each. */
enum {
  F3D_WGPU_WINDOW_METAL_LAYER = 1, /* window: a CAMetalLayer *; display unused */
  F3D_WGPU_WINDOW_XLIB = 2,        /* display: a Display *; window: an X Window */
  F3D_WGPU_WINDOW_WAYLAND = 3,     /* display: a wl_display *; window: a wl_surface * */
  F3D_WGPU_WINDOW_WIN32 = 4,       /* display: the HINSTANCE; window: the HWND */
};

/* A surface over a window of [kind], an F3D_WGPU_WINDOW_*, on [gpu]'s
 * instance; NULL, with the reason kept for f3d_wgpu_take_error, when wgpu
 * cannot make one there (a kind this platform's wgpu-native was built
 * without, a handle it refuses). */
F3D_WGPU_EXPORT F3dWgpuSurface *f3d_wgpu_surface_create(F3dWgpu *gpu, uint32_t kind,
                                                        void *display, uint64_t window);

/* Configures [surface] to [width] × [height] pixels, waiting for the
 * display's refresh when [vsync] is set and presenting as soon as it can
 * otherwise (mailbox, then immediate, where the surface has them). Called
 * again after the window was resized. Returns the WGPUTextureFormat the
 * surface's textures are in, a format without sRGB encoding where there is
 * one, so the bytes a frame holds are the bytes shown; nought, with the
 * reason kept for f3d_wgpu_take_error, when it cannot be configured. */
F3D_WGPU_EXPORT uint32_t f3d_wgpu_surface_configure(F3dWgpuSurface *surface, uint32_t width,
                                                    uint32_t height, int vsync);

/* Draws level nought, layer nought of [image], a colour image any filtering
 * sampler reads, stretched over the surface's next texture, and presents
 * it. 1 when it was presented; 0 when the surface had no texture to give
 * this time (the window hidden, the display slow, or the surface outdated,
 * which the next present configures again at the size it had); -1, with
 * the reason kept for f3d_wgpu_take_error, when the draw failed. */
F3D_WGPU_EXPORT int f3d_wgpu_surface_present(F3dWgpuSurface *surface, F3dWgpuImage *image);

F3D_WGPU_EXPORT void f3d_wgpu_surface_release(F3dWgpuSurface *surface);

/* ------------------------------------------------------------------------
 * External targets (ABI 10): textures the program did not make, such as
 * the colour and depth textures a compositor hands out each frame on
 * visionOS, wrapped as images, and a frame drawn into a layer of one as a
 * surface draws it onto a window. Wrapping needs the build of wgpu-native
 * `tool/hook/wgpu_native_visionos.dart` makes (F3D_WGPU_EXTERNAL_METAL);
 * elsewhere f3d_wgpu_image_from_metal refuses.
 * ---------------------------------------------------------------------- */

typedef struct F3dWgpuTarget F3dWgpuTarget;

/* An image over [metal_texture], an id<MTLTexture> on the adapter's own
 * MTLDevice, which wgpu is to see as f3d_wgpu_image_create's arguments say
 * (one sample); they must be the Metal texture's own. The texture is
 * retained while the image lives, and released with
 * f3d_wgpu_image_release. NULL, with the reason kept for
 * f3d_wgpu_take_error, off Metal or in a build that cannot wrap one. */
F3D_WGPU_EXPORT F3dWgpuImage *f3d_wgpu_image_from_metal(F3dWgpu *gpu, void *metal_texture,
                                                        uint32_t dimension, uint32_t format,
                                                        uint32_t usage, uint32_t width,
                                                        uint32_t height,
                                                        uint32_t depth_or_layers,
                                                        uint32_t mips);

/* What draws frames into targets: the pipeline for the formats it last
 * drew into, kept between frames. */
F3D_WGPU_EXPORT F3dWgpuTarget *f3d_wgpu_target_create(F3dWgpu *gpu);

/* Draws level nought, layer nought of [frame], a colour image any
 * filtering sampler reads, stretched over layer [layer] of [color], and
 * clears that layer of [depth] to [clear_depth] where [depth] is not NULL;
 * then submits. [color] and [depth] are made for render attachment, an
 * image of f3d_wgpu_image_from_metal or one of this library's own. 1 when
 * it was drawn; -1, with the reason kept for f3d_wgpu_take_error, when it
 * was not. */
F3D_WGPU_EXPORT int f3d_wgpu_target_draw(F3dWgpuTarget *target, F3dWgpuImage *frame,
                                         F3dWgpuImage *color, F3dWgpuImage *depth,
                                         uint32_t layer, float clear_depth);

/* f3d_wgpu_target_draw, with the layer of [depth] written rather than
 * cleared: from [view_depth], an image whose alpha holds each pixel's
 * distance along the view axis in metres and nought where nothing was
 * drawn (the engine's surface buffer), sampled stretched as [frame] is,
 * turned into reverse Z between [near_plane] and [far_plane] (one at the
 * near plane, nought at the far one; a far plane of nought is at
 * infinity), as CompositorServices reads a drawable's depth. Both draws
 * decode [frame] from sRGB into a [color] whose format encodes it, since
 * the engine's frame holds sRGB bytes already. */
F3D_WGPU_EXPORT int f3d_wgpu_target_draw_depth(F3dWgpuTarget *target, F3dWgpuImage *frame,
                                               F3dWgpuImage *color, F3dWgpuImage *depth,
                                               uint32_t layer, F3dWgpuImage *view_depth,
                                               float near_plane, float far_plane);

F3D_WGPU_EXPORT void f3d_wgpu_target_release(F3dWgpuTarget *target);

#ifdef __cplusplus
}
#endif

#endif /* F3D_WGPU_H_ */
