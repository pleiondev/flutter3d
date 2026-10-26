import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;
// The generated uniform tables are shared by the engine and its backends,
// released together, and are nobody else's API since 1.0.
// ignore: implementation_imports
import 'package:flutter3d_shaders/internal.dart';
import 'package:vector_math/vector_math.dart';

import '../scene/camera_node.dart';
import '../scene/projection.dart' show ProjectionRequest;
import 'identity_indices.dart';
import 'pass_contributor.dart';
import 'pick.dart' show ContributorHit;
import 'render_node.dart' show FrameContextInternals;

/// What a modeller draws on top of the surface: edges, vertices, the selection.
///
/// **Why this is not `DebugDraw`.** That one answers "show me the normals" for
/// somebody looking for a bug, and it is lines only, always on top, rebuilt
/// from the scene every frame. A modeller's overlay is the interface: it is
/// looked at for hours, it has to sit *on* the surface rather than through it,
/// a vertex has to be a thing a finger can hit, and it is rebuilt when the
/// selection changes rather than when the camera moves. The two share a
/// pipeline and nothing else.
///
/// **Three batches, three draws, whatever is in them.** Lines, solid triangles
/// and translucent ones are three different pieces of state, and everything
/// inside one of them goes in a single buffer — so a hundred thousand edges
/// cost the same three draw calls as one. That is the whole reason the geometry
/// is built on the CPU into one array instead of being asked of the scene node
/// by node.
///
/// **Points and ribbons are sized in pixels, not in metres.** A vertex handle
/// that shrinks as the camera pulls back is a handle nobody can hit; the same
/// is true of a highlighted edge that thins to nothing. So [lookFrom] is told
/// how a pixel maps to the world, and a point stays the same size on screen
/// however far away it is — which is also why the batch has to be rebuilt when
/// the camera moves and the line batch does not.
///
/// **Nudged towards the eye, and tested with `lessEqual`.** An edge drawn
/// exactly on the surface it belongs to is a coin flip per pixel, and the coin
/// lands differently on every backend. Pushing the overlay a hair towards the
/// camera — by a distance that grows with depth, so it is a constant in screen
/// space — and letting equal depths pass is what makes an edge sit on its face
/// rather than flicker through it.
final class MeshOverlay extends PassContributor {
  /// Built with the two stages of the line pipeline, which the renderer holds
  /// as `debugLineVertexShader` and `debugLineFragmentShader`.
  ///
  /// Handed in rather than looked up, because a contributor is given a device
  /// and a pass and nothing else — and widening that interface so one overlay
  /// can find two shaders would be widening it for everybody.
  MeshOverlay({required this.vertexShader, required this.fragmentShader});

  final LineInfoBlock _lineInfo = LineInfoBlock();

  /// The line pipeline's vertex stage, `debugLineVertexShader`.
  final ShaderHandle vertexShader;

  /// The line pipeline's fragment stage, `debugLineFragmentShader`.
  final ShaderHandle fragmentShader;

  /// position.xyz + colour.rgba, which is [VertexLayout.positionColor] and what
  /// the `DebugLine` pipeline reads.
  static const int floatsPerVertex = 7;

  /// Thin lines: the wireframe, the grid, an unselected edge.
  final OverlayBatch lines = OverlayBatch();

  /// Triangles drawn solid: vertex handles and the ribbons of a selected edge.
  final OverlayBatch handles = OverlayBatch();

  /// Triangles drawn translucent: the wash over a selected face.
  final OverlayBatch fill = OverlayBatch();

  /// The same two batches again, for whatever was written inside
  /// [throughGeometry]: drawn first, with no depth test, at
  /// [throughOpacity].
  ///
  /// **Why an overlay that already respects depth needs a way not to.** The
  /// depth test is right for a wireframe — see [_kLineState], where the whole
  /// reasoning is — and wrong for a handle. A gizmo is not part of the model;
  /// it is the thing a person reaches for, and one hidden inside the object it
  /// belongs to is one nobody can find. The modeller's own live run found
  /// exactly that: with the default display mode the arrows were invisible,
  /// because they were inside an opaque cube.
  ///
  /// Drawing the ghost first and the solid copy after gives the answer every
  /// modeller uses: where nothing is in the way the full-strength pass lands
  /// on top of its own ghost and the colour is the handle's own; where the
  /// model covers it, only the ghost is there, and the handle reads as being
  /// behind something without disappearing into it.
  final OverlayBatch linesThrough = OverlayBatch();

