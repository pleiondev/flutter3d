/// Every live particle as a copy of one mesh, drawn in a single instanced call.
///
/// ## A second contributor, not a second mode of the first
///
/// [ParticleContributor] and this one share a pool, a pass and a blend, and
/// almost nothing else. A billboard is built on the CPU and sent as four
/// vertices; a mesh is uploaded once and sent as eight floats of placement.
/// The buffers differ, the layout differs, the shaders differ, and the only
/// code they could share is the fog block and the pass state — which is a
/// constant either way.
///
/// So they sit beside each other. The quad path's goldens were recorded against
/// its own arithmetic, and folding both into one class would have put those
/// pictures at the mercy of a branch taken for the other one.
///
/// ## What the layout says, and why the order matters twice
///
/// Slot 0 is the mesh, stepping per vertex, and it names only `position` and
/// `normal` — the two attributes the stage reads — at their offsets inside the
/// engine's standard vertex. Those offsets are derived from [VertexLayout] and
/// not written down here, so a mesh vertex stays described in one place.
///
/// Slot 1 is the placements, stepping per instance.
///
/// The order of the two matters more than it looks. On Impeller and WebGL an
/// attribute is matched by *name*, so the order is presentation. On the
/// software backend the attributes are assembled in layout order and handed to
/// the stage as one list read by position — see `ParticleMeshVertexShader`,
/// which is written against exactly this order and says so.
library;

import 'dart:developer' as developer;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'particle_system.dart';
import 'pool_overflow.dart';
import 'retired_pipelines.dart';

/// Draws every live particle of [particles] as a copy of [mesh], in one
/// instanced call inside the scene pass: depth-tested, never depth-written,
/// unculled, and blended by [blend]. The library comment says why this is
/// a contributor of its own.
final class MeshParticleContributor extends PassContributor {
  /// A contributor drawing [particles] as copies of [mesh], adding light
  /// unless [blend] is [darkening].
  MeshParticleContributor(
    this.particles, {
    required this.mesh,
    this.blend = BlendState.additive,
  }) : _state = PassState(
         primitiveType: PrimitiveType.triangle,
         polygonMode: PolygonMode.fill,
         cullMode: CullMode.none,
         blend: blend,
         depthWrite: false,
         depthCompare: CompareFunction.less,
       );

  /// Each particle takes its colour out of what is behind it: the
  /// background times one minus the particle's colour. Dark smoke, soot, a
  /// shadow on the water: what additive particles cannot draw, since adding
  /// can only brighten.
  ///
  /// **A particle's colour is how much it darkens**, per channel, and its
  /// alpha scales that, as it scales the light an additive one adds. White
  /// at full alpha blacks out what is behind it; a grey of 0.6 takes sixty
  /// per cent away. Fog fades it to nothing with distance, as it fades an
  /// additive one.
  ///
  /// **Multiplication is commutative**, as addition is, so a batch of these
  /// composites correctly in any order and the pool is still one unsorted
  /// draw. "Over" blending would need the particles sorted every frame; the
  /// six-way stage of `ParticleContributor` pays that for lit smoke.
  static const BlendState darkening = BlendState(
    sourceColorFactor: BlendFactor.zero,
    destinationColorFactor: BlendFactor.oneMinusSourceColor,
    sourceAlphaFactor: BlendFactor.zero,
    destinationAlphaFactor: BlendFactor.one,
  );

  /// The pool drawn: one instance per live particle, placed, coloured and
  /// sized from it each frame.
  final ParticleSystem particles;

  /// The shape every particle is a copy of, already on the device.
  ///
  /// One mesh for the whole system rather than one per effect. Two shapes are
  /// two instanced draws and therefore two contributors, which is cheap to
  /// arrange and honest about the cost.
  final DrawableGeometry mesh;

  /// How a particle meets what is behind it: [BlendState.additive], which
  /// adds light (fire, sparks, a glow), or [darkening], which takes it away.
  /// The fragment stage is the same for both: it hands back the particle's
  /// colour times its alpha, shaded by facing and faded by fog, and the
  /// blend decides whether that is light added or light removed.
  ///
  /// Unculled, depth-tested but never written either way, the same request
  /// the billboard path makes and for the same reasons: a particle mesh
  /// tumbles and is seen from every side, and the fragment stage shades by
  /// facing rather than by winding, so a back face is dim rather than
  /// absent.
  final BlendState blend;

  final PassState _state;

  static const String _infoBlock = 'ParticleMeshInfo';

