import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:vector_math/vector_math.dart';

import 'fluid_medium.dart';
import 'fluid_solver.dart';
import 'shape_solves.dart';
import 'vessel_shape.dart';

/// The waves on a liquid's free surface in a vessel of any shape: how far
/// the surface stands off the plane it settles to, and how that moves.
///
/// **The modes of the vessel, worked out rather than assumed.** Small waves
/// on a liquid of depth h are sums of shapes φ that satisfy ∇²φ = −k²φ over
/// the surface and meet the wall square (∂φ/∂n = 0), each ringing at its own
/// frequency, ω² = (gk + σk³/ρ)·tanh(kh): gravity and surface tension pulling
/// it back, the depth holding it. In a round vessel those shapes are Bessel
/// functions and the k are known zeros; in any other they are whatever the
/// outline makes them. So the surface is laid out as a grid over the plane's
/// cut through the vessel, its Laplacian with the wall's condition is built
/// on the cells inside, and its lowest [modeCount] shapes and k² are found by
/// Lanczos. A round vessel gets its Bessel modes back to a few per cent,
/// which is the test that this is the same physics.
///
/// **Volume stays by construction.** Every shape but the flat one averages
/// to nought over the surface, and the flat one is never kept, so no wave
/// adds or takes away liquid.
///
/// **Viscosity damps them**, twice over. Most of it is lost in the thin
/// layer where the liquid slides past the wall, and for the first mode of a
/// round vessel the measured rate is Stephens and Dodge's,
/// ζ = 0.83·√(ν / √(gR³))·[1 + 0.318 / sinh(1.84h/R)·(1 + (1 − h/R) /
/// cosh(1.84h/R))]; a boundary layer is √(2ν/ω) thick, so a mode n's decay
/// rate goes as the root of its frequency. The rest is lost in the bulk,
/// 2νk², which is what quickly kills short ripples. A vessel that is not
/// round is given the radius of the round one with its surface's area.
final class FreeSurface {
  /// The surface of [medium] on a grid [cells] across, keeping the
  /// [modeCount] lowest shapes; 40 cells and 12 shapes unless given.
  FreeSurface({required this.medium, this.cells = 40, this.modeCount = 12});

  /// The liquid at the surface: the top one, when there are layers.
  FluidMedium medium;

  /// How many cells the grid has across its wider side.
  final int cells;

  /// How many of the lowest shapes are kept.
  final int modeCount;

  /// How far the plane may turn, radians, before the modes are found again.
  static const double reuseTurn = 0.05;

  /// Where a cross-section's modes are worked out: at once by default, or
  /// elsewhere, by a solver that answers null until it has them — the
  /// surface then keeps the modes it has.
  LiquidShapeSolver shapes = LiquidShapeSolver.immediate;

  _Grid? _grid;
  List<Float64List> _modes = const [];
  Float64List _k2 = Float64List(0);
  Float64List _amplitude = Float64List(0);
  Float64List _rate = Float64List(0);
  Float64List? _field;

  /// The plane the surface settles to, in the vessel's frame: its normal and
  /// height along it, as last laid out.
  Vector3 get up => _grid?.up ?? Vector3(0, 1, 0);

  /// The plane's height along [up], in metres.
  double get height => _grid?.height ?? 0.0;

  /// The surface's area, square metres.
  double get area => _grid == null ? 0.0 : _grid!.count * _grid!.cell2;

  /// How much liquid the waves hold above the plane, cubic metres: nought,
  /// since no mode but the flat one has any, and that one is never kept.
  /// For a test to hold the surface to.
  double get displacedVolume {
    final grid = _grid;
    if (grid == null || _modes.isEmpty) return 0.0;
    return _heights().fold(0.0, (sum, h) => sum + h) * grid.cell2;
  }

  /// The wavenumbers of the modes kept, lowest first.
  List<double> get wavenumbers => [for (final k2 in _k2) math.sqrt(k2)];

