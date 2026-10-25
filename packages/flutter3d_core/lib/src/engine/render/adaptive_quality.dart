/// The best picture that fits the frame budget, chosen every frame from a
/// measured table — `N2`.
///
/// **What `AdaptiveScale` could not do.** That controller had one lever and a
/// timer: slow, go smaller; fast for a while, go bigger. It could not know
/// that on this device the fog's steps cost more than a tenth of the
/// resolution and take less out of the picture, because nothing told it what
/// anything costs or what it looks like. A [QualityTable] does: per row, a
/// cost relative to full quality and a perceptual difference against it. The
/// controller's whole job is then to keep an estimate of what each row costs
/// *here, now*, and take the best-looking row whose estimate fits.
///
/// **The estimate is the table scaled by what was measured.** A row's time is
/// `load × cost × correction`:
///
///   * `load` is microseconds per unit of the table's cost — this scene, on
///     this device, at this temperature. It rises to a slow frame at once,
///     because a frame that is late is costing somebody now, and falls back
///     by an exponential average, because coming back up can only be wrong.
///     Heat and background load are seen here, for every row at once.
///   * `correction` is per row, an exponential average of how far the rows
///     actually visited missed their prediction: the table was measured on
///     one device of the class and this is another.
///
/// **Two margins, and a hold before climbing**, for the reason
/// `AdaptiveScale` has asymmetric thresholds: a row is kept while its
/// estimate is under [AdaptiveQualitySettings.headroom] of the budget and
/// only climbed to when it is under [AdaptiveQualitySettings.climbHeadroom]
/// for [AdaptiveQualitySettings.climbFrames] frames in a row. With one
/// margin the quality would flip between two rows at the rate the scene sits
/// between them.
///
/// **In motion the input resolution drops** (R1's camera velocity, passed as
/// [AdaptiveQuality.recordFrame]'s `motion`): a picture moving faster than
/// the eye can follow does not show the resolution it is drawn at, and with
/// the temporal resolve on the output stays full size. Above
/// [AdaptiveQualitySettings.motionThreshold] only rows at or below
/// [AdaptiveQualitySettings.motionScale] are candidates.
///
/// **Heat lowers the aim before it lowers the clocks** (F13): handed the
/// device's thermal pressure (`DeviceReading.thermalPressure` in
/// `flutter3d_app`), the controller aims at a smaller share of the budget as
/// the pressure climbs past [AdaptiveQualitySettings.thermalStart], so a
/// phone draws cheaper frames while it still has headroom rather than late
/// ones once the system has throttled it.
///
/// **One effect off before every effect thinner** (B5): handed the frame's
/// passes (`FrameResult.passes`, timed), the controller that would step down
/// a row first switches off the costliest of
/// [AdaptiveQualitySettings.sheddable] that ran, and only steps down when
/// nothing is left to shed. It brings them back, last shed first, once the
/// rows above have been climbed back and there is room for them.
///
/// Driven by whatever frame time the caller measures: `FrameResult.cpuMicros`,
/// or the sum of `FramePass.gpuMicros` where the device reports them (H2).
library;

import 'dart:math' as math;

import 'package:vector_math/vector_math.dart' as vm;

import 'quality_table.dart';
import 'render_hooks.dart';
import 'render_settings.dart';

/// What the controller aims at, and how cautiously.
final class AdaptiveQualitySettings {
  /// The controller off; switched on, it aims at a 60 Hz frame with a tenth
  /// to spare.
  const AdaptiveQualitySettings({
    this.enabled = false,
    this.budget = const Duration(microseconds: 16667),
    this.headroom = 0.9,
    this.climbHeadroom = 0.75,
    this.climbFrames = 30,
    this.smoothing = 0.1,
    this.correctionSmoothing = 0.02,
    this.motionThreshold = 0.0,
    this.motionScale = 0.7,
    this.thermalStart = 0.5,
    this.thermalShare = 0.6,
    this.sheddable = defaultSheddable,
    this.restoreHeadroom = 0.6,
  }) : assert(
         climbHeadroom < headroom && headroom <= 1.0,
         'climbing has to want more room than staying, or the quality '
         'oscillates across the one margin where they meet',
       ),
       assert(climbFrames >= 1),
       assert(smoothing > 0.0 && smoothing <= 1.0),
       assert(correctionSmoothing >= 0.0 && correctionSmoothing <= 1.0),
       assert(thermalStart >= 0.0 && thermalStart < 1.0),
       assert(thermalShare > 0.0 && thermalShare <= 1.0),
       assert(restoreHeadroom > 0.0 && restoreHeadroom <= climbHeadroom);

