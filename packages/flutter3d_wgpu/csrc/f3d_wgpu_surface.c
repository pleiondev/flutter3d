/*
 * Surfaces (ABI 8): what a frame drawn by the drawing half is shown
 * through when the window is the program's own rather than Flutter's.
 *
 * A surface is made from the native handle a windowing system gives — a
 * CAMetalLayer on Apple platforms, an Xlib window or a Wayland surface on
 * Linux, an HWND on Windows — configured to the window's size in pixels,
 * and presented one image at a time: the image is drawn stretched over the
 * surface's texture by a full-screen triangle, so the frame and the window
 * may differ in size and in format for the frame a resize leaves behind,
 * and the surface's own format is this file's choice, not the renderer's.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "f3d_wgpu_internal.h"

struct F3dWgpuSurface {
  F3dWgpu *gpu;
  WGPUSurface surface;
  /* The format configured, and the pipeline and sampler that draw an image
   * into it, made again when the format changes. */
  WGPUTextureFormat format;
  WGPURenderPipeline pipeline;
  WGPUSampler sampler;
  int configured;
  /* What it was last configured with, to configure it again itself after
   * wgpu says it is outdated or lost. */
  uint32_t width;
  uint32_t height;
  int vsync;
};

/* A full-screen triangle sampling the frame, row nought at the top; the
 * external targets draw with it too. */
const char *const f3d_wgpu_blit_wgsl =
    "@group(0) @binding(0) var frame: texture_2d<f32>;\n"
    "@group(0) @binding(1) var frame_sampler: sampler;\n"
    "struct Out { @builtin(position) position: vec4<f32>, @location(0) uv: vec2<f32> };\n"
    "@vertex fn vertex_main(@builtin(vertex_index) i: u32) -> Out {\n"
    "  let x = f32((i << 1u) & 2u);\n"
    "  let y = f32(i & 2u);\n"
    "  var out: Out;\n"
    "  out.position = vec4<f32>(x * 2.0 - 1.0, 1.0 - y * 2.0, 0.0, 1.0);\n"
    "  out.uv = vec2<f32>(x, y);\n"
    "  return out;\n"
    "}\n"
    "@fragment fn fragment_main(in: Out) -> @location(0) vec4<f32> {\n"
    "  return vec4<f32>(textureSample(frame, frame_sampler, in.uv).rgb, 1.0);\n"
    "}\n";

static void keep(F3dWgpu *gpu, const Scope *scope, const char *otherwise) {
  snprintf(gpu->error, sizeof gpu->error, "%s",
           scope != NULL && scope->message[0] != '\0' ? scope->message : otherwise);
}

F3dWgpuSurface *f3d_wgpu_surface_create(F3dWgpu *gpu, uint32_t kind, void *display,
                                        uint64_t window) {
  WGPUSurfaceDescriptor d;
  memset(&d, 0, sizeof d);
  /* Only the kinds this platform's wgpu-native is built with: it ends the
   * process on a source it has no backend for, rather than refusing it. */
#if defined(__APPLE__)
  WGPUSurfaceSourceMetalLayer metal;
  memset(&metal, 0, sizeof metal);
  (void)display;
  if (kind == F3D_WGPU_WINDOW_METAL_LAYER) {
    metal.chain.sType = WGPUSType_SurfaceSourceMetalLayer;
    metal.layer = (void *)(uintptr_t)window;
    d.nextInChain = &metal.chain;
  }
#elif defined(_WIN32)
  WGPUSurfaceSourceWindowsHWND hwnd;
  memset(&hwnd, 0, sizeof hwnd);
  if (kind == F3D_WGPU_WINDOW_WIN32) {
    hwnd.chain.sType = WGPUSType_SurfaceSourceWindowsHWND;
    hwnd.hinstance = display;
    hwnd.hwnd = (void *)(uintptr_t)window;
    d.nextInChain = &hwnd.chain;
  }
#else
  WGPUSurfaceSourceXlibWindow xlib;
  WGPUSurfaceSourceWaylandSurface wayland;
  memset(&xlib, 0, sizeof xlib);
  memset(&wayland, 0, sizeof wayland);
  if (kind == F3D_WGPU_WINDOW_XLIB) {
    xlib.chain.sType = WGPUSType_SurfaceSourceXlibWindow;
    xlib.display = display;
    xlib.window = window;
    d.nextInChain = &xlib.chain;
  } else if (kind == F3D_WGPU_WINDOW_WAYLAND) {
    wayland.chain.sType = WGPUSType_SurfaceSourceWaylandSurface;
    wayland.display = display;
    wayland.surface = (void *)(uintptr_t)window;
    d.nextInChain = &wayland.chain;
  }
#endif
  if (d.nextInChain == NULL) {
    snprintf(gpu->error, sizeof gpu->error,
             "a window of kind %u has no surface on this platform", kind);
    return NULL;
  }
  if (window == 0) {
    snprintf(gpu->error, sizeof gpu->error, "the window's handle is null");
    return NULL;
  }
  F3dWgpuSurface *s = (F3dWgpuSurface *)calloc(1, sizeof(F3dWgpuSurface));
  if (s == NULL) return NULL;
  s->gpu = gpu;
  s->surface = wgpuInstanceCreateSurface(gpu->instance, &d);
  if (s->surface == NULL) {
    snprintf(gpu->error, sizeof gpu->error, "wgpu made no surface for the window");
    free(s);
    return NULL;
  }
  return s;
}

