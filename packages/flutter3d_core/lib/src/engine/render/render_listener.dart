/// What a renderer tells whoever is listening after each frame.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show PipelineRefusedException;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show BusEvent, EventDigestSink, EventRegistry;

import 'frame_graph.dart' show SkippedPass;
import 'frame_pacing.dart';
import 'frame_result.dart';

export 'frame_pacing.dart' show FramePipelineStall, PipelineStall;

/// Callbacks a `Renderer` calls after each frame it draws — subscribed with
/// `Renderer.listen`.
///
/// **For drawing only.** Every callback runs after the frame is finished and
/// submitted, with the frame's own [FrameResult]. A listener may log, count,
/// show a HUD or lower a quality setting for the *next* frame's
/// `RenderSettings`. It must not change the simulation: a replay is the same
/// inputs stepped the same way, and if a callback fed what the renderer saw
/// back into the world, the replay would depend on a device's timing and on
/// which passes it could run, and stop holding. The renderer does not
/// enforce this and cannot; it is the contract.
///
/// Every field is optional, and a field left null costs nothing.
///
/// **A thin adapter over the bus, when the game has one.** The engine's way
/// to hear the renderer is its event bus: [RenderListener.toBus] makes the
/// listener that publishes each callback as its typed event — [FrameDrawn],
/// [FramePassSkipped], [FrameOverTime] — on the frame channel, since a
/// frame is drawn outside any step. `Renderer.listen` subscribes it, beside
/// any other, and a listener written with callbacks still works.
final class RenderListener {
  /// Publishes every frame's news onto [bus]: each skipped pass, the frame
  /// over [frameBudget] when one is given, then the frame drawn.
  factory RenderListener.toBus(EventRegistry bus, {Duration? frameBudget}) =>
      RenderListener(
        onDrawn: (result) => bus.publish(FrameDrawn(result)),
        onSkipped: (pass) => bus.publish(FramePassSkipped(pass)),
        onOverTime: bus.publish,
        onStalled: (stall) => bus.publish(FramePipelineStall(stall)),
        onRefused: (refusal) => bus.publish(FramePipelineRefused(refusal)),
        onHeld: (result) => bus.publish(FrameHeld(result)),
        frameBudget: frameBudget,
      );

  /// A listener calling whichever of the callbacks are given; every one left
  /// null is skipped at no cost.
  const RenderListener({
    this.onDrawn,
    this.onSkipped,
    this.onOverTime,
    this.onStalled,
    this.onHeld,
    this.frameBudget,
    this.onRefused,
  });

  /// Called once for each entry of [FrameResult.pipelineRefusals], before
  /// [onStalled]: a pipeline the device would not build, whose draws the
  /// frame skipped. Once per pipeline over the renderer's life, so a
  /// listener can log it as it comes.
  final void Function(PipelineRefusedException refusal)? onRefused;

  /// Called once for each entry of [FrameResult.pipelineStalls], before
  /// [onSkipped]: a pipeline build over `FramePacing.stallThreshold`, with the
  /// material and geometry that asked for it — `A1.7`.
  final void Function(PipelineStall stall)? onStalled;

  /// Called instead of everything else for a frame the renderer held because
  /// the GPU was behind — [FrameResult.held] — `A1.4`. [onDrawn] is not
  /// called for it: nothing was drawn.
  final void Function(FrameResult result)? onHeld;

  /// Called once per frame with the frame's result, after [onSkipped] and
  /// [onOverTime] have been told about it.
  final void Function(FrameResult result)? onDrawn;

  /// Called once for each entry of [FrameResult.skipped], in its order: a
  /// pass that did not run, a step switched off through
  /// `RenderSettings.without`, or a request the frame declined — each with
  /// its `PassSkip` reason, which tells them apart.
  final void Function(SkippedPass pass)? onSkipped;