  /// Solid triangles drawn through the model as a faint ghost and then
  /// depth-tested at full strength, as [linesThrough] is for lines.
  final OverlayBatch handlesThrough = OverlayBatch();

  /// How much of a through-drawn colour survives. A ghost, not a second
  /// gizmo: bright enough to follow round the far side of a model, faint
  /// enough that nobody mistakes it for the part they can grab.
  double throughOpacity = 0.35;

  bool _through = false;

  /// How much of the surface a fill lets through.
  ///
  /// **A number the design chose, not a taste.** A fill opaque enough to read
  /// as a selection and thin enough to leave the shading under it visible is
  /// the difference between "this face is selected" and "this face is a flat
  /// colour" — and the second tells a person nothing about the shape they are
  /// working on.
  static const double fillOpacity = 0.55;

  Vector3 _eye = Vector3.zero();
  Vector3 _right = Vector3(1, 0, 0);

  Vector3 _up = Vector3(0, 1, 0);

  double _pixel = 0.0;

  bool _perspective = true;

  /// How far towards the eye the overlay sits, in logical pixels of depth.
  ///
  /// Small enough that nothing looks detached and large enough to beat the
  /// float32 depth buffer at the distances a modeller works at.
  double biasPixels = 12;

  PipelineHandle? _pipeline;

  /// The index sequence 0, 1, 2, … that every draw here is made through.
  ///
  /// **Not an optimisation and not a formality: `CommandEncoder.draw` in this
  /// engine is always indexed, and there is no non-indexed path.** A draw with
  /// a vertex buffer and no index buffer bound is a draw of nothing — silently,
  /// with no refusal and no empty-frame report, because binding nothing is a
  /// legal state that the mesh loop passes through between draws. The overlay
  /// went a whole commit drawing nothing for exactly that reason, and every
  /// test it had still passed, because they all read the batch. `DebugDraw`
  /// keeps the same sequence for the same reason.
  final IdentityIndices _identityIndices = IdentityIndices();

  /// **`lessEqual` rather than `always`, which is the whole difference from
  /// `DebugDraw`.** An overlay drawn over everything shows the edges of the far
  /// side of a box as though they were on the near side, and a person reading a
  /// silhouette cannot tell which is which. Letting the depth buffer refuse the
  /// hidden ones — and letting equal depths through, because the overlay was
  /// nudged to exactly that — is what makes the picture readable.
  static const PassState _kLineState = PassState(
    primitiveType: PrimitiveType.line,
    polygonMode: PolygonMode.fill,
    cullMode: CullMode.none,
    blend: null,
    depthWrite: false,
    depthCompare: CompareFunction.lessEqual,
  );
  static const PassState _kSolidState = PassState(
    primitiveType: PrimitiveType.triangle,
    polygonMode: PolygonMode.fill,
    cullMode: CullMode.none,
    blend: null,
    depthWrite: false,
    depthCompare: CompareFunction.lessEqual,
  );
  static const PassState _kFillState = PassState(
    primitiveType: PrimitiveType.triangle,
    polygonMode: PolygonMode.fill,
    cullMode: CullMode.none,
    blend: BlendState.alphaBlend,
    depthWrite: false,
    depthCompare: CompareFunction.lessEqual,
  );

  /// The two through states: no depth test at all, and blended, because
  /// [throughOpacity] is the whole point of them — an unblended alpha is a
  /// number nothing on screen would show.
  static const PassState _kLineThroughState = PassState(
    primitiveType: PrimitiveType.line,
    polygonMode: PolygonMode.fill,
    cullMode: CullMode.none,
    blend: BlendState.alphaBlend,
    depthWrite: false,
    depthCompare: CompareFunction.always,
  );
  static const PassState _kSolidThroughState = PassState(
    primitiveType: PrimitiveType.triangle,
    polygonMode: PolygonMode.fill,
    cullMode: CullMode.none,
    blend: BlendState.alphaBlend,
    depthWrite: false,
    depthCompare: CompareFunction.always,
  );

  /// Runs [write] with everything it draws going to the through batches.
  ///
  /// A scope rather than a flag a caller sets and clears, because a flag left
  /// set is a wireframe that quietly stops respecting depth — the failure this
  /// whole class's depth reasoning exists to avoid, arriving from the one
  /// place that asked for the opposite.
  void throughGeometry(void Function() write) {
    _through = true;
    try {
      write();
    } finally {
      _through = false;
    }
  }

  OverlayBatch get _lineBatch => _through ? linesThrough : lines;

