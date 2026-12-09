/// The sidecar's drawing functions, the second half of `csrc/f3d_wgpu.h`
/// (ABI 5), in the same library as `wgpu_bindings.dart`'s.
///
/// Views, samplers, shader modules and bind groups are wgpu's own handles
/// and cross as `Pointer<Void>`; a descriptor of many fields crosses as an
/// array of words in the order `csrc/f3d_wgpu_draw.c` gives, built by
/// `wgpu_words.dart`.
// The C names, kept.
// ignore_for_file: non_constant_identifier_names
@DefaultAsset('package:flutter3d_wgpu/src/wgpu_bindings.dart')
library;

import 'dart:ffi';

import 'wgpu_bindings.dart';

/// `F3D_WGPU_USE_VERTEX`: a buffer a draw reads vertices from.
const int wgpuUseVertex = 1;

/// `F3D_WGPU_USE_INDEX`: a buffer a draw reads indices from.
const int wgpuUseIndex = 2;

/// `F3D_WGPU_USE_UNIFORM`: a buffer bound as a uniform block.
const int wgpuUseUniform = 4;

/// `F3D_WGPU_USE_STORAGE`: a buffer bound as storage.
const int wgpuUseStorage = 8;

/// `F3D_WGPU_USE_INDIRECT`: a buffer an indirect draw reads its arguments
/// from.
const int wgpuUseIndirect = 16;

/// The C `F3dWgpuImage`: a texture of any format and shape.
final class F3dWgpuImage extends Opaque {}

/// The C `F3dWgpuPipeline`: a render pipeline with its bind group layouts.
final class F3dWgpuPipeline extends Opaque {}

/// The C `F3dWgpuRender`: a render pass recording until it ends.
final class F3dWgpuRender extends Opaque {}

/// The C `F3dWgpuEncoder`: copies recorded until they are submitted.
final class F3dWgpuEncoder extends Opaque {}

/// A buffer of [size] bytes for [usage], a `wgpuUse*` set; `nullptr` on
/// failure.
@Native<Pointer<F3dWgpuBuffer> Function(Pointer<F3dWgpu>, Uint64, Uint32)>()
external Pointer<F3dWgpuBuffer> f3d_wgpu_buffer_create_for(
  Pointer<F3dWgpu> gpu,
  int size,
  int usage,
);

/// The device's limits, in the order `f3d_wgpu_draw.c` lists them, into
/// [out]; returns how many it wrote.
@Native<Uint32 Function(Pointer<F3dWgpu>, Pointer<Uint64>, Uint32)>()
external int f3d_wgpu_limits(
  Pointer<F3dWgpu> gpu,
  Pointer<Uint64> out,
  int count,
);

/// One when the device has [feature], a `WGPUFeatureName`.
@Native<Int32 Function(Pointer<F3dWgpu>, Uint32)>()
external int f3d_wgpu_has_feature(Pointer<F3dWgpu> gpu, int feature);

/// How many views one pass may draw (ABI 6): wgpu's
/// `maxMultiviewViewCount` where the device has multiview and the library
/// was built over the wgpu-native that can be told the views (the hook's
/// `multiview` user define); nought everywhere else.
@Native<Uint32 Function(Pointer<F3dWgpu>)>()
external int f3d_wgpu_multiview_views(Pointer<F3dWgpu> gpu);

/// An image of webgpu.h's [dimension], [format] and [usage]; `nullptr`,
/// with the reason kept for `f3d_wgpu_take_error`, when wgpu refuses it.
@Native<
  Pointer<F3dWgpuImage> Function(
    Pointer<F3dWgpu>,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
  )
>()
external Pointer<F3dWgpuImage> f3d_wgpu_image_create(
  Pointer<F3dWgpu> gpu,
  int dimension,
  int format,
  int usage,
  int width,
  int height,
  int depthOrLayers,
  int mips,
  int samples,
);

/// Destroys [image]; `nullptr` is ignored.
@Native<Void Function(Pointer<F3dWgpuImage>)>()
external void f3d_wgpu_image_release(Pointer<F3dWgpuImage> image);

/// A view of [image]; `nullptr` with the reason kept when wgpu refuses it.
@Native<
  Pointer<Void> Function(
    Pointer<F3dWgpuImage>,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
  )
