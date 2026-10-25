import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/backend.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support.dart';

/// A camera on +Z ten units out, a pixel a hundredth of a unit at one unit:
/// the arms are 9.6 long at the origin and the reach is 1.1.
final ViewScale _view = ViewScale(eye: Vector3(0, 0, 10), pixel: 0.01);

LocalRay _at(double x, double y) =>
    LocalRay(Vector3(x, y, 10), Vector3(0, 0, -1));

void main() {
  late Scene scene;
  late MeshNode box;
  late TransformGizmo gizmo;

  setUp(() {
    scene = Scene();
    box = scene.add(cube('box'));
    gizmo = TransformGizmo(target: box);
  });

  test('an arrow is grabbed along its length and moves the node along it', () {
    expect(
      gizmo.hitTest(_at(5, 0.05), _view)!.handle.axis,
      TransformGizmoAxis.x,
    );
    expect(
      gizmo.hitTest(_at(0.05, 5), _view)!.handle.axis,
      TransformGizmoAxis.y,
    );
    expect(gizmo.hitTest(_at(5, 5), _view), isNull);

    expect(gizmo.begin(_at(5, 0.05), _view), isTrue);
    expect(gizmo.drag(_at(7, 3)), isTrue);
    // Along X only: the pointer's Y is not the arrow's business.
    expect(box.readPosition(), Vector3(2, 0, 0));
    final change = gizmo.end()!;
    expect(change.node, same(box));
    change.undo();
    expect(box.readPosition(), Vector3.zero());
    change.redo();
    expect(box.readPosition().x, closeTo(2, 1e-6));
  });

  test('a snapped move travels in whole steps from where it was', () {
    box.setPosition(0.13, 0, 0);
    gizmo.snapping = const TransformGizmoSnapping(translate: 0.5);
    gizmo.begin(_at(5, 0.05), _view);
    gizmo.drag(_at(6.4, 0));
    // 1.27 of travel is 1.5 in steps; the part keeps its 0.13.
    expect(box.readPosition().x, closeTo(1.63, 1e-5));
  });

  test('a press off the handles belongs to the camera', () {
    expect(gizmo.begin(_at(5, 5), _view), isFalse);
    expect(gizmo.isDragging, isFalse);
    expect(TransformGizmo().begin(_at(5, 0), _view), isFalse);
  });

  test('a ray along the dragged axis is ignored rather than followed', () {
    gizmo.begin(_at(5, 0.05), _view);
    expect(gizmo.drag(LocalRay(Vector3(0, 0, 10), Vector3(1, 0, 0))), isFalse);
    expect(box.readPosition(), Vector3.zero());
  });

  test('a ring turns the node about its axis, in snapped steps', () {
    gizmo
      ..mode = TransformGizmoMode.rotate
      ..snapping = const TransformGizmoSnapping(rotate: math.pi / 12);
    // The Z ring lies in the view plane, radius 8.16.
    expect(gizmo.begin(_at(8.16, 0), _view), isTrue);
    expect(gizmo.active, TransformGizmoAxis.z);
    gizmo.drag(_at(0.3, 8.1));
    final x = _sceneAxis(box, Vector3(1, 0, 0));
    // Mutation: drop the snap and X stops two degrees short of Y.
    expect(x.x, closeTo(0, 1e-5));
    expect(x.y, closeTo(1, 1e-5));
  });

  test('local axes turn with the node, world axes do not', () {
    box.setRotation(Quaternion.axisAngle(Vector3(0, 0, 1), math.pi / 2));
    expect(
      gizmo.hitTest(_at(5, 0.05), _view)!.handle.axis,
      TransformGizmoAxis.x,
    );

    gizmo.space = TransformGizmoSpace.local;
    // Local X now runs along the world's Y.
    expect(
      gizmo.hitTest(_at(0.05, 5), _view)!.handle.axis,
      TransformGizmoAxis.x,
    );
    gizmo.begin(_at(0.05, 5), _view);
    gizmo.drag(_at(0, 7));
    expect(box.readPosition().y, closeTo(2, 1e-5));
    expect(box.readPosition().x, closeTo(0, 1e-5));
  });

  test('a turned parent: the world move is still along the world axis', () {
    final child = cube('child');
    final parent = scene.add(SceneNode(name: 'parent'))
      ..setRotation(Quaternion.axisAngle(Vector3(0, 1, 0), math.pi / 2))
      ..add(child);
    expect(parent.children, contains(child));
    gizmo.target = child;
    gizmo.begin(_at(5, 0.05), _view);
    gizmo.drag(_at(8, 0));
    // Mutation: write the scene offset straight into the local position and
    // the child goes along the parent's X, which is the world's -Z.
    final at = child.readScenePosition();
    expect(at.x, closeTo(3, 1e-5));
    expect(at.z, closeTo(0, 1e-5));
  });

  test('a turned parent: a world turn is about the world axis', () {
    final child = cube('child');
    scene.add(SceneNode(name: 'parent'))
      ..setRotation(Quaternion.axisAngle(Vector3(1, 0, 0), math.pi / 2))
      ..add(child);
    gizmo
      ..target = child
      ..mode = TransformGizmoMode.rotate;
    gizmo.begin(_at(8.16, 0), _view);
    gizmo.drag(_at(0, 8.16));
    final sceneX = _sceneAxis(child, Vector3(1, 0, 0));
    expect(sceneX.y, closeTo(1, 1e-4));
  });

  test('an arm stretches its own axis and the middle scales evenly', () {
    gizmo.mode = TransformGizmoMode.scale;
    gizmo.begin(_at(5, 0.05), _view);
    gizmo.drag(_at(7.5, 0));
    expect(box.readScale().x, closeTo(1.5, 1e-5));
    expect(box.readScale().y, closeTo(1, 1e-6));
    gizmo.end();

    expect(gizmo.begin(_at(0.3, 0.4), _view), isTrue);
    expect(gizmo.active, TransformGizmoAxis.uniform);
    gizmo.drag(_at(0.6, 0.8));
    expect(box.readScale().x, closeTo(3, 1e-4));
    expect(box.readScale().y, closeTo(2, 1e-4));

    gizmo.cancel();
    expect(box.readScale(), Vector3(1.5, 1, 1));
  });

  test('a drag that goes nowhere leaves no change', () {
    gizmo.begin(_at(5, 0.05), _view);
    gizmo.drag(_at(5, 2));
    expect(gizmo.end(), isNull);
  });

  test('the handles draw through the model and the hovered one lights', () {
    final overlay =
        MeshOverlay(
          vertexShader: wrapShader(backend: 0, name: 'DebugLineVertex'),
          fragmentShader: wrapShader(backend: 1, name: 'DebugLine'),
        )..lookFrom(
          eye: Vector3(0, 0, 10),
          right: Vector3(1, 0, 0),
          up: Vector3(0, 1, 0),
          pixel: 0.01,
        );
    expect(gizmo.hover(_at(5, 0.05), _view), isTrue);
    expect(gizmo.hovered, TransformGizmoAxis.x);
    expect(gizmo.hover(_at(5, 0.05), _view), isFalse);
    gizmo.drawInto(overlay, _view);
    expect(overlay.handlesThrough.vertexCount, greaterThan(0));
    expect(overlay.handles.isEmpty, isTrue);
  });

  test('the spaces and the handles are open sets, read back by name', () {
    // Mutation: make either a Dart enum again, and `byName` is gone and a
    // name a later version adds cannot answer null.
    for (final space in TransformGizmoSpace.values) {
      expect(TransformGizmoSpace.byName(space.name), same(space));
    }
    for (final axis in TransformGizmoAxis.values) {
      expect(TransformGizmoAxis.byName(axis.name), same(axis));
    }
    expect(TransformGizmoSpace.byName('parent'), isNull);
    expect(TransformGizmoAxis.byName('xy'), isNull);
    expect(TransformGizmoAxis.uniform.toString(), 'TransformGizmoAxis.uniform');
    expect(TransformGizmoAxis.values.map((a) => a.name), <String>[
      'x',
      'y',
      'z',
      'uniform',
    ]);
    expect(TransformGizmoSpace.values.map((s) => s.name), <String>[
      'world',
      'local',
    ]);
  });
}

Vector3 _sceneAxis(SceneNode node, Vector3 axis) {
  final m = node.sceneMatrix;
  return (m.transformed3(axis) - m.transformed3(Vector3.zero()))..normalize();
}
