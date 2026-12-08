// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/backend.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support.dart';

MeshOverlay _overlay() =>
    MeshOverlay(
      vertexShader: wrapShader(backend: 0, name: 'DebugLineVertex'),
      fragmentShader: wrapShader(backend: 1, name: 'DebugLine'),
    )..lookFrom(
      eye: Vector3(0, 0, 10),
      right: Vector3(1, 0, 0),
      up: Vector3(0, 1, 0),
      pixel: 0.01,
    );

void main() {
  test('a distance reads the length and its run on each axis', () {
    final d = DistanceMeasurement(Vector3(0, 0, 0), Vector3(3, 4, 0));
    expect(d.value, closeTo(5, 1e-9));
    expect(d.delta, Vector3(3, 4, 0));
    expect(d.describe(unit: LengthUnit.millimeters), '5000.00 mm');
    expect(LengthUnit.inches.length(0.0254), '1.00 in');
  });

  test('an angle is measured at its middle point', () {
    final right = AngleMeasurement(
      Vector3(1, 0, 0),
      Vector3.zero(),
      Vector3(0, 0, 5),
    );
    expect(right.degrees, closeTo(90, 1e-9));
    expect(right.describe(), '90.0°');
    final none = AngleMeasurement(
      Vector3.zero(),
      Vector3.zero(),
      Vector3(1, 0, 0),
    );
    expect(none.value, 0);
  });

  test('an area is exact for a tilted outline', () {
    // A 2 by 3 rectangle turned 30 degrees about X: still six square metres.
    final turn = Matrix4.rotationX(math.pi / 6);
    final outline = <Vector3>[
      Vector3(0, 0, 0),
      Vector3(2, 0, 0),
      Vector3(2, 3, 0),
      Vector3(0, 3, 0),
    ].map(turn.transformed3).toList();
    final area = AreaMeasurement(outline);
    expect(area.value, closeTo(6, 1e-5));
    expect(area.perimeter, closeTo(10, 1e-5));
    expect(area.normal.z, closeTo(math.cos(math.pi / 6), 1e-6));
    expect(area.describe(unit: LengthUnit.centimeters), '60000.00 cm²');
    expect(
      () => AreaMeasurement(outline.take(2).toList()),
      throwsArgumentError,
    );
  });

  test('the tool finishes each kind on its own count of points', () {
    final tool = MeasureTool();
    expect(tool.addPoint(Vector3.zero()), isNull);
    expect(tool.pending, hasLength(1));
    final d = tool.addPoint(Vector3(0, 2, 0))! as DistanceMeasurement;
    expect(d.value, 2);
    expect(tool.pending, isEmpty);

    tool.mode = MeasureMode.angle;
    tool
      ..addPoint(Vector3(1, 0, 0))
      ..addPoint(Vector3.zero());
    expect(tool.undoPoint(), isTrue);
    tool.addPoint(Vector3.zero());
    final a = tool.addPoint(Vector3(0, 1, 0))! as AngleMeasurement;
    expect(a.degrees, closeTo(90, 1e-9));

    tool.mode = MeasureMode.area;
    for (final p in <Vector3>[
      Vector3(0, 0, 0),
      Vector3(1, 0, 0),
      Vector3(1, 1, 0),
    ]) {
      expect(tool.addPoint(p), isNull);
    }
    // Back on the first point closes the outline.
    final area = tool.addPoint(Vector3.zero())! as AreaMeasurement;
    expect(area.value, closeTo(0.5, 1e-9));
    expect(tool.measurements, hasLength(3));
  });

  test('a snapped corner to a snapped corner measures the cube', () {
    // The acceptance line: the viewer kit measures a model.
    final scene = Scene()..add(cube('box', size: 2));
    final snapper = Snapper();
    final view = ViewScale(eye: Vector3(0, 0, 5), pixel: 0.01);
    final tool = MeasureTool();
    SnapResult at(double x, double y) => snapper.pick(
      scene,
      Raycaster()..ray.setFrom(Vector3(x, y, 5), Vector3(0, 0, -1)),
      view,
    )!;
    tool.add(at(-0.93, -0.9));
    final d = tool.add(at(0.9, -0.95))!;
    // Mutation: drop the vertex snap and this reads 1.83.
    expect(d.value, closeTo(2, 1e-6));
  });

  test('measurements draw through the model', () {
    final overlay = _overlay();
    final tool = MeasureTool()
      ..addPoint(Vector3.zero())
      ..addPoint(Vector3(1, 0, 0))
      ..addPoint(Vector3(0, 1, 0));
    tool.drawInto(overlay);
    expect(overlay.handlesThrough.vertexCount, greaterThan(0));
    expect(overlay.handles.isEmpty, isTrue);

    final area = _overlay();
    AreaMeasurement(<Vector3>[
      Vector3.zero(),
      Vector3(1, 0, 0),
      Vector3(1, 1, 0),
    ]).drawInto(area);
    // The wash is depth-tested, the outline is not.
    expect(area.fill.vertexCount, 9);
    expect(area.handlesThrough.vertexCount, greaterThan(0));
  });
}
