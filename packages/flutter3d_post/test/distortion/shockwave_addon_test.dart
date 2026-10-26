/// The shockwave: rings spawned on the addon reach its stage as uniforms,
/// on the frames they are alive in, and on no other.
///
///     dart test test/distortion/shockwave_addon_test.dart
library;

import 'package:flutter3d_core/flutter3d_core.dart' show ResourceOverflow;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show PluginApiVersion, PluginTouches, RenderAnchor;
import 'package:flutter3d_post/distortion.dart';
import 'package:test/test.dart';

import '../stages/runtime_stage.dart';

/// The crest's scale: `x(1 − x²)` peaks at 2/(3√3).
const double _crest = 2.598076211353316;

void main() {
  test('a view plugin on plugin API 1.0, in the package\'s namespace', () {
    final manifest = ShockwaveAddon().manifest;
    expect(manifest.idProblem, isNull);
    expect(manifest.id, 'flutter3d_post.shockwave');
    expect(manifest.touches, PluginTouches.view);
    expect(manifest.apiVersion, const PluginApiVersion(1, 0));
  });

  test(
    'a ring grows at its speed and fades as the square of the time left',
    () {
      const wave = Shockwave(x: 0.5, y: 0.5, speed: 2.0, durationSeconds: 0.5);
      expect(wave.radiusAt(0.25), 0.5);
      expect(wave.strengthAt(0.0), wave.strength);
      // Mutation: fade straight down rather than as the square.
      expect(wave.strengthAt(0.25), closeTo(wave.strength * 0.25, 1e-12));
      expect(wave.strengthAt(0.5), 0.0);
      expect(wave.strengthAt(9.0), 0.0);
    },
  );

  test('installed, its step is placed at the end of the frame, after tone '
      'mapping, and draws nothing until a ring is spawned', () async {
    final stage = RuntimeStage();
    stage.install(<ShockwaveAddon>[ShockwaveAddon()]);
    await stage.shaders.settled;
    // Mutation: a program that sets a uniform the stage does not declare,
    // and the step is off with that reason here.
    expect(stage.shaders.statuses, <String, String?>{shockwaveStepName: null});
    expect(
      stage.renderer.renderSteps.nodesAt(RenderAnchor.beforePresent),
      contains(shockwaveStepName),
    );
    // Mutation: draw every frame with the uniforms' defaults.
    expect(stage.frame('PostShockwave').params, isEmpty);
  });

  test('a spawned ring is drawn from the next frame, from where it was '
      'spawned, at its full push', () async {
    final stage = RuntimeStage();
    final shockwaves = ShockwaveAddon(thickness: 0.1, fringe: 0.25);
    stage.install(<ShockwaveAddon>[shockwaves]);
    await stage.shaders.settled;

    shockwaves.spawn(const Shockwave(x: 0.25, y: 0.75, strength: 0.04));
    final drawn = stage.frame('PostShockwave').params.single;
    // Its age counts from this frame's time: nought, so no radius yet.
    expect(drawn['wave0'], f32(<double>[0.25, 0.75, 0.0, 0.04 * _crest]));
    // Mutation: hand an unused slot a ring, and the picture bends where
    // nothing was spawned.
    for (final unused in <String>['wave1', 'wave2', 'wave3']) {
      expect(drawn[unused]![3], 0.0, reason: unused);
    }
    expect(drawn['thickness'], f32(<double>[0.1]));
    expect(drawn['fringe'], f32(<double>[0.25]));
    // Mutation: the picture's height over its width.
    expect(
      drawn['aspect'],
      f32(<double>[RuntimeStage.width / RuntimeStage.height]),
    );
  });

  test('a fifth ring lets the oldest go', () async {
    final stage = RuntimeStage();
    final shockwaves = ShockwaveAddon();
    stage.install(<ShockwaveAddon>[shockwaves]);
    await stage.shaders.settled;
    for (var i = 0; i < 5; i++) {
      shockwaves.spawn(Shockwave(x: i / 10.0, y: 0.5));
    }
    final (:result, :params) = stage.frame('PostShockwave');
    final drawn = params.single;
    expect(<double>[
      for (final slot in <String>['wave0', 'wave1', 'wave2', 'wave3'])
        drawn[slot]![0],
    ], f32(<double>[0.1, 0.2, 0.3, 0.4]));
    expect(shockwaves.alive, ShockwaveAddon.maxWaves);
    // And the frame says one ring was let go, in its list of overflows.
    // Mutation: drop the oldest without reporting it, and the list is empty.
    expect(
      result.overflowOf(ShockwaveAddon.overflowResource),
      const ResourceOverflow(
        resource: ShockwaveAddon.overflowResource,
        capacity: ShockwaveAddon.maxWaves,
        dropped: 1,
      ),
    );
    expect(stage.frame('PostShockwave').result.overflows, isEmpty);
  });

  test('a ring past its duration is let go, and the step draws nothing '
      'again', () async {
    final stage = RuntimeStage();
    final shockwaves = ShockwaveAddon();
    stage.install(<ShockwaveAddon>[shockwaves]);
    await stage.shaders.settled;
    // A microsecond: gone by the frame after the one that starts it.
    shockwaves.spawn(const Shockwave(x: 0.5, y: 0.5, durationSeconds: 1e-6));
    expect(stage.frame('PostShockwave').params, hasLength(1));
    expect(stage.frame('PostShockwave').params, isEmpty);
    expect(shockwaves.alive, 0);
  });

  test('switched off, its step and pass go, and its rings with them', () async {
    final stage = RuntimeStage();
    final shockwaves = ShockwaveAddon();
    final host = stage.install(<ShockwaveAddon>[shockwaves]);
    await stage.shaders.settled;
    shockwaves.spawn(const Shockwave(x: 0.5, y: 0.5));
    host
      ..disable(shockwaves.id)
      ..applyPending(1);
    expect(
      stage.renderer.renderSteps.nodesAt(RenderAnchor.beforePresent),
      isNot(contains(shockwaveStepName)),
    );
    expect(stage.renderer.renderSteps.named(shockwaveStepName), isNull);
    expect(shockwaves.alive, 0);
  });

  test('with no RuntimeShaders to build its stage, it registers nothing', () {
    final stage = RuntimeStage()
      ..installWithoutShaders(<ShockwaveAddon>[ShockwaveAddon()]);
    expect(stage.renderer.renderSteps.named(shockwaveStepName), isNull);
  });
}
