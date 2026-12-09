/*
 * External targets (ABI 10): textures this library did not make, wrapped as
 * images, and a frame of the drawing half drawn into one.
 *
 * What a compositor hands out is such a texture: on visionOS an immersive
 * space has no layer and no surface, and each frame the compositor gives
 * new colour and depth textures to draw into (CompositorServices'
 * LayerRenderer drawable). f3d_wgpu_image_from_metal wraps one as an
 * F3dWgpuImage, which the drawing half then draws into like any image of
 * its own, and an F3dWgpuTarget draws a finished frame over a layer of it
 * as a surface draws a frame onto a window (f3d_wgpu_surface.c): stretched
 * by a full-screen triangle, so the frame's size and format are the
 * renderer's and the target's are the compositor's.
 *
 * Wrapping needs wgpu-native's wgpuDeviceCreateTextureFromMetalF3D, which
 * only the build of `tool/hook/wgpu_native_visionos.dart` has; this file
 * calls it only when compiled with F3D_WGPU_EXTERNAL_METAL, and refuses
 * with the reason kept otherwise.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "f3d_wgpu_internal.h"

struct F3dWgpuTarget {
  F3dWgpu *gpu;
  /* The pipeline for the colour and depth formats it was last drawn into,
   * made again when either changes. */
  WGPUTextureFormat color;
  WGPUTextureFormat depth;
  WGPURenderPipeline pipeline;
  WGPUSampler sampler;
};

static void keep(F3dWgpu *gpu, const Scope *scope, const char *otherwise) {
  snprintf(gpu->error, sizeof gpu->error, "%s",
           scope != NULL && scope->message[0] != '\0' ? scope->message : otherwise);
}

F3dWgpuImage *f3d_wgpu_image_from_metal(F3dWgpu *gpu, void *metal_texture, uint32_t dimension,
                                        uint32_t format, uint32_t usage, uint32_t width,
                                        uint32_t height, uint32_t depth_or_layers,
                                        uint32_t mips) {
  if (metal_texture == NULL) {
    snprintf(gpu->error, sizeof gpu->error, "the Metal texture is null");
    return NULL;
  }
#if defined(F3D_WGPU_EXTERNAL_METAL)
  if (gpu->backend != F3D_WGPU_BACKEND_METAL) {
    snprintf(gpu->error, sizeof gpu->error, "the adapter is not on Metal");
    return NULL;
  }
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
  d.sampleCount = 1;
  f3d_wgpu_push_scope(gpu);
  image->texture = wgpuDeviceCreateTextureFromMetalF3D(gpu->device, metal_texture, &d);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope) || image->texture == NULL) {
    keep(gpu, &scope, "wgpu would not wrap the Metal texture");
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
#else
  (void)dimension;
  (void)format;
  (void)usage;
  (void)width;
  (void)height;
  (void)depth_or_layers;
  (void)mips;
  snprintf(gpu->error, sizeof gpu->error,
           "this library was built over a wgpu-native that cannot wrap a Metal texture");
  return NULL;
#endif
}

F3dWgpuTarget *f3d_wgpu_target_create(F3dWgpu *gpu) {
  F3dWgpuTarget *t = (F3dWgpuTarget *)calloc(1, sizeof(F3dWgpuTarget));
  if (t == NULL) return NULL;
  t->gpu = gpu;
  return t;
}

/* The pipeline that draws a frame into [color], with [depth] attached
 * (WGPUTextureFormat_Undefined: none) and left as the pass cleared it. */
