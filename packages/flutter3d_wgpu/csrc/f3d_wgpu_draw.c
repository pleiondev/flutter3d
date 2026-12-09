/*
 * The sidecar's drawing half over wgpu-native v29: the second half of
 * f3d_wgpu.h (ABI 5).
 *
 * Images of any format and shape, views of them, samplers, shader modules,
 * render pipelines with their bind group layouts, bind groups, render
 * passes recorded call by call from Dart, copies, and region reads and
 * writes. Every enum value arrives as webgpu.h's own number; a descriptor
 * with many fields arrives as words, read in the order each function's
 * comment gives. Calls that can fail validation run in an error scope, so a
 * pipeline wgpu refuses is a NULL and a sentence rather than an uncaptured
 * error, and a pass that does not validate is a 0 from its end.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "f3d_wgpu_internal.h"

/* Bind groups a pipeline layout has at most. */
#define F3D_WGPU_MAX_GROUPS 4u
/* Entries one group's layout has at most. */
#define F3D_WGPU_MAX_ENTRIES 64u
#define F3D_WGPU_MAX_VERTEX_BUFFERS 8u
#define F3D_WGPU_MAX_ATTRIBUTES 16u
#define F3D_WGPU_MAX_TARGETS 8u

#if !defined(F3D_WGPU_MULTIVIEW)
/* Why a view mask is refused by a build over the released wgpu-native. */
#define NO_MULTIVIEW                                                         \
  "this build links the released wgpu-native, which cannot say which views " \
  "a pass draws; build with the multiview user define"
#endif

/* What a layout entry is, so a bind group knows what each resource is. */
enum {
  KIND_UNIFORM = 0,
  KIND_STORAGE = 1,
  KIND_TEXTURE = 2,
  KIND_SAMPLER = 3,
  KIND_STORAGE_TEXTURE = 4,
};

typedef struct GroupLayout {
  WGPUBindGroupLayout layout;
  uint32_t count;
  uint32_t bindings[F3D_WGPU_MAX_ENTRIES];
  uint32_t kinds[F3D_WGPU_MAX_ENTRIES];
} GroupLayout;

struct F3dWgpuPipeline {
  F3dWgpu *gpu;
  WGPURenderPipeline pipeline;
  WGPUPipelineLayout layout;
  uint32_t group_count;
  GroupLayout groups[F3D_WGPU_MAX_GROUPS];
};

/* A pass, or a bundle being recorded (ABI 9): exactly one of [pass] and
 * [bundle] is set, and every f3d_wgpu_render_* a bundle can record records
 * into whichever it is. A bundle has no encoder of its own. */
struct F3dWgpuRender {
  F3dWgpu *gpu;
  WGPUCommandEncoder encoder;
  WGPURenderPassEncoder pass;
  WGPURenderBundleEncoder bundle;
};

struct F3dWgpuEncoder {
  F3dWgpu *gpu;
  WGPUCommandEncoder encoder;
};

static float float_of(uint32_t bits) {
  float f;
  memcpy(&f, &bits, sizeof f);
  return f;
}

/* Keeps the scope's message as the device's last error, for
 * f3d_wgpu_take_error. */
static void keep_error(F3dWgpu *gpu, const Scope *scope, const char *otherwise) {
  snprintf(gpu->error, sizeof gpu->error, "%s",
           scope->message[0] != '\0' ? scope->message : otherwise);
}

F3dWgpuBuffer *f3d_wgpu_buffer_create_for(F3dWgpu *gpu, uint64_t size, uint32_t usage) {
  F3dWgpuBuffer *b = (F3dWgpuBuffer *)calloc(1, sizeof(F3dWgpuBuffer));
  if (b == NULL) return NULL;
  WGPUBufferDescriptor d;
  memset(&d, 0, sizeof d);
  d.usage = WGPUBufferUsage_CopySrc | WGPUBufferUsage_CopyDst;
  if (usage & F3D_WGPU_USE_VERTEX) d.usage |= WGPUBufferUsage_Vertex;
  if (usage & F3D_WGPU_USE_INDEX) d.usage |= WGPUBufferUsage_Index;
  if (usage & F3D_WGPU_USE_UNIFORM) d.usage |= WGPUBufferUsage_Uniform;
  if (usage & F3D_WGPU_USE_STORAGE) d.usage |= WGPUBufferUsage_Storage;
  if (usage & F3D_WGPU_USE_INDIRECT) d.usage |= WGPUBufferUsage_Indirect;
  d.size = f3d_wgpu_padded(size);
  b->gpu = gpu;
  b->size = size;
  b->id = ++gpu->next_id;
  b->buffer = wgpuDeviceCreateBuffer(gpu->device, &d);
  if (b->buffer == NULL) {
    free(b);
    return NULL;
  }
  return b;
}

/* The limits, in this order: maxTextureDimension1D, 2D, 3D,
 * maxTextureArrayLayers, maxBindGroups, maxSampledTexturesPerShaderStage,
 * maxSamplersPerShaderStage, maxStorageBuffersPerShaderStage,
 * maxStorageTexturesPerShaderStage, maxUniformBuffersPerShaderStage,
 * maxUniformBufferBindingSize, maxStorageBufferBindingSize, maxBufferSize,
 * minUniformBufferOffsetAlignment, minStorageBufferOffsetAlignment,
 * maxVertexBuffers, maxVertexAttributes, maxVertexBufferArrayStride,
 * maxInterStageShaderVariables, maxColorAttachments,
 * maxColorAttachmentBytesPerSample, maxComputeWorkgroupStorageSize,
 * maxComputeInvocationsPerWorkgroup, maxComputeWorkgroupSizeX, Y, Z,
 * maxComputeWorkgroupsPerDimension, maxDynamicUniformBuffersPerPipelineLayout. */
uint32_t f3d_wgpu_limits(F3dWgpu *gpu, uint64_t *out, uint32_t count) {
  WGPULimits l;
  memset(&l, 0, sizeof l);
  if (wgpuDeviceGetLimits(gpu->device, &l) != WGPUStatus_Success) return 0;
  const uint64_t all[] = {
      l.maxTextureDimension1D,
      l.maxTextureDimension2D,
      l.maxTextureDimension3D,
      l.maxTextureArrayLayers,
      l.maxBindGroups,
      l.maxSampledTexturesPerShaderStage,
      l.maxSamplersPerShaderStage,
      l.maxStorageBuffersPerShaderStage,
      l.maxStorageTexturesPerShaderStage,
      l.maxUniformBuffersPerShaderStage,
      l.maxUniformBufferBindingSize,
      l.maxStorageBufferBindingSize,
      l.maxBufferSize,
      l.minUniformBufferOffsetAlignment,
      l.minStorageBufferOffsetAlignment,
      l.maxVertexBuffers,
      l.maxVertexAttributes,
      l.maxVertexBufferArrayStride,
      l.maxInterStageShaderVariables,
      l.maxColorAttachments,
      l.maxColorAttachmentBytesPerSample,
      l.maxComputeWorkgroupStorageSize,
      l.maxComputeInvocationsPerWorkgroup,
      l.maxComputeWorkgroupSizeX,
      l.maxComputeWorkgroupSizeY,
      l.maxComputeWorkgroupSizeZ,
      l.maxComputeWorkgroupsPerDimension,
      l.maxDynamicUniformBuffersPerPipelineLayout,
  };
  const uint32_t n = (uint32_t)(sizeof all / sizeof all[0]);
  const uint32_t k = count < n ? count : n;
  for (uint32_t i = 0; i < k; i++) out[i] = all[i];
  return k;
}