  /// Lays the surface out over the plane `up · p = height` through [shape],
  /// keeping the liquid where it was: the waves there are carried over, and
  /// a plane that has turned or moved leaves them that much further from it.
  ///
  /// A plane that has turned by less than [reuseTurn] and moved by less than
  /// half a cell keeps the modes it has: the cut has hardly changed shape,
  /// and the modes are what cost time to find. Only the liquid left behind
  /// by the move is added to the waves.
  void layOut(VesselShape shape, Vector3 up, double height) {
    // What landed on the old grid is laid on its modes before they go.
    if (_modes.isNotEmpty) _applyLandings();
    final old = _grid;
    if (old != null &&
        _modes.isNotEmpty &&
        1.0 - old.up.dot(up.normalized()) < 0.5 * reuseTurn * reuseTurn &&
        (height - old.height).abs() < 0.5 * old.cell) {
      final moved = old.movedTo(up, height);
      final behind = Float64List(moved.count);
      for (var i = 0; i < moved.count; i++) {
        final p = moved.point(i);
        behind[i] = -(old.up.dot(p) - old.height);
      }
      _grid = moved;
      final added = _project(behind);
      for (var n = 0; n < added.length; n++) {
        _amplitude[n] += added[n];
      }
      _field = null;
      return;
    }
    final grid = _Grid.cut(shape, up, height, cells);
    final SurfaceModes? solved;
    if (grid.count < 6) {
      solved = null;
    } else {
      solved = shapes.surfaceModes(
        SurfaceModesRequest(
          columns: grid.columns,
          rows: grid.rows,
          cell: grid.cell,
          index: grid.index,
          count: modeCount,
        ),
      );
      // Not worked out yet: the surface rings on the grid it has until
      // they are.
      if (solved == null && old != null && _modes.isNotEmpty) return;
    }
    final oldHeights = old == null ? null : _heights();
    final oldRates = old == null ? null : _sumModes(_rate);
    _grid = grid;
    _field = null;
    if (solved == null) {
      _modes = const [];
      _k2 = Float64List(0);
      _amplitude = Float64List(0);
      _rate = Float64List(0);
      return;
    }
    _modes = solved.shapes;
    _k2 = solved.k2;
    // The liquid stays: what stood off the old plane stands off the new one
    // by that, less how far the new plane is above the old one there.
    final heights = Float64List(grid.count);
    final rates = Float64List(grid.count);
    for (var i = 0; i < grid.count; i++) {
      final p = grid.point(i);
      if (old != null) {
        heights[i] = old.sample(oldHeights!, p) - (old.up.dot(p) - old.height);
        rates[i] = old.sample(oldRates!, p);
      }
    }
    _amplitude = _project(heights);
    _rate = _project(rates);
  }

  /// Moves the waves on by [dt] seconds under gravity [g], over a liquid
  /// [depth] deep on average: each mode exactly, as the damped oscillator it
  /// is, so any step is stable. The ringing is [solver]'s, the reference's
  /// unless a `LiquidBody` stepped by a `FluidWorld` passes the world's.
  void step(
    double dt, {
    required double g,
    required double depth,
    FluidSolver solver = const DartFluid(),
  }) {
    _depth = depth;
    if (_modes.isEmpty) return;
    _applyLandings();
    // Still water stays still: nothing to ring.
    var still = true;
    for (var n = 0; n < _amplitude.length && still; n++) {
      still = _amplitude[n] == 0.0 && _rate[n] == 0.0;
    }
    if (still) return;
    _norm(0);
    _omega2 = Float64List(_modes.length);
    _decay = Float64List(_modes.length);
    solver.ringModes(
      ModeRinging(
        k2: _k2,
        norms: _norms,
        amplitude: _amplitude,
        rate: _rate,
        omega2: _omega2,
        decay: _decay,
        dt: dt,
        g: g,
        depth: depth,
        area: area,
        medium: medium,
      ),
    );
    _field = null;
  }

  Float64List _omega2 = Float64List(0);
  Float64List _decay = Float64List(0);

  /// The force the waves put on the vessel, newtons, in its frame, for a
  /// liquid of [density]: the liquid's centre of mass moves as the surface
  /// rocks, and what moves it pushes back on the glass. Each mode shifts the
  /// centre by its first moment over the surface times its amplitude, so the
  /// force is −ρ Σ Mₙ äₙ, with äₙ = −ωₙ²aₙ − 2σₙȧₙ as the mode rings.
  Vector3 force(double density) {
    final grid = _grid;
    final out = Vector3.zero();
    if (grid == null || _omega2.length != _modes.length) return out;
    for (var n = 0; n < _modes.length; n++) {
      final moment = Vector3.zero();
      final shape = _modes[n];
      for (var i = 0; i < grid.count; i++) {
        moment.addScaled(grid.e1, shape[i] * grid.cellsU[i]);
        moment.addScaled(grid.e2, shape[i] * grid.cellsV[i]);
      }
      moment.scale(grid.cell2);
      final accel = -_omega2[n] * _amplitude[n] - 2.0 * _decay[n] * _rate[n];
      out.addScaled(moment, -density * accel);
    }
    return out;
  }

