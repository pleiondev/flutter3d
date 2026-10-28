/// Rings that run out across the finished picture, bending it and fringing
/// it with colour at their crest: a blast, a spell landing, a tap on a
/// product card.
///
/// Quoted by `shockwave.md` and shown whole in the Source tab.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_post/distortion.dart';
import 'package:flutter3d_showcase/pages/post/post_stage.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `shockwave` page: the post stage drawn through a `Flutter3dView`
/// with the shockwave added to it, a ring spawned where the picture is
/// tapped and, while the switch is on, one every second and a half. Its
/// check is that a ring was spawned; its test, that the view's frames ran
/// the shockwave's step while one was in flight.
final class ShockwaveDemo extends ShowcaseDemo {
  /// Whether a ring starts on its own every second and a half.
  bool repeat = true;

  /// How far a ring's crest pushes the picture, in picture heights.
  double strength = 0.03;

  // #region addon
  /// The plugin, kept: it is what the page spawns rings on.
  final ShockwaveAddon shockwaves = ShockwaveAddon();
  // #endregion addon

  late final Scene _scene;
  double _sinceRing = 1.5;

  /// How many frames the view drew with the shockwave's step in them: one
  /// for every frame a ring was in flight.
  int framesWithRings = 0;

  @override
  void configureView(DemoContext context) => PostStage.frame(context);

  @override
  Scene build(DemoContext context) => _scene = PostStage.build(context).scene;

  @override
  void update(DemoContext context, double dt) {
    _sinceRing += dt;
    if (repeat && _sinceRing >= 1.5) {
      _sinceRing = 0.0;
      _spawn(0.5, 0.6);
    }
  }

  // #region spawn
  /// A ring from ([x], [y]), as fractions of the picture from its top left:
  /// where a tap lands, or where a blast projects onto the screen.
  void _spawn(double x, double y) =>
      shockwaves.spawn(Shockwave(x: x, y: y, strength: strength));
  // #endregion spawn

  @override
  Widget? customBody(BuildContext buildContext, DemoContext context) =>
      LayoutBuilder(
        builder: (BuildContext _, BoxConstraints box) => GestureDetector(
          // #region tap
          onTapUp: (TapUpDetails tap) => _spawn(
            tap.localPosition.dx / box.maxWidth,
            tap.localPosition.dy / box.maxHeight,
          ),
          // #endregion tap
          // #region view
          child: Flutter3dView(
            device: DeviceSettings(
              device: context.device,
              renderer: context.renderer,
            ),
            scene: _scene,
            camera: context.camera,
            view: ViewSettings(views: <CameraView>[context.view]),
            plugins: PluginSettings(plugins: <Flutter3dPlugin>[shockwaves]),
            onBeforeFrame: (EngineFrame _) =>
                context.orbit.syncProjectionDepth(context.camera),
            onFrame: (EngineFrame frame) {
              final FrameResult? result = frame.frame.result;
              if (result != null && passRan(result, shockwaveStepName)) {
                framesWithRings++;
              }
            },
          ),
          // #endregion view
        ),
      );

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ToggleControl(
      'A ring every 1.5 s',
      value: () => repeat,
      onChanged: (bool value) => repeat = value,
    ),
    SliderControl(
      'Strength',
      min: 0.005,
      max: 0.08,
      value: () => strength,
      onChanged: (double value) => strength = value,
      format: (double value) => '${(value * 100).toStringAsFixed(1)}% high',
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) {
      throw StateError('the stage was not drawn');
    }
    // The page's first update spawned a ring, which waits for the next
    // frame the view draws.
    if (shockwaves.alive < 1) {
      throw StateError('no ring was spawned');
    }
  }
}
