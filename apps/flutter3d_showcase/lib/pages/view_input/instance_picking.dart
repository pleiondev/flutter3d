// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Naming one copy of an instanced batch: a tap read by a ray on the host
/// and by the frame's id pass, the copy outlined on its own, and the pick's
/// depth and position in the scene.
///
/// Quoted by `instance_picking.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `instance-picking` page: four hundred blocks drawn as one batch, a
/// tap that selects one of them, its box drawn round it and a bead set where
/// the pick landed. Its check is that the ray named a copy, that the copy's
/// own box holds the point it hit, and that the box was drawn.
final class InstancePickingDemo extends ShowcaseDemo {
  static const int _side = 20;

  late final CameraNode _camera;
  late final InstancedMeshNode _blocks;
  late final MeshNode _bead;
  late final Scene _scene;
  final Raycaster _raycaster = Raycaster();
  double _aspect = 16 / 9;

  /// Where the last tap was, as fractions of the viewport from its top left.
  Offset tap = const Offset(0.52, 0.58);

  /// The copy the ray through [tap] hit, outlined in the picture.
  InstanceRef? selected;

  /// What the ray answered, in the scene.
  HitResult? hostHit;

  /// The id pass's answer to the last tap, once its frame has come back.
  PickResult? picked;

  /// The pick in flight, for a test to wait on.
  Future<PickResult?>? pending;

  bool _ask = true;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 11.0
      ..yaw = 0.35
      ..pitch = 0.75;
  }

  @override
  Scene build(DemoContext context) {
    _camera = context.camera;
    // #region batch
    // Four hundred blocks of one mesh and one material: one draw.
    _blocks = InstancedMeshNode(
      DeviceMesh.upload(
        context.device,
        CuboidShape(size: Vector3(0.36, 0.36, 0.36)).build(),
      ),
      RenderMaterial(
        name: 'blocks',
        baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
        roughness: 0.55,
      ),
      capacity: _side * _side,
      name: 'blocks',
    );
    for (var i = 0; i < _side * _side; i++) {
      final int x = i % _side, z = i ~/ _side;
      final double lift = 0.25 * math.sin(x * 0.6) * math.cos(z * 0.5);
      _blocks.addInstance(
        Matrix4.translationValues(
          (x - (_side - 1) / 2) * 0.45,
          0.18 + lift,
          (z - (_side - 1) / 2) * 0.45,
        ),
        color: LinearColor(0.3 + x / 30.0, 0.45, 0.85 - z / 30.0, 1.0),
      );
    }
    // #endregion batch
    _bead = MeshNode(
      DeviceMesh.upload(
        context.device,
        SphereShape(radius: 0.06, segments: 12, rings: 6).build(),
      ),
      RenderMaterial(
        name: 'bead',
        lighting: LightingModel.unlit,
        baseColor: LinearColor.fromSrgb(1.0, 0.85, 0.2, 1.0),
      ),
      name: 'bead',
    )..isVisible = false;
    // The bead marks where a pick landed; it is not something to pick.
    return _scene = Scene()
      ..ambientIntensity = 0.25 * LightNode.legacyUnit
      ..add(_blocks)
      ..add(_bead)
      ..add(
        LightNode(name: 'sun', intensity: 2.8 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.4, -1.0, -0.3)),
      );
  }

  @override
  void resize(DemoContext context, int width, int height) =>
      _aspect = width / math.max(1, height);

  @override
  void update(DemoContext context, double dt) {
    context.orbit.update(dt);
    if (!_ask) return;
    _ask = false;
    // #region ray
    // On the host, now: the ray tests the batch a copy at a time, on each
    // copy's triangles, and names the copy it hit.
    hostHit = _raycaster
        .setFromNdc(
          _camera,
          tap.dx * 2.0 - 1.0,
          1.0 - tap.dy * 2.0,
          aspect: _aspect,
        )
        .intersectScene(_scene);
    final int? copy = hostHit?.instanceIndex;
    selected = copy == null ? null : InstanceRef(_blocks, copy);
    // #endregion ray
    // #region pick
    // On the GPU, a frame later: the id pass gives every copy a number of its
    // own and writes the depth beside it, so the answer is the drawn pixel's.
    pending = context.renderer.pick(PickRequest(tap.dx, tap.dy))
      ..then((PickResult? result) {
        picked = result;
        final Vector3? point = result?.point;
        _bead.isVisible = point != null;
        if (point != null) _bead.setPositionFrom(point);
        if (result?.instanceIndex case final int i) {
          selected = InstanceRef(_blocks, i);
        }
      }, onError: (Object _) => picked = null);
    // #endregion pick
  }

  // #region tap
  /// A press asks again where it landed; it does not claim the pointer, so
  /// a drag still turns the camera.
  @override
  bool pointerDown(DemoContext context, Offset position, Size size) {
    tap = Offset(position.dx / size.width, position.dy / size.height);
    _ask = true;
    return false;
  }
  // #endregion tap

  // #region outline
  /// The selected copy is outlined alone; `highlighted` would outline the
  /// whole batch.
  @override
  RenderSettings settings(DemoContext context) =>
      RenderSettings(highlightedInstances: <InstanceRef>[?selected]);
  // #endregion outline

  @override
  Widget? viewportOverlay(BuildContext buildContext, DemoContext context) {
    final PickResult? result = picked;
    final String line = switch (result) {
      PickResult(:final int instanceIndex, :final double depth) =>
        'copy $instanceIndex of ${_blocks.count}, ${depth.toStringAsFixed(2)} m',
      PickResult(:final int instanceIndex) =>
        'copy $instanceIndex of ${_blocks.count}',
      _ => 'tap a block',
    };
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          line,
          style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 13),
        ),
      ),
    );
  }

  @override
  void verify(Scene scene, FrameResult frame) {
    final HitResult? hit = hostHit;
    final InstanceRef? copy = selected;
    if (hit == null || copy == null || hit.instanceIndex != copy.index) {
      throw StateError('the ray through the tap named no copy');
    }
    // The copy's own box, not the batch's, holds the point the ray hit.
    final Aabb3? box = copy.sceneBounds;
    if (box == null ||
        !box.containsVector3(hit.point) ||
        (_blocks.mesh.bounds.max - _blocks.mesh.bounds.min).length >
            (box.max - box.min).length + 1e-4) {
      throw StateError('copy ${copy.index}\'s box does not hold ${hit.point}');
    }
    // A box is twelve lines, drawn round that one copy.
    if (frame.debugLines < 12 || frame.drawCalls < 1) {
      throw StateError('the selected copy was not outlined');
    }
  }
}