/* The pipeline that draws an image into [format], made once per format. */
static int prepare(F3dWgpuSurface *s, WGPUTextureFormat format) {
  if (s->pipeline != NULL && s->format == format) return 1;
  if (s->pipeline != NULL) {
    wgpuRenderPipelineRelease(s->pipeline);
    s->pipeline = NULL;
  }
  F3dWgpu *gpu = s->gpu;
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
  target.format = format;
  target.writeMask = WGPUColorWriteMask_All;
  WGPUFragmentState fragment;
  memset(&fragment, 0, sizeof fragment);
  fragment.module = module;
  fragment.entryPoint = f3d_wgpu_view_of("fragment_main");
  fragment.targetCount = 1;
  fragment.targets = &target;
  WGPURenderPipelineDescriptor pd;
  memset(&pd, 0, sizeof pd);
  pd.vertex.module = module;
  pd.vertex.entryPoint = f3d_wgpu_view_of("vertex_main");
  pd.primitive.topology = WGPUPrimitiveTopology_TriangleList;
  pd.multisample.count = 1;
  pd.multisample.mask = 0xFFFFFFFFu;
  pd.fragment = &fragment;
  s->pipeline = wgpuDeviceCreateRenderPipeline(gpu->device, &pd);
  if (s->sampler == NULL) {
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
    s->sampler = wgpuDeviceCreateSampler(gpu->device, &sd);
  }
  Scope scope;
  const int failed = f3d_wgpu_pop_failed(gpu, &scope) || s->pipeline == NULL ||
                     s->sampler == NULL;
  if (module != NULL) wgpuShaderModuleRelease(module);
  if (failed) {
    keep(gpu, &scope, "wgpu made no pipeline to draw a frame onto the surface");
    if (s->pipeline != NULL) wgpuRenderPipelineRelease(s->pipeline);
    s->pipeline = NULL;
    return 0;
  }
  s->format = format;
  return 1;
}

/* Whether [format] stores its bytes sRGB-encoded. */
static int srgb(WGPUTextureFormat format) {
  return format == WGPUTextureFormat_RGBA8UnormSrgb || format == WGPUTextureFormat_BGRA8UnormSrgb;
}

uint32_t f3d_wgpu_surface_configure(F3dWgpuSurface *s, uint32_t width, uint32_t height,
                                    int vsync) {
  F3dWgpu *gpu = s->gpu;
  if (width == 0 || height == 0) {
    snprintf(gpu->error, sizeof gpu->error, "a surface of %ux%u pixels shows nothing", width,
             height);
    return 0;
  }
  WGPUSurfaceCapabilities caps;
  memset(&caps, 0, sizeof caps);
  if (wgpuSurfaceGetCapabilities(s->surface, gpu->adapter, &caps) != WGPUStatus_Success ||
      caps.formatCount == 0) {
    snprintf(gpu->error, sizeof gpu->error,
             "the adapter cannot present to this window's surface");
    wgpuSurfaceCapabilitiesFreeMembers(caps);
    return 0;
  }
  /* The surface's first format without sRGB encoding: the engine's frame
   * is already encoded for the display, and an sRGB texture would encode it
   * a second time. Its first format where every one encodes. */
  WGPUTextureFormat format = caps.formats[0];
  for (size_t i = 0; i < caps.formatCount; i++) {
    if (!srgb(caps.formats[i])) {
      format = caps.formats[i];
      break;
    }
  }
  WGPUPresentMode mode = WGPUPresentMode_Fifo;
  if (!vsync) {
    for (size_t i = 0; i < caps.presentModeCount; i++) {
      if (caps.presentModes[i] == WGPUPresentMode_Mailbox) mode = WGPUPresentMode_Mailbox;
    }
    if (mode == WGPUPresentMode_Fifo) {
      for (size_t i = 0; i < caps.presentModeCount; i++) {
        if (caps.presentModes[i] == WGPUPresentMode_Immediate) mode = WGPUPresentMode_Immediate;
      }
    }
  }
  const WGPUCompositeAlphaMode alpha =
      caps.alphaModeCount > 0 ? caps.alphaModes[0] : WGPUCompositeAlphaMode_Auto;
  wgpuSurfaceCapabilitiesFreeMembers(caps);
  WGPUSurfaceConfiguration c;
  memset(&c, 0, sizeof c);
  c.device = gpu->device;
  c.format = format;
  c.usage = WGPUTextureUsage_RenderAttachment;
  c.width = width;
  c.height = height;
  c.alphaMode = alpha;
  c.presentMode = mode;
  f3d_wgpu_push_scope(gpu);
  wgpuSurfaceConfigure(s->surface, &c);
  Scope scope;
  if (f3d_wgpu_pop_failed(gpu, &scope)) {
    keep(gpu, &scope, "wgpu would not configure the surface");
    s->configured = 0;
    return 0;
  }
  s->configured = 1;
  s->width = width;
  s->height = height;
  s->vsync = vsync;
  if (!prepare(s, format)) return 0;
  return (uint32_t)format;
}

