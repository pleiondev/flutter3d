/// `smaa_edges.frag`, `smaa_weights.frag` and `smaa_blend.frag`: SMAA 1x —
/// `P1` — line for line, so the software backend smooths the same edges by
/// the same amounts as the GPUs.
///
/// Three passes over the finished picture. The first marks where the luma
/// steps: red for a step across a pixel's left side, green across its top.
/// The second walks along each marked edge to both of its ends, reads which
/// sides of each end a crossing edge stands on, and looks up in the engine's
/// area table how much of this pixel the line behind the staircase covers.
/// The third moves each pixel that far towards its neighbour across the
/// edge.
///
/// The diagonal search, since 1.0.0-rc.3 and only while
/// `SmaaSettings.diagonalSteps` asks: an edge in a run of one-pixel steps
/// takes the shares the line through the run cuts off, in closed form
/// where the paper samples a second table. The corner rounding of the
/// paper is not here, on either side of the backend boundary.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';

/// How far a search walks from the one pixel it starts at, either way, when
/// the frame does not say: `MaxSearch` in the GLSL reads nought as this.
/// `SmaaSettings.searchSteps` says otherwise, one to sixty-four.
const int kSmaaMaxSearch = 32;

/// `kSmaaDiagonalBound` in the GLSL: the most steps the diagonal search
/// walks either way, whatever `SmaaSettings.diagonalSteps` asks.
const int smaaDiagonalBound = 16;

/// `Luma` in `smaa_edges.frag`: Rec. 709 weights on the encoded picture.
double _luma(Vector4 c) => 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z;

/// GLSL's `step(edge, x)`.
double _step(double edge, double x) => x < edge ? 0.0 : 1.0;

/// `smaa_edges.frag`.
final class SmaaEdgesShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `SmaaEdges`.
  const SmaaEdgesShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final source = b.textures['source_texture'];
    if (source == null) return Vector4.zero();
    final params = b.vec4('SmaaInfo', 'params', Vector4(0.0, 0.0, 0.1, 2.0));
    double at(double dx, double dy) =>
        _luma(source.sample(v[0] + dx * params.x, v[1] + dy * params.y));

    final middle = at(0.0, 0.0);
    final left = at(-1.0, 0.0);
    final top = at(0.0, -1.0);
    final deltaLeft = (middle - left).abs();
    final deltaTop = (middle - top).abs();
    var edgeLeft = _step(params.z, deltaLeft);
    var edgeTop = _step(params.z, deltaTop);
    if (edgeLeft + edgeTop == 0.0) return Vector4.zero();

    // Local contrast adaptation: a step is not an edge when a much larger
    // one sits right beside it, which is what keeps the inside of a
    // high-contrast texture from being smoothed as a staircase.
    final right = (middle - at(1.0, 0.0)).abs();
    final bottom = (middle - at(0.0, 1.0)).abs();
    final leftLeft = (left - at(-2.0, 0.0)).abs();
    final topTop = (top - at(0.0, -2.0)).abs();
    final largest = math.max(
      math.max(math.max(deltaLeft, deltaTop), math.max(right, bottom)),
      math.max(leftLeft, topTop),
    );
    edgeLeft *= _step(largest, params.w * deltaLeft);
    edgeTop *= _step(largest, params.w * deltaTop);
    return Vector4(edgeLeft, edgeTop, 0.0, 0.0);
  }
}