  /// The mesh's own attributes, at their offsets inside a standard vertex.
  ///
  /// Derived rather than written out: `VertexLayout.standard` is where a mesh
  /// vertex is described, and a second copy of a stride would be a second thing
  /// to keep right.
  static final BufferLayout _meshSlot = BufferLayout(
    strideInBytes: VertexLayout.standard.strideInBytes,
    attributes: <InputAttribute>[
      InputAttribute(
        name: 'position',
        format: VertexFormat.float32x3,
        offsetInBytes: VertexLayout.standard.floatOffsetOf('position') * 4,
      ),
      InputAttribute(
        name: 'normal',
        format: VertexFormat.float32x3,
        offsetInBytes: VertexLayout.standard.floatOffsetOf('normal') * 4,
      ),
    ],
  );

  /// One placement per particle: where, what colour, how big.
  static const BufferLayout _instanceSlot = BufferLayout(
    strideInBytes: ParticleSystem.floatsPerInstance * 4,
    stepMode: VertexStepMode.instance,
    attributes: <InputAttribute>[
      InputAttribute(name: 'i_position', format: VertexFormat.float32x3),
      InputAttribute(
        name: 'i_color',
        format: VertexFormat.float32x4,
        offsetInBytes: 12,
      ),
      InputAttribute(
        name: 'i_scale',
        format: VertexFormat.float32,
        offsetInBytes: 28,
      ),
    ],
  );

  static final VertexLayoutDescriptor _layout = VertexLayoutDescriptor(
    <BufferLayout>[_meshSlot, _instanceSlot],
  );

  @override
  bool get isActive => particles.aliveCount > 0;

  /// Every live particle's copy of [mesh]: the mesh's bounds scaled by the
  /// particle's size and put at its position, as the vertex stage places it
  /// (`i_position + position * i_scale`).
  @override
  vm.Aabb3 boundsFor(ContributorBoundsContext context) =>
      particles.boundsOf(mesh.bounds);

  /// The live particle nearest along the ray among those whose copy of
  /// [mesh] it passes through — since 1.0.0-rc.3: `ContributorHit.part` is
  /// the `Particle` itself and `ContributorHit.element` its index in
  /// [ParticleSystem.aliveAt] on this frame.
  ///
  /// **A copy is hit inside its box**: the mesh's bounds scaled by the
  /// particle's size and put at its position, as [boundsFor] places it — the
  /// shape of a spark or a shard, not its every triangle. The distance is
  /// to where the ray enters the box, nought from inside it. Not cut by the
  /// section cut, which the particle stages do not read; hidden by a mesh in
  /// front, as the depth test hides it on screen.
  @override
  ContributorHit? hitTest(ContributorHitContext context) {
    final o = context.ray.origin;
    final d = context.ray.direction;
    final low = mesh.bounds.min;
    final high = mesh.bounds.max;
    var best = double.infinity;
    var found = -1;
    for (var i = 0; i < particles.aliveCount; i++) {
      final particle = particles.aliveAt(i);
      final s = particle.size;
      if (s == 0.0) continue;
      final p = particle.position;
      // The slabs of the copy's box, axis by axis; a negative size mirrors
      // the box, which is the same box.
      var enter = 0.0;
      var leave = best;
      for (var axis = 0; axis < 3; axis++) {
        final a = p[axis] + low[axis] * s;
        final b = p[axis] + high[axis] * s;
        final lo = math.min(a, b);
        final hi = math.max(a, b);
        final dir = d[axis];
        final from = o[axis];
        if (dir == 0.0) {
          if (from < lo || from > hi) leave = -1.0;
          continue;
        }
        final t0 = (lo - from) / dir;
        final t1 = (hi - from) / dir;
        enter = math.max(enter, math.min(t0, t1));
        leave = math.min(leave, math.max(t0, t1));
      }
      if (enter > leave || enter >= best) continue;
      best = enter;
      found = i;
    }
    if (found < 0) return null;
    return ContributorHit(
      this,
      element: found,
      part: particles.aliveAt(found),
      distance: best,
      point: d * best + o,
      clippable: false,
    );
  }

  /// [ParticleSystem.dropped] as the last frame reported it.
  int _reportedDropped = 0;

