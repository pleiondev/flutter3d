#version 460 core

// SMAA 1x, second of three passes — `P1`: how far each pixel along an edge
// moves.
//
// From every pixel on an edge, a walk to both ends of the run it belongs
// to: the run ends where the edge stops or where an edge crosses it. Which
// side of each end a crossing stands on says what shape the staircase is —
// a step down, a step up, a U — and the line behind that shape, and this
// pixel's place along it, say how much of the pixel the line covers. That
// area is precomputed: the engine's `smaaArea` table, 16×16 texels for each
// pair of end codes, indexed by the square roots of the two distances.
//
// Red and green: the top edge's two shares, this pixel's and the one
// above's. Blue and alpha: the left edge's, this pixel's and the one to the
// left's. Corner rounding is `search.z`, off by default.
//
// **The diagonal search — 1.0.0-rc.3, off unless `search.y` asks.** A 45°
// edge is a staircase of one-pixel steps, a left edge and a top edge in
// turn along the diagonal, and the orthogonal search reads each step as a
// run one pixel long between two crossings: the shape the table smooths
// least. With the search on, an edge in a run of two or more such steps —
// four edges, left and top in turn, walked up to `search.y` steps each way
// along either slant — takes the shares the line through that run cuts off
// the pixels either side of it, in place of the table's: see
// [StairShares]. Analytic rather than the reference's second area table:
// a line's triangle across a step is a closed form.
//
// `flutter3d_cpu`'s `SmaaWeightsShader` is this, line for line.
//
// SMAA: Jimenez, Echevarria, Sousa and Gutierrez, Eurographics 2012. The
// reference implementation's notice (MIT, Copyright (C) 2013 Jorge Jimenez,
// Jose I. Echevarria, Belen Masia, Fernando Navarro and Diego Gutierrez) is
// in full in `smaa_edges.frag` beside this file.
precision highp float;

#include <lib/int_ops.glsl>

in vec2 v_uv;

out vec4 frag_color;

/// The first pass's edges: red across the left side, green across the top.
uniform sampler2D edges_texture;

/// The engine's `smaaArea` table, 80×80, filtered.
uniform sampler2D area_texture;

uniform SmaaInfo {
  /// x, y: one texel. z, w: the first pass's, unread here.
  vec4 params;
  /// x: the most pixels the second pass's search walks either way, one to
  /// sixty-four, nought for thirty-two. y: the most steps the diagonal
  /// search walks either way, one to sixteen, nought for none — 1.0.0-rc.3.
  /// z: how much of the blend a corner takes away, nought to one, nought for
  /// none — `SmaaSettings.cornerRounding` as one minus its hundredth,
  /// 1.0.0-rc.3. w: unclaimed.
  vec4 search;
}
smaa_info;

/// The most steps the diagonal search may walk either way: the loop's
/// constant bound, which `search.y` stops short of.
const int kSmaaDiagonalBound = 16;

/// How many steps this frame's diagonal search walks either way: nought,
/// the default, for none.
int DiagonalSteps() {
  float steps = smaa_info.search.y;
  return steps < 0.5 ? 0 : F3D_CLAMP_TRUNC(steps + 0.5, 1, kSmaaDiagonalBound);
}

/// Where edge [s] of a one-pixel staircase from [base] is. [falling] is
/// the slant that runs down to the right, otherwise up; an even [s] is a
/// left edge and an odd one a top edge, edge nought the left edge of
/// [base]. The falling stair's step m has its left edge at base + (m, m)
/// and its top edge below that; the rising stair's has both on
/// base + (m, −m).
vec2 StairAt(vec2 base, bool falling, float s) {
  float m = floor(s * 0.5);
  bool top = s - 2.0 * m > 0.5;
  return base + (falling ? vec2(m, top ? m + 1.0 : m) : vec2(m, -m));
}

bool EdgeAt(vec2 at, bool top) {
  vec4 e = textureLod(edges_texture, v_uv + at * smaa_info.params.xy, 0.0);
  return top ? e.g > 0.5 : e.r > 0.5;
}

bool StairEdge(vec2 base, bool falling, float s) {
  return EdgeAt(StairAt(base, falling, s), s - 2.0 * floor(s * 0.5) > 0.5);
}

/// How the stair goes on past its end edge [s], walking [way]: one for a
/// riser two pixels tall (a slope steeper than the stair's), minus one for
/// a tread two pixels long (shallower), nought for neither.
float StairJog(vec2 base, bool falling, float s, float way) {
  vec2 at = StairAt(base, falling, s);
  if (s - 2.0 * floor(s * 0.5) < 0.5) {
    float riser = falling ? way : -way;
    return EdgeAt(at + vec2(0.0, riser), false) ? 1.0 : 0.0;
  }
  return EdgeAt(at + vec2(way, 0.0), true) ? -1.0 : 0.0;
}

