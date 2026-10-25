/// Handles that move, turn and scale any node, and a navigation cube that
/// swings the camera to a face, an edge or a corner.
///
/// Quoted by `transform_gizmo.md` and shown whole in the Source tab.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';

/// The `transform-gizmo` page: a lamp on a floor with a gizmo over it. A
/// pointer drags any handle, and a slider drags the X arrow as a pointer
/// would, in snapped steps; a painted navigation cube in the corner, or a
/// choice of its regions, turns the camera. Its check is that the drag moved
/// the lamp by whole steps and handed back one change.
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

  // #region pointer
  /// The ray under [position] on a viewport of [size].
  LocalRay _rayAt(Offset position, Size size) {
    final caster = Raycaster()
      ..setFromScreen(
        _camera,
        position.dx,
        position.dy,
        width: size.width,
        height: size.height,
      );
    return LocalRay(caster.ray.origin, caster.ray.direction);
  }

  @override
  bool pointerDown(DemoContext context, Offset position, Size size) {
    if (size.isEmpty) return false;
    final view = ViewScale.ofCamera(_camera, size.height);
    // A press off the handles is not claimed, and turns the camera.
    if (!_gizmo.begin(_rayAt(position, size), view)) return false;
    _lastChange = null;
    return true;
  }

  @override
  void pointerMove(DemoContext context, Offset position, Size size) {
    if (!size.isEmpty) _gizmo.drag(_rayAt(position, size));
  }

  @override
  void pointerUp(DemoContext context) => _lastChange = _gizmo.end();
  // #endregion pointer

  // #region paint
  @override
  Widget viewportOverlay(BuildContext buildContext, DemoContext context) =>
      Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox.square(dimension: 96, child: NavCubeButton(_orbit)),
        ),
      );
  // #endregion paint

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

/// A navigation cube painted from `NavCube.faces` for [orbit]'s angles: a tap
/// on a face, an edge or a corner swings the orbit to look from there.
///
/// The cube's arithmetic is the kit's; the look is this widget's, which is
/// the split `NavCube` is written for.
final class NavCubeButton extends StatelessWidget {
  /// A cube turning [orbit].
  const NavCubeButton(this.orbit, {super.key});

  /// The orbit the cube follows and swings.
  final OrbitController orbit;

  static final NavCube _cube = NavCube();

  /// The region under [local] on a cube drawn [size] across, or null where
  /// the point misses it.
  static NavCubeRegion? regionAt(
    Offset local,
    Size size,
    OrbitController orbit,
  ) => _cube.hit(
    local.dx / size.width * 2 - 1,
    1 - local.dy / size.height * 2,
    yaw: orbit.yaw,
    pitch: orbit.pitch,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints box) => GestureDetector(
      onTapUp: (TapUpDetails details) => regionAt(
        details.localPosition,
        box.biggest,
        orbit,
      )?.view(currentYaw: orbit.yaw).applyTo(orbit),
      child: CustomPaint(
        size: box.biggest,
        painter: _NavCubePainter(
          _cube.faces(yaw: orbit.yaw, pitch: orbit.pitch),
        ),
      ),
    ),
  );
}

/// Paints the faces farthest first, shaded by how squarely each faces the
/// viewer, with the name of each face turned towards it.
final class _NavCubePainter extends CustomPainter {
  _NavCubePainter(this.faces);

  final List<NavCubeFace> faces;

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(Vector2 corner) => Offset(
      (corner.x + 1) / 2 * size.width,
      (1 - corner.y) / 2 * size.height,
    );
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF14161A);
    for (final face in faces) {
      if (face.facing <= 0) continue;
      final path = Path()..addPolygon(face.corners.map(at).toList(), true);
      final light = (110 + 120 * face.facing).round();
      canvas
        ..drawPath(
          path,
          Paint()..color = Color.fromARGB(235, light, light, 255),
        )
        ..drawPath(path, edge);
      if (face.facing < 0.35) continue;
      final centre = face.corners.map(at).reduce((a, b) => a + b) / 4;
      final label = TextPainter(
        text: TextSpan(
          text: face.region.label,
          style: const TextStyle(color: Color(0xFF14161A), fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, centre - Offset(label.width / 2, label.height / 2));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_NavCubePainter old) => true;
}