  /// How wide a [knock] spreads, metres: the patch's standard deviation.
  double get knockSpread => 2.0 * (_grid?.cell ?? 0.0);

  /// The liquid's depth on the last step, for [strike].
  double _depth = 0.0;

  /// Liquid landing at [point] (vessel frame): [heap], its volume over the
  /// patch [knock] spreads it on, in metres; and [flux], that volume times
  /// the speed it comes down at over the same patch, in m²/s.
  ///
  /// **The strike.** An impulse that sudden is an impulsive pressure, which
  /// leaves the liquid under it with a velocity potential φ = −P/ρ and
  /// nothing else yet; on a mode of wavenumber k the surface then moves at
  /// k·tanh(kh) times that mode's share of φ (linear waves, η_t = φ_z). A
  /// stream landing in one place keeps a dip under it; drops arriving one
  /// by one set it ringing.
  ///
  /// **Gathered and laid on the modes once a step.** A pour lands a thousand
  /// drops a second, and projecting each onto the modes as it came was most
  /// of what the pour cost; the waves cannot tell, since they move only when
  /// stepped.
  void land(Vector3 point, {double heap = 0.0, double flux = 0.0}) {
    disturbances++;
    final grid = _grid;
    if (grid == null || _modes.isEmpty) return;
    if (heap != 0.0) {
      _gather(_pendingHeap ??= Float64List(grid.count), point, heap);
    }
    if (flux != 0.0) {
      _gather(_pendingPhi ??= Float64List(grid.count), point, -flux);
    }
  }

  Float64List? _pendingHeap;
  Float64List? _pendingPhi;

  /// Adds a bump [strength] high at [point], [knockSpread] wide, into
  /// [field]: only where it is more than a ten-thousandth of its height.
  void _gather(Float64List field, Vector3 point, double strength) {
    final grid = _grid!;
    final spread = knockSpread;
    final reach2 = 18.4 * spread * spread; // e^(−r²/2s²) > 1e-4
    for (var i = 0; i < grid.count; i++) {
      final d = grid.point(i) - point;
      final along = grid.up.dot(d);
      final r2 = d.length2 - along * along;
      if (r2 > reach2) continue;
      field[i] += strength * Portable.exp(-r2 / (2.0 * spread * spread));
    }
  }

  /// Lays what [land] gathered onto the modes.
  void _applyLandings() {
    final heap = _pendingHeap;
    final phi = _pendingPhi;
    _pendingHeap = null;
    _pendingPhi = null;
    if (heap != null) {
      final added = _project(heap);
      for (var n = 0; n < added.length; n++) {
        _amplitude[n] += added[n];
      }
    }
    if (phi != null) {
      final share = _project(phi);
      final h = math.max(_depth, 1e-6);
      for (var n = 0; n < share.length; n++) {
        final k = math.sqrt(_k2[n]);
        _rate[n] += k * _tanh(k * h) * share[n];
      }
    }
    if (heap != null || phi != null) _field = null;
  }

  /// Knocks the surface at [point] (vessel frame) [strength] metres high,
  /// over a patch two cells across: what is not a wave — the patch's mean —
  /// is not kept, so no liquid is added.
  void knock(Vector3 point, double strength) {
    disturbances++;
    final grid = _grid;
    if (grid == null || _modes.isEmpty) return;
    final spread = knockSpread;
    final bump = Float64List(grid.count);
    for (var i = 0; i < grid.count; i++) {
      final d = grid.point(i) - point;
      final along = grid.up.dot(d);
      final r2 = d.length2 - along * along;
      if (r2 > 18.4 * spread * spread) continue;
      bump[i] = strength * Portable.exp(-r2 / (2.0 * spread * spread));
    }
    final added = _project(bump);
    for (var n = 0; n < added.length; n++) {
      _amplitude[n] += added[n];
    }
    _field = null;
  }

  /// How far the surface stands off its plane, along [up], over [point]
  /// (vessel frame); nought outside it.
  double displacement(Vector3 point) {
    final grid = _grid;
    if (grid == null || _modes.isEmpty) return 0.0;
    return grid.sample(_heights(), point);
  }

