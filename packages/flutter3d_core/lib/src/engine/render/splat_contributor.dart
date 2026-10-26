/// Drawing a fitted Gaussian cloud — `gfx-80n`.
///
/// **The quads are built on the CPU, and that is this engine's existing
/// answer rather than a shortcut.** A splat reaches the screen as an ellipse,
/// and turning a point into one needs either a geometry stage — flutter_gpu has
/// none — or four vertices carrying the same centre plus a corner index, which
/// is the same bandwidth with a reconstruction on top. `particle.vert`'s own
/// comment made that call for particles; splats reuse that vertex stage exactly,
/// so the whole of the GPU side is one fragment shader.
///
/// **The ellipse is the perspective one, `J W Σ Wᵀ Jᵀ`, drawn in the plane
/// through the splat parallel to the glass.** `J` is the Jacobian of the
/// perspective divide at the splat's centre. A plane at constant depth `z`
/// reaches the screen at one uniform scale, `f / z`, so the quad can stay in
/// world units there and `J`'s two rows reduce to the camera's right and up
/// each leaned along the view axis by the splat's offset from it:
/// `r − (x/z)·forward` and `u − (y/z)·forward`. Leaving the lean out — the
/// covariance projected onto right and up alone — is exact at the middle of
/// the frame and loses everything a splat holds along the view ray toward
/// the edges, which is most of a ground disc seen at a grazing angle.
///
/// **Every footprint is widened by 0.3 px² on the screen**, the low-pass
/// filter of the EWA splatting the method comes from, which the captures
/// were trained with and so have in their look: a thin or distant splat
/// keeps at least about half a pixel of standard deviation rather than
/// eroding to nothing, or to a zero-width quad when seen edge on.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
// The generated uniform tables are shared by the engine and its backends,
// released together, and are nobody else's API since 1.0.
// ignore: implementation_imports
import 'package:flutter3d_shaders/internal.dart';
import 'package:vector_math/vector_math.dart';

import '../../formats/splat/splat_cloud.dart';
import '../scene/projection.dart' show isOrthographic;
import '../scene/scene_node.dart';
import 'engine_tables.dart';
import 'identity_indices.dart';
import 'pass_contributor.dart';
import 'pick.dart' show ContributorHit;
import 'render_node.dart' show FrameContextInternals;
import 'splat_lod.dart';
import 'splat_sort.dart';
import 'splat_sort_gpu.dart';

/// How far out the quad reaches, in standard deviations.
///
/// Three, where a Gaussian is under a hundredth of its peak. Further is quads
/// that cost fill rate to add nothing; nearer and the cut-off in `splat.frag`
/// starts clipping something visible, which shows as the quad's own square edge
/// — a field of faint rectangles.
const double splatReach = 3.0;

/// Floats per vertex in `VertexLayout.positionColorTexcoord`: xyz, rgba, uv.
const int splatFloatsPerVertex = 9;

/// Six vertices a splat: two triangles sharing no vertex between them, drawn
/// through the identity index buffer `MeshOverlay` also reaches for, since
/// this engine has no unindexed draw at all.
const int splatVerticesPerSplat = 6;

/// The screen-space low-pass filter every splat's footprint is widened by, in
/// pixels squared: the variance a Gaussian at least one pixel across has.
const double splatLowPass = 0.3;

/// How far off the view axis the perspective lean is taken, as a multiple of
/// the half field of view: a splat centred beyond the frame's edge is leaned
/// as if it sat at 1.3 times the edge, so one far off to the side and close
/// to the eye does not become a streak across the whole screen.
const double splatLeanLimit = 1.3;

/// What [SplatQuads.build] needs of a camera beyond its right and up axes:
/// its view axis, and how the projection turns depth into pixels.
///
/// Read out of the projection matrix rather than the camera's settings, so
/// that whatever matrix the frame is actually drawn with — jittered,
/// orthographic, handed in whole by an application — is the one the ellipses
/// follow.
final class SplatLens {
  /// A lens looking down [forward] with [focal], unweighted and unshifted in
  /// depth, with half-angle tangents of one (a 90-degree view) unless told.
  const SplatLens({
    required this.forward,
    required this.focal,
    this.depthWeight = 1.0,
    this.depthOffset = 0.0,
    this.tanHalfWidth = 1.0,
    this.tanHalfHeight = 1.0,
  });

  /// The lens of [projection], drawn into a viewport [viewportHeight] pixels
  /// tall, looking along [forward].
  factory SplatLens.of(
    Matrix4 projection,
    Vector3 forward,
    double viewportHeight,
  ) {
    final p = projection.storage;
    return SplatLens(
      forward: forward,
      focal: 0.5 * p[5] * viewportHeight,
      // Clip w is `p[11]·z + p[15]` of an eye-space z, and the depth along
      // [forward] is `−z`: one for a perspective divide, nought for an
      // orthographic one, whose `w` is one everywhere.
      depthWeight: -p[11],
      depthOffset: p[15],
      tanHalfWidth: p[0] != 0.0 ? 1.0 / p[0].abs() : 1.0,
      tanHalfHeight: p[5] != 0.0 ? 1.0 / p[5].abs() : 1.0,
    );
  }

  /// The camera's view axis, unit length, in world space.
  final Vector3 forward;

  /// Whether this is an orthographic lens: clip `w` does not grow with depth.
  bool get isOrthographic => depthWeight == 0.0;

