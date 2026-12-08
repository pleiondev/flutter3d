// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Drawing a [PointCloudNode]: squares turned to the eye, built on the host
/// for the points a view chose, through stages every backend already has.
///
/// **Quads, not points, on every backend.** A point primitive is one pixel
/// on WebGPU whatever size is asked, and its size is capped differently on
/// every other API; two triangles a point are the same everywhere. They are
/// built here rather than in a vertex stage for the reason `particle.vert`
/// gives — flutter_gpu has no geometry stage — and drawn through that stage
/// and `point.frag`: an opaque square of the point's colour, depth written,
/// fogged as the splats are, and written into the surface buffer as a
/// surface facing the eye, so the passes that read the buffer (eye-dome
/// lighting per pixel among them) see the cloud.
///
/// **Rebuilt only when something moved**: the camera, the node, the points
/// or the cut. A still view of a still cloud costs one draw.
///
/// **Eye-dome lighting on the host, a point at a time** ([EyeDomeLighting],
/// off by default). A scan has no normals to light, so a flat-coloured cloud
/// reads as a stain; shading each point by how far it sits behind the
/// front-most points round it on screen brings the shape out. The depths
/// are gathered on a grid of the screen while the squares are built, and
/// each point's colour is darkened before it is written, so it costs no
/// stage, no pass and no depth read on any of the four backends, and is
/// rebuilt with the squares and only then.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show WorldPosition;
// The generated uniform tables are shared by the engine and its backends,
// released together, and are nobody else's API since 1.0.
// ignore: implementation_imports
import 'package:flutter3d_shaders/internal.dart';
import 'package:vector_math/vector_math.dart';

import '../../formats/srgb.dart';
import '../scene/point_cloud_node.dart';
import '../scene/projection.dart' show isOrthographic;
import '../scene/raycaster.dart' show Raycaster;
import 'clipping.dart' show ClipUniforms;
import 'pass_contributor.dart';
import 'pick.dart' show ContributorHit;
import 'render_node.dart' show FrameContextInternals;
import 'render_settings.dart';
import 'splat_contributor.dart' show SplatLens;

/// Floats a vertex in `VertexLayout.positionColorTexcoord`: xyz, rgba, uv.
const int _floatsPerVertex = 9;

/// How [PointCloudContributor.eyeDome] shades a cloud: each point darkened by
/// how far, in powers of two of its distance, it sits behind the front-most
/// points [radius] pixels round it, as `exp(-300 × strength × response)`,
/// the response the mean of those steps over the eight around.
///
/// A point in front of everything round it, or alone, keeps its colour: the
/// shading falls on the far side of every edge, which is where a silhouette
/// and a step in a surface show. The radius is about a point's own size on
/// screen, so the neighbours compared are the next points over.
///
/// **A point is compared with the points of its own cloud**, at its centre:
/// a mesh in front of the cloud, or a second cloud, casts no shade on it,
/// and a square is one shade across. That is the price of doing it on the
/// host; `RenderSettings.eyeDome` takes the same value and shades every
/// pixel by the scene's depth instead, at the cost of a full-screen pass.
final class EyeDomeLighting {
  /// Shading of [strength] (nought draws flat) over [radius] pixels.
  const EyeDomeLighting({this.strength = 0.4, this.radius = 2.0})
    : assert(strength >= 0.0, 'a negative strength would lighten'),
      assert(radius > 0.0, 'the neighbours are at least a pixel away');

  /// How dark a step behind a neighbour makes a point.
  final double strength;

  /// How far, in pixels, a point looks for the points it is compared with.
  final double radius;

  @override
  bool operator ==(Object other) =>
      other is EyeDomeLighting &&
      other.strength == strength &&
      other.radius == radius;

  @override
  int get hashCode => Object.hash(strength, radius);
}