static int prepare(F3dWgpuTarget *t, WGPUTextureFormat color, WGPUTextureFormat depth) {
  if (t->pipeline != NULL && t->color == color && t->depth == depth) return 1;
  if (t->pipeline != NULL) {
    wgpuRenderPipelineRelease(t->pipeline);
    t->pipeline = NULL;
  }
  F3dWgpu *gpu = t->gpu;
  WGPUShaderSourceWGSL source;
  memset(&source, 0, sizeof source);
  source.chain.sType = WGPUSType_ShaderSourceWGSL;
  source.code = f3d_wgpu_view_of(f3d_wgpu_blit_wgsl);
  WGPUShaderModuleDescriptor md;
  memset(&md, 0, sizeof md);
  md.nextInChain = &source.chain;
  f3d_wgpu_push_scope(gpu);
  WGPUShaderModule module = wgpuDeviceCreateShaderModule(gpu->device, &md);
  WGPUColorTargetState target;
  memset(&target, 0, sizeof target);
  target.format = color;
  target.writeMask = WGPUColorWriteMask_All;
  WGPUFragmentState fragment;
  memset(&fragment, 0, sizeof fragment);
  fragment.module = module;
  fragment.entryPoint = f3d_wgpu_view_of("fragment_main");
  fragment.targetCount = 1;
  fragment.targets = &target;
  WGPUDepthStencilState stencil;
  memset(&stencil, 0, sizeof stencil);
  stencil.format = depth;
  stencil.depthWriteEnabled = WGPUOptionalBool_False;
  stencil.depthCompare = WGPUCompareFunction_Always;
  stencil.stencilFront.compare = WGPUCompareFunction_Always;
  stencil.stencilBack.compare = WGPUCompareFunction_Always;
  WGPURenderPipelineDescriptor pd;
  memset(&pd, 0, sizeof pd);
  pd.vertex.module = module;
  pd.vertex.entryPoint = f3d_wgpu_view_of("vertex_main");
  pd.primitive.topology = WGPUPrimitiveTopology_TriangleList;
  pd.multisample.count = 1;
  pd.multisample.mask = 0xFFFFFFFFu;
  pd.fragment = &fragment;
  if (depth != WGPUTextureFormat_Undefined) pd.depthStencil = &stencil;
  t->pipeline = wgpuDeviceCreateRenderPipeline(gpu->device, &pd);
  if (t->sampler == NULL) {
    WGPUSamplerDescriptor sd;
    memset(&sd, 0, sizeof sd);
    sd.addressModeU = WGPUAddressMode_ClampToEdge;
    sd.addressModeV = WGPUAddressMode_ClampToEdge;
    sd.addressModeW = WGPUAddressMode_ClampToEdge;
    sd.magFilter = WGPUFilterMode_Linear;
    sd.minFilter = WGPUFilterMode_Linear;
    sd.mipmapFilter = WGPUMipmapFilterMode_Nearest;
    sd.lodMaxClamp = 32.0f;
    sd.maxAnisotropy = 1;
    t->sampler = wgpuDeviceCreateSampler(gpu->device, &sd);
  }
  Scope scope;
  const int failed =
      f3d_wgpu_pop_failed(gpu, &scope) || t->pipeline == NULL || t->sampler == NULL;
  if (module != NULL) wgpuShaderModuleRelease(module);
  if (failed) {
    keep(gpu, &scope, "wgpu made no pipeline to draw a frame into the target");
    if (t->pipeline != NULL) wgpuRenderPipelineRelease(t->pipeline);
    t->pipeline = NULL;
    return 0;
  }
  t->color = color;
  t->depth = depth;
  return 1;
}

/* A 2D view of layer [layer] of [image], level nought. */
static WGPUTextureView layer_view(F3dWgpuImage *image, uint32_t layer) {
  WGPUTextureViewDescriptor vd;
  memset(&vd, 0, sizeof vd);
  vd.format = (WGPUTextureFormat)image->format;
  vd.dimension = WGPUTextureViewDimension_2D;
  vd.aspect = WGPUTextureAspect_All;
  vd.mipLevelCount = 1;
  vd.baseArrayLayer = layer;
  vd.arrayLayerCount = 1;
  return wgpuTextureCreateView(image->texture, &vd);
}