int f3d_wgpu_has_feature(F3dWgpu *gpu, uint32_t feature) {
  return wgpuDeviceHasFeature(gpu->device, (WGPUFeatureName)feature) ? 1 : 0;
}

uint32_t f3d_wgpu_multiview_views(F3dWgpu *gpu) {
#if defined(F3D_WGPU_MULTIVIEW)
  if (!wgpuDeviceHasFeature(gpu->device, (WGPUFeatureName)WGPUNativeFeature_Multiview)) return 0;
  WGPUNativeLimits native;
  memset(&native, 0, sizeof native);
  native.chain.sType = (WGPUSType)WGPUSType_NativeLimits;
  WGPULimits l;
  memset(&l, 0, sizeof l);
  l.nextInChain = &native.chain;
  if (wgpuDeviceGetLimits(gpu->device, &l) != WGPUStatus_Success) return 0;
  return native.maxMultiviewViewCount;
#else
  (void)gpu;
  return 0;
#endif
}

/* ------------------------------------------------------------- images */

F3dWgpuImage *f3d_wgpu_image_create(F3dWgpu *gpu, uint32_t dimension, uint32_t format,
                                    uint32_t usage, uint32_t width, uint32_t height,
                                    uint32_t depth_or_layers, uint32_t mips, uint32_t samples) {
  F3dWgpuImage *image = (F3dWgpuImage *)calloc(1, sizeof(F3dWgpuImage));
  if (image == NULL) return NULL;
  WGPUTextureDescriptor d;
  memset(&d, 0, sizeof d);
  d.usage = (WGPUTextureUsage)usage;
  d.dimension = (WGPUTextureDimension)dimension;
  d.size.width = width;
  d.size.height = height;
  d.size.depthOrArrayLayers = depth_or_layers;
  d.format = (WGPUTextureFormat)format;
  d.mipLevelCount = mips;
  d.sampleCount = samples;
  f3d_wgpu_push_scope(gpu);
  image->texture = wgpuDeviceCreateTexture(gpu->device, &d);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope) || image->texture == NULL) {
    keep_error(gpu, &scope, "wgpu made no texture");
    if (image->texture != NULL) wgpuTextureRelease(image->texture);
    free(image);
    return NULL;
  }
  image->gpu = gpu;
  image->format = format;
  image->width = width;
  image->height = height;
  image->depth_or_layers = depth_or_layers;
  return image;
}

void f3d_wgpu_image_release(F3dWgpuImage *image) {
  if (image == NULL) return;
  /* Released, not destroyed: a pass recorded with it may not be submitted
   * yet, and wgpu frees it once the last command that names it is done. */
  if (image->texture != NULL) wgpuTextureRelease(image->texture);
  free(image);
}

void *f3d_wgpu_image_view(F3dWgpuImage *image, uint32_t dimension, uint32_t aspect,
                          uint32_t base_mip, uint32_t mips, uint32_t base_layer,
                          uint32_t layers) {
  WGPUTextureViewDescriptor d;
  memset(&d, 0, sizeof d);
  d.format = (WGPUTextureFormat)image->format;
  d.dimension = (WGPUTextureViewDimension)dimension;
  d.aspect = (WGPUTextureAspect)aspect;
  d.baseMipLevel = base_mip;
  d.mipLevelCount = mips;
  d.baseArrayLayer = base_layer;
  d.arrayLayerCount = layers;
  f3d_wgpu_push_scope(image->gpu);
  WGPUTextureView view = wgpuTextureCreateView(image->texture, &d);
  Scope scope;
  if (f3d_wgpu_pop_failed(image->gpu, &scope)) {
    keep_error(image->gpu, &scope, "wgpu made no view");
    if (view != NULL) wgpuTextureViewRelease(view);
    return NULL;
  }
  return (void *)view;
}

void f3d_wgpu_view_release(void *view) {
  if (view != NULL) wgpuTextureViewRelease((WGPUTextureView)view);
}

int f3d_wgpu_image_write(F3dWgpu *gpu, F3dWgpuImage *image, uint32_t mip, uint32_t x,
                         uint32_t y, uint32_t z, uint32_t w, uint32_t h, uint32_t d,
                         uint32_t aspect, const void *data, uint64_t size,
                         uint32_t bytes_per_row, uint32_t rows_per_image) {
  WGPUTexelCopyTextureInfo destination;
  memset(&destination, 0, sizeof destination);
  destination.texture = image->texture;
  destination.mipLevel = mip;
  destination.origin.x = x;
  destination.origin.y = y;
  destination.origin.z = z;
  destination.aspect = (WGPUTextureAspect)aspect;
  WGPUTexelCopyBufferLayout layout;
  memset(&layout, 0, sizeof layout);
  layout.bytesPerRow = bytes_per_row;
  layout.rowsPerImage = rows_per_image;
  WGPUExtent3D extent = {w, h, d};
  f3d_wgpu_push_scope(gpu);
  wgpuQueueWriteTexture(gpu->queue, &destination, data, (size_t)size, &layout, &extent);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope)) {
    keep_error(gpu, &scope, "wgpu would not write the texture");
    return 0;
  }
  return 1;
}

int f3d_wgpu_image_read(F3dWgpu *gpu, F3dWgpuImage *image, uint32_t mip, uint32_t layer,
                        uint32_t x, uint32_t y, uint32_t w, uint32_t h, uint32_t aspect,
                        uint32_t bytes_per_texel, void *out) {
  /* A copy to a buffer takes rows 256 bytes apart. */
  const uint32_t row = w * bytes_per_texel;
  const uint32_t stride = (row + 255u) & ~255u;
  const uint64_t span = (uint64_t)stride * h;
  WGPUBufferDescriptor bd;
  memset(&bd, 0, sizeof bd);
  bd.usage = WGPUBufferUsage_MapRead | WGPUBufferUsage_CopyDst;
  bd.size = span;
  WGPUBuffer staging = wgpuDeviceCreateBuffer(gpu->device, &bd);
  if (staging == NULL) return 0;
  WGPUTexelCopyTextureInfo source;
  memset(&source, 0, sizeof source);
  source.texture = image->texture;
  source.mipLevel = mip;
  source.origin.x = x;
  source.origin.y = y;
  source.origin.z = layer;
  source.aspect = (WGPUTextureAspect)aspect;
  WGPUTexelCopyBufferInfo destination;
  memset(&destination, 0, sizeof destination);
  destination.buffer = staging;
  destination.layout.bytesPerRow = stride;
  destination.layout.rowsPerImage = h;
  WGPUExtent3D extent = {w, h, 1};
  f3d_wgpu_push_scope(gpu);
  WGPUCommandEncoder encoder = wgpuDeviceCreateCommandEncoder(gpu->device, NULL);
  wgpuCommandEncoderCopyTextureToBuffer(encoder, &source, &destination, &extent);
  Scope scope;
  if (!f3d_wgpu_submit_scoped(gpu, encoder, &scope)) {
    keep_error(gpu, &scope, "wgpu would not copy the texture out");
    wgpuBufferRelease(staging);
    return 0;
  }
  int ok = f3d_wgpu_map_wait(gpu, staging, span);
  if (ok) {
    const uint8_t *data = (const uint8_t *)wgpuBufferGetConstMappedRange(staging, 0, (size_t)span);
    if (data == NULL) {
      ok = 0;
    } else {
      for (uint32_t r = 0; r < h; r++) {
        memcpy((uint8_t *)out + (size_t)r * row, data + (size_t)r * stride, row);
      }
    }
    wgpuBufferUnmap(staging);
  }
  wgpuBufferRelease(staging);
  return ok;
}