  /// The optional steps [sheddable] names by default: the screen-space and
  /// marched effects and the lens's, each a pass of its own whose time the
  /// frame reports, none of which the picture needs to be the scene.
  static const Set<RenderStep> defaultSheddable = <RenderStep>{
    RenderStep.volumetricFog,
    RenderStep.lightShafts,
    RenderStep.reflections,
    RenderStep.ambientOcclusion,
    RenderStep.contactShadows,
    RenderStep.depthOfField,
    RenderStep.motionBlur,
    RenderStep.lensFlare,
    RenderStep.bloom,
    RenderStep.localExposure,
  };

  /// A copy with the given fields replaced.
  AdaptiveQualitySettings copyWith({
    bool? enabled,
    Duration? budget,
    double? headroom,
    double? climbHeadroom,
    int? climbFrames,
    double? smoothing,
    double? correctionSmoothing,
    double? motionThreshold,
    double? motionScale,
    double? thermalStart,
    double? thermalShare,
    Set<RenderStep>? sheddable,
    double? restoreHeadroom,
  }) => AdaptiveQualitySettings(
    enabled: enabled ?? this.enabled,
    budget: budget ?? this.budget,
    headroom: headroom ?? this.headroom,
    climbHeadroom: climbHeadroom ?? this.climbHeadroom,
    climbFrames: climbFrames ?? this.climbFrames,
    smoothing: smoothing ?? this.smoothing,
    correctionSmoothing: correctionSmoothing ?? this.correctionSmoothing,
    motionThreshold: motionThreshold ?? this.motionThreshold,
    motionScale: motionScale ?? this.motionScale,
    thermalStart: thermalStart ?? this.thermalStart,
    thermalShare: thermalShare ?? this.thermalShare,
    sheddable: sheddable ?? this.sheddable,
    restoreHeadroom: restoreHeadroom ?? this.restoreHeadroom,
  );

  /// Off by default: an application that has not asked for its settings to
  /// move should not find them moving.
  final bool enabled;

  /// The frame time aimed at, against the wall clock. 16667 microseconds is
  /// sixty a second.
  final Duration budget;

  /// A row is kept while its estimate is under this share of the budget.
  /// The tenth left over is what a row's time can grow in one frame without
  /// the frame being late — heat does not arrive faster than that.
  final double headroom;

  /// A better row is climbed to only when its estimate is under this share.
  final double climbHeadroom;

  /// Frames in a row a better row has to fit before it is climbed to.
  final int climbFrames;

  /// How fast `load` comes back down after a slow frame, per frame.
  final double smoothing;

  /// How fast a row's correction follows its measurements, per frame it is
  /// visited. Slow: it is a property of the device, not of the moment.
  final double correctionSmoothing;

  /// Screen motion, as [screenMotion] measures it, above which the picture
  /// is taken to be moving too fast to resolve. Nought is never.
  /// A fraction of the screen's width.
  final double motionThreshold;

  /// The largest render scale a row may have while in motion.
  final double motionScale;

  /// The thermal pressure ([AdaptiveQuality.recordFrame]'s
  /// `thermalPressure`) above which the budget starts to shrink. A half is
  /// the warm step where nothing is throttled yet (`ThermalState.fair`):
  /// lowering the tier there costs a little picture, and waiting for the
  /// system to throttle costs the frame.
  final double thermalStart;

  /// The share of [budget] aimed at once the pressure reaches one, where
  /// the system throttles hard; between [thermalStart] and one the share
  /// falls in a straight line from the whole budget. A frame drawn in less
  /// time heats the device less, so the controller lowers its row before
  /// the headroom runs out instead of after the clocks drop.
  final double thermalShare;

  /// The optional steps the controller may switch off, costliest first,
  /// before it lowers the row, when [AdaptiveQuality.recordFrame] is handed
  /// the frame's passes: one effect gone is a smaller loss than every effect
  /// thinned and the whole picture smaller. Empty never sheds.
  final Set<RenderStep> sheddable;