  /// Whether nothing moves that the eye would see: every mode under a tenth
  /// of a millimetre, and slower than that a radian.
  bool get isSettled {
    for (var n = 0; n < _amplitude.length; n++) {
      if (_amplitude[n].abs() * _norm(n) > 1e-4) return false;
      if (_rate[n].abs() * _norm(n) > 1e-3) return false;
    }
    return true;
  }

  /// How many times the surface has been knocked or landed on: a body that
  /// sleeps while nothing happens to it wakes when this moves.
  int disturbances = 0;

  /// Whether the waves are too small to see or to matter: no mode stands a
  /// tenth of a micrometre off the plane or moves a micrometre a second,
  /// and nothing waits to land.
  bool get isQuiet {
    if (_pendingHeap != null || _pendingPhi != null) return false;
    for (var n = 0; n < _amplitude.length; n++) {
      if (_amplitude[n].abs() * _norm(n) > 1e-7) return false;
      if (_rate[n].abs() * _norm(n) > 1e-6) return false;
    }
    return true;
  }

  /// Takes every wave away.
  void calm() {
    _amplitude = Float64List(_amplitude.length);
    _rate = Float64List(_rate.length);
    _field = null;
  }

  /// The surface's displacement at each cell.
  Float64List _heights() => _field ??= _sumModes(_amplitude);

  Float64List _sumModes(Float64List weights) {
    final grid = _grid!;
    final out = Float64List(grid.count);
    for (var n = 0; n < _modes.length && n < weights.length; n++) {
      final w = weights[n];
      if (w == 0.0) continue;
      final shape = _modes[n];
      for (var i = 0; i < out.length; i++) {
        out[i] += w * shape[i];
      }
    }
    return out;
  }

  /// The largest a mode stands anywhere, per unit amplitude.
  /// The largest a mode gets anywhere on the surface, once a layout.
  double _norm(int n) {
    if (!identical(_normsOf, _modes)) {
      _normsOf = _modes;
      _norms = Float64List.fromList([
        for (final mode in _modes)
          mode.fold(0.0, (most, x) => math.max(most, x.abs())),
      ]);
    }
    return _norms[n];
  }

  List<Float64List>? _normsOf;
  Float64List _norms = Float64List(0);

  /// The most the waves can stand off the plane anywhere just now: no more
  /// than every mode at its peak at once. In metres.
  double get reach {
    var sum = 0.0;
    for (var n = 0; n < _amplitude.length; n++) {
      sum += _amplitude[n].abs() * _norm(n);
    }
    return sum;
  }

  /// [values] over the cells as amplitudes of the kept modes: the modes are
  /// orthonormal under the area, so each is the area-weighted dot product.
  Float64List _project(Float64List values) {
    final cell2 = _grid!.cell2;
    final out = Float64List(_modes.length);
    for (var n = 0; n < _modes.length; n++) {
      var sum = 0.0;
      final shape = _modes[n];
      for (var i = 0; i < values.length; i++) {
        sum += values[i] * shape[i];
      }
      out[n] = sum * cell2;
    }
    return out;
  }

  static double _tanh(double x) {
    if (x > 20.0) return 1.0;
    final e = Portable.exp(-2.0 * x);
    return (1.0 - e) / (1.0 + e);
  }

  /// Stephens and Dodge's damping ratio for the first mode of a round
  /// vessel of [radius], liquid [depth] deep.
  static double _stephens(double nu, double g, double radius, double depth) {
    final r = math.max(radius, 1e-6);
    final ratio = 1.84 * depth / r;
    final sinh = 0.5 * (Portable.exp(ratio) - Portable.exp(-ratio));
    final cosh = 0.5 * (Portable.exp(ratio) + Portable.exp(-ratio));
    final shallow = ratio > 30.0
        ? 0.0
        : 0.318 / math.max(sinh, 1e-9) * (1.0 + (1.0 - depth / r) / cosh);
    return 0.83 * math.sqrt(nu / math.sqrt(g * r * r * r)) * (1.0 + shallow);
  }