void *f3d_wgpu_image_native_metal(F3dWgpuImage *image) {
#if defined(__APPLE__)
  return wgpuTextureGetNativeMetalTexture(image->texture);
#else
  (void)image;
  return NULL;
#endif
}

/* ----------------------------------------------------------- samplers */

void *f3d_wgpu_sampler_create(F3dWgpu *gpu, const uint32_t *words, uint32_t count) {
  if (count < 10) return NULL;
  WGPUSamplerDescriptor d;
  memset(&d, 0, sizeof d);
  d.addressModeU = (WGPUAddressMode)words[0];
  d.addressModeV = (WGPUAddressMode)words[1];
  d.addressModeW = (WGPUAddressMode)words[2];
  d.magFilter = (WGPUFilterMode)words[3];
  d.minFilter = (WGPUFilterMode)words[4];
  d.mipmapFilter = (WGPUMipmapFilterMode)words[5];
  d.lodMinClamp = float_of(words[6]);
  d.lodMaxClamp = float_of(words[7]);
  d.compare = (WGPUCompareFunction)words[8];
  d.maxAnisotropy = (uint16_t)(words[9] == 0 ? 1u : words[9]);
  /* Since ABI 9 an eleventh word, when it is there and not nought, is the
   * border a WGPUNativeAddressMode_ClampToBorder reads (a
   * WGPUSamplerBorderColor). */
  WGPUSamplerDescriptorExtras extras;
  memset(&extras, 0, sizeof extras);
  if (count > 10 && words[10] != 0) {
    extras.chain.sType = (WGPUSType)WGPUSType_SamplerDescriptorExtras;
    extras.samplerBorderColor = (WGPUSamplerBorderColor)words[10];
    d.nextInChain = &extras.chain;
  }
  f3d_wgpu_push_scope(gpu);
  WGPUSampler sampler = wgpuDeviceCreateSampler(gpu->device, &d);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope)) {
    keep_error(gpu, &scope, "wgpu made no sampler");
    if (sampler != NULL) wgpuSamplerRelease(sampler);
    return NULL;
  }
  return (void *)sampler;
}

void f3d_wgpu_sampler_release(void *sampler) {
  if (sampler != NULL) wgpuSamplerRelease((WGPUSampler)sampler);
}

/* ------------------------------------------------------------ modules */

void *f3d_wgpu_module_create(F3dWgpu *gpu, const char *wgsl, char *error, uint32_t capacity) {
  if (capacity > 0) error[0] = '\0';
  WGPUShaderSourceWGSL source;
  memset(&source, 0, sizeof source);
  source.chain.sType = WGPUSType_ShaderSourceWGSL;
  source.code = f3d_wgpu_view_of(wgsl);
  WGPUShaderModuleDescriptor d;
  memset(&d, 0, sizeof d);
  d.nextInChain = &source.chain;
  f3d_wgpu_push_scope(gpu);
  WGPUShaderModule module = wgpuDeviceCreateShaderModule(gpu->device, &d);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope) || module == NULL) {
    if (capacity > 0) {
      snprintf(error, capacity, "%s",
               scope.message[0] != '\0' ? scope.message : "the module did not validate");
    }
    if (module != NULL) wgpuShaderModuleRelease(module);
    return NULL;
  }
  return (void *)module;
}

void f3d_wgpu_module_release(void *module) {
  if (module != NULL) wgpuShaderModuleRelease((WGPUShaderModule)module);
}

/* ---------------------------------------------------------- pipelines */

typedef struct Words {
  const uint32_t *at;
  uint32_t count;
  uint32_t next;
  int short_read;
} Words;

static uint32_t take(Words *w) {
  if (w->next >= w->count) {
    w->short_read = 1;
    return 0;
  }
  return w->at[w->next++];
}

static void pipeline_free(F3dWgpuPipeline *p) {
  if (p->pipeline != NULL) wgpuRenderPipelineRelease(p->pipeline);
  if (p->layout != NULL) wgpuPipelineLayoutRelease(p->layout);
  for (uint32_t g = 0; g < p->group_count; g++) {
    if (p->groups[g].layout != NULL) wgpuBindGroupLayoutRelease(p->groups[g].layout);
  }
  free(p);
}

/*
 * The words of a pipeline, in order:
 *
 *  - the bind groups: their count G, then for each its entry count E and E
 *    entries of five words — binding, visibility (WGPUShaderStage bits),
 *    kind (KIND_*), a, b:
 *      uniform:          a = has dynamic offset, b = min binding size
 *      storage:          a = read only
 *      texture:          a = WGPUTextureSampleType, b = WGPUTextureViewDimension
 *      sampler:          a = WGPUSamplerBindingType
 *      storage texture:  a = WGPUStorageTextureAccess, b = WGPUTextureFormat
 *                        (a 2D view)
 *  - the vertex buffers: their count V, then for each its stride, its step
 *    mode (WGPUVertexStepMode), its attribute count A and A attributes of
 *    three words — WGPUVertexFormat, offset, shader location;
 *  - the primitive: WGPUPrimitiveTopology, strip index format
 *    (WGPUIndexFormat), WGPUFrontFace, WGPUCullMode, unclipped depth;
 *  - depth and stencil: present (0 or 1), then when present the
 *    WGPUTextureFormat, depth write (WGPUOptionalBool), depth compare, the
 *    front face's compare, fail, depth fail and pass, the back face's four,
 *    read mask, write mask, depth bias (as an int32), slope scale and clamp
 *    (float bits);
 *  - multisample: the sample count, alpha to coverage;
 *  - the colour targets: their count T, then for each nine words —
 *    WGPUTextureFormat, blend enabled, colour operation, source and
 *    destination factor, alpha operation, source and destination factor,
 *    write mask (WGPUColorWriteMask bits);
 *  - and, since ABI 6 and only when it is not nought, the views the
 *    pipeline draws in one pass (a bit each, the pass's own mask), which
 *    only a build with F3D_WGPU_MULTIVIEW can say.
 */
