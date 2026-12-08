// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A product page in one widget: `ModelViewer3D` reading a model from a
/// URL, a picture standing over it and a bar counting the bytes until it
/// arrives, framed when it lands, lit by a preset and idling on a
/// turntable.
///
/// Quoted by `model_viewer.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `model-viewer` page: the robot of the samples in a `ModelViewer3D`,
/// with a light preset, a turntable and the studio behind it in the panel.
/// Its check is the framing rule the viewer documents (the whole model in
/// the picture from where it puts the camera) and the preset's light on
/// the scene.
final class ModelViewerDemo extends ShowcaseDemo {
  /// The page, reading the robot over the network from beside [base] when
  /// one is given; in a browser [base] is the page's own address.
  ModelViewerDemo({Uri? base}) : base = base ?? (kIsWeb ? Uri.base : null);

  /// Which of `ViewerEnvironment.presets` lights the model.
  int light = 1;

  /// Whether the model idles on a turntable until a drag takes it.
  bool turntable = true;

  /// Whether the preset stands behind the model instead of the page.
  bool studioBehind = false;

  final ModelViewer3DController _viewer = ModelViewer3DController();
  late final ModelAsset _asset;
  late final CameraNode _camera;
  EnvironmentCube? _cube;

  /// The robot of the samples. CC0, Tomás Laulhé, with facial morph
  /// targets by Don McCurdy; see
  /// `packages/flutter3d_samples/assets/ATTRIBUTION.md`.
  static const String _asset464k =
      'packages/flutter3d_samples/assets/RobotExpressive.glb';

  // #region source
  /// The address the page is served from: `Uri.base` in a browser, null
  /// on the desktop.
  final Uri? base;

  /// Where the model is. In a browser it is a URL beside the page, so the
  /// viewer reads it over the network with nothing registered and counts
  /// the bytes as they come; anywhere else the same file is an asset of
  /// the app.
  String get source => switch (base) {
    final Uri page => page.resolve('assets/$_asset464k').toString(),
    null => _asset464k,
  };
  // #endregion source

