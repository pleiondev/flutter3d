import 'package:flutter3d_core/flutter3d_core.dart' show FramePacing;
import 'package:flutter3d_hardware/flutter3d_hardware.dart' show PipelineHandle;

/// Pipelines a shader reload took out of use, given back through
/// `PipelineHandle.dispose` once no frame in flight can still be drawing with
/// them — since 1.0.0-rc.4.
///
/// **A reload used to drop them for the collector.** `relinkShaders` cleared
/// the contributor's fields and the next frame linked a new set, which is a
/// free where a pipeline is a Dart object and a driver object left alive per
/// reload on WebGL2 and wgpu. Not given back at the reload itself: the frames
/// already submitted may still bind them, so each waits the renderer's own
/// ring, `FramePacing.maxFramesInFlight` frames after the last one drawn.
final class RetiredPipelines {
  final List<({PipelineHandle pipeline, int releaseAt})> _waiting =
      <({PipelineHandle pipeline, int releaseAt})>[];

  /// The frame drawn last, which is the last a pipeline retired now can have
  /// been bound in.
  int _lastFrame = 0;

  /// How many pipelines wait to be given back.
  int get waiting => _waiting.length;

  /// Notes that [frameIndex] is being drawn, and gives back every pipeline
  /// whose frames are all done.
  void sweep(int frameIndex) {
    _lastFrame = frameIndex;
    _waiting.removeWhere((r) {
      if (r.releaseAt > frameIndex) return false;
      if (!r.pipeline.isDisposed) r.pipeline.dispose();
      return true;
    });
  }

  /// Takes [pipelines] out of use: each is given back by the first [sweep]
  /// that is past the frames in flight.
  void retire(Iterable<PipelineHandle?> pipelines) {
    final releaseAt = _lastFrame + FramePacing.maxFramesInFlight;
    for (final pipeline in pipelines) {
      if (pipeline != null) {
        _waiting.add((pipeline: pipeline, releaseAt: releaseAt));
      }
    }
  }

  /// Forgets every waiting pipeline without giving it back: the device lost
  /// them (`PassContributor.forgetDeviceObjects`).
  void forget() => _waiting.clear();
}
