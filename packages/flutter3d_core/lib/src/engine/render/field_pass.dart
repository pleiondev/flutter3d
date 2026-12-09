/// A field that evolves by full-screen passes — `H5`.
///
/// **Compute without compute.** Two render targets of one spec, one holding
/// the field as it is and one to write the next step into; [step] draws a
/// kernel over the whole of it, reading the current texel and writing the
/// next, and then the two swap. A kernel is an ordinary fragment stage through
/// `FullscreenVertex`, so it runs wherever the engine runs: a probe update, a
/// simulation grid, a blur that has to happen many times. And a vertex stage
/// can read the field straight back by sampling it, which is how a height
/// field or a particle state reaches geometry without a readback.
///
/// Where `GraphicsDevice.supportsCompute` is true a compute pass does the same
/// thing with less ceremony; this is the path every backend has.
library;

import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// Two targets, a current one, and the kernels that step between them.
final class FieldPass {
  /// Two targets of [spec] created on [device], the first current, linking
  /// at most [maxPipelines] kernels at once.
  FieldPass(this.device, this.spec, {this.maxPipelines = defaultMaxPipelines})
    : assert(maxPipelines > 0, 'a step needs one pipeline to draw with'),
      _current = device.createTexture(spec),
      _next = device.createTexture(spec);

  /// What [maxPipelines] is unless a caller says: more kernels than a field
  /// steps through in practice, so the ordinary use never relinks.
  static const int defaultMaxPipelines = 16;

  /// The device the targets live on and the kernels run on.
  final GraphicsDevice device;

  /// Both targets' size, format and storage. A field worth stepping is
  /// usually `r16g16b16a16Float` or `r32g32b32a32Float`.
  final RenderTargetDescriptor spec;

  /// How many kernels keep a linked pipeline between steps.
  ///
  /// **A ceiling, because a kernel is a key a caller can keep making.** A
  /// tool that recompiles its kernel on every edit hands this a new
  /// [ShaderHandle] each time, and a map keyed by handle would keep every
  /// pipeline it ever linked for the life of the field. Past the ceiling the
  /// kernel stepped least recently gives its pipeline back to [device]
  /// (`GraphicsDevice.releasePipeline`) and links again if it is stepped
  /// again; [evictedPipelines] counts how often that happened.
  final int maxPipelines;

  TextureHandle _current;
  TextureHandle _next;

  /// Least recently stepped first: a step moves its kernel to the end.
  final Map<ShaderHandle, PipelineHandle> _pipelines =
      <ShaderHandle, PipelineHandle>{};

  int _evicted = 0;

  /// How many kernels hold a linked pipeline now; never above [maxPipelines].
  int get pipelineCount => _pipelines.length;

  /// How many pipelines the ceiling has given back since this field was made.
  int get evictedPipelines => _evicted;

  /// How many steps have run.
  int steps = 0;

  /// The field as it stands: the target the last [step] wrote, or the first
  /// one before any step has run. Sample it, draw into it to set a start, or
  /// read it back.
  TextureHandle get current => _current;

  /// One step: [kernel] reads `field_texture` — [current], sampled nearest and
  /// clamped — and writes every texel of the other target, which becomes
  /// [current]. [bind] binds whatever else the kernel declares.
  void step(
    ShaderHandle kernel, {
    void Function(PassEncoder pass)? bind,
    String label = 'field step',
  }) {
    final vertex = device.shaders['FullscreenVertex'];
    if (vertex == null) {
      throw StateError(
        'this device has no FullscreenVertex stage, which every field kernel '
        'is drawn through',
      );
    }
    final pass = device.beginRenderPass(
      RenderPassDescriptor(
        colors: <ColorTarget>[
          ColorTarget(texture: _next, loadAction: LoadAction.dontCare),
        ],
        label: label,
      ),
    );
    pass
      ..setPrimitiveType(PrimitiveType.triangle)
      ..setCullMode(CullMode.none)
      ..setBlend(null)
      ..bindPipeline(_pipelineFor(vertex, kernel))
      ..bindTexture(
        kernel,
        'field_texture',
        _current,
        sampler: SamplerDescriptor.nearestClamp,
      );
    bind?.call(pass);
    pass
      ..bindVertexData(ByteData.sublistView(_triangle()), 3)
      ..bindIndexData(
        ByteData.sublistView(Uint16List.fromList(const <int>[0, 1, 2])),
        IndexType.int16,
        3,
      )
      ..draw()
      ..submit();
    final written = _next;
    _next = _current;
    _current = written;
    steps++;
  }

  /// A triangle covering the target, with texture coordinates that put a
  /// texel of [current] under the same texel of the target on every backend
  /// — the pairing `Renderer`'s own full-screen passes use, for the reason
  /// given there: on a backend whose row zero is the bottom, clip `y = +1` is
  /// the last row, and an unflipped pairing turns the field over every step.
  Float32List _triangle() {
    final flip = device.framebufferOrigin == FramebufferOrigin.bottomLeft;
    final top = flip ? 2.0 : -1.0;
    final bottom = flip ? 0.0 : 1.0;
    return Float32List.fromList(<double>[
      -1.0, -1.0, 0.0, bottom, //
      3.0, -1.0, 2.0, bottom, //
      -1.0, 3.0, 0.0, top, //
    ]);
  }

  /// [kernel]'s pipeline, linked on its first step and moved to the newest
  /// end of the map on every one; the oldest goes back to the device when a
  /// new kernel would put the map past [maxPipelines].
  ///
  /// Released at once rather than after a frame: every [step] submits its
  /// pass before it returns, so no encoded pass still names the pipeline
  /// being let go.
  PipelineHandle _pipelineFor(ShaderHandle vertex, ShaderHandle kernel) {
    final held = _pipelines.remove(kernel);
    if (held != null) return _pipelines[kernel] = held;
    while (_pipelines.length >= maxPipelines) {
      final oldest = _pipelines.keys.first;
      device.releasePipeline(_pipelines.remove(oldest)!);
      _evicted++;
    }
    return _pipelines[kernel] = device.createPipelineFrom(
      PipelineDescriptor(vertex: vertex, fragment: kernel),
    );
  }

  /// Releases both targets and every pipeline the kernels linked.
  void dispose() {
    _pipelines.values.forEach(device.releasePipeline);
    _pipelines.clear();
    device
      ..releaseTexture(_current)
      ..releaseTexture(_next);
  }
}