>()
external Pointer<Void> f3d_wgpu_image_view(
  Pointer<F3dWgpuImage> image,
  int dimension,
  int aspect,
  int baseMip,
  int mips,
  int baseLayer,
  int layers,
);

/// Releases a view; `nullptr` is ignored.
@Native<Void Function(Pointer<Void>)>()
external void f3d_wgpu_view_release(Pointer<Void> view);

/// Writes [size] bytes of [data] into a box of [image]'s level [mip]; one
/// on success.
@Native<
  Int32 Function(
    Pointer<F3dWgpu>,
    Pointer<F3dWgpuImage>,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Pointer<Void>,
    Uint64,
    Uint32,
    Uint32,
  )
>()
external int f3d_wgpu_image_write(
  Pointer<F3dWgpu> gpu,
  Pointer<F3dWgpuImage> image,
  int mip,
  int x,
  int y,
  int z,
  int w,
  int h,
  int d,
  int aspect,
  Pointer<Void> data,
  int size,
  int bytesPerRow,
  int rowsPerImage,
);

/// Reads a box of [image]'s level [mip], layer [layer], tightly packed,
/// into [out], waiting for the GPU; one on success.
@Native<
  Int32 Function(
    Pointer<F3dWgpu>,
    Pointer<F3dWgpuImage>,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Pointer<Void>,
  )
>()
external int f3d_wgpu_image_read(
  Pointer<F3dWgpu> gpu,
  Pointer<F3dWgpuImage> image,
  int mip,
  int layer,
  int x,
  int y,
  int w,
  int h,
  int aspect,
  int bytesPerTexel,
  Pointer<Void> out,
);

/// The image's `id<MTLTexture>` on Metal, otherwise `nullptr`.
@Native<Pointer<Void> Function(Pointer<F3dWgpuImage>)>(isLeaf: true)
external Pointer<Void> f3d_wgpu_image_native_metal(Pointer<F3dWgpuImage> image);

/// A sampler from [count] words; `nullptr` when wgpu refuses it.
@Native<Pointer<Void> Function(Pointer<F3dWgpu>, Pointer<Uint32>, Uint32)>()
external Pointer<Void> f3d_wgpu_sampler_create(
  Pointer<F3dWgpu> gpu,
  Pointer<Uint32> words,
  int count,
);

/// Releases a sampler; `nullptr` is ignored.
@Native<Void Function(Pointer<Void>)>()
external void f3d_wgpu_sampler_release(Pointer<Void> sampler);

/// A shader module from NUL-terminated WGSL, or `nullptr` with wgpu's words
/// in [error].
@Native<
  Pointer<Void> Function(
    Pointer<F3dWgpu>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Uint32,
  )
>()
external Pointer<Void> f3d_wgpu_module_create(
  Pointer<F3dWgpu> gpu,
  Pointer<Uint8> wgsl,
  Pointer<Uint8> error,
  int capacity,
);

/// Releases a module; `nullptr` is ignored.
@Native<Void Function(Pointer<Void>)>()
external void f3d_wgpu_module_release(Pointer<Void> module);

/// A render pipeline from [count] words; `nullptr` with wgpu's words in
/// [error].
@Native<
  Pointer<F3dWgpuPipeline> Function(
    Pointer<F3dWgpu>,
    Pointer<Void>,
    Pointer<Uint8>,
    Pointer<Void>,
    Pointer<Uint8>,
    Pointer<Uint32>,
    Uint32,
    Pointer<Uint8>,
    Uint32,
  )
>()
external Pointer<F3dWgpuPipeline> f3d_wgpu_pipeline_create(
  Pointer<F3dWgpu> gpu,
  Pointer<Void> vertexModule,
  Pointer<Uint8> vertexEntry,
  Pointer<Void> fragmentModule,
  Pointer<Uint8> fragmentEntry,
  Pointer<Uint32> words,
  int count,
  Pointer<Uint8> error,
  int capacity,
);

/// Releases a pipeline and its layouts; `nullptr` is ignored.
@Native<Void Function(Pointer<F3dWgpuPipeline>)>()
external void f3d_wgpu_pipeline_release(Pointer<F3dWgpuPipeline> pipeline);