  /// The lowest [count] non-flat modes of the grid's Laplacian with the
  /// wall's condition, orthonormal under the area, and their k²: what
  /// [solveSurfaceModes] does.
  static SurfaceModes _lowestModes(SurfaceModesRequest request) {
    final count = request.count;
    final columns = request.columns;
    final rows = request.rows;
    final index = request.index;
    final cell2 = request.cell * request.cell;
    // The graph Laplacian: each cell against the neighbours it has inside.
    // A neighbour outside is the wall, and leaving it out is ∂φ/∂n = 0.
    final neighbors = <List<int>>[];
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < columns; c++) {
        if (index[r * columns + c] < 0) continue;
        neighbors.add([
          for (final _Step(:dc, :dr) in _neighbourSteps)
            if (c + dc >= 0 &&
                c + dc < columns &&
                r + dr >= 0 &&
                r + dr < rows &&
                index[(r + dr) * columns + c + dc] >= 0)
              index[(r + dr) * columns + c + dc],
        ]);
      }
    }
    final n = neighbors.length;
    final inv = 1.0 / cell2;
    // The lowest of L are the highest of L⁻¹, and well apart there, where
    // near nought they crowd together and Lanczos on L itself would take
    // hundreds of steps to tell them apart.
    //
    // **L + σ factored once, as a band, and each solve two sweeps along
    // it.** The cells are numbered row by row, so a cell's neighbours are
    // within a row's worth of it and L is a band that wide. The Lanczos
    // steps all solve against the same L; conjugate gradients went at it
    // afresh each time, some hundreds of passes over the grid each, and a
    // cross-section's modes cost seventy milliseconds where the factor costs
    // a few. L is singular, the flat mode being free, so σ, a millionth of
    // its scale, makes it definite; the modes are the same and their values
    // come out σ higher, which is taken off below.
    final sigma = 1e-6 * inv;
    var band = 0;
    for (var i = 0; i < n; i++) {
      for (final k in neighbors[i]) {
        band = math.max(band, (i - k).abs());
      }
    }
    final w1 = band + 1;
    // The lower band: L(i, j) at i·w1 + (i − j).
    final factor = Float64List(n * w1);
    for (var i = 0; i < n; i++) {
      factor[i * w1] = neighbors[i].length * inv + sigma;
      for (final k in neighbors[i]) {
        if (k < i) factor[i * w1 + (i - k)] = -inv;
      }
    }
    for (var i = 0; i < n; i++) {
      final lo = math.max(0, i - band);
      for (var j = lo; j <= i; j++) {
        var sum = factor[i * w1 + (i - j)];
        final from = math.max(lo, j - band);
        for (var k = from; k < j; k++) {
          sum -= factor[i * w1 + (i - k)] * factor[j * w1 + (j - k)];
        }
        factor[i * w1 + (i - j)] = i == j
            ? math.sqrt(math.max(sum, 1e-300))
            : sum / factor[j * w1];
      }
    }
    Float64List solve(Float64List b) {
      final x = Float64List.fromList(b);
      _removeMean(x);
      for (var i = 0; i < n; i++) {
        var sum = x[i];
        for (var k = math.max(0, i - band); k < i; k++) {
          sum -= factor[i * w1 + (i - k)] * x[k];
        }
        x[i] = sum / factor[i * w1];
      }
      for (var i = n - 1; i >= 0; i--) {
        var sum = x[i];
        for (var k = i + 1; k <= math.min(n - 1, i + band); k++) {
          sum -= factor[k * w1 + (k - i)] * x[k];
        }
        x[i] = sum / factor[i * w1];
      }
      _removeMean(x);
      return x;
    }

    final steps = math.min(n - 1, 3 * count + 12);
    final basis = <Float64List>[];
    final alpha = <double>[];
    final beta = <double>[];
    // A start that is not flat, with the flat part taken out: the Krylov
    // space then never holds the flat mode.
    var q = Float64List(n);
    for (var i = 0; i < n; i++) {
      q[i] = Portable.sin(1.0 + 0.7 * i) + 0.3 * Portable.cos(0.31 * i * i);
    }
    _removeMean(q);
    _normalize(q);
    var previous = Float64List(n);
    var b = 0.0;
    for (var m = 0; m < steps; m++) {
      basis.add(q);
      final w = solve(q);
      for (var i = 0; i < n; i++) {
        w[i] -= b * previous[i];
      }
      final a = _dot(w, q);
      for (var i = 0; i < n; i++) {
        w[i] -= a * q[i];
      }
      // Full reorthogonalisation, twice: Lanczos alone loses it and finds
      // the same mode again.
      for (var pass = 0; pass < 2; pass++) {
        for (final v in basis) {
          final c = _dot(w, v);
          for (var i = 0; i < n; i++) {
            w[i] -= c * v[i];
          }
        }
        _removeMean(w);
      }
      alpha.add(a);
      b = math.sqrt(_dot(w, w));
      if (b < 1e-12 * a.abs() || m == steps - 1) break;
      beta.add(b);
      previous = q;
      q = Float64List(n);
      for (var i = 0; i < n; i++) {
        q[i] = w[i] / b;
      }
    }
    final size = alpha.length;
    final _Eigen(:values, :vectors) = _tridiagonalEigen(alpha, beta, size);
    // Highest of L⁻¹ first, which is lowest of L.
    final order = List<int>.generate(size, (i) => i)
      ..sort((x, y) => values[y].compareTo(values[x]));
    final modes = <Float64List>[];
    final k2 = <double>[];
    final scale = 1.0 / math.sqrt(cell2);
    for (final r in order) {
      if (values[r] <= 0.0) continue;
      final lambda = 1.0 / values[r] - sigma;
      final shape = Float64List(n);
      for (var j = 0; j < size; j++) {
        final weight = vectors[j * size + r];
        final v = basis[j];
        for (var i = 0; i < n; i++) {
          shape[i] += weight * v[i];
        }
      }
      _normalize(shape);
      for (var i = 0; i < n; i++) {
        shape[i] *= scale;
      }
      modes.add(shape);
      k2.add(lambda);
      if (modes.length == count) break;
    }
    return SurfaceModes(modes, Float64List.fromList(k2));
  }

  static double _dot(Float64List a, Float64List b) {
    var s = 0.0;
    for (var i = 0; i < a.length; i++) {
      s += a[i] * b[i];
    }
    return s;
  }

  static void _normalize(Float64List a) {
    final l = math.sqrt(_dot(a, a));
    if (l == 0.0) return;
    for (var i = 0; i < a.length; i++) {
      a[i] /= l;
    }
  }

  static void _removeMean(Float64List a) {
    var mean = 0.0;
    for (final x in a) {
      mean += x;
    }
    mean /= a.length;
    for (var i = 0; i < a.length; i++) {
      a[i] -= mean;
    }
  }

  /// The eigenvalues and eigenvectors (column r of the row-major matrix) of
  /// the symmetric tridiagonal matrix with [diagonal] and [off] — the
  /// implicit QL method with Wilkinson shifts.
  static _Eigen _tridiagonalEigen(
    List<double> diagonal,
    List<double> off,
    int n,
  ) {
    final d = Float64List.fromList(diagonal);
    final e = Float64List(n);
    for (var i = 0; i < n - 1 && i < off.length; i++) {
      e[i] = off[i];
    }
    final z = Float64List(n * n);
    for (var i = 0; i < n; i++) {
      z[i * n + i] = 1.0;
    }
    for (var l = 0; l < n; l++) {
      var iterations = 0;
      while (true) {
        var m = l;
        for (; m < n - 1; m++) {
          final dd = d[m].abs() + d[m + 1].abs();
          if (e[m].abs() <= 1e-15 * dd) break;
        }
        if (m == l) break;
        if (++iterations > 60) break;
        var g = (d[l + 1] - d[l]) / (2.0 * e[l]);
        var r = _hypot(g, 1.0);
        g = d[m] - d[l] + e[l] / (g + (g >= 0 ? r.abs() : -r.abs()));
        var s = 1.0;
        var c = 1.0;
        var p = 0.0;
        var i = m - 1;
        for (; i >= l; i--) {
          var f = s * e[i];
          final b = c * e[i];
          r = _hypot(f, g);
          e[i + 1] = r;
          if (r == 0.0) {
            d[i + 1] -= p;
            e[m] = 0.0;
            break;
          }
          s = f / r;
          c = g / r;
          g = d[i + 1] - p;
          r = (d[i] - g) * s + 2.0 * c * b;
          p = s * r;
          d[i + 1] = g + p;
          g = c * r - b;
          for (var k = 0; k < n; k++) {
            f = z[k * n + i + 1];
            z[k * n + i + 1] = s * z[k * n + i] + c * f;
            z[k * n + i] = c * z[k * n + i] - s * f;
          }
        }
        if (r == 0.0 && i >= l) continue;
        d[l] -= p;
        e[l] = g;
        e[m] = 0.0;
      }
    }
    return _Eigen(d, z);
  }

  static double _hypot(double a, double b) => math.sqrt(a * a + b * b);
}

