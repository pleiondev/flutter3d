/// Handles that move, turn and scale any node, and a navigation cube that
/// swings the camera to a face, an edge or a corner.
///
/// Quoted by `transform_gizmo.md` and shown whole in the Source tab.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';

/// The `transform-gizmo` page: a lamp on a floor with a gizmo over it. A
/// slider drags the lamp's X arrow as a pointer would, in snapped steps, and
/// a choice of navigation cube regions turns the camera. Its check is that
/// the drag moved the lamp by whole steps and handed back one change.
final class TransformGizmoDemo extends ShowcaseDemo {
  late final CameraNode _camera;
  late final OrbitController _orbit;
  late final MeshOverlay _overlay;
  late final MeshNode _lamp;
  TransformGizmoChange? _lastChange;
  double _drag = 0.0;
  int _region = 0;

  // #region gizmo
  final TransformGizmo _gizmo = TransformGizmo(
    snapping: const TransformGizmoSnapping(translate: 0.25, rotate: 0.2618),
  );
  // #endregion gizmo

  /// The regions the choice offers, the cube's faces and one corner.
  static final List<NavCubeRegion> _regions = <NavCubeRegion>[
    NavCubeRegion(0, 0, 1),
    NavCubeRegion(1, 0, 0),
    NavCubeRegion(0, 1, 0),
    NavCubeRegion(1, 1, 1),
  ];

  @override
  Scene build(DemoContext context) {
    _camera = context.camera;
    _orbit = context.orbit;
    _lamp = MeshNode(
      DeviceMesh.upload(
        context.device,
        CuboidShape(size: Vector3(0.4, 0.8, 0.4)).build(),
      ),
      RenderMaterial(
        name: 'lamp',
        baseColor: LinearColor.fromSrgb(0.85, 0.75, 0.55, 1.0),
        roughness: 0.5,
      ),
      name: 'lamp',
    )..setPosition(0, 0.4, 0);
    final floor = MeshNode(
      DeviceMesh.upload(
        context.device,
        CuboidShape(size: Vector3(4, 0.05, 4)).build(),
      ),
      RenderMaterial(
        name: 'floor',
        baseColor: LinearColor.fromSrgb(0.35, 0.37, 0.4, 1.0),
        roughness: 0.9,
      ),
      name: 'floor',
    )..setPosition(0, -0.025, 0);
    _overlay = MeshOverlay(
      vertexShader: context.renderer.shaders['DebugLineVertex']!,
      fragmentShader: context.renderer.shaders['DebugLine']!,
    );
    context.renderer.renderSteps.addContributor(_overlay);
    _gizmo.target = _lamp;
    return Scene()
      ..add(floor)
      ..add(_lamp)
      ..add(
        LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.4, -1.0, -0.3)),
      );
  }

  // #region drag
  /// Drags the X arrow [metres] to the right as a pointer would: a press on
  /// the arrow seen from straight in front, a move, a release.
  void _dragBy(double metres) {
    _lastChange?.undo();
    _lastChange = null;
    final view = ViewScale(eye: Vector3(0, 0.4, 10), pixel: 0.01);
    final pivot = _lamp.readScenePosition();
    LocalRay at(double x) =>
        LocalRay(Vector3(x, pivot.y, 10), Vector3(0, 0, -1));
    final grab = pivot.x + 5.0;
    if (!_gizmo.begin(at(grab), view)) return;
    _gizmo.drag(at(grab + metres));
    _lastChange = _gizmo.end();
  }
  // #endregion drag

  @override
  void resize(DemoContext context, int width, int height) {
    // #region draw
    _overlay
      ..clear()
      ..lookThrough(_camera, width.toDouble(), height.toDouble());
    _gizmo.drawInto(_overlay, ViewScale.ofCamera(_camera, height.toDouble()));
    // #endregion draw
  }

  @override
  void update(DemoContext context, double dt) => _orbit.update(dt);

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Handles',
      options: const <String>['Move', 'Turn', 'Scale'],
      index: () => TransformGizmoMode.values.indexOf(_gizmo.mode),
      onChanged: (int index) => _gizmo.mode = TransformGizmoMode.values[index],
    ),
    SliderControl(
      'Drag the X arrow',
      min: -1.5,
      max: 1.5,
      value: () => _drag,
      onChanged: (double value) {
        _drag = value;
        _dragBy(value);
      },
      format: (double value) => '${value.toStringAsFixed(2)} m',
    ),
    // #region cube
    ChoiceControl(
      'View from',
      options: <String>[for (final r in _regions) r.label],
      index: () => _region,
      onChanged: (int index) {
        _region = index;
        _regions[index].view(currentYaw: _orbit.yaw).applyTo(_orbit);
      },
    ),
    // #endregion cube
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) {
      throw StateError('the lamp was not drawn');
    }
    // A pointer that travels 0.6 m moves the lamp by two quarter-metre
    // steps, and the drag leaves one change behind for the history.
    _dragBy(0.6);
    final change = _lastChange;
    final x = _lamp.readPosition().x;
    if (change == null || (x - 0.5).abs() > 1e-5) {
      throw StateError('the snapped drag left the lamp at $x');
    }
    change.undo();
    if (_lamp.readPosition().x.abs() > 1e-6) {
      throw StateError('undoing the drag did not put the lamp back');
    }
    _lastChange = null;
    if (_overlay.handlesThrough.isEmpty) {
      throw StateError('the gizmo was not drawn');
    }
  }
}
