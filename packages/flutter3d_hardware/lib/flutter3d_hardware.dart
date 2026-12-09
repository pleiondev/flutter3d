/// The graphics vocabulary `flutter3d` is written against.
///
/// **Nothing here names a graphics API.** That is the entire content of this
/// package: it is what a backend implements and what the engine talks to, so
/// that neither has to know about the other. Four implement it —
/// `flutter3d_impeller` over `flutter_gpu`, `flutter3d_webgl` over WebGL2,
/// `flutter3d_webgpu` over the browser's WebGPU, and `flutter3d_cpu`, a
/// software rasteriser with no driver under it at all — and the engine did
/// not change for any of them. `flutter3d_wgpu` is a fifth, compute-only
/// device over wgpu-native, and `examples/flutter3d_backend_null` is the
/// smallest complete one, for an author starting a backend of their own.
///
/// Two rules hold it in shape, and both are checked rather than intended by
/// `tool/structure.dart`'s **"the hardware layer names no graphics API"** rule,
/// which reads every file in this package's `lib/`:
///
///  * no `flutter_gpu` import anywhere in this package, ever, and no dependency
///    on a backend in its pubspec either — the second because importing nothing
///    and depending on everything would pass a scan of the imports alone. Held
///    by `tool/structure.dart`'s "the hardware layer names no graphics API"
///    rule. It was a `no_backend_test.dart` in this package until the
///    arrangement rules moved into that scanner, and the citation outlived the
///    file by long enough to be quoted in three places;
///  * no `dart:ui` and no `package:flutter/` either, apart from the files
///    `hardwareMayUseFlutter` names. The reason is written where each exception
///    is.
///
/// That citation used to be `flutter3d_hardware/test/no_backend_test.dart`,
/// which has not existed since the boundary tests became one scanner — so the
/// evidence offered for the load-bearing half of the claim led nowhere, in the
/// file a fourth-backend author reads first.
///
/// When another backend arrives, this package does not change. A translation
/// file appears in the new backend, and that is all.
library;

/// Why a device is the one it is: what a registry passed over before it.
export 'src/backend_choice.dart'
    hide recordBackendChoice, recordComputeExecutors, recordComputePassedOver;

/// The name a backend is matched by, and the engine's five.
export 'src/backend_id.dart';

/// What a device can do: features, limits, per-format support, and the
/// refusal every gated call throws.
export 'src/capabilities.dart';

/// Recording a pass — state, bindings, draws.
export 'src/command_encoder.dart';
export 'src/compute.dart' hide wrapComputePipeline, wrapStorageBuffer;

/// Where a compute step runs — the device's own compute, a sidecar, the
/// CPU — and the rule that picks one.
export 'src/compute_placement.dart' hide attachCompute, computePlacementOf;

/// What a piece of compute requires of where it runs, the portable kernel
/// profile, and the tolerance each inexact operation carries.
export 'src/compute_requirement.dart';

/// A simulation's compute as kernels and buffers, which the engine places
/// and runs: the workload, its buffers, the recorder and where it landed.
export 'src/compute_workload.dart';

/// What a backend's caches hold, for the renderer's memory report.
export 'src/device_caches.dart';

/// How a build opens a `GraphicsDevice`, and how a caller finds what shows a
/// frame from one — both as a backend registers into, not a list this
/// package or an assembly layer has to already know every entry of.
export 'src/device_exceptions.dart';

/// What one backend offers beyond the HAL, reached by type through any
/// wrapper.
export 'src/device_extension.dart';
export 'src/device_registry.dart';

/// Every backend a registry tried for one request, each chosen or
/// rejected with why.
export 'src/device_report.dart';

/// An encoded image decoded and uploaded by the device itself, and the
/// size arithmetic of a decode cap.
export 'src/encoded_image.dart';

/// Facts about each format that hold on every device.
export 'src/format_info.dart';

/// Enums, one per thing a caller has to name.
export 'src/formats.dart';

/// Opaque handles for the things a backend owns.
export 'src/geometry_buffer.dart' hide wrapGeometry;
export 'src/gpu_timings.dart';

/// The device: textures, buffers, pipelines, passes.
export 'src/graphics_device.dart';

/// The files this package writes, for a `FormatRegistry`.
export 'src/hardware_formats.dart';

/// How a texture is sampled.
export 'src/mip_chain.dart';

/// Several views of one frame: one multiview pass, or one pass per view.
export 'src/multiview.dart';
// Pass state as one value. No backend implements anything for it — see the
// file's header for why it is here rather than in the engine.
export 'src/pass_state.dart';

/// A pipeline the backend could not build, and the device's record of them.
export 'src/pipeline_descriptor.dart';
export 'src/pipeline_refusal.dart';

/// A platform image (on Flutter, `dart:ui`'s `Image`) taken as a texture with
/// no copy through the host, by a device that mixes it in.
export 'src/platform_textures.dart';

/// What a readback may ask for, checked once for every backend.
export 'src/readback.dart';

/// Reuse of render targets, and the description that makes two of them
/// interchangeable.
export 'src/render_target_pool.dart';

/// Texture shapes and usages, general buffers, query sets, copy locations.
export 'src/resources.dart' hide wrapQuerySet, wrapRenderBundle;
export 'src/sampler.dart';
export 'src/shader.dart' hide forgetShader, wrapPipeline, wrapShader;

/// A bundle that arrives as bytes: the container every backend reads its own
/// section of, and the refusal a device answers with when it cannot.
export 'src/shader_bundle.dart';

/// Textures, buffers and fences two devices see: without a copy where both
/// can, through host memory where they cannot.
export 'src/sharing.dart' hide checkNativeImport, wrapFence;
export 'src/texture.dart' hide wrapTexture;

/// Copies between buffers and textures.
export 'src/transfer.dart';
export 'src/uniform_block.dart';

/// A device that holds every caller to the HAL's contract, and a user of it
/// to the reads and writes it declared.
export 'src/validating_device.dart';
export 'src/vertex_layout_spec.dart';