/// A bind group for [group] of [pipeline]'s layout; `nullptr` with the
/// reason kept.
@Native<
  Pointer<Void> Function(
    Pointer<F3dWgpuPipeline>,
    Uint32,
    Pointer<Uint32>,
    Pointer<Pointer<Void>>,
    Pointer<Uint64>,
    Pointer<Uint64>,
    Uint32,
  )
>()
external Pointer<Void> f3d_wgpu_bind_group_create(
  Pointer<F3dWgpuPipeline> pipeline,
  int group,
  Pointer<Uint32> bindings,
  Pointer<Pointer<Void>> resources,
  Pointer<Uint64> offsets,
  Pointer<Uint64> sizes,
  int count,
);

/// Releases a bind group; `nullptr` is ignored.
@Native<Void Function(Pointer<Void>)>()
external void f3d_wgpu_bind_group_release(Pointer<Void> group);

/// A render pass into [views] from [count] words; `nullptr` with the reason
/// kept.
@Native<
  Pointer<F3dWgpuRender> Function(
    Pointer<F3dWgpu>,
    Pointer<Uint32>,
    Uint32,
    Pointer<Pointer<Void>>,
    Uint32,
  )
>()
external Pointer<F3dWgpuRender> f3d_wgpu_render_begin(
  Pointer<F3dWgpu> gpu,
  Pointer<Uint32> words,
  int count,
  Pointer<Pointer<Void>> views,
  int viewCount,
);

/// Sets the pass's pipeline.
@Native<Void Function(Pointer<F3dWgpuRender>, Pointer<F3dWgpuPipeline>)>(
  isLeaf: true,
)
external void f3d_wgpu_render_pipeline(
  Pointer<F3dWgpuRender> pass,
  Pointer<F3dWgpuPipeline> pipeline,
);

/// Sets bind group [index] with its [count] dynamic offsets.
@Native<
  Void Function(
    Pointer<F3dWgpuRender>,
    Uint32,
    Pointer<Void>,
    Pointer<Uint32>,
    Uint32,
  )
>(isLeaf: true)
external void f3d_wgpu_render_bind_group(
  Pointer<F3dWgpuRender> pass,
  int index,
  Pointer<Void> group,
  Pointer<Uint32> dynamicOffsets,
  int count,
);

/// Sets vertex buffer [slot]; a [size] of nought means to the end.
@Native<
  Void Function(
    Pointer<F3dWgpuRender>,
    Uint32,
    Pointer<F3dWgpuBuffer>,
    Uint64,
    Uint64,
  )
>(isLeaf: true)
external void f3d_wgpu_render_vertex_buffer(
  Pointer<F3dWgpuRender> pass,
  int slot,
  Pointer<F3dWgpuBuffer> buffer,
  int offset,
  int size,
);

/// Sets the index buffer, of a `WGPUIndexFormat`.
@Native<
  Void Function(
    Pointer<F3dWgpuRender>,
    Pointer<F3dWgpuBuffer>,
    Uint32,
    Uint64,
    Uint64,
  )
>(isLeaf: true)
external void f3d_wgpu_render_index_buffer(
  Pointer<F3dWgpuRender> pass,
  Pointer<F3dWgpuBuffer> buffer,
  int format,
  int offset,
  int size,
);

/// Sets the viewport.
@Native<
  Void Function(
    Pointer<F3dWgpuRender>,
    Float,
    Float,
    Float,
    Float,
    Float,
    Float,
  )
>(isLeaf: true)
external void f3d_wgpu_render_viewport(
  Pointer<F3dWgpuRender> pass,
  double x,
  double y,
  double w,
  double h,
  double minDepth,
  double maxDepth,
);

/// Sets the scissor rectangle.
@Native<Void Function(Pointer<F3dWgpuRender>, Uint32, Uint32, Uint32, Uint32)>(
  isLeaf: true,
)
external void f3d_wgpu_render_scissor(
  Pointer<F3dWgpuRender> pass,
  int x,
  int y,
  int w,
  int h,
);

/// Sets the stencil reference.
@Native<Void Function(Pointer<F3dWgpuRender>, Uint32)>(isLeaf: true)
external void f3d_wgpu_render_stencil_reference(
  Pointer<F3dWgpuRender> pass,
  int reference,
);