  /// Pixels per unit of `x / w` on the screen: half the viewport's height
  /// times the projection's vertical scale.
  final double focal;

  /// Clip `w` as `depthWeight · depth + depthOffset`, depth measured along
  /// [forward]: `(1, 0)` for a perspective projection, `(0, 1)` for an
  /// orthographic one.
  /// A unitless factor.
  final double depthWeight;

  /// In clip `w`: unitless.
  final double depthOffset;

  /// The tangents of the half fields of view, which bound the lean.
  final double tanHalfWidth;

  /// Tangent of half the vertical field of view, a unitless ratio.
  final double tanHalfHeight;
}

/// Builds the vertex data for [cloud], back to front, as [camera] sees it.
///
/// Separated from the drawing so that the part with arithmetic in it can be
/// checked without a device — the same split `MeshOverlay` makes between
/// filling a batch and encoding one.
final class SplatQuads {
  /// Quads for every splat of one fixed [cloud].
  SplatQuads(SplatCloud cloud) : _cloud = cloud, lod = null;

  /// Draws a splat tree at [lod]'s budget instead of one fixed cloud: every
  /// time this would sort, the cut is chosen again first and the cut is what
  /// is sorted and drawn — see `splat_lod.dart`.
  SplatQuads.lod(SplatLod this.lod) : _cloud = _noSplats();

  static SplatCloud _noSplats() => SplatCloud(
    centers: Float32List(0),
    colors: Float32List(0),
    scales: Float32List(0),
    rotations: Float32List(0),
  );

  /// The tree and budget this draws from, or null for a fixed cloud.
  final SplatLod? lod;

  /// What is drawn: the cloud given, or the last cut [lod] chose.
  SplatCloud get cloud => _cloud;
  SplatCloud _cloud;

  /// The tree's page version and the budget at the last cut: either moving
  /// means a finer or coarser cut is on offer, so the next [build] sorts.
  int _sortedPageVersion = -1;
  int _sortedBudget = -1;

  /// How far the eye may travel before the cloud is sorted again, as a
  /// fraction of the distance between its nearest and farthest splat at the
  /// last sort.
  ///
  /// **Why a fraction of the cloud's own depth.** A move of `δ` changes the
  /// distance between the eye and any splat by at most `δ`, so two splats can
  /// only swap places if they were within `2δ` of each other; measured
  /// against the depth the sort quantised over, the default of 0.2 % is a
  /// few hundred of the sixteen-bit key's 65 536 steps — splats that close
  /// together are covering the same pixels at nearly the same depth, and
  /// which lands on top of the other is not something a viewer can see. Zero
  /// sorts on every move, the behaviour before this existed.
  double resortFraction = 0.002;

  final SplatSorter _sorter = SplatSorter();

  /// Where the eye was, and where the cloud was placed, at the last sort.
  /// Null until the first, and after [invalidateSort].
  Vector3? _sortedEye;

  /// The axis the last sort ordered along, or null when it ordered by
  /// distance — `P7`.
  Vector3? _sortedAxis;
  final Float64List _sortedModel = Float64List(16);
  bool _sortedWithModel = false;
  bool _sortedKeysOnly = false;

  /// Each splat's key in the cloud's own order, after a [build] with
  /// `keysOnly` — what `SplatGpuSort` orders. Only the first `cloud.count`
  /// entries mean anything.
  Uint32List get keys => _sorter.keys;

  /// How many times [build] has sorted. For the tests that hold it to not
  /// sorting on every frame.
  int get sorts => _sorts;
  int _sorts = 0;

  /// The vertex floats, refilled in place every time the camera moves.
  Float32List _vertices = Float32List(0);
  final Float32List _covariance = Float32List(6);

  /// How many vertices [vertices] currently holds.
  int vertexCount = 0;

  /// The quad vertices the last [build] wrote; only the first [vertexCount]
  /// are current, and the list may be replaced when it grows.
  Float32List get vertices => _vertices;

  /// Makes the next [build] sort, however little the eye moved — for a
  /// caller that has edited [cloud]'s centres in place.
  void invalidateSort() => _sortedEye = null;