/// What `_tridiagonalEigen` finds: the eigen[values], and the eigen[vectors]
/// as the columns of a row-major matrix.
final class _Eigen {
  const _Eigen(this.values, this.vectors);

  final Float64List values;
  final Float64List vectors;
}

/// One step from a grid cell to a neighbour: [dc] columns and [dr] rows.
final class _Step {
  const _Step(this.dc, this.dr);

  final int dc, dr;
}

/// The four neighbours of a grid cell that share an edge with it.
const List<_Step> _neighbourSteps = <_Step>[
  _Step(1, 0),
  _Step(-1, 0),
  _Step(0, 1),
  _Step(0, -1),
];

/// [ringing] rung in Dart: what [DartFluid.ringModes] does.
void ringModesInDart(ModeRinging ringing) {
  final ModeRinging(
    :k2,
    :norms,
    :amplitude,
    :rate,
    :omega2,
    :decay,
    :dt,
    :g,
    :medium,
  ) = ringing;
  final nu = medium.kinematicViscosity;
  final tension = medium.surfaceTension / medium.density;
  final h = math.max(ringing.depth, 1e-6);
  double omega(double k) => math.sqrt(
    math.max((g * k + tension * k * k * k) * FreeSurface._tanh(k * h), 0.0),
  );
  final k1 = math.sqrt(k2[0]);
  final w1 = omega(k1);
  final radius = math.sqrt(ringing.area / math.pi);
  final boundary = FreeSurface._stephens(nu, g, radius, h) * w1;
  for (var n = 0; n < ringing.count; n++) {
    final k = math.sqrt(k2[n]);
    final w = omega(k);
    final damping =
        boundary * math.sqrt(w / math.max(w1, 1e-9)) + 2.0 * nu * k * k;
    omega2[n] = w * w;
    decay[n] = damping;
    final wd = math.sqrt(math.max(w * w - damping * damping, 1e-12));
    final c = Portable.cos(wd * dt);
    final s = Portable.sin(wd * dt);
    final e = Portable.exp(-damping * dt);
    final a = amplitude[n];
    final v = rate[n];
    final b = (v + damping * a) / wd;
    amplitude[n] = e * (a * c + b * s);
    rate[n] = e * (v * c - (damping * b + a * wd) * s);
  }
  // **Every mode steeper than Stokes' limit breaks**: a wave whose height
  // is more than about a seventh of its length cannot stand, and spills its
  // crest. So a mode stands no higher than a fourteenth of its wavelength
  // anywhere, and what was more is lost to the break, its motion with it.
  //
  // A linear model's own bound, imposed. The modes are small waves on a
  // plane, and nothing in them stops one growing past what water does: a
  // flask turned sixty-seven degrees in one frame was laid out with the old
  // level as a thirty-four millimetre wave, which no liquid makes, and it
  // threw four fifths of what the flask held over the lip in ten frames.
  for (var n = 0; n < ringing.count; n++) {
    final k = math.sqrt(k2[n]);
    final peak = amplitude[n].abs() * norms[n];
    final most = 2.0 * math.pi / (14.0 * math.max(k, 1e-9));
    if (peak <= most) continue;
    final keep = most / peak;
    amplitude[n] *= keep;
    rate[n] *= keep;
  }
}