/// Draws one [PointCloudNode] in the scene pass — added with
/// `Renderer.renderSteps.addContributor`, as a splat cloud is.
final class PointCloudContributor extends PassContributor {
  /// Draws [node].
  PointCloudContributor(this.node);

  /// The cloud drawn.
  final PointCloudNode node;

  /// Eye-dome lighting for the cloud; null, the default, draws every point
  /// flat in its own colour.
  EyeDomeLighting? eyeDome;

  final ParticleInfoBlock _particleInfo = ParticleInfoBlock();
  final Float32List _fog = Float32List(4);
  final Float32List _eye = Float32List(4);
  final Float32List _forward = Float32List(4);
  final Float32List _projection = Float32List(4);
  final ClipUniforms _clip = ClipUniforms();

  final List<PointRun> _runs = <PointRun>[];
  Float32List _vertices = Float32List(0);
  int _points = 0;

  PipelineHandle? _pipeline;
  final _QuadIndices _indices = _QuadIndices();

  // What the last build was made for, so a still frame reuses it.
  final Matrix4 _builtFor = Matrix4.zero();
  int _builtVersion = -1;
  int _builtMatrix = -1;
  ClippingSettings? _builtClip;
  WorldPosition? _builtOrigin;
  double _builtHeight = -1.0;
  double _builtSize = -1.0;
  int _builtBudget = -1;
  double _builtWidth = -1.0;
  EyeDomeLighting? _builtEyeDome;

  // Eye-dome lighting's scratch: each drawn point's cell and log depth, and
  // the front-most log depth of every cell.
  Int32List _domeCell = Int32List(0);
  Float32List _domeDepth = Float32List(0);
  Float32List _domeGrid = Float32List(0);

  /// How many points the last frame drew.
  int get drawnPoints => _points;

  static const PassState _state = PassState(
    primitiveType: PrimitiveType.triangle,
    polygonMode: PolygonMode.fill,
    cullMode: CullMode.none,
    blend: null,
    depthWrite: true,
  );

  /// Opaque, so with the opaque half of the scene.
  @override
  int get order => 0;

  @override
  bool get isActive => node.count > 0 && node.isVisibleInHierarchy;

  @override
  Aabb3? boundsFor(ContributorBoundsContext context) {
    final own = node.ownBounds;
    if (own == null) return null;
    return Aabb3.copy(own)..transform(node.sceneMatrix);
  }