  /// Fills the buffer for a camera at [eye] whose axes are [right] and [up],
  /// with the cloud placed in the world by [model] when it is given.
  ///
  /// Both axes are expected orthonormal, which is what a camera's own basis
  /// is. The camera's forward axis is not needed: the order is by distance
  /// from [eye], which a turn does not change — see `splat_sort.dart` —
  /// except through an orthographic [lens], whose order is depth along its
  /// axis.
  ///
  /// The quads are rebuilt every call, since their axes follow the camera's
  /// own; the sort, which is most of the cost, runs only when the eye has
  /// moved further than [resortFraction] allows or [model] has changed.
  ///
  /// With [sorted] false there is no sort at all and the quads come out in
  /// the cloud's own order — `N5`'s hashed splats, which the depth test
  /// orders. The last sort is kept, so going back to sorting re-sorts only if
  /// the eye has moved since.
  ///
  /// [lens] is the rest of the camera: with it each ellipse is the
  /// perspective one and is widened by [splatLowPass] on the screen, which
  /// is how [SplatContributor] always builds. Without it the covariance is
  /// projected onto [right] and [up] alone and nothing is added — the exact
  /// ellipse on the view axis, and a quad whose size is the splat's own, for
  /// a caller with no projection to hand.
  ///
  /// With [keysOnly] the sort stops at the keys — `H11`: the quads come out
  /// in the cloud's own order, [keys] holds each splat's key in that order,
  /// and the ordering is left to `SplatGpuSort`, whose index buffer the draw
  /// binds. [sorts] moves as it would, and says when that is owed again.
  void build({
    required Vector3 eye,
    required Vector3 right,
    required Vector3 up,
    Matrix4? model,
    bool sorted = true,
    bool keysOnly = false,
    SplatLens? lens,
  }) {
    // A tree's cut is chosen where the sort runs, so a hashed build still
    // sorts when the cut moves: the order and the cut have to agree.
    // `P7`: depth along the axis through an orthographic lens.
    final axis = lens != null && lens.isOrthographic ? lens.forward : null;
    if ((sorted || lod != null) && _needsSort(eye, model, axis, keysOnly)) {
      final lod = this.lod;
      if (lod != null) {
        // The cut is chosen by distance in the tree's own space, so the eye
        // is taken there once rather than every node taken to the world.
        _cloud = lod.choose(
          model == null ? eye : Matrix4.inverted(model).transformed3(eye),
        );
        _sortedPageVersion = lod.tree.pageVersion;
        _sortedBudget = lod.budget;
      }
      if (keysOnly) {
        _sorter.quantize(cloud, eye, model: model, axis: axis);
      } else {
        _sorter.sort(cloud, eye, model: model, axis: axis);
      }
      _sorts++;
      _sortedEye = eye.clone();
      _sortedAxis = axis?.clone();
      _sortedWithModel = model != null;
      _sortedKeysOnly = keysOnly;
      if (model != null) _sortedModel.setAll(0, model.storage);
    }
    final order = sorted && !keysOnly ? _sorter.order : null;
    final count = cloud.count;
    final needed = count * splatVerticesPerSplat * splatFloatsPerVertex;
    if (_vertices.length < needed) _vertices = Float32List(needed);

    // The camera's axes as the cloud's own space sees them, when it has one.
    // The ellipse is `[r; u] M Σ Mᵀ [r; u]ᵀ` for a cloud placed by `M`, and
    // that is the unplaced formula with `Mᵀr` and `Mᵀu` in place of `r` and
    // `u` — so the placement costs six dot products once, not a matrix
    // product per splat. The quad's own corners stay in world space, built
    // from the world `r` and `u` below.
    final m = model?.storage;
    final rx = m == null
        ? right.x
        : m[0] * right.x + m[1] * right.y + m[2] * right.z;
    final ry = m == null
        ? right.y
        : m[4] * right.x + m[5] * right.y + m[6] * right.z;
    final rz = m == null
        ? right.z
        : m[8] * right.x + m[9] * right.y + m[10] * right.z;
    final ux = m == null ? up.x : m[0] * up.x + m[1] * up.y + m[2] * up.z;
    final uy = m == null ? up.y : m[4] * up.x + m[5] * up.y + m[6] * up.z;
    final uz = m == null ? up.z : m[8] * up.x + m[9] * up.y + m[10] * up.z;
    final wrx = right.x, wry = right.y, wrz = right.z;
    final wux = up.x, wuy = up.y, wuz = up.z;

    // The view axis, in the world and in the cloud's space as above, when
    // there is a lens to lean the rows of `J` along it.
    final forward = lens?.forward;
    final wfx = forward?.x ?? 0.0;
    final wfy = forward?.y ?? 0.0;
    final wfz = forward?.z ?? 0.0;
    final fx = m == null ? wfx : m[0] * wfx + m[1] * wfy + m[2] * wfz;
    final fy = m == null ? wfy : m[4] * wfx + m[5] * wfy + m[6] * wfz;
    final fz = m == null ? wfz : m[8] * wfx + m[9] * wfy + m[10] * wfz;
    final leanX = lens == null ? 0.0 : splatLeanLimit * lens.tanHalfWidth;
    final leanY = lens == null ? 0.0 : splatLeanLimit * lens.tanHalfHeight;

    var at = 0;
    for (var n = 0; n < count; n++) {
      final i = order == null ? n : order[n];
      cloud.covarianceOf(i, _covariance);

      final lx = cloud.centers[i * 3];
      final ly = cloud.centers[i * 3 + 1];
      final lz = cloud.centers[i * 3 + 2];
      final cx = m == null ? lx : m[0] * lx + m[4] * ly + m[8] * lz + m[12];
      final cy = m == null ? ly : m[1] * lx + m[5] * ly + m[9] * lz + m[13];
      final cz = m == null ? lz : m[2] * lx + m[6] * ly + m[10] * lz + m[14];

      // Where the splat sits in the camera's frame, and so how far `J`'s rows
      // lean: `x/w` and `y/w` along the view axis, bounded as [splatLeanLimit]
      // says, and nothing for an orthographic lens, whose `w` does not move.
      // Its size in pixels is `focal / w` per world unit in the quad's plane.
      final double leanR, leanU, pixel;
      if (lens == null) {
        leanR = 0.0;
        leanU = 0.0;
        pixel = 0.0;
      } else {
        final tx = (cx - eye.x) * wrx + (cy - eye.y) * wry + (cz - eye.z) * wrz;
        final ty = (cx - eye.x) * wux + (cy - eye.y) * wuy + (cz - eye.z) * wuz;
        final tz = (cx - eye.x) * wfx + (cy - eye.y) * wfy + (cz - eye.z) * wfz;
        final w = lens.depthWeight * tz + lens.depthOffset;
        // Behind the eye nothing is drawn, and the divide means nothing.
        final ahead = w > 1e-6;
        leanR = ahead
            ? lens.depthWeight * (tx / w).clamp(-leanX, leanX).toDouble()
            : 0.0;
        leanU = ahead
            ? lens.depthWeight * (ty / w).clamp(-leanY, leanY).toDouble()
            : 0.0;
        pixel = ahead && lens.focal > 0.0 ? w / lens.focal : 0.0;
      }

      // The rows of `J`, rescaled to the quad's plane: right and up, each
      // leaned along the view axis by the splat's offset from it.
      final jrx = rx - leanR * fx, jry = ry - leanR * fy, jrz = rz - leanR * fz;
      final jux = ux - leanU * fx, juy = uy - leanU * fy, juz = uz - leanU * fz;

      // The 3D covariance seen from the camera: `J Σ Jᵀ`, the 2×2 the ellipse
      // comes from. Written out rather than multiplied as matrices because
      // two of the three rows of the result are never used.
      final sxx = _covariance[0], sxy = _covariance[1], sxz = _covariance[2];
      final syy = _covariance[3], syz = _covariance[4], szz = _covariance[5];

      // Σ·j1 and Σ·j2.
      final arx = sxx * jrx + sxy * jry + sxz * jrz;
      final ary = sxy * jrx + syy * jry + syz * jrz;
      final arz = sxz * jrx + syz * jry + szz * jrz;
      final aux = sxx * jux + sxy * juy + sxz * juz;
      final auy = sxy * jux + syy * juy + syz * juz;
      final auz = sxz * jux + syz * juy + szz * juz;

      // With the screen's low-pass filter added to the diagonal, taken from
      // pixels squared to the quad's world units squared.
      final dilation = splatLowPass * pixel * pixel;
      final a = jrx * arx + jry * ary + jrz * arz + dilation;
      final b = jrx * aux + jry * auy + jrz * auz;
      final d = jux * aux + juy * auy + juz * auz + dilation;

      // The 2×2's eigenvectors and the standard deviations along them. A
      // closed form rather than an iteration: for a symmetric 2×2 the whole
      // decomposition is a half-sum, a half-difference and one square root.
      final half = 0.5 * (a + d);
      final spread = math.sqrt(math.max(0.25 * (a - d) * (a - d) + b * b, 0.0));
      final major = math.max(half + spread, 0.0);
      final minor = math.max(half - spread, 0.0);

      // The major axis, in the camera's own 2D frame. When the off-diagonal is
      // nothing the ellipse is already axis-aligned and the general formula
      // divides by zero, so that case is taken directly.
      final double e1x, e1y;
      if (b.abs() < 1e-12) {
        e1x = a >= d ? 1.0 : 0.0;
        e1y = a >= d ? 0.0 : 1.0;
      } else {
        final vx = major - d;
        final length = math.sqrt(vx * vx + b * b);
        e1x = vx / length;
        e1y = b / length;
      }

      final sigma1 = math.sqrt(major) * splatReach;
      final sigma2 = math.sqrt(minor) * splatReach;

      // The two quad axes, back in world space.
      final axX = (e1x * sigma1) * wrx + (e1y * sigma1) * wux;
      final axY = (e1x * sigma1) * wry + (e1y * sigma1) * wuy;
      final axZ = (e1x * sigma1) * wrz + (e1y * sigma1) * wuz;
      final ayX = (-e1y * sigma2) * wrx + (e1x * sigma2) * wux;
      final ayY = (-e1y * sigma2) * wry + (e1x * sigma2) * wuy;
      final ayZ = (-e1y * sigma2) * wrz + (e1x * sigma2) * wuz;

      final r = cloud.colors[i * 4];
      final g = cloud.colors[i * 4 + 1];
      final bl = cloud.colors[i * 4 + 2];
      final alpha = cloud.colors[i * 4 + 3];

      // Two triangles over the four corners. The texture coordinate is the
      // corner's position in the Gaussian's own frame, in standard deviations,
      // which is what `splat.frag` evaluates its falloff from — so the corners
      // carry ±[splatReach] rather than the zero-to-one a texture would want.
      void corner(double sx, double sy) {
        _vertices[at] = cx + axX * sx + ayX * sy;
        _vertices[at + 1] = cy + axY * sx + ayY * sy;
        _vertices[at + 2] = cz + axZ * sx + ayZ * sy;
        _vertices[at + 3] = r;
        _vertices[at + 4] = g;
        _vertices[at + 5] = bl;
        _vertices[at + 6] = alpha;
        _vertices[at + 7] = sx * splatReach;
        _vertices[at + 8] = sy * splatReach;
        at += splatFloatsPerVertex;
      }

      corner(-1, -1);
      corner(1, -1);
      corner(1, 1);
      corner(-1, -1);
      corner(1, 1);
      corner(-1, 1);
    }

    vertexCount = count * splatVerticesPerSplat;
  }