F3dWgpuPipeline *f3d_wgpu_pipeline_create(F3dWgpu *gpu, void *vertex_module,
                                          const char *vertex_entry, void *fragment_module,
                                          const char *fragment_entry, const uint32_t *words,
                                          uint32_t count, char *error, uint32_t capacity) {
  if (capacity > 0) error[0] = '\0';
  F3dWgpuPipeline *p = (F3dWgpuPipeline *)calloc(1, sizeof(F3dWgpuPipeline));
  if (p == NULL) return NULL;
  p->gpu = gpu;
  Words w = {words, count, 0, 0};
  f3d_wgpu_push_scope(gpu);

  const uint32_t groups = take(&w);
  if (groups > F3D_WGPU_MAX_GROUPS) {
    Scope ignored;
    f3d_wgpu_pop_failed(gpu, &ignored);
    if (capacity > 0) {
      snprintf(error, capacity, "%u bind groups; at most %u", groups, F3D_WGPU_MAX_GROUPS);
    }
    free(p);
    return NULL;
  }
  p->group_count = groups;
  WGPUBindGroupLayout layouts[F3D_WGPU_MAX_GROUPS];
  for (uint32_t g = 0; g < groups; g++) {
    const uint32_t n = take(&w);
    if (n > F3D_WGPU_MAX_ENTRIES) {
      Scope ignored;
      f3d_wgpu_pop_failed(gpu, &ignored);
      if (capacity > 0) {
        snprintf(error, capacity, "group %u has %u bindings; at most %u", g, n,
                 F3D_WGPU_MAX_ENTRIES);
      }
      p->group_count = g;
      pipeline_free(p);
      return NULL;
    }
    WGPUBindGroupLayoutEntry entries[F3D_WGPU_MAX_ENTRIES];
    memset(entries, 0, sizeof entries);
    GroupLayout *group = &p->groups[g];
    group->count = n;
    for (uint32_t i = 0; i < n; i++) {
      const uint32_t binding = take(&w);
      const uint32_t visibility = take(&w);
      const uint32_t kind = take(&w);
      const uint32_t a = take(&w);
      const uint32_t b = take(&w);
      group->bindings[i] = binding;
      group->kinds[i] = kind;
      WGPUBindGroupLayoutEntry *e = &entries[i];
      e->binding = binding;
      e->visibility = (WGPUShaderStage)visibility;
      switch (kind) {
        case KIND_UNIFORM:
          e->buffer.type = WGPUBufferBindingType_Uniform;
          e->buffer.hasDynamicOffset = a ? 1u : 0u;
          e->buffer.minBindingSize = b;
          break;
        case KIND_STORAGE:
          e->buffer.type = a ? WGPUBufferBindingType_ReadOnlyStorage : WGPUBufferBindingType_Storage;
          break;
        case KIND_TEXTURE:
          e->texture.sampleType = (WGPUTextureSampleType)a;
          e->texture.viewDimension = (WGPUTextureViewDimension)b;
          break;
        case KIND_SAMPLER:
          e->sampler.type = (WGPUSamplerBindingType)a;
          break;
        default:
          e->storageTexture.access = (WGPUStorageTextureAccess)a;
          e->storageTexture.format = (WGPUTextureFormat)b;
          e->storageTexture.viewDimension = WGPUTextureViewDimension_2D;
          break;
      }
    }
    WGPUBindGroupLayoutDescriptor ld;
    memset(&ld, 0, sizeof ld);
    ld.entryCount = group->count;
    ld.entries = entries;
    group->layout = wgpuDeviceCreateBindGroupLayout(gpu->device, &ld);
    layouts[g] = group->layout;
  }
  WGPUPipelineLayoutDescriptor pld;
  memset(&pld, 0, sizeof pld);
  pld.bindGroupLayoutCount = groups;
  pld.bindGroupLayouts = layouts;
  p->layout = wgpuDeviceCreatePipelineLayout(gpu->device, &pld);

  WGPUVertexBufferLayout buffers[F3D_WGPU_MAX_VERTEX_BUFFERS];
  WGPUVertexAttribute attributes[F3D_WGPU_MAX_VERTEX_BUFFERS][F3D_WGPU_MAX_ATTRIBUTES];
  memset(buffers, 0, sizeof buffers);
  memset(attributes, 0, sizeof attributes);
  uint32_t buffer_count = take(&w);
  if (buffer_count > F3D_WGPU_MAX_VERTEX_BUFFERS) buffer_count = F3D_WGPU_MAX_VERTEX_BUFFERS;
  for (uint32_t i = 0; i < buffer_count; i++) {
    buffers[i].arrayStride = take(&w);
    buffers[i].stepMode = (WGPUVertexStepMode)take(&w);
    const uint32_t n = take(&w);
    uint32_t kept = 0;
    for (uint32_t a = 0; a < n; a++) {
      const uint32_t format = take(&w);
      const uint32_t offset = take(&w);
      const uint32_t location = take(&w);
      if (kept >= F3D_WGPU_MAX_ATTRIBUTES) continue;
      attributes[i][kept].format = (WGPUVertexFormat)format;
      attributes[i][kept].offset = offset;
      attributes[i][kept].shaderLocation = location;
      kept++;
    }
    buffers[i].attributeCount = kept;
    buffers[i].attributes = attributes[i];
  }

  WGPURenderPipelineDescriptor d;
  memset(&d, 0, sizeof d);
  d.layout = p->layout;
  d.vertex.module = (WGPUShaderModule)vertex_module;
  d.vertex.entryPoint = f3d_wgpu_view_of(vertex_entry);
  d.vertex.bufferCount = buffer_count;
  d.vertex.buffers = buffers;
  d.primitive.topology = (WGPUPrimitiveTopology)take(&w);
  d.primitive.stripIndexFormat = (WGPUIndexFormat)take(&w);
  d.primitive.frontFace = (WGPUFrontFace)take(&w);
  d.primitive.cullMode = (WGPUCullMode)take(&w);
  d.primitive.unclippedDepth = take(&w) ? 1u : 0u;

  WGPUDepthStencilState depth;
  memset(&depth, 0, sizeof depth);
  if (take(&w)) {
    depth.format = (WGPUTextureFormat)take(&w);
    depth.depthWriteEnabled = (WGPUOptionalBool)take(&w);
    depth.depthCompare = (WGPUCompareFunction)take(&w);
    depth.stencilFront.compare = (WGPUCompareFunction)take(&w);
    depth.stencilFront.failOp = (WGPUStencilOperation)take(&w);
    depth.stencilFront.depthFailOp = (WGPUStencilOperation)take(&w);
    depth.stencilFront.passOp = (WGPUStencilOperation)take(&w);
    depth.stencilBack.compare = (WGPUCompareFunction)take(&w);
    depth.stencilBack.failOp = (WGPUStencilOperation)take(&w);
    depth.stencilBack.depthFailOp = (WGPUStencilOperation)take(&w);
    depth.stencilBack.passOp = (WGPUStencilOperation)take(&w);
    depth.stencilReadMask = take(&w);
    depth.stencilWriteMask = take(&w);
    depth.depthBias = (int32_t)take(&w);
    depth.depthBiasSlopeScale = float_of(take(&w));
    depth.depthBiasClamp = float_of(take(&w));
    d.depthStencil = &depth;
  }

  d.multisample.count = take(&w);
  d.multisample.mask = 0xFFFFFFFFu;
  d.multisample.alphaToCoverageEnabled = take(&w) ? 1u : 0u;

  WGPUColorTargetState targets[F3D_WGPU_MAX_TARGETS];
  WGPUBlendState blends[F3D_WGPU_MAX_TARGETS];
  memset(targets, 0, sizeof targets);
  memset(blends, 0, sizeof blends);
  uint32_t target_count = take(&w);
  if (target_count > F3D_WGPU_MAX_TARGETS) target_count = F3D_WGPU_MAX_TARGETS;
  for (uint32_t i = 0; i < target_count; i++) {
    targets[i].format = (WGPUTextureFormat)take(&w);
    const uint32_t blending = take(&w);
    blends[i].color.operation = (WGPUBlendOperation)take(&w);
    blends[i].color.srcFactor = (WGPUBlendFactor)take(&w);
    blends[i].color.dstFactor = (WGPUBlendFactor)take(&w);
    blends[i].alpha.operation = (WGPUBlendOperation)take(&w);
    blends[i].alpha.srcFactor = (WGPUBlendFactor)take(&w);
    blends[i].alpha.dstFactor = (WGPUBlendFactor)take(&w);
    targets[i].writeMask = (WGPUColorWriteMask)take(&w);
    targets[i].blend = blending ? &blends[i] : NULL;
  }
  WGPUFragmentState fragment;
  memset(&fragment, 0, sizeof fragment);
  if (fragment_module != NULL) {
    fragment.module = (WGPUShaderModule)fragment_module;
    fragment.entryPoint = f3d_wgpu_view_of(fragment_entry);
    fragment.targetCount = target_count;
    fragment.targets = targets;
    d.fragment = &fragment;
  }

  if (w.short_read) {
    Scope ignored;
    f3d_wgpu_pop_failed(gpu, &ignored);
    if (capacity > 0) {
      snprintf(error, capacity, "the pipeline's description ended after %u words", count);
    }
    pipeline_free(p);
    return NULL;
  }
  const uint32_t view_mask = w.next < w.count ? take(&w) : 0u;
#if defined(F3D_WGPU_MULTIVIEW)
  WGPUMultiviewF3D multiview;
  memset(&multiview, 0, sizeof multiview);
  if (view_mask != 0u) {
    multiview.chain.sType = (WGPUSType)WGPUSType_MultiviewF3D;
    multiview.viewMask = view_mask;
    d.nextInChain = &multiview.chain;
  }
#else
  if (view_mask != 0u) {
    Scope ignored;
    f3d_wgpu_pop_failed(gpu, &ignored);
    if (capacity > 0) snprintf(error, capacity, "%s", NO_MULTIVIEW);
    pipeline_free(p);
    return NULL;
  }
#endif
  p->pipeline = wgpuDeviceCreateRenderPipeline(gpu->device, &d);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope) || p->pipeline == NULL) {
    if (capacity > 0) {
      snprintf(error, capacity, "%s",
               scope.message[0] != '\0' ? scope.message : "the pipeline did not validate");
    }
    pipeline_free(p);
    return NULL;
  }
  return p;
}