int f3d_wgpu_target_draw(F3dWgpuTarget *t, F3dWgpuImage *frame, F3dWgpuImage *color,
                         F3dWgpuImage *depth, uint32_t layer, float clear_depth) {
  F3dWgpu *gpu = t->gpu;
  if (layer >= color->depth_or_layers ||
      (depth != NULL && layer >= depth->depth_or_layers)) {
    snprintf(gpu->error, sizeof gpu->error, "the target has no layer %u", layer);
    return -1;
  }
  const WGPUTextureFormat depth_format =
      depth != NULL ? (WGPUTextureFormat)depth->format : WGPUTextureFormat_Undefined;
  if (!prepare(t, (WGPUTextureFormat)color->format, depth_format)) return -1;
  f3d_wgpu_push_scope(gpu);
  WGPUTextureView source = layer_view(frame, 0);
  WGPUTextureView target = layer_view(color, layer);
  WGPUTextureView depth_view = depth != NULL ? layer_view(depth, layer) : NULL;
  WGPUBindGroupEntry entries[2];
  memset(entries, 0, sizeof entries);
  entries[0].binding = 0;
  entries[0].textureView = source;
  entries[1].binding = 1;
  entries[1].sampler = t->sampler;
  WGPUBindGroupLayout layout = wgpuRenderPipelineGetBindGroupLayout(t->pipeline, 0);
  WGPUBindGroupDescriptor bd;
  memset(&bd, 0, sizeof bd);
  bd.layout = layout;
  bd.entryCount = 2;
  bd.entries = entries;
  WGPUBindGroup group = wgpuDeviceCreateBindGroup(gpu->device, &bd);
  WGPUCommandEncoder encoder = wgpuDeviceCreateCommandEncoder(gpu->device, NULL);
  WGPURenderPassColorAttachment ca;
  memset(&ca, 0, sizeof ca);
  ca.view = target;
  ca.loadOp = WGPULoadOp_Clear;
  ca.storeOp = WGPUStoreOp_Store;
  ca.depthSlice = WGPU_DEPTH_SLICE_UNDEFINED;
  WGPURenderPassDepthStencilAttachment da;
  memset(&da, 0, sizeof da);
  da.view = depth_view;
  da.depthLoadOp = WGPULoadOp_Clear;
  da.depthStoreOp = WGPUStoreOp_Store;
  da.depthClearValue = clear_depth;
  WGPURenderPassDescriptor pd;
  memset(&pd, 0, sizeof pd);
  pd.colorAttachmentCount = 1;
  pd.colorAttachments = &ca;
  if (depth_view != NULL) pd.depthStencilAttachment = &da;
  WGPURenderPassEncoder pass = wgpuCommandEncoderBeginRenderPass(encoder, &pd);
  wgpuRenderPassEncoderSetPipeline(pass, t->pipeline);
  wgpuRenderPassEncoderSetBindGroup(pass, 0, group, 0, NULL);
  wgpuRenderPassEncoderDraw(pass, 3, 1, 0, 0);
  wgpuRenderPassEncoderEnd(pass);
  wgpuRenderPassEncoderRelease(pass);
  Scope scope;
  const int submitted = f3d_wgpu_submit_scoped(gpu, encoder, &scope);
  if (group != NULL) wgpuBindGroupRelease(group);
  if (layout != NULL) wgpuBindGroupLayoutRelease(layout);
  if (source != NULL) wgpuTextureViewRelease(source);
  if (target != NULL) wgpuTextureViewRelease(target);
  if (depth_view != NULL) wgpuTextureViewRelease(depth_view);
  if (!submitted) {
    keep(gpu, &scope, "wgpu refused to draw the frame into the target");
    return -1;
  }
  return 1;
}

void f3d_wgpu_target_release(F3dWgpuTarget *t) {
  if (t == NULL) return;
  if (t->pipeline != NULL) wgpuRenderPipelineRelease(t->pipeline);
  if (t->sampler != NULL) wgpuSamplerRelease(t->sampler);
  free(t);
}