  bool _needsSort(Vector3 eye, Matrix4? model, Vector3? axis, bool keysOnly) {
    final last = _sortedEye;
    if (last == null) return true;
    // Keys alone are not an order, and an order is not the keys in the
    // cloud's own order: moving between the two sorts again.
    if (keysOnly != _sortedKeysOnly) return true;
    final lod = this.lod;
    if (lod != null &&
        (lod.tree.pageVersion != _sortedPageVersion ||
            lod.budget != _sortedBudget)) {
      return true;
    }
    if ((model != null) != _sortedWithModel) return true;
    if (model != null) {
      final storage = model.storage;
      for (var k = 0; k < 16; k++) {
        if (storage[k] != _sortedModel[k]) return true;
      }
    }
    final sortedAxis = _sortedAxis;
    if ((axis != null) != (sortedAxis != null)) return true;
    if (axis != null && sortedAxis != null) {
      // Through an orthographic lens a move changes no order and a turn
      // does: turned by an angle θ, a splat's depth moves by up to the
      // cloud's extent times θ, held to the same fraction a move is. A tree's
      // cut still follows the eye, so a move re-sorts when there is one.
      if (sortedAxis.distanceTo(axis) > resortFraction) return true;
      if (lod == null) return false;
    }
    return last.distanceTo(eye) > resortFraction * _sorter.lastRange;
  }
}