/// A square grid laid over a plane's cut through a vessel: the cells whose
/// middles are inside, and which of their four neighbours are too.
final class _Grid {
  _Grid._({
    required this.up,
    required this.height,
    required this.origin,
    required this.e1,
    required this.e2,
    required this.cell,
    required this.u0,
    required this.v0,
    required this.columns,
    required this.rows,
    required this.index,
    required this.cellsU,
    required this.cellsV,
    required this.neighbors,
  });

  factory _Grid.cut(VesselShape shape, Vector3 up, double height, int cells) {
    final n = up.normalized();
    final helper = n.x.abs() < 0.9 ? Vector3(1, 0, 0) : Vector3(0, 0, 1);
    final e1 = (helper - n * n.dot(helper))..normalize();
    final e2 = n.cross(e1);
    final origin = n * height;
    final s1 = shape.span(e1);
    final s2 = shape.span(e2);
    final cell = math.max(s1.high - s1.low, s2.high - s2.low) / cells;
    final columns = math.max(1, ((s1.high - s1.low) / cell).ceil());
    final rows = math.max(1, ((s2.high - s2.low) / cell).ceil());
    final index = Int32List(columns * rows)..fillRange(0, columns * rows, -1);
    final us = <double>[];
    final vs = <double>[];
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < columns; c++) {
        final u = s1.low + (c + 0.5) * cell;
        final v = s2.low + (r + 0.5) * cell;
        if (shape.contains(origin + e1 * u + e2 * v)) {
          index[r * columns + c] = us.length;
          us.add(u);
          vs.add(v);
        }
      }
    }
    final neighbors = <List<int>>[];
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < columns; c++) {
        if (index[r * columns + c] < 0) continue;
        neighbors.add([
          for (final _Step(:dc, :dr) in _neighbourSteps)
            if (c + dc >= 0 &&
                c + dc < columns &&
                r + dr >= 0 &&
                r + dr < rows &&
                index[(r + dr) * columns + c + dc] >= 0)
              index[(r + dr) * columns + c + dc],
        ]);
      }
    }
    return _Grid._(
      up: n,
      height: height,
      origin: origin,
      e1: e1,
      e2: e2,
      cell: cell,
      u0: s1.low,
      v0: s2.low,
      columns: columns,
      rows: rows,
      index: index,
      cellsU: Float64List.fromList(us),
      cellsV: Float64List.fromList(vs),
      neighbors: neighbors,
    );
  }

  final Vector3 up;

  /// The plane's height along [up], in metres.
  final double height;
  final Vector3 origin;
  final Vector3 e1;
  final Vector3 e2;

  /// A cell's side, in metres.
  final double cell;

  /// Where the grid starts along [e1], in metres from [origin].
  final double u0;

  /// Where the grid starts along [e2], in metres from [origin].
  final double v0;
  final int columns;
  final int rows;
  final Int32List index;
  final Float64List cellsU;
  final Float64List cellsV;
  final List<List<int>> neighbors;

  int get count => cellsU.length;

  /// The same cells on the plane `up · p = height`: a plane that has hardly
  /// moved cuts the vessel in hardly another outline.
  _Grid movedTo(Vector3 up, double height) {
    final n = up.normalized();
    final helper = n.x.abs() < 0.9 ? Vector3(1, 0, 0) : Vector3(0, 0, 1);
    final f1 = (helper - n * n.dot(helper))..normalize();
    return _Grid._(
      up: n,
      height: height,
      origin: n * height,
      e1: f1,
      e2: n.cross(f1),
      cell: cell,
      u0: u0,
      v0: v0,
      columns: columns,
      rows: rows,
      index: index,
      cellsU: cellsU,
      cellsV: cellsV,
      neighbors: neighbors,
    );
  }

  /// A cell's area, in square metres.
  double get cell2 => cell * cell;

  /// The middle of cell [i], on the plane.
  Vector3 point(int i) => origin + e1 * cellsU[i] + e2 * cellsV[i];

  /// [values] at [point] seen square to the plane: bilinear between the
  /// cells round it that are inside, the nearest such when none are.
  double sample(Float64List values, Vector3 point) {
    final d = point - origin;
    final u = (e1.dot(d) - u0) / cell - 0.5;
    final v = (e2.dot(d) - v0) / cell - 0.5;
    final c0 = u.floor();
    final r0 = v.floor();
    final fu = u - c0;
    final fv = v - r0;
    var sum = 0.0;
    var weight = 0.0;
    // The four cells round the point, bilinearly weighted.
    for (var k = 0; k < 4; k++) {
      final dc = k & 1, dr = k >> 1;
      final w = (dc == 1 ? fu : 1 - fu) * (dr == 1 ? fv : 1 - fv);
      final c = c0 + dc;
      final r = r0 + dr;
      if (c < 0 || c >= columns || r < 0 || r >= rows) continue;
      final i = index[r * columns + c];
      if (i < 0) continue;
      sum += values[i] * w;
      weight += w;
    }
    if (weight > 1e-9) return sum / weight;
    // Outside every cell: the nearest one inside, as the wall's own value.
    var best = -1;
    var bestD = double.infinity;
    for (var i = 0; i < count; i++) {
      final du = cellsU[i] - (u + 0.5) * cell - u0;
      final dv = cellsV[i] - (v + 0.5) * cell - v0;
      final dd = du * du + dv * dv;
      if (dd < bestD) {
        bestD = dd;
        best = i;
      }
    }
    return best < 0 ? 0.0 : values[best];
  }
}

/// The lowest `count` non-flat modes of [request]'s cross-section, worked
/// out now: what a [LiquidShapeSolver] asks for a cross-section it has not
/// met, wherever it runs it.
SurfaceModes solveSurfaceModes(SurfaceModesRequest request) =>
    FreeSurface._lowestModes(request);