void f3d_wgpu_pipeline_release(F3dWgpuPipeline *pipeline) {
  if (pipeline != NULL) pipeline_free(pipeline);
}

void *f3d_wgpu_bind_group_create(F3dWgpuPipeline *pipeline, uint32_t group,
                                 const uint32_t *bindings, void *const *resources,
                                 const uint64_t *offsets, const uint64_t *sizes,
                                 uint32_t count) {
  F3dWgpu *gpu = pipeline->gpu;
  if (group >= pipeline->group_count || count > F3D_WGPU_MAX_ENTRIES) {
    snprintf(gpu->error, sizeof gpu->error, "no group %u of %u entries in the layout", group,
             count);
    return NULL;
  }
  const GroupLayout *layout = &pipeline->groups[group];
  WGPUBindGroupEntry entries[F3D_WGPU_MAX_ENTRIES];
  memset(entries, 0, sizeof entries);
  for (uint32_t i = 0; i < count; i++) {
    entries[i].binding = bindings[i];
    uint32_t kind = KIND_TEXTURE;
    for (uint32_t k = 0; k < layout->count; k++) {
      if (layout->bindings[k] == bindings[i]) {
        kind = layout->kinds[k];
        break;
      }
    }
    switch (kind) {
      case KIND_UNIFORM:
      case KIND_STORAGE: {
        const F3dWgpuBuffer *b = (const F3dWgpuBuffer *)resources[i];
        entries[i].buffer = b->buffer;
        entries[i].offset = offsets[i];
        entries[i].size = sizes[i] == 0 ? f3d_wgpu_padded(b->size) - offsets[i] : sizes[i];
        break;
      }
      case KIND_SAMPLER:
        entries[i].sampler = (WGPUSampler)resources[i];
        break;
      default:
        entries[i].textureView = (WGPUTextureView)resources[i];
        break;
    }
  }
  WGPUBindGroupDescriptor d;
  memset(&d, 0, sizeof d);
  d.layout = layout->layout;
  d.entryCount = count;
  d.entries = entries;
  f3d_wgpu_push_scope(gpu);
  WGPUBindGroup made = wgpuDeviceCreateBindGroup(gpu->device, &d);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope) || made == NULL) {
    keep_error(gpu, &scope, "wgpu made no bind group");
    if (made != NULL) wgpuBindGroupRelease(made);
    return NULL;
  }
  return (void *)made;
}

void f3d_wgpu_bind_group_release(void *group) {
  if (group != NULL) wgpuBindGroupRelease((WGPUBindGroup)group);
}

/* ------------------------------------------------------------- passes */

static double double_of(Words *w) {
  const uint64_t low = take(w);
  const uint64_t high = take(w);
  const uint64_t bits = low | (high << 32);
  double value;
  memcpy(&value, &bits, sizeof value);
  return value;
}

/*
 * The words of a pass, in order: the colour attachment count C, then for
 * each thirteen words — the view's index in [views], the resolve target's
 * index (0xFFFFFFFF for none), WGPULoadOp, WGPUStoreOp, the clear value's
 * red, green, blue and alpha (each a double, its low word first, so an
 * integer target clears to a 32-bit value exactly), and the depth slice
 * (0xFFFFFFFF for a view that is not of a 3D texture); then whether there
 * is a depth attachment (0 or 1) and, when there is, nine words — the
 * view's index, depth WGPULoadOp and WGPUStoreOp, the clear depth (float
 * bits), depth read only, stencil WGPULoadOp and WGPUStoreOp, the clear
 * stencil, stencil read only. A load or store of 0 (undefined) is what a
 * read-only aspect, or a format without that aspect, must say. Since ABI 6
 * a last word, when it is there and not nought, is the views the pass draws
 * at once, a bit each, every attachment a 2D array view with a layer per
 * view; only a build with F3D_WGPU_MULTIVIEW can say it.
 */
F3dWgpuRender *f3d_wgpu_render_begin(F3dWgpu *gpu, const uint32_t *words, uint32_t count,
                                     void *const *views, uint32_t view_count) {
  return f3d_wgpu_render_begin_timed(gpu, words, count, views, view_count, NULL, 0xFFFFFFFFu,
                                     0xFFFFFFFFu);
}

F3dWgpuRender *f3d_wgpu_render_begin_timed(F3dWgpu *gpu, const uint32_t *words, uint32_t count,
                                           void *const *views, uint32_t view_count,
                                           F3dWgpuQuerySet *query_set, uint32_t begin,
                                           uint32_t end) {
  return f3d_wgpu_render_begin_queried(gpu, words, count, views, view_count, query_set, begin,
                                       end, NULL);
}