/// How a cloud's overlapping splats are combined — `N5`.
///
/// A class with constants rather than an enum, so a value added in a minor
/// release does not break a `switch` written against it: [name] is what a
/// file or a snapshot writes, and [byName] reads it back.
final class SplatComposite {
  const SplatComposite._(this.name);

  /// [hashed] while a temporal resolve runs, [sorted] otherwise: the noise is
  /// only worth having when something averages it.
  static const SplatComposite automatic = SplatComposite._('automatic');

  /// Sorted back to front and alpha blended, the way a cloud has always been
  /// drawn. Exact in a single frame; costs a sort whenever the eye moves.
  static const SplatComposite sorted = SplatComposite._('sorted');

  /// Unsorted: each splat kept or dropped whole at a pixel against noise, with
  /// its opacity as the chance of keeping it, and written opaque with its
  /// depth. One frame of it is speckle; a temporal resolve averages it into
  /// the blended picture without the cloud ever being sorted.
  ///
  /// The cores come out as the sorted blend does. The faint tails come out
  /// darker: their kept pixels are sparse, and the resolve clips its history
  /// to each pixel's neighbourhood, which there often holds none of them.
  static const SplatComposite hashed = SplatComposite._('hashed');

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<SplatComposite> values = <SplatComposite>[
    automatic,
    sorted,
    hashed,
  ];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static SplatComposite? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name: what a file, a report or a snapshot
  /// writes for this value. Never renamed within a major.
  final String name;

  @override
  String toString() => 'SplatComposite.$name';
}

/// Draws a cloud into the scene pass.
final class SplatContributor extends PassContributor {
  /// A contributor drawing every splat of [cloud], under [node]'s transform
  /// when one is given.
  SplatContributor(
    SplatCloud cloud, {
    this.node,
    this.composite = SplatComposite.automatic,
  }) : quads = SplatQuads(cloud);

  /// Draws a splat tree at [lod]'s budget — the cut is chosen again each
  /// time the cloud is re-sorted, and pages [lod] asks for are drawn as they
  /// arrive. Off unless asked for: the plain constructor draws every splat.
  SplatContributor.lod(
    SplatLod lod, {
    this.node,
    this.composite = SplatComposite.automatic,
  }) : quads = SplatQuads.lod(lod);

  final ParticleInfoBlock _particleInfo = ParticleInfoBlock();
  final SplatHashInfoBlock _hashInfo = SplatHashInfoBlock();

  /// `FogInfo` as `contributor_eye.glsl` declares it for both splat stages:
  /// the fog's colour and density, the eye, the view axis and the lens.
  final Float32List _fog = Float32List(4);
  final Float32List _eye = Float32List(4);

  final Float32List _forward = Float32List(4);

  final Float32List _projection = Float32List(4);

  /// The quads the contributor builds and draws.
  final SplatQuads quads;

  /// Sorted, hashed, or whichever the frame's temporal setting calls for.
  SplatComposite composite;

  /// Whether a sorted cloud is ordered on the GPU where the device can —
  /// `H11`: compute and the `SplatSort` stages, which is WebGPU, and a cloud
  /// of at most [splatGpuSortLimit] splats. On by default. Off sorts on the
  /// CPU everywhere, which is the order the GPU's is held to; the picture is
  /// the same either way.
  bool gpuSort = true;

  /// The GPU sort for the device last drawn with, while it is the one used.
  SplatGpuSort? _gpu;

  /// [SplatQuads.sorts] when [_gpu] last dispatched.
  int _gpuSorted = -1;

  /// Whether the last [encode] drew through [_gpu]'s index buffer, which the
  /// reactive pass then draws through too.
  bool _drewGpuOrder = false;

  /// The node the cloud hangs from, when it has one: its world matrix places
  /// the cloud, and hiding it hides the cloud. Null draws [cloud] in world
  /// units as stored, which is what a PLY capture is.
  ///
  /// A glTF splat primitive belongs to the node that instantiates its mesh —
  /// `ModelSplat.node` names it — and the node's scale and rotation reach
  /// each splat's covariance, not only its centre, as the extension asks.
  final SceneNode? node;