/// `smaa_weights.frag`.
final class SmaaWeightsShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `SmaaWeights`.
  const SmaaWeightsShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final edges = b.textures['edges_texture'];
    final area = b.textures['area_texture'];
    if (edges == null || area == null) return Vector4.zero();
    final params = b.vec4('SmaaInfo', 'params', Vector4.zero());
    // `MaxSearch` in the GLSL: thirty-two when nought, else one to
    // sixty-four.
    final steps = b.vec4('SmaaInfo', 'search', Vector4.zero()).x;
    final maxSearch = steps < 0.5
        ? kSmaaMaxSearch
        : (steps + 0.5).floor().clamp(1, 64);
    // Red: an edge across the left side. Green: across the top.
    Vector4 e(int dx, int dy) =>
        edges.sample(v[0] + dx * params.x, v[1] + dy * params.y);

    final here = e(0, 0);
    final weights = Vector4.zero();

    // `CornerShares` in the GLSL — 1.0.0-rc.3: the share of a run's blend
    // that stays at a corner, one when the strength is nought.
    final cornerStrength = b
        .vec4('SmaaInfo', 'search', Vector4.zero())
        .z
        .clamp(0.0, 1.0);
    Vector2 corner(bool horizontal, int first, int last) {
      if (cornerStrength <= 0.0) return Vector2(1.0, 1.0);
      final nearFirst = first <= last ? 1.0 : 0.0;
      final nearLast = last <= first ? 1.0 : 0.0;
      final total = nearFirst + nearLast;
      final ra = cornerStrength * nearFirst / total;
      final rb = cornerStrength * nearLast / total;
      final a = first;
      final z = last + 1;
      final double x;
      final double y;
      if (horizontal) {
        x = 1.0 - ra * e(-a, 1).x - rb * e(z, 1).x;
        y = 1.0 - ra * e(-a, -2).x - rb * e(z, -2).x;
      } else {
        x = 1.0 - ra * e(1, -a).y - rb * e(1, z).y;
        y = 1.0 - ra * e(-2, -a).y - rb * e(-2, z).y;
      }
      return Vector2(x.clamp(0.0, 1.0), y.clamp(0.0, 1.0));
    }

    // `DiagonalSteps`, `StairEdge`, `StairJog` and `StairShares` in the
    // GLSL — 1.0.0-rc.3.
    final diagonalAsked = b.vec4('SmaaInfo', 'search', Vector4.zero()).y;
    final diagonal = diagonalAsked < 0.5
        ? 0
        : (diagonalAsked + 0.5).floor().clamp(1, smaaDiagonalBound);
    // Where edge [s] of a stair from (bx, by) is: the falling stair's step
    // m has its left edge at (m, m) and its top edge below that; the rising
    // stair's has both on (m, −m).
    (int, int) stairAt(int bx, int by, bool falling, int s) {
      final m = (s / 2).floor();
      final top = s - 2 * m == 1;
      return (bx + m, falling ? by + (top ? m + 1 : m) : by - m);
    }

    bool edgeAt(int x, int y, bool top) {
      final edge = e(x, y);
      return top ? edge.y > 0.5 : edge.x > 0.5;
    }

    bool stairEdge(int bx, int by, bool falling, int s) {
      final (x, y) = stairAt(bx, by, falling, s);
      return edgeAt(x, y, s.isOdd);
    }

    // How the stair goes on past its end edge [s], walking [way]: one for
    // a riser two pixels tall (a slope steeper than the stair's), minus one
    // for a tread two pixels long (shallower), nought for neither.
    int stairJog(int bx, int by, bool falling, int s, int way) {
      final (x, y) = stairAt(bx, by, falling, s);
      if (s.isEven) {
        final riser = falling ? way : -way;
        return edgeAt(x, y + riser, false) ? 1 : 0;
      }
      return edgeAt(x + way, y, true) ? -1 : 0;
    }

    // The two shares across edge [s0] of the stair from (bx, by): the near
    // one for the pixel the edge is the left or top side of, the far one
    // for its neighbour; null where the edge is not in a run of four.
    Vector2? stairShares(int bx, int by, bool falling, int s0) {
      var forward = 0;
      for (var k = 1; k <= 2 * diagonal; k++) {
        if (!stairEdge(bx, by, falling, s0 + k)) break;
        forward++;
      }
      var backward = 0;
      for (var k = 1; k <= 2 * diagonal; k++) {
        if (!stairEdge(bx, by, falling, s0 - k)) break;
        backward++;
      }
      final count = forward + backward + 1;
      if (count < 4) return null;
      final ahead = stairJog(bx, by, falling, s0 + forward, 1);
      final behind = stairJog(bx, by, falling, s0 - backward, -1);
      final sweep = ahead == behind ? (falling ? ahead : -ahead) : 0;
      final t = (backward + 0.5) / count;
      final cut = sweep == 0 ? 0.5 : (sweep > 0 ? t : 1.0 - t);
      final over = 0.5 * (1.0 - cut) * (1.0 - cut);
      final under = 0.5 * cut * cut;
      // Rising, a left edge's sides trade places: its pixel is the
      // stair's lower one.
      return falling || s0.isOdd
          ? Vector2(s0.isOdd ? under : over, s0.isOdd ? over : under)
          : Vector2(under, over);
    }

    final topShares = diagonal > 0 && here.y > 0.5
        ? stairShares(0, -1, true, 1) ?? stairShares(0, 0, false, 1)
        : null;
    final leftShares = diagonal > 0 && here.x > 0.5
        ? stairShares(0, 0, true, 0) ?? stairShares(0, 0, false, 0)
        : null;
    if (topShares != null) {
      weights
        ..x = topShares.x
        ..y = topShares.y;
    } else if (here.y > 0.5) {
      // Along a top edge, to the left: an end where this pixel's own left
      // side is crossed, or where the next one has no top edge.
      var first = maxSearch;
      for (var i = 0; i < maxSearch; i++) {
        if (e(-i, 0).x > 0.5 || e(-i - 1, 0).y < 0.5) {
          first = i;
          break;
        }
      }
      var last = maxSearch;
      for (var i = 0; i < maxSearch; i++) {
        final next = e(i + 1, 0);
        if (next.x > 0.5 || next.y < 0.5) {
          last = i;
          break;
        }
      }
      // A crossing on the near side of the edge counts three, on the far
      // side one: the codes the bilinear fetch of the reference gives.
      final codeFirst = first == maxSearch
          ? 0.0
          : 3.0 * e(-first, 0).x + e(-first, -1).x;
      final codeLast = last == maxSearch
          ? 0.0
          : 3.0 * e(last + 1, 0).x + e(last + 1, -1).x;
      final share =
          _area(area, first, last, codeFirst, codeLast).clone()
            ..multiply(corner(true, first, last));
      weights
        ..x = share.x
        ..y = share.y;
    }

    if (leftShares != null) {
      weights
        ..z = leftShares.x
        ..w = leftShares.y;
    } else if (here.x > 0.5) {
      // Along a left edge, upwards and then down.
      var first = maxSearch;
      for (var i = 0; i < maxSearch; i++) {
        if (e(0, -i).y > 0.5 || e(0, -i - 1).x < 0.5) {
          first = i;
          break;
        }
      }
      var last = maxSearch;
      for (var i = 0; i < maxSearch; i++) {
        final next = e(0, i + 1);
        if (next.y > 0.5 || next.x < 0.5) {
          last = i;
          break;
        }
      }
      final codeFirst = first == maxSearch
          ? 0.0
          : 3.0 * e(0, -first).y + e(-1, -first).y;
      final codeLast = last == maxSearch
          ? 0.0
          : 3.0 * e(0, last + 1).y + e(-1, last + 1).y;
      final share =
          _area(area, first, last, codeFirst, codeLast).clone()
            ..multiply(corner(false, first, last));
      weights
        ..z = share.x
        ..w = share.y;
    }
    return weights;
  }

  /// `Area` in the GLSL: the table's texel for the two ends' codes and the
  /// square roots of the two distances, filtered between square roots.
  static Vector2 _area(
    BoundTexture area,
    int first,
    int last,
    double codeFirst,
    double codeLast,
  ) {
    const cell = 16.0;
    const size = 80.0;
    final u = (cell * codeFirst + math.sqrt(first) + 0.5) / size;
    final w = (cell * codeLast + math.sqrt(last) + 0.5) / size;
    final texel = area.sample(u, w);
    return Vector2(texel.x, texel.y);
  }
}