/// Sets the blend constant.
@Native<Void Function(Pointer<F3dWgpuRender>, Double, Double, Double, Double)>(
  isLeaf: true,
)
external void f3d_wgpu_render_blend_constant(
  Pointer<F3dWgpuRender> pass,
  double r,
  double g,
  double b,
  double a,
);

/// Records a draw of the vertices in order.
@Native<Void Function(Pointer<F3dWgpuRender>, Uint32, Uint32, Uint32, Uint32)>(
  isLeaf: true,
)
external void f3d_wgpu_render_draw(
  Pointer<F3dWgpuRender> pass,
  int vertices,
  int instances,
  int firstVertex,
  int firstInstance,
);

/// Records an indexed draw.
@Native<
  Void Function(Pointer<F3dWgpuRender>, Uint32, Uint32, Uint32, Int32, Uint32)
>(isLeaf: true)
external void f3d_wgpu_render_draw_indexed(
  Pointer<F3dWgpuRender> pass,
  int indices,
  int instances,
  int firstIndex,
  int baseVertex,
  int firstInstance,
);

/// Records an indirect draw, indexed when [indexed] is non-zero.
@Native<
  Void Function(Pointer<F3dWgpuRender>, Pointer<F3dWgpuBuffer>, Uint64, Int32)
>(isLeaf: true)
external void f3d_wgpu_render_draw_indirect(
  Pointer<F3dWgpuRender> pass,
  Pointer<F3dWgpuBuffer> buffer,
  int offset,
  int indexed,
);

/// Ends and submits the pass, and frees it; one when nothing in it failed
/// validation.
@Native<Int32 Function(Pointer<F3dWgpuRender>)>()
external int f3d_wgpu_render_end(Pointer<F3dWgpuRender> pass);

/// Starts recording copies.
@Native<Pointer<F3dWgpuEncoder> Function(Pointer<F3dWgpu>)>()
external Pointer<F3dWgpuEncoder> f3d_wgpu_encoder_begin(Pointer<F3dWgpu> gpu);

/// Records a buffer-to-buffer copy.
@Native<
  Void Function(
    Pointer<F3dWgpuEncoder>,
    Pointer<F3dWgpuBuffer>,
    Uint64,
    Pointer<F3dWgpuBuffer>,
    Uint64,
    Uint64,
  )
>(isLeaf: true)
external void f3d_wgpu_encoder_copy_buffer(
  Pointer<F3dWgpuEncoder> encoder,
  Pointer<F3dWgpuBuffer> from,
  int fromOffset,
  Pointer<F3dWgpuBuffer> to,
  int toOffset,
  int size,
);

/// Records a clear of a buffer's range to zeros.
@Native<
  Void Function(Pointer<F3dWgpuEncoder>, Pointer<F3dWgpuBuffer>, Uint64, Uint64)
>(isLeaf: true)
external void f3d_wgpu_encoder_clear_buffer(
  Pointer<F3dWgpuEncoder> encoder,
  Pointer<F3dWgpuBuffer> buffer,
  int offset,
  int size,
);

/// Records an image-to-image copy between two five-word locations.
@Native<
  Void Function(
    Pointer<F3dWgpuEncoder>,
    Pointer<F3dWgpuImage>,
    Pointer<Uint32>,
    Pointer<F3dWgpuImage>,
    Pointer<Uint32>,
    Uint32,
    Uint32,
    Uint32,
  )
>(isLeaf: true)
external void f3d_wgpu_encoder_copy_image(
  Pointer<F3dWgpuEncoder> encoder,
  Pointer<F3dWgpuImage> from,
  Pointer<Uint32> fromLocation,
  Pointer<F3dWgpuImage> to,
  Pointer<Uint32> toLocation,
  int w,
  int h,
  int d,
);

/// Records a buffer-to-image copy.
@Native<
  Void Function(
    Pointer<F3dWgpuEncoder>,
    Pointer<F3dWgpuBuffer>,
    Uint64,
    Uint32,
    Uint32,
    Pointer<F3dWgpuImage>,
    Pointer<Uint32>,
    Uint32,
    Uint32,
    Uint32,
  )