  /// The point nearest along the ray among those whose square the ray
  /// passes through, as point `element` of [node]'s positions — the answer
  /// `Raycaster.intersectPoints` gives, at the radius the point is drawn.
  ///
  /// A cloud sized in metres is asked at half its [PointCloudNode.pointSize];
  /// one sized in pixels at half that many pixels where each point lies,
  /// through [ContributorHitContext.metersPerPixel], so a point far off is
  /// as easy to hit on the screen as one near. Every point is tested, not
  /// only those the last frame's budget drew. The distance is to the
  /// point's nearest approach to the ray.
  @override
  ContributorHit? hitTest(ContributorHitContext context) {
    final caster = Raycaster();
    // Past the cut-away points to the nearest one left, where the cloud is
    // cut at all: the raycaster reads the node's `clippable`.
    caster.clipping = context.clipping;
    final ray = context.ray;
    final half = node.pointSize * 0.5;
    if (half <= 0.0) return null;
    if (node.sizing != PointSizing.pixels) {
      caster.ray.setFrom(ray.origin, ray.direction);
      final hit = caster.intersectPoints(node, radius: half);
      if (hit == null) return null;
      return ContributorHit(
        this,
        node: node,
        element: hit.instanceIndex,
        distance: hit.distance,
        point: hit.point,
        clippable: node.clippable,
      );
    }

    // Sized in pixels, a point's radius grows with its depth. The cast is
    // made at the widest radius any point of the cloud has — the one at the
    // far corner of its box — and a point it finds that is wider of the ray
    // than its own radius is stepped past, until one is not.
    final camera = context.view.camera;
    final eye = camera.readViewOrigin();
    final forward = camera.readForward();
    final box = boundsFor(
      ContributorBoundsContext(
        view: context.view,
        viewIndex: context.viewIndex,
      ),
    );
    if (box == null) return null;
    var deepest = 0.0;
    for (final x in <double>[box.min.x, box.max.x]) {
      for (final y in <double>[box.min.y, box.max.y]) {
        for (final z in <double>[box.min.z, box.max.z]) {
          deepest = math.max(
            deepest,
            (x - eye.x) * forward.x +
                (y - eye.y) * forward.y +
                (z - eye.z) * forward.z,
          );
        }
      }
    }
    final widest = half * context.metersPerPixel(deepest);
    if (widest <= 0.0) return null;
    final along = Vector3.zero();
    var from = 0.0;
    for (var step = 0; step < _kHitSteps; step++) {
      caster.ray.origin
        ..setFrom(ray.direction)
        ..scale(from)
        ..add(ray.origin);
      caster.ray.direction.setFrom(ray.direction);
      final hit = caster.intersectPoints(node, radius: widest);
      if (hit == null) return null;
      final t = from + hit.distance;
      final p = hit.point;
      final depth =
          (p.x - eye.x) * forward.x +
          (p.y - eye.y) * forward.y +
          (p.z - eye.z) * forward.z;
      along
        ..setFrom(ray.direction)
        ..scale(t)
        ..add(ray.origin);
      if (p.distanceTo(along) <= half * context.metersPerPixel(depth)) {
        return ContributorHit(
          this,
          node: node,
          element: hit.instanceIndex,
          distance: t,
          point: p,
          clippable: node.clippable,
        );
      }
      from = t + 1e-6 * (1.0 + t);
    }
    return null;
  }

  /// How many points one pick in pixels steps past before it gives up — a
  /// cloud whose far corner is many times further than the point under the
  /// cursor can put that many in the widest cast's way.
  static const int _kHitSteps = 64;

  @override
  void relinkShaders() => _pipeline = null;

  @override
  void encode(ContributorFrame frame) {
    final viewProjection = frame.viewProjection;
    final view = frame.view;
    if (viewProjection == null || view == null) return;
    final vertexShader = frame.device.shaders['ParticleVertex'];
    // The point stage, which writes the surface buffer as well; the
    // splat's, the same colour without it, on a device built before it.
    final fragmentShader =
        frame.device.shaders['Point'] ?? frame.device.shaders['Splat'];
    if (vertexShader == null || fragmentShader == null) return;

    final camera = view.camera;
    final m = camera.sceneMatrix.storage;
    final right = Vector3(m[0], m[1], m[2])..normalize();
    final up = Vector3(m[4], m[5], m[6])..normalize();
    final forward = Vector3(-m[8], -m[9], -m[10])..normalize();
    final eye = camera.readViewOrigin();
    final height = frame.height * view.viewportFraction.height;
    final width = frame.width * view.viewportFraction.width;

    _build(
      frame.settings,
      viewProjection,
      camera.sceneMatrix,
      frame.origin,
      width,
      height,
      right,
      up,
      forward,
      eye,
    );
    if (_points == 0) return;

    final device = frame.device;
    frame.encoder
      ..clearBindings()
      ..bindPipeline(
        _pipeline ??= device.createPipelineFrom(
          PipelineDescriptor(vertex: vertexShader, fragment: fragmentShader),
        ),
      );
    frame.state.invalidatePipeline();
    final vertexCount = _points * 4;
    _particleInfo.viewProjection.setAll(0, viewProjection.storage);
    frame.encoder
      ..setState(_state)
      ..bindVertexData(
        ByteData.view(
          _vertices.buffer,
          _vertices.offsetInBytes,
          vertexCount * _floatsPerVertex * 4,
        ),
        vertexCount,
      )
      ..bindIndexBuffer(
        _indices.view(device, _points),
        _QuadIndices.typeFor(vertexCount),
        _points * 6,
      )
      ..bindBlock(vertexShader, _particleInfo);

    // The splat stage's fog, bound as the splats bind it.
    _eye
      ..[0] = eye.x
      ..[1] = eye.y
      ..[2] = eye.z;
    frame.settings.fog.writeFogInfo(
      fog: _fog,
      eye: _eye,
      projection: _projection,
      eyeY: eye.y,
    );
    _forward
      ..[0] = forward.x
      ..[1] = forward.y
      ..[2] = forward.z;
    _projection[0] = isOrthographic(viewProjection) ? 1.0 : 0.0;
    frame.encoder.bindUniformBlock(
      fragmentShader,
      'FogInfo',
      <String, Float32List>{
        'fog': _fog,
        'eye': _eye,
        'forward': _forward,
        'projection': _projection,
      },
    );
    frame.encoder.draw();
    frame.state.drawCalls++;
  }

