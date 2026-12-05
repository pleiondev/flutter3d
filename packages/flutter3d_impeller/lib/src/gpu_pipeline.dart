/// What a `PipelineHandle` holds on this backend: the pair it links, and the
/// linked pipeline while it is.
///
/// **flutter_gpu may refuse a pipeline twice over.** `createRenderPipeline`
/// throws when it cannot make the descriptor, and on OpenGL ES — the
/// fallback an Adreno phone without Vulkan lands on — the link is lazy, so a
/// pair the driver will not link is accepted there and refused at the first
/// draw, as `Exception: Failed to append drawIndexed`. Both used to escape:
/// the first from `createPipeline`, the second from `PassEncoder.draw`, and
/// either one failed every frame.
///
/// Each is now a report to `GraphicsDevice.pipelineRefusals`. The linked
/// object is dropped after a refusal and built again at the next bind, until
/// the record says the pipeline is left refused; then nothing is built and
/// the encoder skips its draws.
///
/// Generic over the linked object, and free of flutter_gpu, so the decisions
/// are tested without a GPU: the backend makes one over
/// `gpu.RenderPipeline`, `gpu_pipeline_test.dart` one over `String`.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'gpu_capabilities.dart' show impellerBackendName;

/// One pipeline `createPipeline` handed out, linked on demand.
final class GpuPipeline<T extends Object> {
  /// A pipeline called [name] that links, when first asked for, with the
  /// builder it is handed.
  GpuPipeline(this.name, this._build);

  /// `vertex+fragment`, as the handle names it.
  final String name;

  T Function()? _build;
  T? _linked;

  /// Lets go of the linked pipeline and of what would link it again: what
  /// `GraphicsDevice.releasePipeline` can do here.
  ///
  /// flutter_gpu's `RenderPipeline` has no dispose, so its native side goes
  /// with its last reference, which this drops — the handle a renderer still
  /// holds in a field no longer keeps it, nor the two stages it was linked
  /// from. A released pipeline links nothing again: its draws are skipped,
  /// as a debug build's `debugCheckLive` at the bind would have said.
  void release() {
    _linked = null;
    _build = null;
  }

  /// Whether [release] has run.
  bool get isReleased => _build == null;

  /// The linked pipeline, linking it first when it is not: at creation, and
  /// at the bind after a refusal dropped it.
  ///
  /// Null when the pipeline cannot be had now — left refused by [refusals],
  /// even one linked before, or refused by this link, which is reported
  /// there, or [release]d — and the draws that follow its bind are skipped.
  T? linked(
    PipelineHandle handle,
    PipelineRefusals refusals, {
    required bool deviceLost,
  }) {
    // The record first, whatever was linked: a pipeline it leaves refused is
    // skipped on every backend, built or not.
    if (refusals.isRefused(handle)) return null;
    final build = _build;
    if (build == null) return null;
    final linked = _linked;
    if (linked != null) return linked;
    try {
      return _linked = build();
    } on Exception catch (error) {
      refusals.report(handle, _refusal(error, deviceLost: deviceLost));
      return null;
    }
  }

  /// The driver refused a draw with this pipeline: [error] is what
  /// flutter_gpu threw. Reported, and the linked object dropped, so the next
  /// bind builds it again.
  void refusedAtDraw(
    PipelineHandle handle,
    PipelineRefusals refusals,
    Object error, {
    required bool deviceLost,
  }) {
    _linked = null;
    refusals.report(handle, _refusal(error, deviceLost: deviceLost));
  }

  PipelineRefusedException _refusal(Object error, {required bool deviceLost}) =>
      PipelineRefusedException(
        pipeline: name,
        backend: impellerBackendName,
        // flutter_gpu says only that it failed, never why: a compile and a
        // link refusal read the same, and a link is the one the field met.
        reason: deviceLost
            ? PipelineRefusalReason.deviceLost
            : PipelineRefusalReason.link,
        detail: '$error',
        cause: error,
      );
}

/// The texture units a draw may use on Impeller's OpenGL ES backend in
/// Flutter 3.47, the vertex and the fragment stage together.
///
/// That backend hands the fragment stage the units after the vertex stage's
/// and checks the running unit against the per-stage limit, which a driver
/// may report as sixteen and ANGLE on Direct3D 11 does; a draw past it fails
/// validation and aborts the render pass, as a skinned mesh did on Windows
/// (flutter/flutter#189332, fixed in 3.50, which checks the combined limit).
// TODO(impeller): drop with the Flutter 3.50 floor.
const int glesTextureUnits = 16;

/// Why a pipeline of [vertex] and [fragment], the stages' kept bindings, is
/// refused on the OpenGL ES path, or null when it fits in
/// [glesTextureUnits] or a stage's bindings are not known (an application's
/// own bundle). [name] is the pipeline's, `vertex+fragment`.
///
/// Refused at `createPipeline`, so the draws through it are skipped and the
/// refusal is told, where the pass would otherwise be aborted with every
/// other draw in it.
String? glesTextureUnitProblem(
  String name,
  StageBindings? vertex,
  StageBindings? fragment,
) {
  if (vertex == null || fragment == null) return null;
  final units = vertex.samplers.length + fragment.samplers.length;
  if (units <= glesTextureUnits) return null;
  return '$name samples $units textures (${vertex.samplers.length} in the '
      'vertex stage, ${fragment.samplers.length} in the fragment stage), and '
      'Impeller\'s OpenGL ES backend on this Flutter allows '
      '$glesTextureUnits across both: a draw past that aborts its render '
      'pass (flutter/flutter#189332, fixed in Flutter 3.50)';
}

/// Whether [error], thrown by flutter_gpu's `draw` or `drawIndexed`, is the
/// driver refusing the bound pipeline rather than a mistake in the bindings.
///
/// flutter_gpu has one sentence for a draw its native side would not append,
/// and the reason it would not is the pipeline: everything else the call
/// checks (a sparse vertex slot, a negative count) is thrown before it, as a
/// `StateError` or a `RangeError`.
bool isRefusedDraw(Object error) =>
    error is Exception && '$error'.contains('Failed to append draw');
