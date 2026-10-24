/// Colour vision as a step: `ColorVision`'s matrix reaches the stage row by
/// row, with the compare line, while a vision is set, and nothing is drawn
/// while none is.
///
///     dart test test/accessibility/color_vision_addon_test.dart
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show PluginApiVersion, PluginTouches, RenderAnchor;
import 'package:flutter3d_post/accessibility.dart';
import 'package:flutter3d_post/distortion.dart';
import 'package:test/test.dart';

import '../stages/runtime_stage.dart';

void main() {
  test('a view plugin on plugin API 1.0, in the package\'s namespace', () {
    final manifest = ColorVisionAddon().manifest;
    expect(manifest.idProblem, isNull);
    expect(manifest.id, 'flutter3d_post.color_vision');
    expect(manifest.touches, PluginTouches.view);
    expect(manifest.apiVersion, const PluginApiVersion(1, 0));
  });

  test('off until a vision is set: the frame draws nothing of it', () async {
    final stage = RuntimeStage();
    stage.install(<ColorVisionAddon>[ColorVisionAddon()]);
    await stage.shaders.settled;
    expect(stage.shaders.statuses, <String, String?>{
      colorVisionStepName: null,
    });
    expect(
      stage.renderer.renderSteps.nodesAt(RenderAnchor.beforePresent),
      contains(colorVisionStepName),
    );
    // Mutation: draw the identity every frame.
    expect(stage.frame('PostColorVision').params, isEmpty);
  });

  test(
    'a protan simulation draws with the paper\'s matrix, row by row',
    () async {
      final stage = RuntimeStage();
      final addon = ColorVisionAddon();
      stage.install(<ColorVisionAddon>[addon]);
      await stage.shaders.settled;

      const vision = ColorVision.simulate(ColorVisionDeficiency.protan);
      addon.vision = vision;
      final drawn = stage.frame('PostColorVision').params.single;
      final m = vision.matrix;
      // Mutation: hand the stage the matrix's columns, and red and blue swap
      // what they take from each other.
      expect(drawn['red'], f32(m.sublist(0, 3)));
      expect(drawn['green'], f32(m.sublist(3, 6)));
      expect(drawn['blue'], f32(m.sublist(6, 9)));
      expect(drawn['compare'], f32(<double>[0.0]));
    },
  );

  test('its correction, and the compare line, reach the next frame', () async {
    final stage = RuntimeStage();
    final addon = ColorVisionAddon(
      vision: const ColorVision.simulate(ColorVisionDeficiency.deutan),
    );
    stage.install(<ColorVisionAddon>[addon]);
    await stage.shaders.settled;
    stage.frame('PostColorVision');

    const correct = ColorVision.correct(ColorVisionDeficiency.protan);
    addon
      ..vision = correct
      ..compare = 0.5;
    final drawn = stage.frame('PostColorVision').params.single;
    // Mutation: read the vision once at install.
    expect(drawn['red'], f32(correct.matrix.sublist(0, 3)));
    expect(drawn['compare'], f32(<double>[0.5]));

    addon.vision = null;
    expect(stage.frame('PostColorVision').params, isEmpty);
  });

  test('the compare line is a share of the picture', () {
    expect(() => ColorVisionAddon(compare: 1.5), throwsArgumentError);
    expect(() => ColorVisionAddon().compare = -0.1, throwsArgumentError);
  });

  test('after the shockwave, which bends the picture it shows', () async {
    final stage = RuntimeStage();
    // Installed the other way round, so the order is the constraint's.
    stage.install(<RenderStepAddon>[ColorVisionAddon(), ShockwaveAddon()]);
    await stage.shaders.settled;
    final plan = stage.renderer.planFrame(
      scene: Scene()..add(stage.camera),
      views: <CameraView>[CameraView(camera: stage.camera)],
      settings: const RenderSettings(),
    );
    final order = <String>[for (final node in plan.order) node.name];
    // Mutation: drop the shockwave's `before`.
    expect(
      order.indexOf(shockwaveStepName),
      lessThan(order.indexOf(colorVisionStepName)),
    );
  });

  test('switched off, its step and pass go', () async {
    final stage = RuntimeStage();
    final addon = ColorVisionAddon(
      vision: const ColorVision.correct(ColorVisionDeficiency.tritan),
    );
    final host = stage.install(<ColorVisionAddon>[addon]);
    await stage.shaders.settled;
    expect(stage.frame('PostColorVision').params, hasLength(1));
    host
      ..disable(addon.id)
      ..applyPending(1);
    expect(stage.renderer.renderSteps.named(colorVisionStepName), isNull);
    expect(stage.frame('PostColorVision').params, isEmpty);
  });
}