int f3d_wgpu_surface_present(F3dWgpuSurface *s, F3dWgpuImage *image) {
  F3dWgpu *gpu = s->gpu;
  if (!s->configured && s->width > 0 &&
      f3d_wgpu_surface_configure(s, s->width, s->height, s->vsync) == 0) {
    return -1;
  }
  if (!s->configured || s->pipeline == NULL) {
    snprintf(gpu->error, sizeof gpu->error, "the surface is not configured");
    return -1;
  }
  WGPUSurfaceTexture st;
  memset(&st, 0, sizeof st);
  wgpuSurfaceGetCurrentTexture(s->surface, &st);
  switch ((uint32_t)st.status) {
    case WGPUSurfaceGetCurrentTextureStatus_SuccessOptimal:
    case WGPUSurfaceGetCurrentTextureStatus_SuccessSuboptimal:
      break;
    case WGPUSurfaceGetCurrentTextureStatus_Timeout:
    case WGPUSurfaceGetCurrentTextureStatus_Occluded:
      /* Hidden, or the display was slow: nothing is shown this time, and
       * the surface is as it was. */
      if (st.texture != NULL) wgpuTextureRelease(st.texture);
      return 0;
    case WGPUSurfaceGetCurrentTextureStatus_Outdated:
    case WGPUSurfaceGetCurrentTextureStatus_Lost:
      /* Configured again before the next present. */
      if (st.texture != NULL) wgpuTextureRelease(st.texture);
      s->configured = 0;
      return 0;
    default:
      if (st.texture != NULL) wgpuTextureRelease(st.texture);
      snprintf(gpu->error, sizeof gpu->error, "the surface gave no texture (status %u)",
               (unsigned)st.status);
      return -1;
  }
  f3d_wgpu_push_scope(gpu);
  WGPUTextureView target = wgpuTextureCreateView(st.texture, NULL);
  WGPUTextureViewDescriptor vd;
  memset(&vd, 0, sizeof vd);
  vd.format = (WGPUTextureFormat)image->format;
  vd.dimension = WGPUTextureViewDimension_2D;
  vd.aspect = WGPUTextureAspect_All;
  vd.mipLevelCount = 1;
  vd.arrayLayerCount = 1;
  WGPUTextureView source = wgpuTextureCreateView(image->texture, &vd);
  WGPUBindGroupEntry entries[2];
  memset(entries, 0, sizeof entries);
  entries[0].binding = 0;
  entries[0].textureView = source;
  entries[1].binding = 1;
  entries[1].sampler = s->sampler;
  WGPUBindGroupDescriptor bd;
  memset(&bd, 0, sizeof bd);
  WGPUBindGroupLayout layout = wgpuRenderPipelineGetBindGroupLayout(s->pipeline, 0);
  bd.layout = layout;
  bd.entryCount = 2;
  bd.entries = entries;
  WGPUBindGroup group = wgpuDeviceCreateBindGroup(gpu->device, &bd);
  WGPUCommandEncoder encoder = wgpuDeviceCreateCommandEncoder(gpu->device, NULL);
  WGPURenderPassColorAttachment color;
  memset(&color, 0, sizeof color);
  color.view = target;
  color.loadOp = WGPULoadOp_Clear;
  color.storeOp = WGPUStoreOp_Store;
  color.depthSlice = WGPU_DEPTH_SLICE_UNDEFINED;
  WGPURenderPassDescriptor pd;
  memset(&pd, 0, sizeof pd);
  pd.colorAttachmentCount = 1;
  pd.colorAttachments = &color;
  WGPURenderPassEncoder pass = wgpuCommandEncoderBeginRenderPass(encoder, &pd);
  wgpuRenderPassEncoderSetPipeline(pass, s->pipeline);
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
  if (!submitted) {
    keep(gpu, &scope, "wgpu refused to draw the frame onto the surface");
    wgpuTextureRelease(st.texture);
    return -1;
  }
  const WGPUStatus presented = wgpuSurfacePresent(s->surface);
  wgpuTextureRelease(st.texture);
  if (presented != WGPUStatus_Success) {
    s->configured = 0;
    return 0;
  }
  return 1;
}

void f3d_wgpu_surface_release(F3dWgpuSurface *s) {
  if (s == NULL) return;
  if (s->pipeline != NULL) wgpuRenderPipelineRelease(s->pipeline);
  if (s->sampler != NULL) wgpuSamplerRelease(s->sampler);
  if (s->configured) wgpuSurfaceUnconfigure(s->surface);
  wgpuSurfaceRelease(s->surface);
  free(s);
}
