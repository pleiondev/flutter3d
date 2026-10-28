/// Finding which mesh a ray hits, entirely on the CPU: no frame, no readback,
/// an answer the moment it is asked.
///
/// Quoted by `raycast.md` and shown whole in the Source tab.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `raycast` page: a ball hit by a ray cast on the CPU. Its check is
/// that a ray through the centre of the screen hits the ball.
final class RaycastDemo extends ShowcaseDemo {
  late final CameraNode _camera;
  late final Scene _scene;

  // #region raycaster
  final Raycaster _raycaster = Raycaster();
  // #endregion raycaster

  /// What the last ray through the centre of the screen hit, or null when it
  /// missed.
  HitResult? lastHit;

  /// Which copy of the row of crates the probe drops onto, 0 to 3.
  int target = 3;

  /// What the probe dropped on crate [target] hit.
  HitResult? copyHit;

  /// What a probe through the gap beside that crate hit: nothing, since the
  /// ray tests each copy rather than the batch's box.
  HitResult? gapHit;

  @override
  Scene build(DemoContext context) {
    _camera = context.camera;
    final RenderMaterial stone = RenderMaterial(
      name: 'stone',
      baseColor: LinearColor.fromSrgb(0.7, 0.5, 0.4, 1.0),
      roughness: 0.7,
    );
    final MeshNode ball = MeshNode(
      DeviceMesh.upload(
        context.device,
        SphereShape(segments: 32, rings: 16).build(),
      ),
      stone,
      name: 'ball',
    );
    // #region crates
    // Five crates behind the ball, drawn as one batch.
    final InstancedMeshNode crates = InstancedMeshNode(
      DeviceMesh.upload(
        context.device,
        CuboidShape(size: Vector3(0.4, 0.4, 0.4)).build(),
      ),
      stone,
      capacity: 5,
      name: 'crates',
    );
    for (var i = 0; i < 5; i++) {
      crates.addInstance(Matrix4.translationValues(i * 0.8 - 1.6, 0.0, -2.0));
    }
    // #endregion crates
    _scene = Scene()
      ..add(ball)
      ..add(crates)
      ..add(
        LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.4, -1.0, -0.3)),
      );
    return _scene;
  }

  // #region cast
  void _castAtCentre() {
    _raycaster.setFromNdc(_camera, 0.0, 0.0, aspect: 16 / 9);
    lastHit = _raycaster.intersectScene(_scene);
  }
  // #endregion cast

  // #region copies
  void _dropOnCopy() {
    final double x = target * 0.8 - 1.6;
    _raycaster.ray.setFrom(Vector3(x, 5.0, -2.0), Vector3(0.0, -1.0, 0.0));
    copyHit = _raycaster.intersectScene(_scene);
    // Halfway to the next crate: inside the batch's box, between two copies.
    _raycaster.ray.setFrom(
      Vector3(x + 0.4, 5.0, -2.0),
      Vector3(0.0, -1.0, 0.0),
    );
    gapHit = _raycaster.intersectScene(_scene);
  }
  // #endregion copies

  @override
  void update(DemoContext context, double dt) {
    _dropOnCopy();
    _castAtCentre();
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    SliderControl(
      'Crate',
      min: 0,
      max: 3,
      divisions: 3,
      // Crate 4 has no gap to its right inside the batch, so the slider stops
      // at 3.
      value: () => target.toDouble(),
      onChanged: (double v) => target = v.round(),
      format: (double v) => '${v.round()}',
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) {
      throw StateError('the ball was not drawn');
    }
    // The ball sits on the camera's own axis, so a ray straight down the
    // middle of the screen has to find it.
    final HitResult? hit = lastHit;
    if (hit == null || hit.node?.name != 'ball') {
      throw StateError(
        'a ray through the centre of the screen missed the ball',
      );
    }
    if (copyHit?.node?.name != 'crates' || copyHit?.instanceIndex != target) {
      throw StateError(
        'the probe dropped on crate $target hit copy '
        '${copyHit?.instanceIndex} of ${copyHit?.node?.name}',
      );
    }
    if (gapHit != null) {
      throw StateError('a probe between two crates hit ${gapHit!.node?.name}');
    }
  }
}