  /// Reports a full pool as `ParticleContributor.overflowResource`, as the
  /// sprite contributor does — since 1.0.0-rc.3.
  @override
  void encode(ContributorFrame frame) {
    _retired.sweep(frame.frameIndex);
    _reportedDropped = reportPoolOverflow(
      frame,
      particles,
      reported: _reportedDropped,
    );
    final view = frame.view;
    final viewProjection = frame.viewProjection;
    if (view == null || viewProjection == null) return;
    developer.Timeline.startSync('MeshParticleContributor.encode');

    final instances = _instances ??= Float32List(
      particles.capacity * ParticleSystem.floatsPerInstance,
    );
    final written = particles.writeInstances(instances);
    if (written == 0) {
      developer.Timeline.finishSync();
      return;
    }

    final vertexShader = _shader(frame, 'ParticleMeshVertex');
    final fragmentShader = _shader(frame, 'ParticleMesh');
    if (vertexShader == null || fragmentShader == null) {
      developer.Timeline.finishSync();
      return;
    }

    final encoder = frame.encoder;

    // Whatever drew last left its own pipeline and buffers bound, and this one
    // has two vertex buffers where everything else in the engine has one.
    encoder.clearBindings();
    encoder.bindPipeline(
      _pipeline ??= frame.device.createPipeline(
        vertexShader,
        fragmentShader,
        layout: _layout,
      ),
    );
    encoder.setState(_state);

    encoder.bindVertexBuffer(mesh.vertices, mesh.vertexCount);
    encoder.bindVertexData(
      ByteData.sublistView(
        instances,
        0,
        written * ParticleSystem.floatsPerInstance,
      ),
      written,
      slot: 1,
    );
    encoder.bindIndexBuffer(mesh.indices, mesh.indexType, mesh.indexCount);

    encoder.bindUniformBlock(vertexShader, _infoBlock, <String, Float32List>{
      'view_projection': viewProjection.storage,
    });

    view.camera.readViewOrigin(_eye);
    _eyeData[0] = _eye.x;
    _eyeData[1] = _eye.y;
    _eyeData[2] = _eye.z;
    // The air as thick as it is at the camera, and how fast it thins
    // upwards: the stage integrates a height fog along the ray as the lit
    // stages' `ApplyFog` does — `P5`; or a linear fog's range.
    frame.settings.fog.writeFogInfo(
      fog: _fog,
      eye: _eyeData,
      projection: _projectionData,
      eyeY: _eye.y,
    );
    // The view axis and the lens, so the stage measures the fog from the
    // eye's plane through an orthographic camera rather than in rings round a
    // point the picture does not depend on — `P7`.
    view.camera.readForward(_eye);
    _forwardData
      ..[0] = _eye.x
      ..[1] = _eye.y
      ..[2] = _eye.z;
    _projectionData[0] = isOrthographic(viewProjection) ? 1.0 : 0.0;
    encoder.bindUniformBlock(fragmentShader, 'FogInfo', <String, Float32List>{
      'fog': _fog,
      'eye': _eyeData,
      'forward': _forwardData,
      'projection': _projectionData,
    });

    encoder.draw(instanceCount: written);
    frame
      ..noteDraw()
      ..invalidatePipeline();
    developer.Timeline.finishSync();
  }

  /// Looks a stage up, and complains once if it is missing.
  ///
  /// Once rather than every frame: sixty identical lines a second is how a real
  /// message gets scrolled away, and silence is how the billboard path's
  /// misspelled stage name survived being written.
  ShaderHandle? _shader(ContributorFrame frame, String name) {
    final shader = frame.device.shaders[name];
    if (shader == null && _missing.add(name)) {
      assert(() {
        developer.log(
          'MeshParticleContributor: the shader bundle has no "$name"; '
          'no mesh particles will be drawn.',
          name: 'flutter3d_particles',
        );
        return true;
      }());
    }
    return shader;
  }

  final Set<String> _missing = <String>{};
  final Float32List _fog = Float32List(4);
  final Float32List _eyeData = Float32List(4);
  final Float32List _forwardData = Float32List(4);
  final Float32List _projectionData = Float32List(4);
  final vm.Vector3 _eye = vm.Vector3.zero();
  PipelineHandle? _pipeline;
  Float32List? _instances;

  final RetiredPipelines _retired = RetiredPipelines();

  /// Drops the pipeline, which the next frame links again from the reloaded
  /// stages, and gives it back once the frames in flight are done with it.
  @override
  void relinkShaders() {
    _retired.retire(<PipelineHandle?>[_pipeline]);
    _pipeline = null;
  }

  /// Drops the pipeline as [relinkShaders] does, and gives it back to
  /// nobody: the device lost it.
  @override
  void forgetDeviceObjects() {
    _retired.forget();
    _pipeline = null;
  }
}