/// `smaa_blend.frag`.
final class SmaaBlendShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `SmaaBlend`.
  const SmaaBlendShader();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final source = b.textures['source_texture'];
    final blend = b.textures['blend_texture'];
    if (source == null) return Vector4(0.0, 0.0, 0.0, 1.0);
    if (blend == null) return source.sample(v[0], v[1]);
    final params = b.vec4('SmaaInfo', 'params', Vector4.zero());

    // What the four sides of this pixel ask of it: right and bottom are the
    // neighbours' far shares, top and left this pixel's own near ones.
    final right = blend.sample(v[0] + params.x, v[1]).w;
    final bottom = blend.sample(v[0], v[1] + params.y).y;
    final mine = blend.sample(v[0], v[1]);
    final top = mine.x;
    final left = mine.z;
    if (right + bottom + top + left < 1e-5) return source.sample(v[0], v[1]);

    final across = math.max(right, left) > math.max(bottom, top);
    final double toward;
    final double away;
    final Vector4 first;
    final Vector4 second;
    if (across) {
      toward = right;
      away = left;
      first = source.sample(v[0] + right * params.x, v[1]);
      second = source.sample(v[0] - left * params.x, v[1]);
    } else {
      toward = bottom;
      away = top;
      first = source.sample(v[0], v[1] + bottom * params.y);
      second = source.sample(v[0], v[1] - top * params.y);
    }
    final total = toward + away;
    return first * (toward / total) + second * (away / total);
  }
}