  OverlayBatch get _handleBatch => _through ? handlesThrough : handles;

  /// [color] as the current pass wants it: untouched ordinarily, faded to
  /// [throughOpacity] inside [throughGeometry].
  LinearColor _inThisPass(LinearColor color) =>
      _through ? color.withAlpha(color.a * throughOpacity) : color;

  /// Drawn last, over everything the scene put down.
  @override
  int get order => 900;

  /// An overlay, so it follows a debug wipe's `DebugViewSettings.overlays`.
  @override
  bool get isOverlay => true;

  @override
  bool get isActive =>
      !lines.isEmpty ||
      !handles.isEmpty ||
      !fill.isEmpty ||
      !linesThrough.isEmpty ||
      !handlesThrough.isEmpty;

  /// Every vertex the five batches hold, which are in scene space already
  /// and are what [encode] draws, the same in every view. An empty box,
  /// minimum past maximum, when they hold none.
  @override
  Aabb3 boundsFor(ContributorBoundsContext context) {
    final min = Vector3.all(double.infinity);
    final max = Vector3.all(double.negativeInfinity);
    for (final batch in <OverlayBatch>[
      lines,
      handles,
      fill,
      linesThrough,
      handlesThrough,
    ]) {
      batch._include(min, max);
    }
    return Aabb3.minMax(min, max);
  }

  /// Where the camera is and how big a pixel is in the world.
  ///
  /// [pixel] is the world size of one logical pixel: at one unit of distance
  /// for a perspective camera, and everywhere for an orthographic one. A
  /// caller with a vertical field of view `f` over a viewport `h` pixels tall
  /// passes `2 * tan(f / 2) / h`; one with an orthographic height `H` passes
  /// `H / h`.
  void lookFrom({
    required Vector3 eye,
    required Vector3 right,
    required Vector3 up,
    required double pixel,
    bool perspective = true,
  }) {
    _eye = Vector3.copy(eye);
    _right = right.normalized();
    _up = up.normalized();
    _pixel = pixel;
    _perspective = perspective;
  }

  /// [lookFrom] for [camera], drawn into a viewport [width] by [height]
  /// logical pixels — `P7`.
  ///
  /// What a caller should use rather than working the pixel out itself: the
  /// example's overlay did, from a field of view it took from the projection
  /// when there was one and from a quarter turn when there was not, so through
  /// an orthographic camera every handle and line was sized as if seen in
  /// perspective. Read off the projection's own matrix instead, which answers
  /// for every kind of lens: its vertical scale is `1 / tan(f / 2)` through a
  /// perspective one and `2 / H` through an orthographic one, so `2 / (scale ×
  /// height)` is the pixel either way, and its bottom row says which.
  void lookThrough(CameraNode camera, double width, double height) {
    final world = camera.sceneMatrix.storage;
    final projection = camera.projection
        .toMatrix(ProjectionRequest(aspect: width / height))
        .storage;
    lookFrom(
      eye: camera.readScenePosition(),
      right: Vector3(world[0], world[1], world[2]),
      up: Vector3(world[4], world[5], world[6]),
      pixel: 2.0 / (projection[5].abs() * height),
      perspective: projection[11] != 0.0,
    );
  }

  /// How far from the eye a point is, in the units [lookFrom]'s pixel scales by.
  double _depth(Vector3 at) => _perspective ? (at - _eye).length : 1.0;

  /// The world size of [pixels] logical pixels at [at].
  double sceneSize(double pixels, Vector3 at) => pixels * _pixel * _depth(at);

  /// Empties all five batches, keeping the buffers they grew.
  void clear() {
    lines.clear();
    handles.clear();
    fill.clear();
    linesThrough.clear();
    handlesThrough.clear();
  }

  /// **Colours are linear [LinearColor]s, written as they are.** This
  /// overlay is drawn inside the scene pass — it has to be, or the depth test
  /// could not let an edge sit on its own face — so everything written here
  /// is treated as a light quantity and encoded on the way out, unlike
  /// `DebugDraw`, which is drawn after the encode. A design colour (`#2A3234`
  /// for a grid line) is handed over as `LinearColor.fromSrgb`, and the
  /// encode gives the hex back; written as sRGB numbers it came back as
  /// `#717B7D`, half again as bright.
  ///
  /// The alpha is a coverage, not a colour, and the fill's 55 per cent means
  /// 55 per cent of the way to the surface either way.
  ///
  /// What the encode does *not* undo is the exposure and the tone curve. A
  /// viewport lighting a scene at 1.6 shows the grid a little lighter than the
  /// hex says, and that is deliberate: the floor is in the picture rather than
  /// pasted on top of it, and a floor that ignored the exposure would be the
  /// one thing on screen that did.
  ///
  /// Every point is in scene space, relative to `Scene.origin`, as the
  /// surface it is drawn on is.

