// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The best picture that fits the budget, from a measured table — `N2`.
///
///     dart test test/engine/adaptive_quality_test.dart
///
/// The controller is driven by a simulated device: each row really costs the
/// table's cost times a load that follows a recorded trace (a device warming
/// up, holding hot, cooling down) times a few per cent of its own that the
/// table got wrong. What the plan asks of it is that no frame it chooses is
/// late on that trace, and that it climbs back when the times fall.
library;

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' as vm;

/// A table shaped like a measured one: cost falls with the pixel count and
/// the tier, the picture gets worse with both.
QualityTable _table() => QualityTable(
  deviceClass: DeviceClass.desktop,
  rows: <QualityRow>[
    for (final s in QualitySetting.grid)
      QualityRow(
        s,
        cost: s.renderScale * s.renderScale * (1.0 - 0.15 * s.tier),
        flip: (1.0 - s.renderScale) * 0.3 + s.tier * 0.02,
      ),
  ],
);

/// Microseconds per unit of cost at frame [t]: 14 ms, warming to 30 ms over
/// 200 frames, hot for 100, cooling to 10 ms over 50; then something in the
/// background taking three per cent more every frame for 40 frames, holding,
/// and letting go.
double _load(int t) => switch (t) {
  < 100 => 14000.0,
  < 300 => 14000.0 + (t - 100) * 80.0,
  < 400 => 30000.0,
  < 450 => 30000.0 - (t - 400) * 400.0,
  < 550 => 10000.0,
  < 590 => 10000.0 * math.pow(1.03, t - 550),
  < 650 => 10000.0 * math.pow(1.03, 40),
  _ => 10000.0,
};

/// What row [i] really costs on the simulated device: the table's guess off
/// by up to three per cent, differently for every row.
double _truth(QualityTable table, int i, int t) =>
    _load(t) * table.rows[i].cost * (1.0 + 0.03 * math.sin(i * 1.7));

const AdaptiveQualitySettings _on = AdaptiveQualitySettings(enabled: true);