  /// Called when the frame took longer than [frameBudget] on the CPU, with
  /// the frame and the budget it went over in one [FrameOverTime], the
  /// event the bus carries, so what it is told can grow.
  ///
  /// Measured by [FrameResult.cpuMicros], the wall-clock time inside
  /// `Renderer.render`, which already includes [FrameResult.submitMicros];
  /// adding the two would count the submit twice. Not the GPU's time: the
  /// frame is still executing when this number is taken.
  final void Function(FrameOverTime event)? onOverTime;

  /// The CPU time a frame may take before [onOverTime] is called. Null, the
  /// default, never calls it.
  final Duration? frameBudget;

  /// Tells this listener about [result]: [onSkipped] per entry, [onOverTime] if
  /// it went over, then [onDrawn].
  void notify(FrameResult result) {
    if (result.held) {
      onHeld?.call(result);
      return;
    }
    final refusedTo = onRefused;
    if (refusedTo != null) {
      for (final refusal in result.pipelineRefusals) {
        refusedTo(refusal);
      }
    }
    final stalledTo = onStalled;
    if (stalledTo != null) {
      for (final stall in result.pipelineStalls) {
        stalledTo(stall);
      }
    }
    final skippedTo = onSkipped;
    if (skippedTo != null) {
      for (final pass in result.skipped) {
        skippedTo(pass);
      }
    }
    final budget = frameBudget;
    final overTimeTo = onOverTime;
    if (budget != null &&
        overTimeTo != null &&
        result.cpuMicros > budget.inMicroseconds) {
      overTimeTo(FrameOverTime(result, budget));
    }
    onDrawn?.call(result);
  }
}

/// A frame was drawn: [RenderListener.onDrawn], on the bus. About the picture,
/// never the run.
final class FrameDrawn extends BusEvent {
  /// The event for the frame [result] describes.
  const FrameDrawn(this.result);

  /// What the renderer reported for the frame.
  final FrameResult result;

  @override
  String get name => 'render.drawn';
}

/// A frame was held rather than drawn, the GPU being behind:
/// [RenderListener.onHeld], on the bus. Nothing in the digest, since whether
/// the GPU fell behind is the machine's, not the run's.
final class FrameHeld extends BusEvent {
  /// The event for the held frame [result] describes.
  const FrameHeld(this.result);

  /// What the renderer reported for the held frame.
  final FrameResult result;

  @override
  String get name => 'render.held';
}

/// A pass did not run, with why: [RenderListener.onSkipped], on the bus.
final class FramePassSkipped extends BusEvent {
  /// The event for the skipped [pass].
  const FramePassSkipped(this.pass);

  /// The pass that did not run, and why.
  final SkippedPass pass;

  @override
  String get name => 'render.skipped';

  @override
  void digestInto(EventDigestSink sink) => sink
    ..add(pass.name)
    ..add(pass.reason.name);
}

/// A pipeline the device would not build, its draws skipped:
/// [RenderListener.onRefused], on the bus.
///
/// Nothing goes into the event digest, for the reason [FramePipelineStall]
/// gives: whether a driver links a pair is a fact about the machine, and a
/// replay on another one must not differ by it.
final class FramePipelineRefused extends BusEvent {
  /// The event for the pipeline [refusal] names.
  const FramePipelineRefused(this.refusal);

  /// The pipeline the device would not build, with the material and geometry
  /// that asked for it.
  final PipelineRefusedException refusal;

  @override
  String get name => 'render.pipelineRefused';
}

/// A frame took longer than its budget on the CPU:
/// [RenderListener.onOverTime], on the bus.
final class FrameOverTime extends BusEvent {
  /// The event for the frame [result] describes, over [budget].
  const FrameOverTime(this.result, this.budget);

  /// What the renderer reported for the frame that ran over.
  final FrameResult result;

  /// The CPU time the frame was allowed, which it exceeded.
  final Duration budget;

  @override
  String get name => 'render.overTime';

  @override
  void digestInto(EventDigestSink sink) => sink.add(budget.inMicroseconds);
}