  /// A line between two points.
  void edge(Vector3 from, Vector3 to, LinearColor color) {
    final drawn = _inThisPass(color);
    _lineBatch
      ..vertex(_towardsEye(from), drawn)
      ..vertex(_towardsEye(to), drawn);
  }

  /// A square facing the camera, [size] logical pixels across.
  ///
  /// What a vertex is, and the reason a vertex is not a line: a point of one
  /// pixel is unhittable on a phone and invisible on a display that scales.
  void point(Vector3 at, LinearColor color, {double size = 7}) {
    final half = sceneSize(size, at) * 0.5;
    final x = _right * half;
    final y = _up * half;
    final middle = _towardsEye(at);
    _quad(
      _handleBatch,
      middle - x - y,
      middle + x - y,
      middle + x + y,
      middle - x + y,
      _inThisPass(color),
    );
  }

  /// A band from [from] to [to], [width] logical pixels across, turned to face
  /// the camera.
  ///
  /// A selected edge drawn as a line is a selected edge nobody can see against
  /// the wireframe beside it. The width is in pixels for the same reason a
  /// point's size is.
  void ribbon(Vector3 from, Vector3 to, LinearColor color, {double width = 3}) {
    final along = to - from;
    if (along.length2 == 0) return;
    final middle = (from + to) * 0.5;
    var side = along.cross(middle - _eye);
    if (side.length2 == 0) side = _right.clone();
    side.normalize();
    final half = sceneSize(width, middle) * 0.5;
    final offset = side * half;
    _quad(
      _handleBatch,
      _towardsEye(from) - offset,
      _towardsEye(to) - offset,
      _towardsEye(to) + offset,
      _towardsEye(from) + offset,
      _inThisPass(color),
    );
  }

  /// A translucent triangle over a face.
  void wash(Vector3 a, Vector3 b, Vector3 c, LinearColor color) {
    final washed = color.withAlpha(fillOpacity);
    fill
      ..vertex(_towardsEye(a), washed)
      ..vertex(_towardsEye(b), washed)
      ..vertex(_towardsEye(c), washed);
  }

  Vector3 _towardsEye(Vector3 at) {
    final away = _eye - at;
    final distance = away.length;
    if (distance == 0) return Vector3.copy(at);
    return at + away * (sceneSize(biasPixels, at) / distance);
  }

  void _quad(
    OverlayBatch batch,
    Vector3 a,
    Vector3 b,
    Vector3 c,
    Vector3 d,
    LinearColor color,
  ) {
    batch
      ..vertex(a, color)
      ..vertex(b, color)
      ..vertex(c, color)
      ..vertex(a, color)
      ..vertex(c, color)
      ..vertex(d, color);
  }

  /// How near a pick's ray must pass to a line of [lines] or [linesThrough]
  /// to hit it, in pixels of the view across — since 1.0.0-rc.3. A drawn
  /// line is a pixel wide, which no finger lands on.
  double lineHitPixels = 8;