void main() {
  test('the budget is a Duration, sixty frames a second by default', () {
    expect(_on.budget, const Duration(microseconds: 16667));
    expect(
      _on.copyWith(budget: const Duration(milliseconds: 33)).budget,
      const Duration(milliseconds: 33),
    );
  });

  test('no chosen frame is late on a trace that warms and cools', () {
    final table = _table();
    final controller = AdaptiveQuality(table, settings: _on);
    var late = 0;
    var lowest = 0;
    for (var t = 0; t < 800; t++) {
      final i = controller.index;
      final micros = _truth(table, i, t);
      if (t > 0 && micros > _on.budget.inMicroseconds) late++;
      lowest = math.max(lowest, i);
      controller.recordFrame(micros.round());
    }
    // Mutation: let the load follow a slow frame by the exponential average
    // instead of at once, and the warm-up makes frames late.
    expect(late, 0);
    // Hot, it had to give quality away...
    expect(lowest, greaterThan(0));
    // ...and cooled, it climbs back to full. Mutation: never climb.
    expect(controller.index, 0);
    expect(controller.row.setting, QualitySetting.full);
  });

  test('it waits before climbing, and does not flicker between two rows', () {
    final table = _table();
    final controller = AdaptiveQuality(table, settings: _on);
    // Hot enough that full does not fit.
    for (var t = 0; t < 5; t++) {
      controller.recordFrame(_truth(table, controller.index, 350).round());
    }
    final hot = controller.index;
    expect(hot, greaterThan(0));
    // Cooler at once: nothing moves for fewer than `climbFrames` frames.
    var changes = 0;
    var last = controller.index;
    for (var t = 0; t < _on.climbFrames - 1; t++) {
      controller.recordFrame(_truth(table, controller.index, 700).round());
      if (controller.index != last) changes++;
      last = controller.index;
    }
    // Mutation: climb on the first frame that fits.
    expect(changes, 0);
    expect(controller.index, hot);
  });

  test('in motion it trades resolution first, and takes it back after', () {
    final table = _table();
    const settings = AdaptiveQualitySettings(
      enabled: true,
      motionThreshold: 0.01,
      motionScale: 0.7,
    );
    final controller = AdaptiveQuality(table, settings: settings);
    controller.recordFrame(_truth(table, 0, 700).round());
    expect(controller.index, 0);

    controller.recordFrame(
      _truth(table, controller.index, 700).round(),
      motion: 0.05,
    );
    // The best row at 0.7 or below, which with room to spare is 0.7 itself
    // at full effects. Mutation: ignore `motion`.
    expect(controller.row.setting.renderScale, lessThanOrEqualTo(0.7));
    expect(controller.row.setting.tier, 0);

    for (var t = 0; t < settings.climbFrames; t++) {
      controller.recordFrame(_truth(table, controller.index, 700).round());
    }
    expect(controller.row.setting, QualitySetting.full);
  });

  test('off, it sits at full and passes the settings through untouched', () {
    final table = _table();
    final controller = AdaptiveQuality(table);
    for (var t = 0; t < 50; t++) {
      controller.recordFrame(1000000);
    }
    expect(controller.index, 0);
    const full = RenderSettings(
      ambientOcclusion: AmbientOcclusionSettings(enabled: true),
    );
    expect(identical(controller.apply(full), full), isTrue);
  });

  group('a setting', () {
    const full = RenderSettings(
      ambientOcclusion: AmbientOcclusionSettings(enabled: true, samples: 12),
      volumetricFog: VolumetricFogSettings(enabled: true, steps: 24),
      shadows: ShadowSettings(resolution: 2048, cubeResolution: 512),
      frameWorkBudget: Duration(microseconds: 2000),
    );

    test('at full is the application\'s own settings, the same object', () {
      expect(identical(QualitySetting.full.apply(full), full), isTrue);
    });

    test('pulls its levers down and never switches anything on', () {
      const setting = QualitySetting(renderScale: 0.7, tier: 2);
      final applied = setting.apply(full);
      expect(applied.renderScale, closeTo(0.7, 1e-12));
      expect(applied.ambientOcclusion.samples, 6);
      expect(applied.volumetricFog.steps, 12);
      expect(applied.shadows.resolution, 1024);
      expect(applied.shadows.cubeResolution, 256);
      expect(applied.frameWorkBudget, const Duration(microseconds: 1000));
      // Off in the application's settings, and left off and untouched.
      expect(applied.reflections.enabled, isFalse);
      expect(identical(applied.reflections, full.reflections), isTrue);
      expect(applied.lightShafts.enabled, isFalse);
    });

    test('marches reflections fewer steps at a smaller size, only down', () {
      final withReflections = full.copyWith(
        reflections: const ReflectionSettings(enabled: true, steps: 128),
      );
      final tier2 = const QualitySetting(
        renderScale: 1.0,
        tier: 2,
      ).apply(withReflections).reflections;
      expect(tier2.steps, 64);
      expect(tier2.resolutionScale, 0.75);
      final tier3 = const QualitySetting(
        renderScale: 1.0,
        tier: 3,
      ).apply(withReflections).reflections;
      expect(tier3.steps, 32);
      expect(tier3.resolutionScale, 0.5);
      // An application already at a quarter keeps it.
      final small = withReflections.copyWith(
        reflections: withReflections.reflections.copyWith(
          resolutionScale: 0.25,
        ),
      );
      expect(
        const QualitySetting(
          renderScale: 1.0,
          tier: 3,
        ).apply(small).reflections.resolutionScale,
        0.25,
      );
    });

    test('takes the occlusion\'s depth chain at tier 2 and its specular share at 3', () {
      final gtao = full.copyWith(
        ambientOcclusion: const AmbientOcclusionSettings(
          enabled: true,
          method: AmbientOcclusionMethod.gtao,
          specularOcclusion: true,
        ),
      );
      AmbientOcclusionSettings at(int tier, RenderSettings s) => QualitySetting(
        renderScale: 1.0,
        tier: tier,
      ).apply(s).ambientOcclusion;
      expect(at(1, gtao).depthMips, isFalse);
      expect(at(1, gtao).specularOcclusion, isTrue);
      expect(at(2, gtao).depthMips, isTrue);
      expect(at(2, gtao).specularOcclusion, isTrue);
      expect(at(3, gtao).specularOcclusion, isFalse);
      // The kernel has no chain to read, and never gains one.
      final ssao = full.copyWith(
        ambientOcclusion: const AmbientOcclusionSettings(enabled: true),
      );
      expect(at(3, ssao).depthMips, isFalse);
    });

    test('scales the application\'s own render scale, not a fixed one', () {
      const setting = QualitySetting(renderScale: 0.5, tier: 0);
      expect(
        setting.apply(full.copyWith(renderScale: 0.8)).renderScale,
        closeTo(0.4, 1e-12),
      );
    });

    test('takes the temporal clip one k-DOP size down per tier', () {
      RenderSettings clipped(TemporalClip clip) => full.copyWith(
        antiAlias: AntiAliasSettings(
          temporal: TemporalSettings(enabled: true, clip: clip),
        ),
      );
      TemporalClip at(int tier, TemporalClip clip) => QualitySetting(
        renderScale: 1.0,
        tier: tier,
      ).apply(clipped(clip)).antiAlias.temporal.clip;
      // Mutation: drop the `antiAlias` lever in `QualitySetting.apply`; the
      // 32-DOP stays at every tier.
      expect(at(1, TemporalClip.kdop32), TemporalClip.kdop16);
      expect(at(2, TemporalClip.kdop32), TemporalClip.kdop8);
      expect(at(3, TemporalClip.kdop32), TemporalClip.aabb);
      expect(at(1, TemporalClip.kdop8), TemporalClip.aabb);
      // The box is the floor, and a resolve that is off stays off.
      expect(at(3, TemporalClip.aabb), TemporalClip.aabb);
      final off = QualitySetting(renderScale: 1.0, tier: 3).apply(full);
      expect(identical(off.antiAlias, full.antiAlias), isTrue);
    });
  });

  test('every class has a table, best picture first, full at the top', () {
    for (final deviceClass in DeviceClass.values) {
      final table = QualityTable.of(deviceClass);
      expect(table.rows, hasLength(QualitySetting.grid.length));
      expect(table.rows.first.setting, QualitySetting.full);
      expect(table.rows.first.cost, 1.0);
      expect(table.rows.first.flip, 0.0);
      for (var i = 1; i < table.rows.length; i++) {
        expect(
          table.rows[i].flip,
          greaterThanOrEqualTo(table.rows[i - 1].flip),
        );
      }
    }
  });

  group('screen motion', () {
    vm.Matrix4 viewProjection(double yaw) {
      final camera = vm.makePerspectiveMatrix(1.0, 1.5, 0.1, 100.0);
      return camera * vm.Matrix4.rotationY(yaw);
    }

    test('is nought for a still camera', () {
      expect(
        screenMotion(viewProjection(0.3), viewProjection(0.3)),
        closeTo(0.0, 1e-6),
      );
    });

    test('grows with how far the camera turned', () {
      final small = screenMotion(viewProjection(0.0), viewProjection(0.01));
      final large = screenMotion(viewProjection(0.0), viewProjection(0.05));
      expect(small, greaterThan(0.0));
      expect(large, greaterThan(small * 3.0));
    });
  });

  group('heat (F13)', () {
    test('the budget shrinks from the warm step to the throttling one', () {
      expect(_on.thermalBudgetShare(null), 1.0);
      expect(_on.thermalBudgetShare(0.3), 1.0);
      expect(_on.thermalBudgetShare(0.75), closeTo(0.8, 1e-12));
      expect(_on.thermalBudgetShare(1.0), closeTo(0.6, 1e-12));
      expect(_on.thermalBudgetShare(1.4), closeTo(0.6, 1e-12));
    });

    test('a warming phone lowers its row before the headroom runs out', () {
      final table = _table();
      // Full quality at 13 ms: inside the 60 Hz budget with its tenth to
      // spare, so a cool device never leaves the top row.
      double frame(int i) => 13000.0 * table.rows[i].cost;
      final cool = AdaptiveQuality(table, settings: _on);
      final warming = AdaptiveQuality(table, settings: _on);
      int? loweredAt;
      for (var t = 0; t <= 100; t++) {
        // The forecast climbs from cool to throttling over 100 frames.
        final pressure = t / 100.0;
        cool.recordFrame(frame(cool.index).round());
        warming.recordFrame(
          frame(warming.index).round(),
          thermalPressure: pressure,
        );
        if (warming.index > 0) loweredAt ??= t;
      }
      expect(cool.index, 0);
      // Mutation: ignore `thermalPressure`; the warming phone stays at full
      // until the system throttles it and its frames are late.
      expect(loweredAt, isNotNull);
      expect(loweredAt, lessThan(100));
      expect(warming.index, greaterThan(0));
    });

    test('a policy reads the pressure and the passes', () {
      final table = _table();
      final seen = _Seen();
      final controller = AdaptiveQuality(table, settings: _on, policy: seen);
      final passes = <FramePass>[_pass('volumetric fog', 3000)];
      controller.recordFrame(9000, thermalPressure: 0.7, passes: passes);
      expect(seen.last!.thermalPressure, 0.7);
      expect(seen.last!.passes, same(passes));
      expect(seen.last!.stepsShed, isEmpty);
    });
  });

  group('one effect off before every effect thinner (B5)', () {
    const full = RenderSettings(
      volumetricFog: VolumetricFogSettings(enabled: true, steps: 24),
      ambientOcclusion: AmbientOcclusionSettings(enabled: true),
    );

    // A frame of [base] microseconds plus the fog and the occlusion where
    // they are on, all scaled by the row's cost, with the passes it reports.
    (int, List<FramePass>) frame(
      QualityTable table,
      AdaptiveQuality controller,
      double base,
    ) {
      final shed = controller.stepsShed;
      final scale = table.rows[controller.index].cost;
      final fog = shed.contains(RenderStep.volumetricFog) ? 0 : 5000;
      final ao = shed.contains(RenderStep.ambientOcclusion) ? 0 : 1500;
      final passes = <FramePass>[
        _pass('scene', (base * scale).round()),
        if (fog > 0) _pass('volumetric fog', (fog * scale).round()),
        if (ao > 0) _pass('ssao', (ao * scale * 0.7).round()),
        if (ao > 0) _pass('ssao blur', (ao * scale * 0.3).round()),
      ];
      final micros = passes.fold<int>(0, (sum, p) => sum + p.gpuMicros!);
      return (micros, passes);
    }

    test('the costliest step goes and the row stays', () {
      final table = _table();
      final controller = AdaptiveQuality(table, settings: _on);
      // 11 + 5 + 1.5 ms: over the budget's nine tenths, and under it with
      // the fog gone.
      for (var t = 0; t < 3; t++) {
        final (micros, passes) = frame(table, controller, 11000);
        controller.recordFrame(micros, passes: passes);
      }
      // Mutation: skip the shedding; the controller steps down a row.
      expect(controller.index, 0);
      expect(controller.stepsShed, <RenderStep>{RenderStep.volumetricFog});
      final applied = controller.apply(full);
      expect(applied.volumetricFog.enabled, isFalse);
      expect(applied.ambientOcclusion.enabled, isTrue);
      expect(applied.stepsOff, contains(RenderStep.volumetricFog));
    });

    test('without the passes it steps down, as it always did', () {
      final table = _table();
      final controller = AdaptiveQuality(table, settings: _on);
      final (micros, _) = frame(table, controller, 11000);
      controller.recordFrame(micros);
      expect(controller.index, greaterThan(0));
      expect(controller.stepsShed, isEmpty);
    });

    test('with nothing left to shed it steps down', () {
      final table = _table();
      final controller = AdaptiveQuality(table, settings: _on);
      // 20 ms of scene alone: no effect's time saves the frame.
      final (micros, passes) = frame(table, controller, 20000);
      controller.recordFrame(micros, passes: passes);
      expect(controller.stepsShed, <RenderStep>{
        RenderStep.volumetricFog,
        RenderStep.ambientOcclusion,
      });
      expect(controller.index, greaterThan(0));
    });

    test('a shed step comes back once there is room for it', () {
      final table = _table();
      final controller = AdaptiveQuality(table, settings: _on);
      final (slow, slowPasses) = frame(table, controller, 11000);
      controller.recordFrame(slow, passes: slowPasses);
      expect(controller.stepsShed, contains(RenderStep.volumetricFog));
      // The scene gets cheap: 3 ms + 1.5 ms, and the fog's 5 ms back fits
      // under the restoring share.
      for (var t = 0; t < _on.climbFrames + 40; t++) {
        final (micros, passes) = frame(table, controller, 3000);
        controller.recordFrame(micros, passes: passes);
      }
      // Mutation: never restore.
      expect(controller.stepsShed, isEmpty);
      expect(controller.index, 0);
    });

    test('switched off, it forgets what it shed', () {
      final table = _table();
      final off = AdaptiveQuality(table);
      final (micros, passes) = frame(table, off, 11000);
      off.recordFrame(micros, passes: passes);
      expect(off.stepsShed, isEmpty);
      expect(identical(off.apply(full), full), isTrue);
    });
  });
}

FramePass _pass(String name, int gpuMicros) => FramePass(
  name: name,
  active: true,
  micros: 50,
  gpuMicros: gpuMicros,
  drawCalls: 1,
  triangles: 3,
  pipelineSwitches: 0,
);

final class _Seen extends QualityPolicy {
  QualityContext? last;

  @override
  int? choose(QualityContext context) {
    last = context;
    return null;
  }
}