F3dWgpuRender *f3d_wgpu_render_begin_queried(F3dWgpu *gpu, const uint32_t *words, uint32_t count,
                                             void *const *views, uint32_t view_count,
                                             F3dWgpuQuerySet *query_set, uint32_t begin,
                                             uint32_t end, F3dWgpuQuerySet *occlusion) {
  Words w = {words, count, 0, 0};
  WGPURenderPassColorAttachment colors[F3D_WGPU_MAX_TARGETS];
  memset(colors, 0, sizeof colors);
  uint32_t color_count = take(&w);
  if (color_count > F3D_WGPU_MAX_TARGETS) color_count = F3D_WGPU_MAX_TARGETS;
  for (uint32_t i = 0; i < color_count; i++) {
    const uint32_t view = take(&w);
    const uint32_t resolve = take(&w);
    colors[i].view = view < view_count ? (WGPUTextureView)views[view] : NULL;
    colors[i].resolveTarget = resolve < view_count ? (WGPUTextureView)views[resolve] : NULL;
    colors[i].loadOp = (WGPULoadOp)take(&w);
    colors[i].storeOp = (WGPUStoreOp)take(&w);
    colors[i].clearValue.r = double_of(&w);
    colors[i].clearValue.g = double_of(&w);
    colors[i].clearValue.b = double_of(&w);
    colors[i].clearValue.a = double_of(&w);
    colors[i].depthSlice = take(&w);
  }
  WGPURenderPassDepthStencilAttachment depth;
  memset(&depth, 0, sizeof depth);
  const int has_depth = take(&w) != 0;
  if (has_depth) {
    const uint32_t view = take(&w);
    depth.view = view < view_count ? (WGPUTextureView)views[view] : NULL;
    depth.depthLoadOp = (WGPULoadOp)take(&w);
    depth.depthStoreOp = (WGPUStoreOp)take(&w);
    depth.depthClearValue = float_of(take(&w));
    depth.depthReadOnly = take(&w) ? 1u : 0u;
    depth.stencilLoadOp = (WGPULoadOp)take(&w);
    depth.stencilStoreOp = (WGPUStoreOp)take(&w);
    depth.stencilClearValue = take(&w);
    depth.stencilReadOnly = take(&w) ? 1u : 0u;
  }
  if (w.short_read) {
    snprintf(gpu->error, sizeof gpu->error, "the pass's description ended after %u words", count);
    return NULL;
  }
  const uint32_t view_mask = w.next < w.count ? take(&w) : 0u;
#if !defined(F3D_WGPU_MULTIVIEW)
  if (view_mask != 0u) {
    snprintf(gpu->error, sizeof gpu->error, "%s", NO_MULTIVIEW);
    return NULL;
  }
#endif
  F3dWgpuRender *pass = (F3dWgpuRender *)calloc(1, sizeof(F3dWgpuRender));
  if (pass == NULL) return NULL;
  pass->gpu = gpu;
  f3d_wgpu_push_scope(gpu);
  pass->encoder = wgpuDeviceCreateCommandEncoder(gpu->device, NULL);
  WGPURenderPassDescriptor d;
  memset(&d, 0, sizeof d);
  d.colorAttachmentCount = color_count;
  d.colorAttachments = colors;
  d.depthStencilAttachment = has_depth ? &depth : NULL;
  WGPUPassTimestampWrites writes;
  memset(&writes, 0, sizeof writes);
  if (query_set != NULL) {
    writes.querySet = query_set->set;
    writes.beginningOfPassWriteIndex = begin == 0xFFFFFFFFu ? WGPU_QUERY_SET_INDEX_UNDEFINED : begin;
    writes.endOfPassWriteIndex = end == 0xFFFFFFFFu ? WGPU_QUERY_SET_INDEX_UNDEFINED : end;
    d.timestampWrites = &writes;
  }
  if (occlusion != NULL) d.occlusionQuerySet = occlusion->set;
#if defined(F3D_WGPU_MULTIVIEW)
  WGPUMultiviewF3D multiview;
  memset(&multiview, 0, sizeof multiview);
  if (view_mask != 0u) {
    multiview.chain.sType = (WGPUSType)WGPUSType_MultiviewF3D;
    multiview.viewMask = view_mask;
    d.nextInChain = &multiview.chain;
  }
#endif
  pass->pass = wgpuCommandEncoderBeginRenderPass(pass->encoder, &d);
  /* The contract's starting blend constant, transparent black, said
   * outright: wgpu refuses a draw reading a constant nobody set. */
  const WGPUColor transparent = {0, 0, 0, 0};
  wgpuRenderPassEncoderSetBlendConstant(pass->pass, &transparent);
  return pass;
}

void f3d_wgpu_render_pipeline(F3dWgpuRender *pass, F3dWgpuPipeline *pipeline) {
  if (pass->bundle != NULL) {
    wgpuRenderBundleEncoderSetPipeline(pass->bundle, pipeline->pipeline);
  } else {
    wgpuRenderPassEncoderSetPipeline(pass->pass, pipeline->pipeline);
  }
}

void f3d_wgpu_render_bind_group(F3dWgpuRender *pass, uint32_t index, void *group,
                                const uint32_t *dynamic_offsets, uint32_t count) {
  if (pass->bundle != NULL) {
    wgpuRenderBundleEncoderSetBindGroup(pass->bundle, index, (WGPUBindGroup)group, count,
                                        dynamic_offsets);
  } else {
    wgpuRenderPassEncoderSetBindGroup(pass->pass, index, (WGPUBindGroup)group, count,
                                      dynamic_offsets);
  }
}

void f3d_wgpu_render_vertex_buffer(F3dWgpuRender *pass, uint32_t slot, F3dWgpuBuffer *buffer,
                                   uint64_t offset, uint64_t size) {
  const uint64_t span = size == 0 ? WGPU_WHOLE_SIZE : size;
  if (pass->bundle != NULL) {
    wgpuRenderBundleEncoderSetVertexBuffer(pass->bundle, slot, buffer->buffer, offset, span);
  } else {
    wgpuRenderPassEncoderSetVertexBuffer(pass->pass, slot, buffer->buffer, offset, span);
  }
}

void f3d_wgpu_render_index_buffer(F3dWgpuRender *pass, F3dWgpuBuffer *buffer, uint32_t format,
                                  uint64_t offset, uint64_t size) {
  const uint64_t span = size == 0 ? WGPU_WHOLE_SIZE : size;
  if (pass->bundle != NULL) {
    wgpuRenderBundleEncoderSetIndexBuffer(pass->bundle, buffer->buffer, (WGPUIndexFormat)format,
                                          offset, span);
  } else {
    wgpuRenderPassEncoderSetIndexBuffer(pass->pass, buffer->buffer, (WGPUIndexFormat)format,
                                        offset, span);
  }
}

/* The four that belong to a pass and not to its draws: a bundle records
 * none of them, and the Dart side refuses them there before they come. */
void f3d_wgpu_render_viewport(F3dWgpuRender *pass, float x, float y, float w, float h,
                              float min_depth, float max_depth) {
  if (pass->pass == NULL) return;
  wgpuRenderPassEncoderSetViewport(pass->pass, x, y, w, h, min_depth, max_depth);
}

void f3d_wgpu_render_scissor(F3dWgpuRender *pass, uint32_t x, uint32_t y, uint32_t w,
                             uint32_t h) {
  if (pass->pass == NULL) return;
  wgpuRenderPassEncoderSetScissorRect(pass->pass, x, y, w, h);
}

void f3d_wgpu_render_stencil_reference(F3dWgpuRender *pass, uint32_t reference) {
  if (pass->pass == NULL) return;
  wgpuRenderPassEncoderSetStencilReference(pass->pass, reference);
}

void f3d_wgpu_render_blend_constant(F3dWgpuRender *pass, double r, double g, double b,
                                    double a) {
  if (pass->pass == NULL) return;
  WGPUColor color = {r, g, b, a};
  wgpuRenderPassEncoderSetBlendConstant(pass->pass, &color);
}

void f3d_wgpu_render_draw(F3dWgpuRender *pass, uint32_t vertices, uint32_t instances,
                          uint32_t first_vertex, uint32_t first_instance) {
  if (pass->bundle != NULL) {
    wgpuRenderBundleEncoderDraw(pass->bundle, vertices, instances, first_vertex, first_instance);
  } else {
    wgpuRenderPassEncoderDraw(pass->pass, vertices, instances, first_vertex, first_instance);
  }
}