  /// What the overlay drew under a pick's point — since 1.0.0-rc.3: the
  /// nearest along the ray of a triangle of [handles], [fill] or
  /// [handlesThrough] the ray passes through, and of a line of [lines] or
  /// [linesThrough] it passes within [lineHitPixels] of.
  ///
  /// `ContributorHit.part` is the [OverlayBatch] the hit is in and
  /// `ContributorHit.element` the index of the primitive's first vertex in
  /// it — in the order the batch was written, so a caller that wrote a
  /// gizmo's handles knows which one it was. The distance is to the
  /// triangle, or to the line's nearest approach.
  ///
  /// **As the picture shows it.** The overlay is drawn whole through a
  /// section cut, so its hits are never cut; what was written inside
  /// [throughGeometry] is drawn through the model, so a mesh in front does
  /// not hide it, while the rest is depth-tested and hidden as on screen.
  @override
  ContributorHit? hitTest(ContributorHitContext context) {
    final o = context.ray.origin;
    final d = context.ray.direction;
    final camera = context.view.camera;
    final forward = camera.readForward();
    // A depth on the view axis, for the width a line is hit within.
    final startDepth = (o - camera.readViewOrigin()).dot(forward);
    final slope = d.dot(forward);
    ContributorHit? best;
    var nearest = double.infinity;
    void take(OverlayBatch batch, int first, double t, {required bool over}) {
      if (t >= nearest) return;
      nearest = t;
      best = ContributorHit(
        this,
        element: first,
        part: batch,
        distance: t,
        position: d * t + o,
        clippable: false,
        occludable: !over,
      );
    }

    for (final (batch, over) in <(OverlayBatch, bool)>[
      (handles, false),
      (fill, false),
      (handlesThrough, true),
    ]) {
      for (var v = 0; v + 3 <= batch.vertexCount; v += 3) {
        final t = batch._triangleAlong(v, o, d);
        if (t != null) take(batch, v, t, over: over);
      }
    }
    for (final (batch, over) in <(OverlayBatch, bool)>[
      (lines, false),
      (linesThrough, true),
    ]) {
      for (var v = 0; v + 2 <= batch.vertexCount; v += 2) {
        final approach = batch._segmentApproach(v, o, d);
        if (approach == null) continue;
        final (:along, :across) = approach;
        final reach =
            0.5 *
            lineHitPixels *
            context.metersPerPixel(startDepth + along * slope);
        if (across <= reach) take(batch, v, along, over: over);
      }
    }
    return best;
  }

  @override
  void relinkShaders() => _pipeline = null;

  @override
  void encode(ContributorFrame frame) {
    final viewProjection = frame.viewProjection;
    if (viewProjection == null) return;

    // The mesh draws left an index buffer bound, and these are non-indexed:
    // a stale one would read triangle indices as overlay vertices.
    frame.encoder.clearBindings();
    frame.encoder.bindPipeline(
      _pipeline ??= frame.device.createPipelineFrom(
        PipelineDescriptor(vertex: vertexShader, fragment: fragmentShader),
      ),
    );
    frame.state.invalidatePipeline();

    // The ghost first, so the depth-tested copy of the same geometry lands on
    // top of it wherever nothing is in the way — see [linesThrough].
    _draw(frame, linesThrough, _kLineThroughState, viewProjection);
    _draw(frame, handlesThrough, _kSolidThroughState, viewProjection);
    _draw(frame, lines, _kLineState, viewProjection);
    _draw(frame, handles, _kSolidState, viewProjection);
    _draw(frame, fill, _kFillState, viewProjection);
  }

  void _draw(
    ContributorFrame frame,
    OverlayBatch batch,
    PassState state,
    Matrix4 viewProjection,
  ) {
    if (batch.isEmpty) return;
    _lineInfo.viewProjection.setAll(0, viewProjection.storage);
    frame.encoder
      ..setState(state)
      ..bindVertexData(batch.vertexBytes, batch.vertexCount)
      ..bindIndexBuffer(
        _identityIndices.view(frame.device, batch.vertexCount),
        IdentityIndices.typeFor(batch.vertexCount),
        batch.vertexCount,
      )
      ..bindBlock(vertexShader, _lineInfo)
      ..draw();
    frame.state.drawCalls++;
  }
}

/// One buffer of overlay vertices, grown rather than reallocated.
///
/// A modeller rebuilds this every time a selection changes — which, while
/// somebody is dragging a box round part of a model, is every frame. A fresh
/// `Float32List` per rebuild on a mesh with two hundred thousand edges is five
/// megabytes a frame of garbage for numbers that are overwritten immediately.
final class OverlayBatch {
  /// An empty batch with room for [reserveVertices] vertices, at least one,
  /// before it has to grow.
  OverlayBatch({int reserveVertices = 256})
    : _data = Float32List(
        math.max(1, reserveVertices) * MeshOverlay.floatsPerVertex,
      );

  Float32List _data;
  int _floats = 0;

  /// How many vertices the batch holds.
  int get vertexCount => _floats ~/ MeshOverlay.floatsPerVertex;

  /// Whether the batch holds no vertex.
  bool get isEmpty => _floats == 0;

  /// The used part of the buffer, ready to upload.
  ByteData get vertexBytes =>
      _data.buffer.asByteData(_data.offsetInBytes, _floats * 4);

  /// Empties the batch, keeping its storage for the next rebuild.
  void clear() => _floats = 0;