>(isLeaf: true)
external void f3d_wgpu_encoder_copy_buffer_to_image(
  Pointer<F3dWgpuEncoder> encoder,
  Pointer<F3dWgpuBuffer> from,
  int offset,
  int bytesPerRow,
  int rowsPerImage,
  Pointer<F3dWgpuImage> to,
  Pointer<Uint32> location,
  int w,
  int h,
  int d,
);

/// Records an image-to-buffer copy.
@Native<
  Void Function(
    Pointer<F3dWgpuEncoder>,
    Pointer<F3dWgpuImage>,
    Pointer<Uint32>,
    Pointer<F3dWgpuBuffer>,
    Uint64,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
  )
>(isLeaf: true)
external void f3d_wgpu_encoder_copy_image_to_buffer(
  Pointer<F3dWgpuEncoder> encoder,
  Pointer<F3dWgpuImage> from,
  Pointer<Uint32> location,
  Pointer<F3dWgpuBuffer> to,
  int offset,
  int bytesPerRow,
  int rowsPerImage,
  int w,
  int h,
  int d,
);

/// Submits what was recorded and frees the encoder; one when nothing in it
/// failed validation.
@Native<Int32 Function(Pointer<F3dWgpuEncoder>)>()
external int f3d_wgpu_encoder_submit(Pointer<F3dWgpuEncoder> encoder);

/// `F3D_WGPU_QUERY_OCCLUSION`: a query set of sample counts — ABI 7.
const int wgpuQueryOcclusion = 1;

/// `F3D_WGPU_QUERY_TIMESTAMP`: a query set of GPU times — ABI 7.
const int wgpuQueryTimestamp = 2;

/// A set of [count] queries of [type], a `wgpuQuery*`; `nullptr` with the
/// reason kept for `f3d_wgpu_take_error`.
@Native<Pointer<F3dWgpuQuerySet> Function(Pointer<F3dWgpu>, Uint32, Uint32)>()
external Pointer<F3dWgpuQuerySet> f3d_wgpu_query_set_create(
  Pointer<F3dWgpu> gpu,
  int type,
  int count,
);

/// Lets go of [querySet]; `nullptr` is ignored.
@Native<Void Function(Pointer<F3dWgpuQuerySet>)>()
external void f3d_wgpu_query_set_release(Pointer<F3dWgpuQuerySet> querySet);

/// [count] results from [first] into [out] once every pass submitted
/// before is done — timestamps in nanoseconds; one on success.
@Native<
  Int32 Function(Pointer<F3dWgpuQuerySet>, Uint32, Uint32, Pointer<Uint64>)
>()
external int f3d_wgpu_query_read(
  Pointer<F3dWgpuQuerySet> querySet,
  int first,
  int count,
  Pointer<Uint64> out,
);

/// [f3d_wgpu_render_begin], writing the pass's start and end into queries
/// [begin] and [end] of [querySet] (`0xFFFFFFFF`: none).
@Native<
  Pointer<F3dWgpuRender> Function(
    Pointer<F3dWgpu>,
    Pointer<Uint32>,
    Uint32,
    Pointer<Pointer<Void>>,
    Uint32,
    Pointer<F3dWgpuQuerySet>,
    Uint32,
    Uint32,
  )
>()
external Pointer<F3dWgpuRender> f3d_wgpu_render_begin_timed(
  Pointer<F3dWgpu> gpu,
  Pointer<Uint32> words,
  int count,
  Pointer<Pointer<Void>> views,
  int viewCount,
  Pointer<F3dWgpuQuerySet> querySet,
  int begin,
  int end,
);

/// [count] indexed indirect draws from [offset] of [buffer]; with
/// [countBuffer], at most the 32-bit value at [countOffset] of it, which
/// needs `WGPUNativeFeature_MultiDrawIndirectCount`.
@Native<
  Void Function(
    Pointer<F3dWgpuRender>,
    Pointer<F3dWgpuBuffer>,
    Uint64,
    Uint32,
    Pointer<F3dWgpuBuffer>,
    Uint64,
  )
>(isLeaf: true)
external void f3d_wgpu_render_multi_draw_indirect(
  Pointer<F3dWgpuRender> pass,
  Pointer<F3dWgpuBuffer> buffer,
  int offset,
  int count,
  Pointer<F3dWgpuBuffer> countBuffer,
  int countOffset,
);