  // #region viewer
  @override
  Widget? customBody(BuildContext buildContext, DemoContext context) =>
      ModelViewer3D(
        source: source,
        semanticsLabel: 'A small yellow robot',
        controller: _viewer,
        device: DeviceSettings(device: context.device),
        // Stands over the view until the model is in the scene: what a
        // product page shows first, so it does not jump.
        placeholder: const _Poster(),
        progressBuilder: (BuildContext _, ModelViewerProgress progress) =>
            _Progress(progress),
        environment: ViewerEnvironment.presets[light],
        showsEnvironment: studioBehind,
        clearColor: LinearColor.fromSrgb(0.09, 0.1, 0.12, 1.0),
        autoRotate: turntable,
        minPitch: 0.0,
        maxPitch: 1.1,
      );
  // #endregion viewer

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Light',
      options: <String>[
        for (final ViewerEnvironment e in ViewerEnvironment.presets) e.name,
      ],
      index: () => light,
      onChanged: (int i) => light = i,
    ),
    // #region turntable
    ToggleControl(
      'Turntable',
      value: () => turntable,
      onChanged: (bool v) {
        turntable = v;
        // The widget reads `autoRotate` when it changes; a drag stops the
        // turn on its own, so the switch also starts it again.
        if (_viewer.isAttached) _viewer.orbit.isAutoRotating = v;
      },
    ),
    // #endregion turntable
    ToggleControl(
      'Light behind the model',
      value: () => studioBehind,
      onChanged: (bool v) => studioBehind = v,
    ),
  ];

  // What the test draws: the same file, framed by the rule the viewer
  // states, in the same preset's light.
  @override
  Future<void> prepare(DemoContext context) async {
    final ModelDocument document = await loadModelByPath(_asset464k);
    _asset = await ModelAsset.fromDocument(document, device: context.device);
  }

  @override
  Scene build(DemoContext context) {
    _camera = context.camera;
    final Scene scene = Scene()
      ..ambientColor = LinearColor(0.6, 0.62, 0.66)
      ..ambientIntensity = 0.3 * LightNode.legacyUnit
      ..add(
        LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.4, -1.0, -0.5)),
      );
    final ModelInstance robot = _asset.instantiate(scene);
    final SkySettings? sky = ViewerEnvironment.presets[light].sky;
    if (sky != null && EnvironmentMap.isSupportedOn(context.device)) {
      final EnvironmentCube cube = EnvironmentMap.fromSky(context.device, sky);
      _cube = cube;
      scene
        ..environment = cube.texture
        ..environmentLevels = cube.levels;
    }
    // #region framing
    // Framed as the viewer frames a model when it lands: turned round the
    // middle of its box, from where its bounding sphere fills a 45-degree
    // view with a quarter to spare.
    final Aabb3 bounds = robot.root.subtreeBounds!;
    final Vector3 middle = (bounds.min + bounds.max)..scale(0.5);
    final double radius = ((bounds.max - bounds.min)..scale(0.5)).length;
    context.orbit
      ..distance = radius / math.sin(math.pi / 8) * 1.25
      ..pitch = 0.3
      ..yaw = 0.6;
    context.orbit.target.setFrom(middle);
    context.orbit.apply();
    // #endregion framing
    return scene;
  }

  @override
  void dispose() {
    _viewer.dispose();
    _cube?.texture.dispose();
    _asset.dispose();
  }

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) throw StateError('the robot was not drawn');
    // #region check
    // Every corner of the model's box lands inside the picture from where
    // the framing put the camera, at the size the frame was drawn.
    final Aabb3 bounds = scene.root.subtreeBounds!;
    final viewProjection = _camera.viewProjection(320 / 180);
    for (var i = 0; i < 8; i++) {
      final Vector4 clip = viewProjection.transformed(
        Vector4(
          i & 1 == 0 ? bounds.min.x : bounds.max.x,
          i & 2 == 0 ? bounds.min.y : bounds.max.y,
          i & 4 == 0 ? bounds.min.z : bounds.max.z,
          1.0,
        ),
      );
      if (clip.w <= 0.0 ||
          (clip.x / clip.w).abs() > 1.0 ||
          (clip.y / clip.w).abs() > 1.0) {
        throw StateError('a corner of the robot is out of the picture');
      }
    }
    // The preset's light is on the scene wherever the device has cubes.
    if (_cube != null && scene.environment == null) {
      throw StateError('the preset did not light the scene');
    }
    // #endregion check
  }
}

/// The picture over the view until the model lands: a product page's
/// poster, here a plain card with the model's name.
final class _Poster extends StatelessWidget {
  const _Poster();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[Color(0xFF2A2F38), Color(0xFF15171C)],
      ),
    ),
    child: Center(
      child: Text(
        'RobotExpressive',
        style: TextStyle(color: Color(0xFF8A93A3), fontSize: 18.0),
      ),
    ),
  );
}

// #region progress
/// The load as it moves: the bytes while they arrive (a share when the
/// server said how many), then the stage after them.
final class _Progress extends StatelessWidget {
  const _Progress(this.progress);

  final ModelViewerProgress progress;

  @override
  Widget build(BuildContext context) {
    final double? share = progress.fraction;
    final AssetProgress? bytes = progress.bytes;
    final String said = switch (progress.state) {
      AssetLoadState.loading when bytes != null =>
        'reading ${(bytes.received / 1024).round()} KB',
      final AssetLoadState state => state.name,
    };
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              said,
              style: const TextStyle(color: Color(0xFFCFD6E2), fontSize: 12.0),
            ),
            const SizedBox(height: 6.0),
            SizedBox(
              height: 3.0,
              width: 200.0,
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: share ?? 0.3,
                child: const ColoredBox(color: Color(0xFFFFB03B)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// #endregion progress