void f3d_wgpu_render_draw_indexed(F3dWgpuRender *pass, uint32_t indices, uint32_t instances,
                                  uint32_t first_index, int32_t base_vertex,
                                  uint32_t first_instance) {
  if (pass->bundle != NULL) {
    wgpuRenderBundleEncoderDrawIndexed(pass->bundle, indices, instances, first_index, base_vertex,
                                       first_instance);
  } else {
    wgpuRenderPassEncoderDrawIndexed(pass->pass, indices, instances, first_index, base_vertex,
                                     first_instance);
  }
}

void f3d_wgpu_render_draw_indirect(F3dWgpuRender *pass, F3dWgpuBuffer *buffer, uint64_t offset,
                                   int indexed) {
  if (pass->bundle != NULL) {
    if (indexed) {
      wgpuRenderBundleEncoderDrawIndexedIndirect(pass->bundle, buffer->buffer, offset);
    } else {
      wgpuRenderBundleEncoderDrawIndirect(pass->bundle, buffer->buffer, offset);
    }
  } else if (indexed) {
    wgpuRenderPassEncoderDrawIndexedIndirect(pass->pass, buffer->buffer, offset);
  } else {
    wgpuRenderPassEncoderDrawIndirect(pass->pass, buffer->buffer, offset);
  }
}

/* A bundle has no multi-draw: its draws are recorded one by one, and a
 * count buffer, which one by one cannot honour, is refused on the Dart side
 * before it comes. */
void f3d_wgpu_render_multi_draw_indirect(F3dWgpuRender *pass, F3dWgpuBuffer *buffer,
                                         uint64_t offset, uint32_t count,
                                         F3dWgpuBuffer *count_buffer, uint64_t count_offset) {
  if (pass->bundle != NULL) {
    for (uint32_t i = 0; i < count; i++) {
      wgpuRenderBundleEncoderDrawIndexedIndirect(pass->bundle, buffer->buffer,
                                                 offset + (uint64_t)i * 20u);
    }
  } else if (count_buffer == NULL) {
    wgpuRenderPassEncoderMultiDrawIndexedIndirect(pass->pass, buffer->buffer, offset, count);
  } else {
    wgpuRenderPassEncoderMultiDrawIndexedIndirectCount(pass->pass, buffer->buffer, offset,
                                                       count_buffer->buffer, count_offset, count);
  }
}

void f3d_wgpu_render_begin_occlusion(F3dWgpuRender *pass, uint32_t index) {
  if (pass->pass == NULL) return;
  wgpuRenderPassEncoderBeginOcclusionQuery(pass->pass, index);
}

void f3d_wgpu_render_end_occlusion(F3dWgpuRender *pass) {
  if (pass->pass == NULL) return;
  wgpuRenderPassEncoderEndOcclusionQuery(pass->pass);
}

void f3d_wgpu_render_execute_bundles(F3dWgpuRender *pass, void *const *bundles, uint32_t count) {
  if (pass->pass == NULL || count == 0) return;
  wgpuRenderPassEncoderExecuteBundles(pass->pass, count, (const WGPURenderBundle *)bundles);
}

int f3d_wgpu_render_end(F3dWgpuRender *pass) {
  F3dWgpu *gpu = pass->gpu;
  if (pass->pass == NULL) {
    snprintf(gpu->error, sizeof gpu->error, "a bundle is finished, not ended");
    return 0;
  }
  wgpuRenderPassEncoderEnd(pass->pass);
  wgpuRenderPassEncoderRelease(pass->pass);
  Scope scope;
  const int failed = !f3d_wgpu_submit_scoped(gpu, pass->encoder, &scope);
  if (failed) keep_error(gpu, &scope, "wgpu refused the pass");
  free(pass);
  return !failed;
}

/* ------------------------------------------------------------ bundles */

F3dWgpuRender *f3d_wgpu_bundle_begin(F3dWgpu *gpu, const uint32_t *color_formats,
                                     uint32_t color_count, uint32_t depth_format,
                                     uint32_t samples, int depth_read_only,
                                     int stencil_read_only) {
  if (color_count > F3D_WGPU_MAX_TARGETS) {
    snprintf(gpu->error, sizeof gpu->error, "%u colour formats; at most %u", color_count,
             F3D_WGPU_MAX_TARGETS);
    return NULL;
  }
  WGPUTextureFormat formats[F3D_WGPU_MAX_TARGETS];
  for (uint32_t i = 0; i < color_count; i++) formats[i] = (WGPUTextureFormat)color_formats[i];
  WGPURenderBundleEncoderDescriptor d;
  memset(&d, 0, sizeof d);
  d.colorFormatCount = color_count;
  d.colorFormats = formats;
  d.depthStencilFormat = (WGPUTextureFormat)depth_format;
  d.sampleCount = samples == 0 ? 1u : samples;
  d.depthReadOnly = depth_read_only ? 1u : 0u;
  d.stencilReadOnly = stencil_read_only ? 1u : 0u;
  F3dWgpuRender *pass = (F3dWgpuRender *)calloc(1, sizeof(F3dWgpuRender));
  if (pass == NULL) return NULL;
  pass->gpu = gpu;
  f3d_wgpu_push_scope(gpu);
  pass->bundle = wgpuDeviceCreateRenderBundleEncoder(gpu->device, &d);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope) || pass->bundle == NULL) {
    keep_error(gpu, &scope, "wgpu made no bundle encoder");
    if (pass->bundle != NULL) wgpuRenderBundleEncoderRelease(pass->bundle);
    free(pass);
    return NULL;
  }
  return pass;
}

void *f3d_wgpu_bundle_finish(F3dWgpuRender *pass) {
  F3dWgpu *gpu = pass->gpu;
  if (pass->bundle == NULL) {
    snprintf(gpu->error, sizeof gpu->error, "a pass is ended, not finished");
    return NULL;
  }
  /* wgpu checks what a bundle recorded when it is finished, so the scope
   * is around this alone: a pass open meanwhile keeps its own. */
  f3d_wgpu_push_scope(gpu);
  WGPURenderBundle bundle = wgpuRenderBundleEncoderFinish(pass->bundle, NULL);
  wgpuRenderBundleEncoderRelease(pass->bundle);
  free(pass);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope) || bundle == NULL) {
    keep_error(gpu, &scope, "wgpu refused the bundle");
    if (bundle != NULL) wgpuRenderBundleRelease(bundle);
    return NULL;
  }
  return (void *)bundle;
}

void f3d_wgpu_bundle_release(void *bundle) {
  if (bundle != NULL) wgpuRenderBundleRelease((WGPURenderBundle)bundle);
}

/* ------------------------------------------------------------ queries */

F3dWgpuQuerySet *f3d_wgpu_query_set_create(F3dWgpu *gpu, uint32_t type, uint32_t count) {
  F3dWgpuQuerySet *q = (F3dWgpuQuerySet *)calloc(1, sizeof(F3dWgpuQuerySet));
  if (q == NULL) return NULL;
  WGPUQuerySetDescriptor d;
  memset(&d, 0, sizeof d);
  d.type = type == F3D_WGPU_QUERY_TIMESTAMP ? WGPUQueryType_Timestamp : WGPUQueryType_Occlusion;
  d.count = count;
  f3d_wgpu_push_scope(gpu);
  q->set = wgpuDeviceCreateQuerySet(gpu->device, &d);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope) || q->set == NULL) {
    keep_error(gpu, &scope, "wgpu made no query set");
    if (q->set != NULL) wgpuQuerySetRelease(q->set);
    free(q);
    return NULL;
  }
  q->gpu = gpu;
  q->type = type;
  q->count = count;
  return q;
}