/// [f3d_wgpu_render_begin_timed] whose draws count their samples into
/// [occlusion], a set of [wgpuQueryOcclusion], where it is not `nullptr` —
/// ABI 9.
@Native<
  Pointer<F3dWgpuRender> Function(
    Pointer<F3dWgpu>,
    Pointer<Uint32>,
    Uint32,
    Pointer<Pointer<Void>>,
    Uint32,
    Pointer<F3dWgpuQuerySet>,
    Uint32,
    Uint32,
    Pointer<F3dWgpuQuerySet>,
  )
>()
external Pointer<F3dWgpuRender> f3d_wgpu_render_begin_queried(
  Pointer<F3dWgpu> gpu,
  Pointer<Uint32> words,
  int count,
  Pointer<Pointer<Void>> views,
  int viewCount,
  Pointer<F3dWgpuQuerySet> querySet,
  int begin,
  int end,
  Pointer<F3dWgpuQuerySet> occlusion,
);

/// Starts counting samples into query [index] of the pass's occlusion set.
@Native<Void Function(Pointer<F3dWgpuRender>, Uint32)>(isLeaf: true)
external void f3d_wgpu_render_begin_occlusion(
  Pointer<F3dWgpuRender> pass,
  int index,
);

/// Stops the query [f3d_wgpu_render_begin_occlusion] opened.
@Native<Void Function(Pointer<F3dWgpuRender>)>(isLeaf: true)
external void f3d_wgpu_render_end_occlusion(Pointer<F3dWgpuRender> pass);

/// A bundle being recorded for attachments of [colorFormats] (`count` of
/// them), [depthFormat] (nought: none) and [samples]; recorded through the
/// `f3d_wgpu_render_*` calls and ended by [f3d_wgpu_bundle_finish] — ABI 9.
/// `nullptr` with the reason kept.
@Native<
  Pointer<F3dWgpuRender> Function(
    Pointer<F3dWgpu>,
    Pointer<Uint32>,
    Uint32,
    Uint32,
    Uint32,
    Int32,
    Int32,
  )
>()
external Pointer<F3dWgpuRender> f3d_wgpu_bundle_begin(
  Pointer<F3dWgpu> gpu,
  Pointer<Uint32> colorFormats,
  int colorCount,
  int depthFormat,
  int samples,
  int depthReadOnly,
  int stencilReadOnly,
);

/// The bundle [bundle] recorded, the encoder freed either way; `nullptr`
/// with wgpu's words kept when it does not validate.
@Native<Pointer<Void> Function(Pointer<F3dWgpuRender>)>()
external Pointer<Void> f3d_wgpu_bundle_finish(Pointer<F3dWgpuRender> bundle);

/// Lets go of a finished bundle; `nullptr` is ignored.
@Native<Void Function(Pointer<Void>)>()
external void f3d_wgpu_bundle_release(Pointer<Void> bundle);

/// Replays [count] finished bundles into [pass].
@Native<Void Function(Pointer<F3dWgpuRender>, Pointer<Pointer<Void>>, Uint32)>(
  isLeaf: true,
)
external void f3d_wgpu_render_execute_bundles(
  Pointer<F3dWgpuRender> pass,
  Pointer<Pointer<Void>> bundles,
  int count,
);

/// The C `F3dWgpuSurface`: a window's drawable — ABI 8.
final class F3dWgpuSurface extends Opaque {}

/// `F3D_WGPU_WINDOW_METAL_LAYER`: the window is a `CAMetalLayer *`.
const int wgpuWindowMetalLayer = 1;

/// `F3D_WGPU_WINDOW_XLIB`: a `Display *` and an X `Window`.
const int wgpuWindowXlib = 2;

/// `F3D_WGPU_WINDOW_WAYLAND`: a `wl_display *` and a `wl_surface *`.
const int wgpuWindowWayland = 3;

/// `F3D_WGPU_WINDOW_WIN32`: an `HINSTANCE` and an `HWND`.
const int wgpuWindowWin32 = 4;

/// A surface over a window of [kind], a `wgpuWindow*`; `nullptr`, with the
/// reason kept for `f3d_wgpu_take_error`, where wgpu makes none.
@Native<
  Pointer<F3dWgpuSurface> Function(
    Pointer<F3dWgpu>,
    Uint32,
    Pointer<Void>,
    Uint64,
  )
