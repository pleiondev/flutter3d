/// A pass of the frame that computes rather than draws, and where it runs
/// — 1.0.
///
/// **Compute everywhere, placed by the hardware layer.** A [ComputeStep] is
/// a [RenderNode]: it declares what it reads and writes, the frame graph
/// orders and culls it like any other pass, and the renderer runs it in
/// order. What is its own is where its work goes, and that is not its to
/// say: [prepare] hands its kernels to `FrameCompute`, which loads them on
/// the first device of the frame's that takes them and answers a
/// [ComputeSite]. A step that cannot be placed is not supported
/// ([isSupported] false), so the frame reports it as `PassSkip.unsupported`
/// with [refusal] saying why, and whatever only read its output is culled
/// with it, rather than a frame that throws.
///
/// **Placed before the frame, not by it.** Loading a kernel is asynchronous
/// on every device (`GraphicsDevice.loadShaders`), and a frame is not; so the
/// placement is a step of its own, done when the step is added, the way
/// pipelines are warmed up. `FrameGraph.compile` needs nothing new for it:
/// it already asks every node [isSupported], and that answer is the
/// placement's. A step never prepared is unsupported.
///
/// **A step may take the site's encoder directly.** [record] is handed the
/// [ComputeContext]: the device its work is encoded on, each kernel's stage
/// on that device and `beginPass`, which is that device's own
/// `ComputeEncoder`. A step on the drawing device reads and writes the
/// frame's buffers as they are; one elsewhere hands its results over
/// through `SharedBuffer` or `SharedTexture`, which copy through host
/// memory where the two devices share nothing.
///
/// **Breaking in 1.0.0-rc.1.** A step no longer demands a placement
/// (`demand` is gone), is no longer handed executors (`prepare` takes the
/// device the frame is drawn on), and learns a [ComputeSite], not an
/// executor: where compute runs is the hardware layer's alone.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter3d_hardware/backend.dart' show SynchronousBufferReadback;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show RenderAnchor;
import 'package:flutter3d_shaders/kernel.dart';

import 'frame_graph.dart' show PlacementRequest, ResourceId;
import 'frame_plan.dart' show FrameResourceIds;
import 'render_node.dart';

/// What a [ComputeStep] records its work with: where it was placed, its
/// kernels' stages there, and the frame it is part of.
///
/// **One context that can grow**, never a list of parameters that does: a
/// later minor adds members here, and a step written against this one keeps
/// compiling.
final class ComputeContext {
  ComputeContext._(this.step, this.frame, this.site, this._stages);

  /// The step recording, by its name in the frame.
  final String step;

  /// The frame this step is a pass of: its resources, its settings, the
  /// device that draws it.
  final RenderFrame frame;

  /// Where the step was placed. Since 1.0.0-rc.1, in place of the
  /// executor.
  final ComputeSite site;

  final Map<String, ShaderHandle> _stages;

  /// The device the step's work is encoded on.
  GraphicsDevice get device => site.device;

  /// Whether that is the device drawing the frame, so the frame's own
  /// buffers and textures can be bound as they are.
  ///
  /// For whoever writes a step's `record` — a game, a plugin: a step that
  /// may land elsewhere asks this before it binds `frame.resources`
  /// directly, and otherwise hands its output over through `SharedBuffer`
  /// or `SharedTexture`.
  bool get isOnFrameDevice => identical(device, frame.device);

  /// The stage of the kernel called [kernel] on [device]. Throws an
  /// [ArgumentError] for a name the step's kernels do not have.
  ShaderHandle stage(String kernel) =>
      _stages[kernel] ??
      (throw ArgumentError.value(
        kernel,
        'kernel',
        'is not one of this step\'s kernels (${_stages.keys.join(', ')})',
      ));

  /// Opens a compute pass on [device]: its own encoder, which the caller
  /// binds, dispatches and submits. Labelled with the step's name unless
  /// [label] says otherwise.
  ComputeEncoder beginPass({String? label}) =>
      site.beginPass(label: label ?? step);
}