  /// A shed step comes back once the row's estimate with the step's time
  /// added is under this share of the budget for [climbFrames] frames
  /// running. Below [climbHeadroom], because a step's time was measured
  /// once, when it was shed, and has only been guessed at since.
  final double restoreHeadroom;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AdaptiveQualitySettings &&
          other.enabled == enabled &&
          other.budget == budget &&
          other.headroom == headroom &&
          other.climbHeadroom == climbHeadroom &&
          other.climbFrames == climbFrames &&
          other.smoothing == smoothing &&
          other.correctionSmoothing == correctionSmoothing &&
          other.motionThreshold == motionThreshold &&
          other.motionScale == motionScale &&
          other.thermalStart == thermalStart &&
          other.thermalShare == thermalShare &&
          other.sheddable.length == sheddable.length &&
          other.sheddable.containsAll(sheddable) &&
          other.restoreHeadroom == restoreHeadroom;

  @override
  int get hashCode => Object.hash(
    enabled,
    budget,
    headroom,
    climbHeadroom,
    climbFrames,
    smoothing,
    correctionSmoothing,
    motionThreshold,
    motionScale,
    thermalStart,
    thermalShare,
    Object.hashAllUnordered(sheddable),
    restoreHeadroom,
  );

  /// The share of [budget] aimed at under thermal [pressure]: the whole of
  /// it below [thermalStart] or with nothing known, [thermalShare] at one
  /// and past it.
  double thermalBudgetShare(double? pressure) {
    if (pressure == null || pressure <= thermalStart) return 1.0;
    final t = math.min(1.0, (pressure - thermalStart) / (1.0 - thermalStart));
    return 1.0 + (thermalShare - 1.0) * t;
  }
}

/// Chooses a [QualityRow] of [table] each frame.
///
/// Holds its own state: feed it every frame's time and read [row], or pass
/// the application's settings through [apply].
final class AdaptiveQuality {
  /// A controller choosing rows of [table] under [settings].
  ///
  /// Asserts a budget above nought.
  AdaptiveQuality(
    this.table, {
    this.settings = const AdaptiveQualitySettings(),
    this.policy,
    this.hooks,
  }) : assert(
         settings.budget > Duration.zero,
         'a budget of nothing fits no row',
       ),
       _correction = List<double>.filled(table.rows.length, 1.0);

  /// An application's own rule for the next row, asked once the engine's
  /// has chosen and answering for it where it answers at all (D22b). Null
  /// for the engine's rule alone, or for the policies of [hooks].
  final QualityPolicy? policy;

  /// The hooks of the renderer this controller chooses for
  /// (`Renderer.hooks`): the quality policies plugins registered there
  /// (`RenderHooks.addQualityPolicy`) are asked after [policy], in their
  /// dependency order, null passing to the next. Null asks none.
  final RenderHooks? hooks;

  /// The measured rows the controller chooses between.
  final QualityTable table;

  /// What the controller aims at, and how cautiously.
  final AdaptiveQualitySettings settings;

  /// Microseconds per unit of cost, or null before the first frame.
  double? _load;
  final List<double> _correction;
  int _index = 0;
  int _climbCount = 0;
  int _climbTarget = -1;
  // The shed steps in the order they went, each with its time when it went
  // as a share of that frame's, which is what it is guessed to add back.
  final List<(RenderStep, double)> _shed = <(RenderStep, double)>[];
  int _restoreCount = 0;

  /// Where in [QualityTable.rows] the controller sits.
  int get index => _index;

  /// The row the next frame should be drawn at.
  QualityRow get row => table.rows[_index];

  /// The optional steps switched off to keep [row], in the order they were
  /// switched off; empty unless [recordFrame] has been handed the passes.
  Set<RenderStep> get stepsShed => <RenderStep>{
    for (final (step, _) in _shed) step,
  };

  /// [full] at [row] and without [stepsShed], or [full] itself while
  /// disabled.
  RenderSettings apply(RenderSettings full) {
    if (!settings.enabled) return full;
    final at = row.setting.apply(full);
    return _shed.isEmpty ? at : at.without(stepsShed);
  }

