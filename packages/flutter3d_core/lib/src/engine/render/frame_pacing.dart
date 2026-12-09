/// How far the renderer lets the CPU run ahead of the GPU, and what it says
/// about a frame that waited on a pipeline — `A1.4` and `A1.7`.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart' show BusEvent;

import 'render_hooks.dart';

/// The renderer's pacing: frames in flight, holding a frame when the GPU is
/// behind, and the threshold above which a pipeline build is a stall.
///
/// Set on `Renderer.pacing`; read at the top of every `Renderer.render`.
///
/// **Frames in flight.** A frame's GPU work finishes some time after
/// `render` returns, and the renderer counts the frames whose completion the
/// device has not reported (`GraphicsDevice.onFrameComplete`). With
/// [framesInFlight] of them unfinished, a new frame would queue behind them,
/// and on a backend whose uniform ring is that deep it would overwrite
/// uniforms the GPU is still reading. So the new frame is not drawn: `render`
/// hands back the previous frame's result again with `FrameResult.held` set,
/// the view presents the picture it already has, and the UI thread goes on
/// to answer input instead of waiting on the GPU. `Renderer.heldFrames`
/// counts these.
///
/// Three, the default, is the depth every backend's per-frame ring has, and
/// the most this accepts. Two trades a frame of throughput under load for a
/// frame less of latency; one waits for each frame before drawing the next.
/// The frame just submitted is not counted against the limit before the next
/// frame starts — Impeller only learns a frame is complete once the next one
/// begins, and counting it would hold every frame at one for ever.
///
/// A synchronous backend — the software rasteriser, WebGL — reports each
/// frame complete as it is submitted, and never holds. So does the wgpu
/// drawing device, which waits for its queue to be idle when the frame is
/// submitted: there the CPU waits for the GPU instead of running ahead, and
/// [framesInFlight] changes nothing.
final class FramePacing {
  /// Pacing with three frames in flight, holding a frame when the GPU is
  /// behind and reporting builds over 8 ms.
  ///
  /// Asserts that [framesInFlight] is one to three.
  const FramePacing({
    this.framesInFlight = _maxFramesInFlight,
    this.holdWhenBehind = true,
    this.stallThreshold = const Duration(milliseconds: 8),
    this.policy,
  }) : assert(
         framesInFlight >= 1 && framesInFlight <= _maxFramesInFlight,
         'frames in flight are one to three',
       );

  /// Frames whose GPU work may be unfinished when the next one starts.
  final int framesInFlight;

  /// Whether a frame that finds [framesInFlight] unfinished is held — the
  /// previous picture presented again — rather than drawn. Off draws it
  /// anyway, which is the renderer before this existed: the finished-frame
  /// ring grows a texture and the GPU's queue grows a frame.
  final bool holdWhenBehind;

  /// How long a pipeline build may take before it is reported as a
  /// [PipelineStall]. Eight milliseconds is half a frame at sixty.
  final Duration stallThreshold;

  /// A plugin's or an application's own rule for holding a frame, asked
  /// before the engine's — [holdWhenBehind] — and answering for it where it
  /// answers at all (D22b). Null for the engine's rule alone.
  final PacingPolicy? policy;

  /// The depth of the renderer's deferred-release rings and of the backends'
  /// per-frame uniform rings, and so the most frames that may be in flight.
  ///
  /// A getter, not a constant: a deeper ring in a later release is not a
  /// break for code that reads it.
  static int get maxFramesInFlight => _maxFramesInFlight;
  static const int _maxFramesInFlight = 3;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  FramePacing copyWith({
    int? framesInFlight,
    bool? holdWhenBehind,
    Duration? stallThreshold,
    PacingPolicy? policy,
    bool clearPolicy = false,
  }) => FramePacing(
    framesInFlight: framesInFlight ?? this.framesInFlight,
    holdWhenBehind: holdWhenBehind ?? this.holdWhenBehind,
    stallThreshold: stallThreshold ?? this.stallThreshold,
    policy: clearPolicy ? null : policy ?? this.policy,
  );

  /// **Equal when every field is**, the [policy] by identity — since
  /// 1.0.0-rc.4. A view's settings carry a pacing (`ViewSettings.pacing`)
  /// and compare by value, and a pacing built at run time rather than as a
  /// constant was unequal to itself rebuilt.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FramePacing &&
          other.framesInFlight == framesInFlight &&
          other.holdWhenBehind == holdWhenBehind &&
          other.stallThreshold == stallThreshold &&
          identical(other.policy, policy);

  @override
  int get hashCode => Object.hash(
    framesInFlight,
    holdWhenBehind,
    stallThreshold,
    policy == null ? null : identityHashCode(policy),
  );
}

