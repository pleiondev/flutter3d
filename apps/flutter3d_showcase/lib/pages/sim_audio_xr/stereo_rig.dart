/// Two cameras under a head, under a stage the application moves: a stereo
/// pair drawn side by side into one frame.
///
/// Quoted by `stereo_rig.md` and shown whole in the Source tab.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d/flutter3d.dart' as f3d show RenderMaterial;
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_stereo/flutter3d_stereo.dart';

/// The `stereo-rig` page: a ball seen by a stereo pair side by side. Its
/// check is that the rig draws two views, one filling each half of the frame.
final class StereoRigDemo extends ShowcaseDemo {
  // #region rig
  final StereoRig _rig = StereoRig();
  // #endregion rig

  late Scene _scene;

  @override
  Scene build(DemoContext context) {
    final material = f3d.RenderMaterial(
      name: 'ball',
      baseColor: LinearColor.fromSrgb(0.8, 0.5, 0.3, 1.0),
    );
    final ball = MeshNode(
      DeviceMesh.upload(context.device, SphereShape(segments: 24).build()),
      material,
    )..setPosition(0, 0, -2);
    _rig.stage.setPosition(0, 0, 0);
    _scene = Scene()
      ..add(_rig.stage)
      ..add(ball)
      ..add(
        LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.4, -1.0, -0.3)),
      );
    return _scene;
  }

  @override
  Widget? customBody(BuildContext buildContext, DemoContext context) {
    // #region surface
    return StereoSurface(
      renderer: context.renderer,
      scene: _scene,
      rig: _rig,
      settings: () => _pair.forStereo(),
      onBeforeDraw: () {},
    );
    // #endregion surface
  }

  // #region multiview
  // Both eyes in one scene pass where the device has multiview; elsewhere
  // the frame draws them a view at a time and says why.
  static const RenderSettings _pair = RenderSettings(multiview: true);

  @override
  List<CameraView> views(DemoContext context) => _rig.views;

  @override
  RenderSettings settings(DemoContext context) => _pair.forStereo();
  // #endregion multiview

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region views
    // Two views, side by side, half the frame's width apart.
    if (_rig.views.length != 2) {
      throw StateError('a stereo rig draws exactly two views');
    }
    final left = _rig.views[0].viewportFraction;
    final right = _rig.views[1].viewportFraction;
    // #endregion views
    if (left.x != 0.0 || right.x != 0.5 || left.width != 0.5) {
      throw StateError(
        'the left view should fill the left half of the '
        'frame and the right view the right half',
      );
    }
    // #region eyes
    // Each view says which eye it is, so a pipeline's `when: {eye: [...]}`
    // holds for it without the application tagging the views itself.
    final List<String?> eyes = <String?>[
      for (final CameraView view in _rig.views) view.settings.eye,
    ];
    // #endregion eyes
    if (eyes.first != 'left' || eyes.last != 'right') {
      throw StateError('the views say they are the eyes $eyes');
    }
    if (frame.multiviewViews != 2 && frame.multiviewDeclined == null) {
      throw StateError('the pair neither drew in one pass nor said why not');
    }
  }
}