/// What a [ComputeStep] is told when it is placed ([ComputeStep.prepare]):
/// one object that can gain members — the resources a device keeps for it,
/// what a device lost and found again asks of it — rather than the device
/// alone, which is the hardware interface's to grow.
final class ComputePrepareContext {
  /// A placement for frames drawn on [device].
  const ComputePrepareContext({required this.device});

  /// The device the frames are drawn on, whose compute the step is placed
  /// on.
  final GraphicsDevice device;
}

/// A compute pass in the frame graph, run where [prepare] placed it.
///
/// A subclass names its [kernels], declares its reads and writes as any
/// node does, and [record]s its passes.
///
/// **Implementable outside this package, and stays so through 1.x**: a
/// member added later arrives with a default body.
abstract base class ComputeStep extends RenderNode {
  /// A step; a subclass says what it computes.
  ComputeStep();

  /// The kernels this step dispatches, loaded together where it is placed.
  List<ComputeKernel> get kernels;

  /// Records this frame's work: binds, dispatches and submits on
  /// `context.beginPass()`.
  void record(ComputeContext context);

  /// What this step cannot do without, which the hardware layer meets when
  /// it places it: `ComputeRequirement.bitExact` for a step a replay or a
  /// rollback reads, `beyondPortableProfile` for kernels past the portable
  /// profile. A requirement, never a placement. None by default — since
  /// 1.0.0-rc.1.
  Set<ComputeRequirement> get requirements => const <ComputeRequirement>{};

  /// Where compute meant for the frame's draws belongs when nobody says:
  /// before the opaque scene, which is what reads a compute step's output
  /// most often.
  @override
  RenderAnchor get defaultAnchor => RenderAnchor.beforeOpaque;

  ComputeSite? _site;
  Map<String, ShaderHandle> _stages = const <String, ShaderHandle>{};
  ComputePlacementException? _refusal = const ComputePlacementException(
    step: '',
    reason: ComputeRefusalReason.notPlaced,
    tried: <String>['ComputeStep.prepare places a step before its frame'],
  );

  /// Where the last [prepare] placed this step, or null. Since
  /// 1.0.0-rc.1, in place of `executor`.
  ComputeSite? get site => _site;

  /// Why this step is not placed: the refusal of the last [prepare], or
  /// that it was never prepared. Null once placed.
  ComputePlacementException? get refusal => switch (_refusal) {
    final r? when r.step.isEmpty => ComputePlacementException(
      step: name,
      reason: r.reason,
      tried: r.tried,
    ),
    final r => r,
  };

  /// Placed, and so in the frame.
  @override
  bool get isSupported => _site != null;

  /// False while a [prepare] is loading the kernels: the frame reports the
  /// step as `PassSkip.pending` until it is placed or refused.
  @override
  bool get isReady => _preparing == 0;
  int _preparing = 0;

  /// Once a frame: compute has no view.
  @override
  ViewRuns get viewRuns => ViewRuns.once;

  /// Places this step for frames drawn on [ComputePrepareContext.device]:
  /// `FrameCompute.of` that device loads the step's [kernels] on the first
  /// of the frame's compute devices that takes them. A device that refuses
  /// the bundle is passed over, and its refusal kept as the cause.
  ///
  /// Answers the refusal when nothing fits, which [refusal] also holds;
  /// null when placed. Until it answers the step is not [isReady].
  Future<ComputePlacementException?> prepare(ComputePrepareContext context) =>
      _waiting(_prepare(context.device, besideFrame: true));

  /// [placing] with the step held not ready until it settles: what every
  /// placement of a subclass goes through.
  Future<T> _waiting<T>(Future<T> placing) {
    _preparing++;
    return placing.whenComplete(() => _preparing--);
  }

  Future<ComputePlacementException?> _prepare(
    GraphicsDevice device, {
    required bool besideFrame,
  }) async {
    try {
      final placed = await FrameCompute.of(device).place(
        name,
        (GraphicsDevice on) => _loadKernels(on, name, kernels),
        besideFrame: besideFrame,
        needs: kernelNeeds(kernels, requirements),
      );
      _place(placed.site, placed.loaded, null);
      return null;
    } on ComputePlacementException catch (refused) {
      _place(null, const <String, ShaderHandle>{}, refused);
      return refused;
    }
  }

  /// Sets where this step stands, for the steps of this library that place
  /// by a rule of their own.
  void _place(
    ComputeSite? site,
    Map<String, ShaderHandle> stages,
    ComputePlacementException? refusal,
  ) {
    _site = site;
    _stages = stages;
    _refusal = refusal;
  }

  /// Runs [record] where it was placed. Called only for a step the frame
  /// kept, which a step that is not placed never is.
  @override
  void execute(RenderFrame frame) {
    final site = _site;
    if (site == null) {
      throw StateError('"$name" ran without a placement: ${refusal?.message}');
    }
    record(ComputeContext._(name, frame, site, _stages));
  }
}