/// The kind of geometry a pipeline was built for: which vertex stage the
/// material's fragment stage was linked with.
///
/// A class of constants rather than an enum, so that a kind added later — a
/// morphing mesh, a split one — breaks no `switch` somebody wrote over these.
final class PipelineGeometry {
  const PipelineGeometry._(this.name);

  /// A plain mesh.
  static const PipelineGeometry plain = PipelineGeometry._('plain');

  /// A mesh with a skeleton.
  static const PipelineGeometry skinned = PipelineGeometry._('skinned');

  /// An instanced batch.
  static const PipelineGeometry instanced = PipelineGeometry._('instanced');

  /// A level mesh drawn with its lightmap.
  static const PipelineGeometry lightmapped = PipelineGeometry._('lightmapped');

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static PipelineGeometry? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// Every kind, in the order above.
  static const List<PipelineGeometry> values = <PipelineGeometry>[
    plain,
    skinned,
    instanced,
    lightmapped,
  ];

  /// The kind's name, as a report prints it.
  final String name;

  @override
  String toString() => 'PipelineGeometry.$name';
}

/// A pipeline build that took [PipelineStall.micros] on the frame that asked
/// for it — `A1.7`.
///
/// **A hitch with a name.** Linking a pipeline is the slowest thing a frame
/// can ask of a device, and the frame a door opens on a new material is the
/// frame that pays. Over `FramePacing.stallThreshold`, the build is reported
/// with what asked for it: the material's lighting model by its shader name,
/// whether it was the opaque variant, and the geometry. That is enough to add
/// the pair to a warm-up, or to see that a level loads a material nobody
/// warmed.
///
/// On `FrameResult.pipelineStalls`, through `RenderListener.onStalled`, and on
/// the bus as [FramePipelineStall].
///
/// **And the draw that paid, by name — `A9`.** A lighting model's shader
/// name is what a warm-up takes, and it is the same `Pbr` for every
/// material in a product catalogue; what a person looking at a hitch wants
/// is which of them it was. [materialName] and [node] are the
/// `RenderMaterial.name` and the `SceneNode.name` of the draw that asked
/// for the pipeline, null where either has no name or no draw asked.
final class PipelineStall {
  /// A stall of [micros] building the pipeline for [material] over
  /// [geometry], in frame [frame].
  const PipelineStall({
    required this.material,
    required this.geometry,
    required this.micros,
    required this.frame,
    this.opaque = false,
    this.vertexShader,
    this.materialName,
    this.node,
  });

  /// The lighting model's shader name — `LightingModel.shaderName`.
  final String material;

  /// The `RenderMaterial.name` of the draw that asked for the pipeline, or
  /// null when it has none.
  final String? materialName;

  /// The name of the node whose draw asked for the pipeline — the geometry
  /// that paid for it — or null when it has none.
  final String? node;

  /// The vertex stage a material brought, or null for the engine's own.
  final String? vertexShader;

  /// What kind of mesh the pipeline was built for: plain, skinned,
  /// instanced or lightmapped.
  final PipelineGeometry geometry;

  /// Whether this was the opaque variant of the model's stage.
  final bool opaque;

  /// Wall-clock time inside the build, in microseconds.
  final int micros;

  /// `Renderer.frameIndex` of the frame that paid for it.
  final int frame;

  /// What a tool shows for the stall: every field, the absent names left
  /// out.
  Map<String, Object?> toJson() => <String, Object?>{
    'material': material,
    'materialName': ?materialName,
    'node': ?node,
    'vertexShader': ?vertexShader,
    'geometry': geometry.name,
    'opaque': opaque,
    'micros': micros,
    'frame': frame,
  };

  @override
  String toString() =>
      'PipelineStall($material${opaque ? ' (opaque)' : ''}, ${geometry.name}'
      '${vertexShader == null ? '' : ', vertex $vertexShader'}'
      '${materialName == null ? '' : ', material "$materialName"'}'
      '${node == null ? '' : ', node "$node"'}, '
      '${(micros / 1000).toStringAsFixed(1)} ms, frame $frame)';
}

/// A pipeline build over the stall threshold: `RenderListener.onStalled`, on
/// the frame channel of the bus.
///
/// Nothing goes into the event digest: whether a build crosses the threshold
/// is a fact about the machine, and a replay on another one must not differ
/// by it.
final class FramePipelineStall extends BusEvent {
  /// The event for [stall].
  const FramePipelineStall(this.stall);

  /// The pipeline build that ran over the threshold.
  final PipelineStall stall;

  @override
  String get name => 'render.pipelineStall';
}