/// The two shares across edge [s0] of the stair from [base], the near one
/// for the pixel the edge is the left or top side of and the far one for
/// its neighbour, in xy; z one where the edge is in a run of four or more
/// — two whole steps — walking [steps] steps each way, nought where it is
/// not. Three is the corner every step of a shallower slope makes, a tread,
/// the riser and the next tread, and is left to the orthogonal search.
///
/// Along a run the true line drifts from one side of the steps to the
/// other, which is what the jogs at its two ends say: both risers, a slope
/// steeper than 45°; both treads, shallower; anything else, a line through
/// the steps' midpoints. The share each side is the triangle the line
/// cuts off a pixel, `(1 − c)²/2` and `c²/2` for the line's place c across
/// the step, a straight 45° line's eighth at the middle.
vec3 StairShares(vec2 base, bool falling, float s0, int steps) {
  float forward = 0.0;
  for (int k = 1; k <= 2 * kSmaaDiagonalBound; k++) {
    if (k > 2 * steps) break;
    if (!StairEdge(base, falling, s0 + float(k))) break;
    forward += 1.0;
  }
  float backward = 0.0;
  for (int k = 1; k <= 2 * kSmaaDiagonalBound; k++) {
    if (k > 2 * steps) break;
    if (!StairEdge(base, falling, s0 - float(k))) break;
    backward += 1.0;
  }
  float count = forward + backward + 1.0;
  if (count < 3.5) return vec3(0.0);
  float ahead = StairJog(base, falling, s0 + forward, 1.0);
  float behind = StairJog(base, falling, s0 - backward, -1.0);
  float sweep = ahead == behind ? (falling ? ahead : -ahead) : 0.0;
  float t = (backward + 0.5) / count;
  float cut = sweep == 0.0 ? 0.5 : (sweep > 0.0 ? t : 1.0 - t);
  float over = 0.5 * (1.0 - cut) * (1.0 - cut);
  float under = 0.5 * cut * cut;
  bool top = s0 - 2.0 * floor(s0 * 0.5) > 0.5;
  // Rising, a left edge's sides trade places: its pixel is the stair's
  // lower one.
  vec2 shares = top ? vec2(under, over)
                    : (falling ? vec2(over, under) : vec2(under, over));
  return vec3(shares, 1.0);
}

/// The most pixels a search may walk from the one it starts at, either way:
/// the loops' constant bound, which `search.x` stops short of.
const int kSmaaSearchBound = 64;

/// How far this frame's searches walk: `search.x`, or thirty-two, SMAA's
/// ultra preset and what this pass always walked, when it is nought.
int MaxSearch() {
  float steps = smaa_info.search.x;
  return steps < 0.5 ? 32 : F3D_CLAMP_TRUNC(steps + 0.5, 1, kSmaaSearchBound);
}

vec4 Edges(vec2 offset) {
  return textureLod(edges_texture, v_uv + offset * smaa_info.params.xy, 0.0);
}

/// The table's texel for the two ends' codes and the square roots of the
/// two distances, filtered between square roots.
vec2 Area(float first, float last, float codeFirst, float codeLast) {
  vec2 at = (16.0 * vec2(codeFirst, codeLast) + sqrt(vec2(first, last)) + 0.5) /
            80.0;
  return textureLod(area_texture, at, 0.0).rg;
}

/// The share of a run's blend that stays where the run ends at a corner:
/// the reference's `SMAADetectHorizontalCornerPattern` and its vertical twin.
/// [near] is the nearer end's turn to take the rounding, so a pixel in the
/// middle of a long line is not softened twice. [first] and [last] are the
/// ends' offsets as the search found them. Nought strength is one, whatever
/// the edges beside say.
vec2 CornerShares(bool horizontal, float first, float last) {
  float strength = clamp(smaa_info.search.z, 0.0, 1.0);
  if (strength <= 0.0) return vec2(1.0);
  vec2 leftRight = step(vec2(first, last), vec2(last, first));
  vec2 rounding = strength * leftRight / (leftRight.x + leftRight.y);
  vec2 factor = vec2(1.0);
  if (horizontal) {
    factor.x -= rounding.x * Edges(vec2(-first, 1.0)).r;
    factor.x -= rounding.y * Edges(vec2(last + 1.0, 1.0)).r;
    factor.y -= rounding.x * Edges(vec2(-first, -2.0)).r;
    factor.y -= rounding.y * Edges(vec2(last + 1.0, -2.0)).r;
  } else {
    factor.x -= rounding.x * Edges(vec2(1.0, -first)).g;
    factor.x -= rounding.y * Edges(vec2(1.0, last + 1.0)).g;
    factor.y -= rounding.x * Edges(vec2(-2.0, -first)).g;
    factor.y -= rounding.y * Edges(vec2(-2.0, last + 1.0)).g;
  }
  return clamp(factor, 0.0, 1.0);
}