/// Places [step] as [ComputeStep.prepare] does, kept off a compute-only
/// device beside the frame's: for the engine's own steps whose output the
/// frame draws the same frame, a skinning hook's. Not exported.
Future<ComputePlacementException?> prepareForThisFrame(
  ComputeStep step,
  GraphicsDevice device,
) => step._waiting(step._prepare(device, besideFrame: false));

/// What the hardware layer weighs of work that dispatches [kernels] and
/// requires [requirements]: the largest workgroup, the most storage buffers
/// one kernel binds, and the operations of `kernelTolerances` the kernels
/// use. Not exported.
ComputeNeeds kernelNeeds(
  List<ComputeKernel> kernels, [
  Set<ComputeRequirement> requirements = const <ComputeRequirement>{},
]) => ComputeNeeds(
  requirements: requirements,
  invocationsPerWorkgroup: kernels.fold(
    1,
    (int most, ComputeKernel k) =>
        k.workgroupSize.invocations > most ? k.workgroupSize.invocations : most,
  ),
  storageBuffersPerStage: kernels.fold(0, (int most, ComputeKernel k) {
    final n = k.bindings
        .where((KernelBinding b) => b.kind == KernelBindingKind.buffer)
        .length;
    return n > most ? n : most;
  }),
  // Read off each kernel's typed tree (kernel language 3's
  // `ComputeKernel.inexactOperations`): an integer division, which the
  // engine's own kernels make, is exact and no reason to pass a GPU over.
  inexactOperations: <String>{for (final k in kernels) ...k.inexactOperations},
);

/// The operations of `kernelTolerances` that [source], kernel language
/// text, uses: a call of `sqrt`, `sin`, `cos` or `pow`, and a division.
/// Comments are not code. Not exported. A scan of the text, which takes an
/// integer division for an inexact one; [kernelNeeds] reads the kernels'
/// trees instead.
Set<String> inexactOperationsIn(String source) {
  final code = source.replaceAll(RegExp(r'//[^\n]*'), '');
  return <String>{
    for (final m in RegExp(r'\b(sqrt|sin|cos|pow)\s*\(').allMatches(code))
      m.group(1)!,
    if (RegExp('/').hasMatch(code)) '/',
  };
}

/// [kernels] loaded on [device] as one bundle called [name], each kernel's
/// stage by its name.
Future<Map<String, ShaderHandle>> _loadKernels(
  GraphicsDevice device,
  String name,
  List<ComputeKernel> kernels,
) async {
  final library = await device.loadShaders(
    kernelBundle(name, kernels).encode(),
  );
  return <String, ShaderHandle>{
    for (final kernel in kernels)
      kernel.name:
          library[kernel.name] ??
          (throw StateError(
            '${device.backendName} loaded the bundle and has no stage '
            '"${kernel.name}"',
          )),
  };
}

/// What a node that is not a [ComputeStep] asks with
/// `FrameGraphBuilder.place` to have compute of its own: [kernels] loaded
/// where the hardware layer puts them (`FrameCompute.place`), and the
/// answer handed to it as `RenderFrame.placement`, a
/// [ComputeNodePlacement].
///
/// **The frame's placer does the work.** A renderer hands the graph a
/// placer that takes this request to the hardware layer's placement: the
/// first frame that asks starts loading the kernels and leaves the node
/// out as `PassSkip.pending`; the frame after the load is done runs it
/// where they loaded; a request nothing can run leaves it out as
/// `PassSkip.unsupported`. Asked again with an equal request — the same
/// kernels — it answers what it answered, so a node may make its request
/// afresh in every `setup`.
final class ComputePlacementRequest extends PlacementRequest {
  /// A request for [kernels], loaded together.
  const ComputePlacementRequest(this.kernels);