  void _build(
    RenderSettings settings,
    Matrix4 viewProjection,
    Matrix4 cameraMatrix,
    WorldPosition origin,
    double width,
    double height,
    Vector3 right,
    Vector3 up,
    Vector3 forward,
    Vector3 eye,
  ) {
    final clipping = node.clippable && settings.clipping.enabled
        ? settings.clipping
        : null;
    if (_builtVersion == node.version &&
        _builtMatrix == node.matrixVersion &&
        identical(_builtClip, clipping) &&
        _builtOrigin == origin &&
        _builtHeight == height &&
        _builtSize == node.pointSize &&
        _builtBudget == node.budget &&
        _builtWidth == width &&
        _builtEyeDome == eyeDome &&
        _sameMatrix(_builtFor, viewProjection)) {
      return;
    }
    _builtVersion = node.version;
    _builtMatrix = node.matrixVersion;
    _builtClip = clipping;
    _builtOrigin = origin;
    _builtHeight = height;
    _builtSize = node.pointSize;
    _builtBudget = node.budget;
    _builtWidth = width;
    _builtEyeDome = eyeDome;
    _builtFor.setFrom(viewProjection);

    final most = node.selectRuns(viewProjection, height, _runs);
    final need = most * 4 * _floatsPerVertex;
    if (_vertices.length < need) {
      _vertices = Float32List(math.max(need, _vertices.length * 2));
    }
    if (clipping != null) _clip.write(clipping, origin);
    final planes = clipping == null ? 0 : _clip.params[0].toInt();
    final boxMode = clipping == null ? 0.0 : _clip.params[1];
    final box = Matrix4.fromFloat32List(_clip.box);

    final projection = viewProjection.multiplied(cameraMatrix);
    final lens = SplatLens.of(projection, forward, height);
    final model = node.sceneMatrix.storage;
    final positions = node.positions;
    final colors = node.colors;
    final fallback = node.defaultColor;
    final pixels = node.sizing == PointSizing.pixels;
    final half = node.pointSize * 0.5;
    final out = _vertices;
    final probe = Vector3.zero();
    final dome = eyeDome != null && eyeDome!.strength > 0.0 ? eyeDome : null;
    final vp = viewProjection.storage;
    // The grid's cells are the radius across, made coarser where a huge
    // target would ask for millions of them.
    var cell = math.max(dome?.radius ?? 1.0, 1.0);
    while ((width / cell).ceil() * (height / cell).ceil() > 1 << 22) {
      cell *= 2.0;
    }
    final columns = dome == null ? 0 : (width / cell).ceil();
    final rows = dome == null ? 0 : (height / cell).ceil();
    if (dome != null && _domeCell.length < most) {
      _domeCell = Int32List(math.max(most, _domeCell.length * 2));
      _domeDepth = Float32List(_domeCell.length);
    }
    var o = 0;
    var drawn = 0;
    for (final run in _runs) {
      final end = run.start + run.count;
      for (var k = run.start; k < end; k += run.stride) {
        final i = node.pointAt(k);
        final lx = positions[i * 3];
        final ly = positions[i * 3 + 1];
        final lz = positions[i * 3 + 2];
        final x = model[0] * lx + model[4] * ly + model[8] * lz + model[12];
        final y = model[1] * lx + model[5] * ly + model[9] * lz + model[13];
        final z = model[2] * lx + model[6] * ly + model[10] * lz + model[14];
        if (planes > 0 || boxMode != 0.0) {
          if (_clipTest(x, y, z, planes, boxMode, box, probe)) continue;
        }
        final double s;
        if (pixels) {
          final depth =
              (x - eye.x) * forward.x +
              (y - eye.y) * forward.y +
              (z - eye.z) * forward.z;
          final w = lens.depthWeight * depth + lens.depthOffset;
          if (w <= 0.0) continue;
          s = half * w / lens.focal;
        } else {
          s = half;
        }
        final double r, g, b;
        if (colors != null) {
          r = _linear[colors[i * 4]];
          g = _linear[colors[i * 4 + 1]];
          b = _linear[colors[i * 4 + 2]];
        } else {
          r = _linear[fallback[0]];
          g = _linear[fallback[1]];
          b = _linear[fallback[2]];
        }
        final rx = right.x * s, ry = right.y * s, rz = right.z * s;
        final ux = up.x * s, uy = up.y * s, uz = up.z * s;
        for (var c = 0; c < 4; c++) {
          final sx = (c == 1 || c == 2) ? 1.0 : -1.0;
          final sy = c >= 2 ? 1.0 : -1.0;
          out[o] = x + rx * sx + ux * sy;
          out[o + 1] = y + ry * sx + uy * sy;
          out[o + 2] = z + rz * sx + uz * sy;
          out[o + 3] = r;
          out[o + 4] = g;
          out[o + 5] = b;
          out[o + 6] = 1.0;
          out[o + 7] = 0.0;
          out[o + 8] = 0.0;
          o += _floatsPerVertex;
        }
        if (dome != null) {
          _domeCell[drawn] = -1;
          final cw = vp[3] * x + vp[7] * y + vp[11] * z + vp[15];
          final depth =
              (x - eye.x) * forward.x +
              (y - eye.y) * forward.y +
              (z - eye.z) * forward.z;
          if (cw > 0.0 && depth > 0.0) {
            final cx =
                (((vp[0] * x + vp[4] * y + vp[8] * z + vp[12]) / cw * 0.5 +
                            0.5) *
                        width /
                        cell)
                    .floor();
            final cy =
                (((vp[1] * x + vp[5] * y + vp[9] * z + vp[13]) / cw * 0.5 +
                            0.5) *
                        height /
                        cell)
                    .floor();
            if (cx >= 0 && cy >= 0 && cx < columns && cy < rows) {
              _domeCell[drawn] = cy * columns + cx;
              _domeDepth[drawn] = math.log(depth) * math.log2e;
            }
          }
        }
        drawn++;
      }
    }
    _points = drawn;
    if (dome != null) _shadeEyeDome(dome, drawn, columns, rows);
  }