  /// What row [i] is expected to cost now, in microseconds, or null before
  /// anything has been measured.
  double? estimateMicros(int i) {
    final load = _load;
    return load == null ? null : load * table.rows[i].cost * _correction[i];
  }

  /// Feeds in the time the last frame took at [row] and returns the row for
  /// the next. [motion] is how fast the picture moves, see [screenMotion].
  ///
  /// [thermalPressure] is how close the device is to throttling, nought cool
  /// and one where the system throttles hard (`DeviceReadings.instance
  /// .read().thermalPressure` in `flutter3d_app`): above
  /// [AdaptiveQualitySettings.thermalStart] the budget aimed at shrinks
  /// towards [AdaptiveQualitySettings.thermalShare]. Null is unknown, and
  /// the whole budget.
  ///
  /// [passes] are the frame's passes, timed (`FrameResult.passes` while
  /// `RenderSettings.telemetry` records times): with them, a row that no
  /// longer fits is kept by switching off the costliest step of
  /// [AdaptiveQualitySettings.sheddable] that ran, as long as one did. Read
  /// [stepsShed], or draw with [apply].
  ///
  /// Disabled, this sits at full quality and forgets what it measured.
  ///
  /// With a [policy], or a quality policy among [hooks], the row the first
  /// of them to answer gives instead of the one the engine's rule chose.
  QualityRow recordFrame(
    int micros, {
    double motion = 0.0,
    double? thermalPressure,
    List<FramePass>? passes,
  }) {
    final current = _index;
    final chosen = _recordFrame(
      micros,
      motion: motion,
      thermalPressure: thermalPressure,
      passes: passes,
    );
    final policy = this.policy;
    final registered = hooks?.qualityPolicy;
    if ((policy == null && registered == null) || !settings.enabled) {
      return chosen;
    }
    final context = QualityContext(
      table: table,
      micros: micros,
      motion: motion,
      current: current,
      choice: _index,
      thermalPressure: thermalPressure,
      passes: passes,
      stepsShed: stepsShed,
    );
    final picked = policy?.choose(context) ?? registered?.choose(context);
    if (picked == null) return chosen;
    _index = picked.clamp(0, table.rows.length - 1);
    _climbCount = 0;
    _climbTarget = -1;
    return row;
  }