  PipelineHandle? _pipeline;

  PipelineHandle? _hashedPipeline;

  /// The index sequence 0, 1, 2, … every draw in this engine needs — see
  /// `MeshOverlay._identityIndices`, which keeps the same sequence for the
  /// same reason: `CommandEncoder.draw` has no unindexed path, and a draw
  /// left with a vertex buffer and no index buffer bound draws nothing, with
  /// no refusal to say so.
  final IdentityIndices _identityIndices = IdentityIndices();

  /// The cloud's box in its own space, and the cloud it was measured on.
  Aabb3? _ownBounds;
  SplatCloud? _boundsOf;

  PipelineHandle? _reactivePipeline;

  /// **Blended and depth tested, but not depth written.** A splat is
  /// translucent everywhere, so writing its depth would hide the splats behind
  /// it — which is the whole of what back-to-front ordering exists to get
  /// right. Testing against what the opaque pass left is still wanted: a cloud
  /// behind a wall should be behind it.
  ///
  /// [BlendState.alphaBlend] because the fragment stage writes premultiplied
  /// colour — that state's source factor is `one` and not `sourceAlpha`, which
  /// is what composites a stack of translucent layers correctly in one pass.
  static const PassState _kSplatState = PassState(
    primitiveType: PrimitiveType.triangle,
    polygonMode: PolygonMode.fill,
    cullMode: CullMode.none,
    blend: BlendState.alphaBlend,
    depthWrite: false,
  );

  /// **Unblended and depth written**, which is the whole of `N5`: a hashed
  /// splat is either wholly here or not at all, so the depth test can decide
  /// which of the ones that survived is nearest, and the sort is not needed.
  static const PassState _kHashedState = PassState(
    primitiveType: PrimitiveType.triangle,
    polygonMode: PolygonMode.fill,
    cullMode: CullMode.none,
    blend: null,
    depthWrite: true,
  );

  /// What is drawn: the cloud given, or the cut last chosen from a tree.
  SplatCloud get cloud => quads.cloud;

  /// Whether the last frame drew this cloud in the GPU sort's order — what
  /// a test asks to know which of the two orders it is looking at.
  bool get didDrawGpuOrder => _drewGpuOrder;

  /// [_gpu] for [frame]'s device, made the first time it is asked for, or
  /// null where the CPU sorts.
  SplatGpuSort? _gpuSortFor(ContributorFrame frame, bool hashed) {
    final lod = quads.lod;
    final most = lod != null ? lod.budget : cloud.count;
    if (!gpuSort || hashed || most > splatGpuSortLimit) return null;
    final gpu = _gpu;
    if (gpu != null && identical(gpu.device, frame.device)) return gpu;
    final placed = SplatGpuSort.place(frame.device);
    if (placed == null) return null;
    gpu?.dispose();
    // A new device has none of the old one's order: the next build sorts.
    quads.invalidateSort();
    _gpuSorted = -1;
    return _gpu = placed;
  }

  @override
  void relinkShaders() {
    _pipeline = null;
    _hashedPipeline = null;
    _reactivePipeline = null;
    _gpu?.relink();
  }

  /// After the opaque scene, because every splat is translucent and has to
  /// land on top of whatever solid geometry is behind it.
  @override
  int get order => 100;

  @override
  bool get isActive =>
      // A tree has drawn nothing before its first cut, which is made in
      // encode; asking the cut would keep it from ever being made.
      (quads.lod != null || cloud.count > 0) &&
      (node?.isVisibleInHierarchy ?? true);

  /// Every splat's centre widened by [splatReach] times its largest scale —
  /// the furthest any corner of its quad lies from the centre, since the
  /// quad's half-axes are the projected covariance's, at most the largest
  /// of the three — and placed by [node]'s world matrix.
  ///
  /// Null for a tree: its cut is chosen in [encode], after the fit asks, and
  /// a box from the last cut could miss what this frame draws.
  @override
  Aabb3? boundsFor(ContributorBoundsContext context) {
    if (quads.lod != null) return null;
    final cloud = this.cloud;
    if (!identical(cloud, _boundsOf)) {
      _ownBounds = _measure(cloud);
      _boundsOf = cloud;
    }
    final own = _ownBounds!;
    final node = this.node;
    if (node == null) return Aabb3.copy(own);
    return Aabb3.copy(own)..transform(node.sceneMatrix);
  }

  static Aabb3 _measure(SplatCloud cloud) {
    final centers = cloud.centers;
    final scales = cloud.scales;
    final min = Vector3.all(double.infinity);
    final max = Vector3.all(double.negativeInfinity);
    for (var i = 0; i < cloud.count; i++) {
      final reach =
          splatReach *
          math.max(
            scales[i * 3].abs(),
            math.max(scales[i * 3 + 1].abs(), scales[i * 3 + 2].abs()),
          );
      for (var axis = 0; axis < 3; axis++) {
        final c = centers[i * 3 + axis];
        if (c - reach < min[axis]) min[axis] = c - reach;
        if (c + reach > max[axis]) max[axis] = c + reach;
      }
    }
    return Aabb3.minMax(min, max);
  }