  /// Darkens each of the [drawn] points' four corners by how far it sits
  /// behind the front-most point of the eight cells round its own, on the
  /// grid of [columns] × [rows] the build filled.
  void _shadeEyeDome(EyeDomeLighting dome, int drawn, int columns, int rows) {
    final cells = columns * rows;
    if (_domeGrid.length < cells) _domeGrid = Float32List(cells);
    final grid = _domeGrid..fillRange(0, cells, double.infinity);
    for (var i = 0; i < drawn; i++) {
      final c = _domeCell[i];
      if (c >= 0 && _domeDepth[i] < grid[c]) grid[c] = _domeDepth[i];
    }
    final k = 300.0 * dome.strength / 8.0;
    final out = _vertices;
    for (var i = 0; i < drawn; i++) {
      final c = _domeCell[i];
      if (c < 0) continue;
      final cx = c % columns;
      final cy = c ~/ columns;
      final own = _domeDepth[i];
      var response = 0.0;
      for (var dy = -1; dy <= 1; dy++) {
        final ny = cy + dy;
        if (ny < 0 || ny >= rows) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final nx = cx + dx;
          if ((dx == 0 && dy == 0) || nx < 0 || nx >= columns) continue;
          final step = own - grid[ny * columns + nx];
          // An empty cell is infinitely far, and the step towards it is
          // negative: a point at the edge of the cloud is not darkened by
          // the sky beside it.
          if (step > 0.0) response += step;
        }
      }
      if (response == 0.0) continue;
      final shade = math.exp(-k * response);
      var o = i * 4 * _floatsPerVertex;
      for (var corner = 0; corner < 4; corner++) {
        out[o + 3] *= shade;
        out[o + 4] *= shade;
        out[o + 5] *= shade;
        o += _floatsPerVertex;
      }
    }
  }

  bool _clipTest(
    double x,
    double y,
    double z,
    int planes,
    double boxMode,
    Matrix4 box,
    Vector3 probe,
  ) {
    final p = _clip.planes;
    for (var i = 0; i < planes; i++) {
      if (p[i * 4] * x + p[i * 4 + 1] * y + p[i * 4 + 2] * z + p[i * 4 + 3] <
          0.0) {
        return true;
      }
    }
    if (boxMode == 0.0) return false;
    probe.setValues(x, y, z);
    box.transform3(probe);
    final inside =
        probe.x.abs() <= 1.0 && probe.y.abs() <= 1.0 && probe.z.abs() <= 1.0;
    return inside != (boxMode > 0.0);
  }

  static bool _sameMatrix(Matrix4 a, Matrix4 b) {
    final x = a.storage, y = b.storage;
    for (var i = 0; i < 16; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  /// sRGB bytes to linear light, once.
  static final Float32List _linear = Float32List.fromList(<double>[
    for (var i = 0; i < 256; i++) srgbToLinear(i / 255.0),
  ]);
}

/// The index pattern of quads — 0 1 2, 0 2 3, then the same four on — in a
/// buffer that only grows, sixteen-bit while the vertices fit.
final class _QuadIndices {
  static IndexType typeFor(int vertices) =>
      vertices <= 0xFFFF ? IndexType.int16 : IndexType.int32;

  GeometryBuffer? _short;
  int _shortQuads = 0;
  GeometryBuffer? _wide;
  int _wideQuads = 0;

  GeometryBuffer view(GraphicsDevice device, int quads) {
    final wide = quads * 4 > 0xFFFF;
    final have = wide ? _wideQuads : _shortQuads;
    if (quads > have) {
      var capacity = math.max(have * 2, 1024);
      while (capacity < quads) {
        capacity *= 2;
      }
      if (!wide) capacity = math.min(capacity, 0xFFFF ~/ 4);
      final TypedData data = wide
          ? Uint32List(capacity * 6)
          : Uint16List(capacity * 6);
      final list = data as List<int>;
      for (var q = 0; q < capacity; q++) {
        final v = q * 4;
        list
          ..[q * 6] = v
          ..[q * 6 + 1] = v + 1
          ..[q * 6 + 2] = v + 2
          ..[q * 6 + 3] = v
          ..[q * 6 + 4] = v + 2
          ..[q * 6 + 5] = v + 3;
      }
      final buffer = device.uploadGeometry(
        data.buffer.asByteData(),
        GeometryUsage.indices,
      );
      if (wide) {
        _wide = buffer;
        _wideQuads = capacity;
      } else {
        _short = buffer;
        _shortQuads = capacity;
      }
    }
    final buffer = wide ? _wide! : _short!;
    return buffer.slice(length: quads * 6 * (wide ? 4 : 2));
  }
}