void f3d_wgpu_query_set_release(F3dWgpuQuerySet *query_set) {
  if (query_set == NULL) return;
  if (query_set->set != NULL) wgpuQuerySetRelease(query_set->set);
  free(query_set);
}

int f3d_wgpu_query_read(F3dWgpuQuerySet *query_set, uint32_t first, uint32_t count,
                        uint64_t *out) {
  if (count == 0) return 1;
  F3dWgpu *gpu = query_set->gpu;
  const uint64_t span = (uint64_t)count * 8u;
  /* Resolved into a buffer of its own, at an offset of nought (webgpu.h
   * asks 256-byte alignment of it), then copied out to be mapped. */
  WGPUBufferDescriptor rd;
  memset(&rd, 0, sizeof rd);
  rd.usage = WGPUBufferUsage_QueryResolve | WGPUBufferUsage_CopySrc;
  rd.size = span;
  WGPUBufferDescriptor sd;
  memset(&sd, 0, sizeof sd);
  sd.usage = WGPUBufferUsage_MapRead | WGPUBufferUsage_CopyDst;
  sd.size = span;
  f3d_wgpu_push_scope(gpu);
  WGPUBuffer resolved = wgpuDeviceCreateBuffer(gpu->device, &rd);
  WGPUBuffer staging = wgpuDeviceCreateBuffer(gpu->device, &sd);
  WGPUCommandEncoder encoder = wgpuDeviceCreateCommandEncoder(gpu->device, NULL);
  wgpuCommandEncoderResolveQuerySet(encoder, query_set->set, first, count, resolved, 0);
  wgpuCommandEncoderCopyBufferToBuffer(encoder, resolved, 0, staging, 0, span);
  Scope scope;
  int ok = f3d_wgpu_submit_scoped(gpu, encoder, &scope);
  if (!ok) keep_error(gpu, &scope, "wgpu would not resolve the queries");
  if (ok) ok = f3d_wgpu_map_wait(gpu, staging, span);
  if (ok) {
    const uint64_t *data =
        (const uint64_t *)wgpuBufferGetConstMappedRange(staging, 0, (size_t)span);
    if (data == NULL) {
      ok = 0;
    } else {
      /* Ticks of the queue's period, nanoseconds each only where it is one. */
      const double period = query_set->type == F3D_WGPU_QUERY_TIMESTAMP
                                ? (double)wgpuQueueGetTimestampPeriod(gpu->queue)
                                : 1.0;
      for (uint32_t i = 0; i < count; i++) {
        out[i] = period == 1.0 ? data[i] : (uint64_t)((double)data[i] * period + 0.5);
      }
    }
    wgpuBufferUnmap(staging);
  }
  if (resolved != NULL) wgpuBufferRelease(resolved);
  if (staging != NULL) wgpuBufferRelease(staging);
  return ok;
}

/* ------------------------------------------------------------- copies */

F3dWgpuEncoder *f3d_wgpu_encoder_begin(F3dWgpu *gpu) {
  F3dWgpuEncoder *e = (F3dWgpuEncoder *)calloc(1, sizeof(F3dWgpuEncoder));
  if (e == NULL) return NULL;
  e->gpu = gpu;
  f3d_wgpu_push_scope(gpu);
  e->encoder = wgpuDeviceCreateCommandEncoder(gpu->device, NULL);
  return e;
}

static WGPUTexelCopyTextureInfo located(F3dWgpuImage *image, const uint32_t *at) {
  WGPUTexelCopyTextureInfo info;
  memset(&info, 0, sizeof info);
  info.texture = image->texture;
  info.mipLevel = at[0];
  info.origin.x = at[1];
  info.origin.y = at[2];
  info.origin.z = at[3];
  info.aspect = (WGPUTextureAspect)at[4];
  return info;
}

void f3d_wgpu_encoder_copy_buffer(F3dWgpuEncoder *encoder, F3dWgpuBuffer *from,
                                  uint64_t from_offset, F3dWgpuBuffer *to, uint64_t to_offset,
                                  uint64_t size) {
  wgpuCommandEncoderCopyBufferToBuffer(encoder->encoder, from->buffer, from_offset, to->buffer,
                                       to_offset, size);
}

void f3d_wgpu_encoder_clear_buffer(F3dWgpuEncoder *encoder, F3dWgpuBuffer *buffer,
                                   uint64_t offset, uint64_t size) {
  wgpuCommandEncoderClearBuffer(encoder->encoder, buffer->buffer, offset, size);
}

void f3d_wgpu_encoder_copy_image(F3dWgpuEncoder *encoder, F3dWgpuImage *from,
                                 const uint32_t *from_location, F3dWgpuImage *to,
                                 const uint32_t *to_location, uint32_t w, uint32_t h,
                                 uint32_t d) {
  const WGPUTexelCopyTextureInfo source = located(from, from_location);
  const WGPUTexelCopyTextureInfo destination = located(to, to_location);
  WGPUExtent3D extent = {w, h, d};
  wgpuCommandEncoderCopyTextureToTexture(encoder->encoder, &source, &destination, &extent);
}

void f3d_wgpu_encoder_copy_buffer_to_image(F3dWgpuEncoder *encoder, F3dWgpuBuffer *from,
                                           uint64_t offset, uint32_t bytes_per_row,
                                           uint32_t rows_per_image, F3dWgpuImage *to,
                                           const uint32_t *location, uint32_t w, uint32_t h,
                                           uint32_t d) {
  WGPUTexelCopyBufferInfo source;
  memset(&source, 0, sizeof source);
  source.buffer = from->buffer;
  source.layout.offset = offset;
  source.layout.bytesPerRow = bytes_per_row;
  source.layout.rowsPerImage = rows_per_image;
  const WGPUTexelCopyTextureInfo destination = located(to, location);
  WGPUExtent3D extent = {w, h, d};
  wgpuCommandEncoderCopyBufferToTexture(encoder->encoder, &source, &destination, &extent);
}

void f3d_wgpu_encoder_copy_image_to_buffer(F3dWgpuEncoder *encoder, F3dWgpuImage *from,
                                           const uint32_t *location, F3dWgpuBuffer *to,
                                           uint64_t offset, uint32_t bytes_per_row,
                                           uint32_t rows_per_image, uint32_t w, uint32_t h,
                                           uint32_t d) {
  const WGPUTexelCopyTextureInfo source = located(from, location);
  WGPUTexelCopyBufferInfo destination;
  memset(&destination, 0, sizeof destination);
  destination.buffer = to->buffer;
  destination.layout.offset = offset;
  destination.layout.bytesPerRow = bytes_per_row;
  destination.layout.rowsPerImage = rows_per_image;
  WGPUExtent3D extent = {w, h, d};
  wgpuCommandEncoderCopyTextureToBuffer(encoder->encoder, &source, &destination, &extent);
}

int f3d_wgpu_encoder_submit(F3dWgpuEncoder *encoder) {
  F3dWgpu *gpu = encoder->gpu;
  Scope scope;
  const int failed = !f3d_wgpu_submit_scoped(gpu, encoder->encoder, &scope);
  if (failed) keep_error(gpu, &scope, "wgpu refused the copies");
  free(encoder);
  return !failed;
}