  /// The kernels the node dispatches.
  final List<ComputeKernel> kernels;

  @override
  String get name => kernels.map((ComputeKernel k) => k.name).join(', ');

  @override
  bool operator ==(Object other) {
    if (other is! ComputePlacementRequest) return false;
    if (other.kernels.length != kernels.length) return false;
    for (var i = 0; i < kernels.length; i++) {
      if (other.kernels[i].name != kernels[i].name ||
          other.kernels[i].source != kernels[i].source) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(<Object>[
    for (final kernel in kernels) ...<Object>[kernel.name, kernel.source],
  ]);
}

/// Where the frame's placer put a node's [ComputePlacementRequest]: the
/// site its work is encoded on and each kernel's stage there.
final class ComputeNodePlacement {
  const ComputeNodePlacement._(this.site, this._stages);

  /// Where the kernels loaded.
  final ComputeSite site;

  final Map<String, ShaderHandle> _stages;

  /// The device the work is encoded on.
  GraphicsDevice get device => site.device;

  /// The stage of the kernel called [kernel]. Throws an [ArgumentError] for
  /// a name the request did not have.
  ShaderHandle stage(String kernel) =>
      _stages[kernel] ??
      (throw ArgumentError.value(
        kernel,
        'kernel',
        'is not one of the placed kernels (${_stages.keys.join(', ')})',
      ));

  @override
  String toString() => 'ComputeNodePlacement($site)';
}

/// Places [request] for the node called [node] on frames drawn on
/// [device], through the hardware layer: the placement, or null when
/// nothing takes the kernels. Not exported; the renderer's placer calls it.
Future<ComputeNodePlacement?> placeComputeRequest(
  String node,
  ComputePlacementRequest request,
  GraphicsDevice device,
) async {
  try {
    final placed = await FrameCompute.of(device).place(
      node,
      (GraphicsDevice on) => _loadKernels(on, node, request.kernels),
      needs: kernelNeeds(request.kernels),
    );
    return ComputeNodePlacement._(placed.site, placed.loaded);
  } on ComputePlacementException {
    return null;
  }
}

/// A `ComputeWorkload` in the frame: placed by the hardware layer's
/// workload rule (`FrameCompute.placeHosted`), its buffers made where it
/// landed, and its work recorded there once a frame — since 1.0.0-rc.1.
///
/// **Where is decided by the hardware layer, never here and never by the
/// workload.** [prepare] hands the workload's kernels to `FrameCompute`,
/// which loads them on the GPUs a frame has, in its order, and answers the
/// first that took them, or none when the workload's own host code is to
/// step it. The workload is told the outcome (`ComputeWorkload.placed`)
/// and nothing else.
///
/// **What it draws reaches the drawing device.** A buffer the workload
/// declares drawn is made with `BufferUsage.vertex` on the drawing device
/// and bound as vertices there as it is; from a sidecar or the CPU
/// executor it is copied across through the host after each frame's work,
/// the way a `SharedBuffer` without a shared allocation is, so what is
/// drawn trails the step by the copy.
///
/// **On the host it is in the frame and does nothing**: the workload's own
/// code steps it, and the frame keeps the step only so that a later
/// [prepare] can move it onto a device without the graph changing shape.
final class WorkloadStep extends ComputeStep {
  /// The step that runs [workload].
  WorkloadStep(this.workload);

  /// What it runs.
  final ComputeWorkload workload;

  @override
  String get name => workload.name;

  @override
  late final List<ComputeKernel> kernels = ComputeKernel.parseAll(
    workload.kernelSource,
  );

  @override
  List<ResourceId> get writes => const <ResourceId>[
    FrameResourceIds.computedVertices,
  ];

  /// Whether the last [prepare] left it to the workload's own host code.
  bool get isOnHost => _onHost;
  bool _onHost = false;

  /// Where the last [prepare] put it, as the workload was told; null before.
  WorkloadBinding? get binding => _binding;
  WorkloadBinding? _binding;

  @override
  bool get isSupported => _onHost || super.isSupported;

  _WorkloadResources? _resources;

  /// What the workload requires, as the step's own requirements.
  @override
  Set<ComputeRequirement> get requirements => workload.requirements;

  /// Each device's kernels, by the source they were read from, kept by the
  /// engine instance drawing on [frame] (`FrameCompute.cached`), so a
  /// hundred steps of one workload load them once and nothing outlives the
  /// instance. A load that fails is forgotten there, and asked afresh.
  Future<Map<String, ShaderHandle>> _load(
    FrameCompute frame,
    GraphicsDevice device,
  ) => frame.cached(
    device,
    _CachedKey(_kernelsKey, workload.kernelSource),
    () => _loadKernels(device, name, kernels),
  );

  /// The pipeline of [stage] on [device], kept as [_load] keeps kernels and
  /// given back to the device when the instance goes.
  Future<ComputePipelineHandle> _pipeline(
    FrameCompute frame,
    GraphicsDevice device,
    ShaderHandle stage,
  ) => frame.cached(
    device,
    _CachedKey(_pipelineKey, stage),
    () => device.createComputePipelineAsync(stage),
    release: (ComputePipelineHandle p) => p.dispose(),
  );

  static const Object _kernelsKey = 'workload kernels';
  static const Object _pipelineKey = 'workload pipeline';

  /// Places the workload for frames drawn on [device] by the hardware
  /// layer's workload rule, makes its buffers there and tells it where it
  /// landed. Answers the refusal when nothing fits — no executor and no
  /// host code — and null when it is placed or left to its host code.
  @override
  Future<ComputePlacementException?> prepare(ComputePrepareContext context) =>
      _waiting(_prepareWorkload(context.device));

  Future<ComputePlacementException?> _prepareWorkload(
    GraphicsDevice device,
  ) async {
    _release();
    final frame = FrameCompute.of(device);
    final HostedWork<Map<String, ShaderHandle>> placed;
    try {
      placed = await frame.placeHosted(
        name,
        (GraphicsDevice on) => _load(frame, on),
        hasHost: workload.hasHost,
        needs: kernelNeeds(kernels, requirements),
      );
    } on ComputePlacementException catch (refused) {
      _onHost = false;
      _place(null, const <String, ShaderHandle>{}, refused);
      return refused;
    }
    final site = placed.site;
    final stages = placed.loaded;
    if (site == null || stages == null) {
      _onHost = true;
      _place(null, const <String, ShaderHandle>{}, null);
      workload.placed(_binding = WorkloadBinding.host());
      return null;
    }
    final pipelines = <String, ComputePipelineHandle>{
      for (final MapEntry(key: kernel, value: stage) in stages.entries)
        kernel: await _pipeline(frame, site.device, stage),
    };
    final resources = _resources = _WorkloadResources.make(
      workload,
      site,
      pipelines: pipelines,
      stages: stages,
    );
    _onHost = false;
    _place(site, stages, null);
    workload.placed(
      _binding = WorkloadBinding.at(site, drawn: resources.drawnVertices),
    );
    return null;
  }

  /// Records the workload's frame where it was placed, then hands what it
  /// draws to the drawing device and starts its reads back. What the frames
  /// before asked to read is handed over first
  /// ([_WorkloadResources.settle]), so the workload records knowing what it
  /// last read.
  @override
  void record(ComputeContext context) {
    final resources = _resources;
    if (resources == null) return;
    resources.settle();
    final recorder = _Recorder(resources);
    workload.record(recorder);
    recorder.flush(context.beginPass(label: name));
    resources.afterFrame(recorder.reads);
  }

  @override
  void execute(RenderFrame frame) {
    if (_onHost) return;
    super.execute(frame);
  }

  /// Lets go of its buffers and tells the workload: what a renderer calls
  /// once no frame in flight can still be using them, when the registration
  /// that added the workload is cancelled. Since 1.0.0-rc.1, `release`.
  @override
  void dispose() {
    _release();
    _binding = null;
    workload.released();
  }

  void _release() {
    _resources?.dispose();
    _resources = null;
  }
}

/// A workload's buffers where it was placed, the drawing device's copies of
/// the drawn ones where those are two devices, and the reads in flight.
final class _WorkloadResources {
  _WorkloadResources._(
    this.site,
    this.drawing,
    this.buffers,
    this.copies,
    this.pipelines,
    this.stages,
    this.kernels,
  );

  static _WorkloadResources make(
    ComputeWorkload workload,
    ComputeSite site, {
    required Map<String, ComputePipelineHandle> pipelines,
    required Map<String, ShaderHandle> stages,
  }) {
    final device = site.device;
    final drawing = site.frameDevice;
    final here = site.isOnFrameDevice;
    final buffers = <String, StorageBuffer>{};
    final copies = <String, StorageBuffer>{};
    for (final b in workload.buffers) {
      final drawnHere = b.drawn && here;
      final read = b.readable || (b.drawn && !here);
      final usage = drawnHere
          ? (read
                ? BufferUsage.standardStorage |
                      BufferUsage.vertex |
                      BufferUsage.hostReadable
                : BufferUsage.standardStorage | BufferUsage.vertex)
          : (read
                ? BufferUsage.standardStorage | BufferUsage.hostReadable
                : BufferUsage.standardStorage);
      buffers[b.name] = device.createBuffer(
        BufferDescriptor(
          lengthInBytes: b.lengthInBytes,
          usage: usage,
          label: '${workload.name} ${b.name}',
        ),
      );
      if (b.drawn && !here) {
        copies[b.name] = drawing.createBuffer(
          BufferDescriptor(
            lengthInBytes: b.lengthInBytes,
            usage: BufferUsage.vertex | BufferUsage.copyDestination,
            label: '${workload.name} ${b.name}, drawn',
          ),
        );
      }
    }
    final kernels = <String, ComputeKernel>{
      for (final k in ComputeKernel.parseAll(workload.kernelSource)) k.name: k,
    };
    return _WorkloadResources._(
      site,
      drawing,
      buffers,
      copies,
      pipelines,
      stages,
      kernels,
    );
  }

  final ComputeSite site;
  final GraphicsDevice drawing;
  final Map<String, StorageBuffer> buffers;

  /// The drawing device's copy of each drawn buffer made elsewhere.
  final Map<String, StorageBuffer> copies;
  final Map<String, ComputePipelineHandle> pipelines;
  final Map<String, ShaderHandle> stages;
  final Map<String, ComputeKernel> kernels;

  /// The buffers a read of is in flight: one at a time each.
  final Set<String> _reading = <String>{};

  /// The reads started and not handed over yet, by what they read: a
  /// buffer's name, or a drawn copy's key.
  final Map<String, _InFlight> _inFlight = <String, _InFlight>{};
  bool _disposed = false;

  /// Each drawn buffer as the drawing device binds it.
  Map<String, GeometryBuffer> get drawnVertices => <String, GeometryBuffer>{
    for (final MapEntry(key: name, value: buffer) in buffers.entries)
      name: ?(copies[name] ?? buffer).asVertices,
  };

  StorageBuffer buffer(String name) =>
      buffers[name] ??
      (throw ArgumentError.value(
        name,
        'buffer',
        'is not one of the workload\'s buffers (${buffers.keys.join(', ')})',
      ));

  /// Starts the reads the frame asked for, and the copies of what is drawn
  /// across to the drawing device.
  void afterFrame(List<_Read> reads) {
    final device = site.device;
    for (final read in reads) {
      final source = buffer(read.buffer);
      _start(
        read.buffer,
        _read(device, source, read.offset, read.size),
        (SynchronousBufferReadback d) => d.readBufferSync(
          source,
          offsetInBytes: read.offset,
          sizeInBytes: read.size,
        ),
        read.done,
      );
    }
    for (final MapEntry(key: name, value: copy) in copies.entries) {
      final key = '\u0000copy $name';
      if (!_reading.add(key)) continue;
      final source = buffers[name]!;
      _start(
        key,
        device.readBuffer(source),
        (SynchronousBufferReadback d) => d.readBufferSync(source),
        (ByteData bytes) => drawing.writeBuffer(copy, 0, bytes),
      );
    }
  }

  /// Keeps the read of [key] in flight until [reading] lands or [settle]
  /// reads it [again], whichever is first, and hands its bytes to [land]
  /// once.
  void _start(
    String key,
    Future<ByteData> reading,
    ByteData Function(SynchronousBufferReadback device) again,
    void Function(ByteData bytes) land,
  ) {
    final read = _inFlight[key] = _InFlight(again, land);
    unawaited(reading.then((ByteData bytes) => _land(key, read, bytes)));
  }

  void _land(String key, _InFlight read, ByteData bytes) {
    if (read.landed) return;
    read.landed = true;
    if (identical(_inFlight[key], read)) _inFlight.remove(key);
    _reading.remove(key);
    if (!_disposed) read.land(bytes);
  }

  /// Hands over every read an earlier frame asked for, before this frame
  /// records: one still in flight is read again in this turn where the
  /// device reads synchronously, and what it reads is what the buffer held
  /// when the read was asked for, since nothing has run on it since. So a
  /// workload's read is a frame behind at most, however soon one frame
  /// follows another, as the workloads promise; frames paced by a display
  /// find their reads landed and wait for nothing. Where the device has no
  /// synchronous read (WebGPU), a read lands when the GPU is done.
  void settle() {
    final device = site.device;
    if (_inFlight.isEmpty || device is! SynchronousBufferReadback) return;
    for (final MapEntry(:key, :value) in _inFlight.entries.toList()) {
      _land(key, value, value.again(device));
    }
  }

  /// Whether a read of [name] may start now; marks it started.
  bool startRead(String name) => _reading.add(name);

  /// [size] bytes of [buffer] from [offset] (to its end when [size] is
  /// null): only that range copied back where the device maps a range, the
  /// whole buffer cut down otherwise.
  static Future<ByteData> _read(
    GraphicsDevice device,
    StorageBuffer buffer,
    int offset,
    int? size,
  ) async {
    final n = size ?? buffer.lengthInBytes - offset;
    if (offset == 0 && n == buffer.lengthInBytes) {
      return device.readBuffer(buffer);
    }
    if (device.features.has(DeviceFeature.mappedBuffers)) {
      final mapped = await device.mapBuffer(
        buffer,
        MapMode.read,
        offsetInBytes: offset,
        sizeInBytes: n,
      );
      try {
        final bytes = mapped.bytes;
        return ByteData.sublistView(
          Uint8List.fromList(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          ),
        );
      } finally {
        mapped.unmap();
      }
    }
    final all = await device.readBuffer(buffer);
    return ByteData.sublistView(all, offset, offset + n);
  }

  void dispose() {
    _disposed = true;
    for (final b in buffers.values) {
      b.dispose();
    }
    for (final b in copies.values) {
      b.dispose();
    }
  }
}

/// A read started and not handed over yet: how to read it again in the
/// calling turn, and who is told.
final class _InFlight {
  _InFlight(this.again, this.land);
  final ByteData Function(SynchronousBufferReadback device) again;
  final void Function(ByteData bytes) land;

  /// Whether its bytes were handed over, by whichever read came first.
  bool landed = false;
}

/// A read a frame asked for: which buffer, which range, and who is told.
final class _Read {
  const _Read({
    required this.buffer,
    required this.offset,
    required this.size,
    required this.done,
  });

  final String buffer;
  final int offset;
  final int? size;
  final void Function(ByteData bytes) done;
}

/// A write a frame recorded: [bytes] into [target] at [offset].
final class _Write {
  const _Write(this.target, this.offset, this.bytes);

  final StorageBuffer target;
  final int offset;
  final ByteData bytes;
}

/// A dispatch a frame recorded: [kernel] over `x × y × z` workgroups.
final class _Dispatch {
  const _Dispatch(this.kernel, this.x, this.y, this.z);

  final String kernel;
  final int x;
  final int y;
  final int z;
}

/// What a step keeps in `FrameCompute.cached`: one kind of thing, for one
/// source. A map key, so compared by value.
final class _CachedKey {
  const _CachedKey(this.kind, this.of);

  final Object kind;
  final Object of;

  @override
  bool operator ==(Object other) =>
      other is _CachedKey && other.kind == kind && other.of == of;

  @override
  int get hashCode => Object.hash(kind, of);
}

/// The recorder a frame hands a workload: its names bound to the buffers
/// and pipelines of the device it runs on.
///
/// **Queue semantics on every executor**: the frame's writes are held and
/// made before its first dispatch is encoded, whatever order the workload
/// recorded them in, as a GPU queue takes a write ahead of the pass it was
/// recorded beside. A device that runs a dispatch as it is encoded (the
/// CPU) then sees what a GPU sees.
final class _Recorder extends WorkloadRecorder {
  _Recorder(this._resources);

  final _WorkloadResources _resources;

  /// The writes recorded this frame, made before any dispatch.
  final List<_Write> _writes = <_Write>[];

  /// The dispatches recorded this frame, in order.
  final List<_Dispatch> _dispatches = <_Dispatch>[];

  /// The reads asked for this frame, started once its work is submitted.
  final List<_Read> reads = <_Read>[];

  @override
  void write(String buffer, ByteData bytes, {int offsetInBytes = 0}) {
    final target = _resources.buffer(buffer);
    if (offsetInBytes < 0 ||
        offsetInBytes + bytes.lengthInBytes > target.lengthInBytes) {
      throw RangeError(
        'write: ${bytes.lengthInBytes} bytes at $offsetInBytes do not fit in '
        '"$buffer", ${target.lengthInBytes} bytes long',
      );
    }
    // Copied: the workload may reuse its bytes before the frame flushes.
    _writes.add(
      _Write(
        target,
        offsetInBytes,
        ByteData.sublistView(
          Uint8List.fromList(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          ),
        ),
      ),
    );
  }

  @override
  void dispatch(String kernel, int x, [int y = 1, int z = 1]) {
    if (!_resources.pipelines.containsKey(kernel)) {
      throw ArgumentError.value(
        kernel,
        'kernel',
        'is not one of the workload\'s kernels '
            '(${_resources.pipelines.keys.join(', ')})',
      );
    }
    _dispatches.add(_Dispatch(kernel, x, y, z));
  }

  @override
  bool readback(String buffer, void Function(ByteData bytes) done) =>
      readbackRange(buffer, 0, null, done);

  @override
  bool readbackRange(
    String buffer,
    int offsetInBytes,
    int? sizeInBytes,
    void Function(ByteData bytes) done,
  ) {
    final target = _resources.buffer(buffer);
    final size = sizeInBytes ?? target.lengthInBytes - offsetInBytes;
    if (offsetInBytes < 0 ||
        size < 0 ||
        offsetInBytes + size > target.lengthInBytes) {
      throw RangeError(
        'readbackRange: $size bytes at $offsetInBytes leave "$buffer", '
        '${target.lengthInBytes} bytes long',
      );
    }
    if (!_resources.startRead(buffer)) return false;
    reads.add(
      _Read(
        buffer: buffer,
        offset: offsetInBytes,
        size: sizeInBytes,
        done: done,
      ),
    );
    return true;
  }

  /// Makes the frame's writes, then encodes its dispatches on [encoder] and
  /// submits it.
  void flush(ComputeEncoder encoder) {
    final device = _resources.site.device;
    for (final _Write(:target, :offset, :bytes) in _writes) {
      device.writeBuffer(target, offset, bytes);
    }
    for (final _Dispatch(:kernel, :x, :y, :z) in _dispatches) {
      final stage = _resources.stages[kernel]!;
      encoder.bindPipeline(_resources.pipelines[kernel]!);
      for (final b in _resources.kernels[kernel]!.bindings) {
        if (b.kind != KernelBindingKind.buffer) continue;
        encoder.bindStorageBuffer(stage, b.name, _resources.buffer(b.name));
      }
      encoder.dispatch(x, y, z);
    }
    encoder.submit();
  }
}