void main() {
  vec4 here = Edges(vec2(0.0));
  vec4 weights = vec4(0.0);
  int maxSearch = MaxSearch();
  int diagonal = DiagonalSteps();
  // The top edge is edge one of the falling stair whose left edge is the
  // pixel above's, and of the rising stair whose left edge is this one's.
  vec3 topStair = vec3(0.0);
  if (diagonal > 0 && here.g > 0.5) {
    topStair = StairShares(vec2(0.0, -1.0), true, 1.0, diagonal);
    if (topStair.z < 0.5) {
      topStair = StairShares(vec2(0.0), false, 1.0, diagonal);
    }
  }
  vec3 leftStair = vec3(0.0);
  if (diagonal > 0 && here.r > 0.5) {
    leftStair = StairShares(vec2(0.0), true, 0.0, diagonal);
    if (leftStair.z < 0.5) {
      leftStair = StairShares(vec2(0.0), false, 0.0, diagonal);
    }
  }

  if (topStair.z > 0.5) {
    weights.rg = topStair.xy;
  } else if (here.g > 0.5) {
    // Along a top edge, to the left: an end where this pixel's own left
    // side is crossed, or where the next one has no top edge.
    int first = maxSearch;
    for (int i = 0; i < kSmaaSearchBound; i++) {
      if (i >= maxSearch) break;
      if (Edges(vec2(-float(i), 0.0)).r > 0.5 ||
          Edges(vec2(-float(i) - 1.0, 0.0)).g < 0.5) {
        first = i;
        break;
      }
    }
    int last = maxSearch;
    for (int i = 0; i < kSmaaSearchBound; i++) {
      if (i >= maxSearch) break;
      vec4 next = Edges(vec2(float(i) + 1.0, 0.0));
      if (next.r > 0.5 || next.g < 0.5) {
        last = i;
        break;
      }
    }
    // A crossing on the near side of the edge counts three, on the far
    // side one: the codes the bilinear fetch of the reference gives.
    float f = float(first);
    float l = float(last);
    float codeFirst = first == maxSearch
                          ? 0.0
                          : 3.0 * Edges(vec2(-f, 0.0)).r +
                                Edges(vec2(-f, -1.0)).r;
    float codeLast = last == maxSearch
                         ? 0.0
                         : 3.0 * Edges(vec2(l + 1.0, 0.0)).r +
                               Edges(vec2(l + 1.0, -1.0)).r;
    weights.rg = Area(f, l, codeFirst, codeLast) * CornerShares(true, f, l);
  }

  if (leftStair.z > 0.5) {
    weights.ba = leftStair.xy;
  } else if (here.r > 0.5) {
    // Along a left edge, upwards and then down.
    int first = maxSearch;
    for (int i = 0; i < kSmaaSearchBound; i++) {
      if (i >= maxSearch) break;
      if (Edges(vec2(0.0, -float(i))).g > 0.5 ||
          Edges(vec2(0.0, -float(i) - 1.0)).r < 0.5) {
        first = i;
        break;
      }
    }
    int last = maxSearch;
    for (int i = 0; i < kSmaaSearchBound; i++) {
      if (i >= maxSearch) break;
      vec4 next = Edges(vec2(0.0, float(i) + 1.0));
      if (next.g > 0.5 || next.r < 0.5) {
        last = i;
        break;
      }
    }
    float f = float(first);
    float l = float(last);
    float codeFirst = first == maxSearch
                          ? 0.0
                          : 3.0 * Edges(vec2(0.0, -f)).g +
                                Edges(vec2(-1.0, -f)).g;
    float codeLast = last == maxSearch
                         ? 0.0
                         : 3.0 * Edges(vec2(0.0, l + 1.0)).g +
                               Edges(vec2(-1.0, l + 1.0)).g;
    weights.ba = Area(f, l, codeFirst, codeLast) * CornerShares(false, f, l);
  }

  frag_color = weights;
}