  /// Widens [min] and [max] to every position this batch holds.
  void _include(Vector3 min, Vector3 max) {
    for (var i = 0; i < _floats; i += MeshOverlay.floatsPerVertex) {
      for (var axis = 0; axis < 3; axis++) {
        final value = _data[i + axis];
        if (value < min[axis]) min[axis] = value;
        if (value > max[axis]) max[axis] = value;
      }
    }
  }

  /// How far along the ray from [o] down the unit [d] it crosses the
  /// triangle of vertices [first] to `first + 2`, or null where it misses
  /// it or the triangle is behind the ray's start. Either face.
  double? _triangleAlong(int first, Vector3 o, Vector3 d) {
    const f = MeshOverlay.floatsPerVertex;
    final a = first * f, b = a + f, c = b + f;
    final ax = _data[a], ay = _data[a + 1], az = _data[a + 2];
    final e1x = _data[b] - ax, e1y = _data[b + 1] - ay, e1z = _data[b + 2] - az;
    final e2x = _data[c] - ax, e2y = _data[c + 1] - ay, e2z = _data[c + 2] - az;
    // Möller and Trumbore: the ray's crossing in the triangle's own
    // coordinates.
    final px = d.y * e2z - d.z * e2y;
    final py = d.z * e2x - d.x * e2z;
    final pz = d.x * e2y - d.y * e2x;
    final det = e1x * px + e1y * py + e1z * pz;
    if (det.abs() < 1e-12) return null;
    final inv = 1.0 / det;
    final tx = o.x - ax, ty = o.y - ay, tz = o.z - az;
    final u = (tx * px + ty * py + tz * pz) * inv;
    if (u < 0.0 || u > 1.0) return null;
    final qx = ty * e1z - tz * e1y;
    final qy = tz * e1x - tx * e1z;
    final qz = tx * e1y - ty * e1x;
    final v = (d.x * qx + d.y * qy + d.z * qz) * inv;
    if (v < 0.0 || u + v > 1.0) return null;
    final t = (e2x * qx + e2y * qy + e2z * qz) * inv;
    return t < 0.0 ? null : t;
  }

  /// Where the ray from [o] down the unit [d] comes nearest the line of
  /// vertices [first] and `first + 1`: how far [along] the ray, and how far
  /// [across] from the line there; null where that is behind the ray's
  /// start.
  ({double along, double across})? _segmentApproach(
    int first,
    Vector3 o,
    Vector3 d,
  ) {
    const f = MeshOverlay.floatsPerVertex;
    final a = first * f, b = a + f;
    final px = _data[a], py = _data[a + 1], pz = _data[a + 2];
    final vx = _data[b] - px, vy = _data[b + 1] - py, vz = _data[b + 2] - pz;
    final wx = o.x - px, wy = o.y - py, wz = o.z - pz;
    final dv = d.x * vx + d.y * vy + d.z * vz;
    final vv = vx * vx + vy * vy + vz * vz;
    final dw = d.x * wx + d.y * wy + d.z * wz;
    final vw = vx * wx + vy * wy + vz * wz;
    final denominator = vv - dv * dv;
    // Where along the line, held to its two ends; a line along the ray is
    // met at its start.
    final s = vv == 0.0 || denominator.abs() < 1e-12
        ? 0.0
        : ((vw - dv * dw) / denominator).clamp(0.0, 1.0);
    final cx = px + vx * s, cy = py + vy * s, cz = pz + vz * s;
    final along = (cx - o.x) * d.x + (cy - o.y) * d.y + (cz - o.z) * d.z;
    if (along < 0.0) return null;
    final ex = o.x + d.x * along - cx;
    final ey = o.y + d.y * along - cy;
    final ez = o.z + d.z * along - cz;
    return (along: along, across: math.sqrt(ex * ex + ey * ey + ez * ez));
  }

  /// One vertex at [at], in scene space, in [color], written as it is.
  void vertex(Vector3 at, LinearColor color) {
    if (_floats + MeshOverlay.floatsPerVertex > _data.length) {
      _grow(_floats + MeshOverlay.floatsPerVertex);
    }
    _data[_floats] = at.x;
    _data[_floats + 1] = at.y;
    _data[_floats + 2] = at.z;
    _data[_floats + 3] = color.r;
    _data[_floats + 4] = color.g;
    _data[_floats + 5] = color.b;
    _data[_floats + 6] = color.a;
    _floats += MeshOverlay.floatsPerVertex;
  }

  void _grow(int need) {
    var length = _data.length * 2;
    while (length < need) {
      length *= 2;
    }
    _data = Float32List(length)..setRange(0, _floats, _data);
  }
}