  /// The splat nearest along the ray among those it passes through, as
  /// splat `element` of [cloud] under [node].
  ///
  /// **A splat is hit within one standard deviation of its largest axis**:
  /// a sphere that wide round its centre, placed and widened by [node]'s
  /// matrix, which is where a Gaussian is still above six tenths of its
  /// peak — the part of a splat that reads as the thing, not the haze
  /// [splatReach] lets the quad fade to. A splat whose alpha is under one
  /// step of eight bits draws nothing and is never hit. The distance is to
  /// where the ray enters that sphere. A tree is tested on the cut it last
  /// drew.
  @override
  ContributorHit? hitTest(ContributorHitContext context) {
    final cloud = this.cloud;
    final node = this.node;
    final model = node?.sceneMatrix.storage;
    // The largest of the node's scales widens every splat's sphere.
    final widen = model == null
        ? 1.0
        : math.sqrt(
            math.max(
              model[0] * model[0] + model[1] * model[1] + model[2] * model[2],
              math.max(
                model[4] * model[4] + model[5] * model[5] + model[6] * model[6],
                model[8] * model[8] +
                    model[9] * model[9] +
                    model[10] * model[10],
              ),
            ),
          );
    final o = context.ray.origin;
    final d = context.ray.direction;
    final centers = cloud.centers;
    final scales = cloud.scales;
    final colors = cloud.colors;
    var best = double.infinity;
    var found = -1;
    for (var i = 0; i < cloud.count; i++) {
      if (colors[i * 4 + 3] < 1.0 / 255.0) continue;
      final lx = centers[i * 3];
      final ly = centers[i * 3 + 1];
      final lz = centers[i * 3 + 2];
      final double x, y, z;
      if (model == null) {
        (x, y, z) = (lx, ly, lz);
      } else {
        x = model[0] * lx + model[4] * ly + model[8] * lz + model[12];
        y = model[1] * lx + model[5] * ly + model[9] * lz + model[13];
        z = model[2] * lx + model[6] * ly + model[10] * lz + model[14];
      }
      final r =
          widen *
          math.max(
            scales[i * 3].abs(),
            math.max(scales[i * 3 + 1].abs(), scales[i * 3 + 2].abs()),
          );
      final vx = x - o.x, vy = y - o.y, vz = z - o.z;
      final along = vx * d.x + vy * d.y + vz * d.z;
      final across2 = vx * vx + vy * vy + vz * vz - along * along;
      if (across2 > r * r) continue;
      final enter = along - math.sqrt(r * r - across2);
      final t = enter >= 0.0 ? enter : along;
      if (t < 0.0 || t >= best) continue;
      best = t;
      found = i;
    }
    if (found < 0) return null;
    return ContributorHit(
      this,
      node: node,
      element: found,
      distance: best,
      position: context.ray.origin + context.ray.direction * best,
      // The splat pass draws whole through a section cut, so its pick does.
      clippable: false,
    );
  }