>()
external Pointer<F3dWgpuSurface> f3d_wgpu_surface_create(
  Pointer<F3dWgpu> gpu,
  int kind,
  Pointer<Void> display,
  int window,
);

/// Configures [surface] to [width] by [height] pixels; the
/// `WGPUTextureFormat` chosen, or nought with the reason kept.
@Native<Uint32 Function(Pointer<F3dWgpuSurface>, Uint32, Uint32, Int32)>()
external int f3d_wgpu_surface_configure(
  Pointer<F3dWgpuSurface> surface,
  int width,
  int height,
  int vsync,
);

/// Draws [image] onto the surface's next texture and presents it: one when
/// shown, nought when the surface had no texture to give this time, minus
/// one with the reason kept.
@Native<Int32 Function(Pointer<F3dWgpuSurface>, Pointer<F3dWgpuImage>)>()
external int f3d_wgpu_surface_present(
  Pointer<F3dWgpuSurface> surface,
  Pointer<F3dWgpuImage> image,
);

/// Lets go of [surface]; `nullptr` is ignored.
@Native<Void Function(Pointer<F3dWgpuSurface>)>()
external void f3d_wgpu_surface_release(Pointer<F3dWgpuSurface> surface);

/// The C `F3dWgpuTarget` (ABI 10): what draws frames into a compositor's
/// textures, its pipeline kept between frames.
final class F3dWgpuTarget extends Opaque {}

/// An image over [metalTexture], an `id<MTLTexture>` the program did not
/// make, seen as [f3d_wgpu_image_create]'s arguments say; `nullptr`, with
/// the reason kept, off Metal or in a build that cannot wrap one.
@Native<
  Pointer<F3dWgpuImage> Function(
    Pointer<F3dWgpu>,
    Pointer<Void>,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
    Uint32,
  )
>()
external Pointer<F3dWgpuImage> f3d_wgpu_image_from_metal(
  Pointer<F3dWgpu> gpu,
  Pointer<Void> metalTexture,
  int dimension,
  int format,
  int usage,
  int width,
  int height,
  int depthOrLayers,
  int mips,
);

/// A target on [gpu]; `nullptr` when there is no memory for one.
@Native<Pointer<F3dWgpuTarget> Function(Pointer<F3dWgpu>)>()
external Pointer<F3dWgpuTarget> f3d_wgpu_target_create(Pointer<F3dWgpu> gpu);

/// Draws [frame] over layer [layer] of [color], clearing that layer of
/// [depth] (`nullptr`: none) to [clearDepth]; one when drawn, minus one
/// with the reason kept.
@Native<
  Int32 Function(
    Pointer<F3dWgpuTarget>,
    Pointer<F3dWgpuImage>,
    Pointer<F3dWgpuImage>,
    Pointer<F3dWgpuImage>,
    Uint32,
    Float,
  )
>()
external int f3d_wgpu_target_draw(
  Pointer<F3dWgpuTarget> target,
  Pointer<F3dWgpuImage> frame,
  Pointer<F3dWgpuImage> color,
  Pointer<F3dWgpuImage> depth,
  int layer,
  double clearDepth,
);

/// [f3d_wgpu_target_draw], with the layer of [depth] written from the
/// distances in [viewDepth]'s alpha, in reverse Z between [nearPlane] and
/// [farPlane] (nought: at infinity).
@Native<
  Int32 Function(
    Pointer<F3dWgpuTarget>,
    Pointer<F3dWgpuImage>,
    Pointer<F3dWgpuImage>,
    Pointer<F3dWgpuImage>,
    Uint32,
    Pointer<F3dWgpuImage>,
    Float,
    Float,
  )
>()
external int f3d_wgpu_target_draw_depth(
  Pointer<F3dWgpuTarget> target,
  Pointer<F3dWgpuImage> frame,
  Pointer<F3dWgpuImage> color,
  Pointer<F3dWgpuImage> depth,
  int layer,
  Pointer<F3dWgpuImage> viewDepth,
  double nearPlane,
  double farPlane,
);

/// Lets go of [target]; `nullptr` is ignored.
@Native<Void Function(Pointer<F3dWgpuTarget>)>()
external void f3d_wgpu_target_release(Pointer<F3dWgpuTarget> target);