  QualityRow _recordFrame(
    int micros, {
    required double motion,
    required double? thermalPressure,
    required List<FramePass>? passes,
  }) {
    if (!settings.enabled) {
      _load = null;
      _correction.fillRange(0, _correction.length, 1.0);
      _index = 0;
      _climbCount = 0;
      _climbTarget = -1;
      _shed.clear();
      _restoreCount = 0;
      return row;
    }

    final current = table.rows[_index];
    final unit = current.cost * _correction[_index];
    final implied = micros / unit;
    final load = _load;
    if (load == null) {
      _load = implied;
    } else {
      // How far this row missed its prediction, split between the moment
      // (load) and the row (correction). The row takes a small share, so a
      // spike moves the load and a steady miss moves the row.
      final surprise = implied / load;
      _correction[_index] *=
          1.0 + settings.correctionSmoothing * (surprise - 1.0);
      final corrected = micros / (current.cost * _correction[_index]);
      _load = corrected > load
          ? corrected
          : load + settings.smoothing * (corrected - load);
    }

    final budget =
        settings.budget.inMicroseconds *
        settings.thermalBudgetShare(thermalPressure);
    final moving =
        settings.motionThreshold > 0.0 && motion > settings.motionThreshold;
    // Never below the table's own smallest scale, or nothing would be left.
    final motionScale = math.max(
      settings.motionScale,
      table.rows.map((QualityRow r) => r.setting.renderScale).reduce(math.min),
    );
    bool allowed(int i) =>
        !moving || table.rows[i].setting.renderScale <= motionScale;
    bool fits(int i, double share) => estimateMicros(i)! <= budget * share;

    // The best row that fits with the staying margin; the cheapest allowed
    // when none does.
    int bestFitting(double share) {
      for (var i = 0; i < table.rows.length; i++) {
        if (allowed(i) && fits(i, share)) return i;
      }
      var cheapest = -1;
      for (var i = 0; i < table.rows.length; i++) {
        if (!allowed(i)) continue;
        if (cheapest < 0 || estimateMicros(i)! < estimateMicros(cheapest)!) {
          cheapest = i;
        }
      }
      return cheapest;
    }

    // Before stepping down, the costliest optional step that ran goes, then
    // the next, while the row still does not fit and one is left. The load
    // is what the frame would have cost without them.
    if (allowed(_index) && !fits(_index, settings.headroom) && passes != null) {
      final unit = current.cost * _correction[_index];
      final costs = _sheddableCosts(passes);
      var left = micros.toDouble();
      while (!fits(_index, settings.headroom) && costs.isNotEmpty) {
        final (step, cost) = costs.removeAt(0);
        _shed.add((step, cost / unit));
        left = math.max(0.0, left - cost);
        _load = left / unit;
      }
      if (fits(_index, settings.headroom)) {
        _climbCount = 0;
        _climbTarget = -1;
        _restoreCount = 0;
        return row;
      }
    }

    if (!allowed(_index) || !fits(_index, settings.headroom)) {
      // Down at once, to the best row that fits.
      _index = bestFitting(settings.headroom);
      _climbCount = 0;
      _climbTarget = -1;
      _restoreCount = 0;
      return row;
    }

    // Up only after the better row has fitted with room to spare for
    // [climbFrames] frames running.
    final target = bestFitting(settings.climbHeadroom);
    if (target >= 0 &&
        target < _index &&
        fits(target, settings.climbHeadroom)) {
      _climbCount = target == _climbTarget ? _climbCount + 1 : 1;
      _climbTarget = target;
      if (_climbCount >= settings.climbFrames) {
        _index = target;
        _climbCount = 0;
        _climbTarget = -1;
      }
      _restoreCount = 0;
      return row;
    }
    _climbCount = 0;
    _climbTarget = -1;

    // With no row above to climb to, the last step shed comes back once the
    // row has had room for it for [climbFrames] frames running.
    if (_shed.isEmpty) return row;
    final (_, added) = _shed.last;
    final withIt =
        (_load! + added) * table.rows[_index].cost * _correction[_index];
    if (withIt <= budget * settings.restoreHeadroom) {
      _restoreCount++;
      if (_restoreCount >= settings.climbFrames) {
        _shed.removeLast();
        _load = _load! + added;
        _restoreCount = 0;
      }
    } else {
      _restoreCount = 0;
    }
    return row;
  }

  /// The steps of [AdaptiveQualitySettings.sheddable] not yet shed that ran
  /// in [passes], each with the time of the passes it owns (the GPU's where
  /// the device measured it, the encoding's otherwise), costliest first.
  List<(RenderStep, double)> _sheddableCosts(List<FramePass> passes) {
    final shed = stepsShed;
    return <(RenderStep, double)>[
      for (final step in settings.sheddable)
        if (!shed.contains(step))
          (
            step,
            passes
                .where((p) => p.active && step.ownsPass(p.name))
                .fold<double>(0.0, (sum, p) => sum + (p.gpuMicros ?? p.micros)),
          ),
    ].where((entry) => entry.$2 > 0.0).toList()..sort(
      (a, b) => b.$2.compareTo(a.$2),
    );
  }
}

/// How far the picture moved between two frames, as a fraction of the
/// screen's width: the mean distance five points spread over the view moved
/// between [previous] and [current], two unjittered view-projections
/// (`FrameHistory.viewProjection` and `CameraNode.viewProjection`).
///
/// The points sit halfway into the clip-space depth range, so a turn counts
/// in full and a step forward counts as much as it moves something at that
/// depth. Nought for a still camera.
double screenMotion(vm.Matrix4 previous, vm.Matrix4 current) {
  final inverse = vm.Matrix4.inverted(current);
  // `x, y` pairs in clip space.
  const points = <double>[0.0, 0.0, -0.5, -0.5, 0.5, -0.5, -0.5, 0.5, 0.5, 0.5];
  var sum = 0.0;
  for (var i = 0; i < points.length; i += 2) {
    final x = points[i], y = points[i + 1];
    final world = inverse.transform(vm.Vector4(x, y, 0.5, 1.0));
    final then = previous.transform(world);
    final dx = then.x / then.w - x;
    final dy = then.y / then.w - y;
    // Clip space is two wide.
    sum += math.sqrt(dx * dx + dy * dy) * 0.5;
  }
  return sum / points.length;
}