  @override
  void encode(ContributorFrame frame) {
    final viewProjection = frame.viewProjection;
    final view = frame.view;
    if (viewProjection == null || view == null) return;

    // Looked up by name from the frame's own bundle, the arrangement
    // `ParticleContributor` uses: the vertex stage is shared with particles and
    // a caller should not have to know that, nor that the fragment stage is
    // called `Splat` and not `SplatFragment`. A missing name draws nothing
    // rather than throwing, because a backend whose bundle predates this row is
    // a backend that should still start.
    final hashed = switch (composite) {
      SplatComposite.automatic => frame.temporal,
      SplatComposite.sorted => false,
      SplatComposite.hashed => true,
      _ => throw UnsupportedError('no splat draw path for $composite'),
    };
    final vertexShader = frame.device.shaders['ParticleVertex'];
    final fragmentShader =
        frame.device.shaders[hashed ? 'SplatHashed' : 'Splat'];
    if (vertexShader == null || fragmentShader == null) return;

    // The camera's own basis, out of its world matrix: local +X is right and
    // +Y is up. Taken here rather than asked of the node, because
    // `CameraNode` publishes only the forward axis — which the quads do not
    // need, since the order is by distance.
    final camera = view.camera;
    final m = camera.sceneMatrix.storage;
    final right = Vector3(m[0], m[1], m[2])..normalize();
    final up = Vector3(m[4], m[5], m[6])..normalize();
    final eye = camera.readViewOrigin();
    final forward = Vector3(-m[8], -m[9], -m[10])..normalize();

    // The projection the frame draws with, recovered from the matrix it was
    // handed — `P = (P V) V⁻¹`, and `V⁻¹` is the camera's world matrix — so
    // a jittered or application-supplied one is followed as it is. Pixels
    // are the view's own, not the whole target's.
    final projection = viewProjection.multiplied(camera.sceneMatrix);
    final lens = SplatLens.of(
      projection,
      forward,
      frame.height * view.viewportFraction.height,
    );

    final gpu = _gpuSortFor(frame, hashed);
    quads.build(
      eye: eye,
      right: right,
      up: up,
      model: node?.sceneMatrix,
      sorted: !hashed,
      keysOnly: gpu != null,
      lens: lens,
    );
    _drewGpuOrder = false;
    if (quads.vertexCount == 0) return;

    // `H11`: the keys this build made, ordered on the GPU into the index
    // buffer the draw binds — dispatched only when the build sorted, so a
    // still camera costs nothing here either.
    if (gpu != null && quads.sorts != _gpuSorted) {
      gpu.sort(quads.keys, cloud.count, frameIndex: frame.frameIndex);
      _gpuSorted = quads.sorts;
    }
    final indices = gpu != null
        ? gpu.drawn(frame.frameIndex)!
        : _identityIndices.view(frame.device, quads.vertexCount);
    _drewGpuOrder = gpu != null;

    frame.encoder
      ..clearBindings()
      ..bindPipeline(
        hashed
            ? _hashedPipeline ??= frame.device.createPipelineFrom(
                PipelineDescriptor(
                  vertex: vertexShader,
                  fragment: fragmentShader,
                ),
              )
            : _pipeline ??= frame.device.createPipelineFrom(
                PipelineDescriptor(
                  vertex: vertexShader,
                  fragment: fragmentShader,
                ),
              ),
      );
    frame.state.invalidatePipeline();

    final bytes = ByteData.view(
      quads.vertices.buffer,
      quads.vertices.offsetInBytes,
      quads.vertexCount * splatFloatsPerVertex * 4,
    );

    _particleInfo.viewProjection.setAll(0, viewProjection.storage);
    frame.encoder
      ..setState(hashed ? _kHashedState : _kSplatState)
      ..bindVertexData(bytes, quads.vertexCount)
      ..bindIndexBuffer(
        indices,
        // The GPU sort writes 32-bit indices; the identity order is as wide
        // as the cloud needs.
        gpu != null
            ? IndexType.int32
            : IdentityIndices.typeFor(quads.vertexCount),
        quads.vertexCount,
      )
      ..bindBlock(vertexShader, _particleInfo);

    // **Fog, which both splat stages read and nothing bound.** An unbound
    // block reads as zeros, a density of zero is no fog, and so a cloud stood
    // out of the murk at full colour on every backend while the walls behind
    // it faded. WebGL2 was the one that said so, naming the block at the draw.
    final fog = frame.settings.fog;
    final color = fog.resolvedColor;
    _fog
      ..[0] = color.r
      ..[1] = color.g
      ..[2] = color.b
      ..[3] = fog.densityAt(eye.y);
    // And how fast it thins upwards, which the stages integrate along the
    // ray as the lit stages' `ApplyFog` does — `P5`.
    _eye
      ..[0] = eye.x
      ..[1] = eye.y
      ..[2] = eye.z
      ..[3] = fog.resolvedHeightFalloff;
    // Through an orthographic camera the fog is measured from the eye's
    // plane, along the axis — `P7`.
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
    if (hashed) {
      // The frame's slice of the engine's blue noise, the same slice the
      // post effects read; the eye and the view axis, from which each splat
      // measures the distance its offset into that noise is hashed from.
      // And the target's rows where row zero is its bottom, so the stage
      // reads the tile the right way up on WebGL2 too — `FragCoordFromTop`.
      _hashInfo.frame
        ..[0] = (frame.frameIndex % 32).toDouble()
        ..[1] = frame.device.framebufferOrigin == FramebufferOrigin.bottomLeft
            ? frame.height.toDouble()
            : 0.0;
      _hashInfo.eye
        ..[0] = eye.x
        ..[1] = eye.y
        ..[2] = eye.z;
      _hashInfo.forward
        ..[0] = forward.x
        ..[1] = forward.y
        ..[2] = forward.z;
      frame.encoder
        ..bindBlock(fragmentShader, _hashInfo)
        ..bindTexture(
          fragmentShader,
          'blue_noise_texture',
          EngineTables.of(frame.device).blueNoise,
          sampler: SamplerDescriptor.nearestClamp,
        );
    }
    frame.encoder.draw();
    frame.state.drawCalls++;
  }

  /// Marks the cloud reactive — `R4`: each splat by its own falloff and
  /// alpha, over the quads [encode] built for this frame's camera.
  ///
  /// Reused rather than rebuilt: the sort is the expensive half of a cloud,
  /// and the camera has not moved since the scene pass drew it.
  @override
  void encodeReactive(ReactiveFrame frame) {
    final vertexShader = frame.device.shaders['ParticleVertex'];
    final fragmentShader = frame.spriteStage;
    if (vertexShader == null || fragmentShader == null) return;
    if (quads.vertexCount == 0) return;

    final bytes = ByteData.view(
      quads.vertices.buffer,
      quads.vertices.offsetInBytes,
      quads.vertexCount * splatFloatsPerVertex * 4,
    );
    _particleInfo.viewProjection.setAll(0, frame.viewProjection.storage);
    frame.encoder
      ..clearBindings()
      ..bindPipeline(
        _reactivePipeline ??= frame.device.createPipelineFrom(
          PipelineDescriptor(vertex: vertexShader, fragment: fragmentShader),
        ),
      )
      ..setState(ReactiveFrame.state)
      ..bindVertexData(bytes, quads.vertexCount)
      ..bindIndexBuffer(
        // The scene pass's own order, already marked drawn this frame.
        (_drewGpuOrder ? _gpu?.indices : null) ??
            _identityIndices.view(frame.device, quads.vertexCount),
        _drewGpuOrder && _gpu?.indices != null
            ? IndexType.int32
            : IdentityIndices.typeFor(quads.vertexCount),
        quads.vertexCount,
      )
      ..bindBlock(vertexShader, _particleInfo);
    frame.bindSprite(fragmentShader, ReactiveShape.gaussian);
    frame.encoder.draw();
  }
}
