// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A scan drawn as points under a budget and coloured through a colour map,
/// a point found by a ray, the scan's octree drawn as lines a window of a
/// buffer at a time, and a patterned route flowing over it.
///
/// Quoted by `point_clouds_and_lines.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/flutter3d_core.dart'
    show
        MaterialSurfaceValues,
        MaterialVariant,
        evaluateMaterial,
        parseMaterial,
        specializeMaterial;
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `point-clouds-and-lines` page: twelve thousand points of a scanned
/// dune coloured by height, the boxes of the cloud's octree, a dashed survey
/// route and a bead on the point a ray from above found. Its check is that
/// the colour map put the table's ends on the lowest and highest points,
/// that the ray named a point within its reach, and that the boxes drawn
/// are the window the slider asked for.
final class PointCloudsAndLinesDemo extends ShowcaseDemo {
  static const int _side = 110;

  /// The colour table the map reads, sRGB, left to right: low to high.
  static const List<List<int>> _table = <List<int>>[
    <int>[68, 1, 84],
    <int>[59, 82, 139],
    <int>[33, 145, 140],
    <int>[94, 201, 98],
    <int>[253, 231, 37],
  ];

  late final PointCloudNode _cloud;
  late final LineSetNode _cells;
  late final MeshNode _bead;
  late final int _cellCount;

  /// How many of the octree's cells are drawn, from the root down.
  double cellsShown = 1.0;

  /// The point the ray from above found.
  PointHit? found;

  /// The height of each point, for the colour map and the check.
  late final Float32List _heights;

  /// The dune's height at [x], [z].
  static double duneAt(double x, double z) =>
      0.35 * math.sin(x * 1.3 + math.cos(z * 0.7)) +
      0.2 * math.cos(z * 1.9) +
      0.08 * math.sin((x + z) * 6.0);

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 6.0
      ..yaw = 0.6
      ..pitch = 0.6;
  }

  @override
  Scene build(DemoContext context) {
    // #region scan
    // A scanned dune: one point every five centimetres, a little jitter as
    // a sensor has, measured from the scan's own origin.
    final Float32List positions = Float32List(_side * _side * 3);
    _heights = Float32List(_side * _side);
    final math.Random jitter = math.Random(5);
    for (var i = 0; i < _side * _side; i++) {
      final double x =
          (i % _side - _side / 2) * 0.05 + jitter.nextDouble() * 0.02;
      final double z =
          (i ~/ _side - _side / 2) * 0.05 + jitter.nextDouble() * 0.02;
      _heights[i] = duneAt(x, z);
      positions
        ..[i * 3] = x
        ..[i * 3 + 1] = _heights[i]
        ..[i * 3 + 2] = z;
    }
    // #endregion scan

    // #region colormap
    // The colours come from a material in version 5 of the language, run on
    // the host by the evaluator that reads the same tree the GLSL is written
    // from: `colormap` reads the table at the height, between lo and hi.
    final MaterialProgram heat = specializeMaterial(
      parseMaterial('''
f3dmat 5
material Heat {
  uniform float lo = -0.6;
  uniform float hi = 0.6;
  texture lut;
  fragment { return vec4(colormap(lut, world.y, lo, hi).rgb, alpha); }
}
'''),
      const MaterialVariant('Heat'),
    );
    final Uint8List colors = Uint8List(_side * _side * 4);
    for (var i = 0; i < _side * _side; i++) {
      final List<double> rgba = evaluateMaterial(
        heat,
        MaterialSurfaceValues(
          inputs: <String, List<double>>{
            'world': <double>[0.0, _heights[i], 0.0],
            'alpha': const <double>[1.0],
          },
          sample: (_, double u, _) => _lookUp(u),
        ),
      );
      colors.setAll(i * 4, <int>[
        for (final double c in rgba) (c * 255.0).round().clamp(0, 255),
      ]);
    }
    // #endregion colormap

    // #region cloud
    // The node keeps an octree of the points and draws at most `budget` of
    // them a frame; the contributor draws them as squares turned to the eye.
    _cloud = PointCloudNode(
      PointCloud(positions: positions, colors: colors),
      pointSize: 3.0,
      budget: 200000,
      leafCapacity: 1024,
      name: 'dune',
    );
    context.renderer.renderSteps.addContributor(PointCloudContributor(_cloud));
    // #endregion cloud

    _cells = _octreeBoxes(context.device, _cloud.octree!.root);
    _bead = MeshNode(
      DeviceMesh.upload(
        context.device,
        SphereShape(radius: 0.04, segments: 12, rings: 6).build(),
      ),
      RenderMaterial(
        name: 'bead',
        lighting: LightingModel.unlit,
        baseColor: LinearColor.fromSrgb(1.0, 0.3, 0.3, 1.0),
      ),
      name: 'bead',
    );

    // #region route
    // A survey route, dashed in metres along its length and flowing towards
    // its end, so the line shows which way it was walked.
    final MeshNode route = MeshNode(
      DeviceMesh.upload(
        context.device,
        buildPolyline(
          <Vector3>[
            for (var k = 0; k <= 40; k++)
              Vector3(
                -2.4 + k * 0.12,
                duneAt(-2.4 + k * 0.12, 1.2 * math.sin(k * 0.2)) + 0.12,
                1.2 * math.sin(k * 0.2),
              ),
          ],
          width: 5.0,
          color: const LinearColor(1.0, 0.55, 0.1),
        ),
      ),
      RenderMaterial.polyline(segment: 0.18, gap: 0.1, flowSpeed: 0.4),
      name: 'route',
    );
    // #endregion route

    return Scene()
      ..add(_cloud)
      ..add(_cells)
      ..add(route)
      ..add(_bead);
  }

  /// The colour [_table] holds at [u] across it, linearly between entries.
  static List<double> _lookUp(double u) {
    final double at = u.clamp(0.0, 1.0) * (_table.length - 1);
    final int i = math.min(at.floor(), _table.length - 2);
    final double t = at - i;
    return <double>[
      for (var c = 0; c < 3; c++)
        (_table[i][c] + (_table[i + 1][c] - _table[i][c]) * t) / 255.0,
      1.0,
    ];
  }

  // #region boxes
  /// Every cell of the octree as a box of twelve segments, root first and
  /// then down a level at a time, all in one line set.
  LineSetNode _octreeBoxes(GraphicsDevice device, PointOctreeCell root) {
    final List<PointOctreeCell> cells = <PointOctreeCell>[root];
    for (var i = 0; i < cells.length; i++) {
      cells.addAll(cells[i].children);
    }
    _cellCount = cells.length;
    final Float32List corners = Float32List(cells.length * 8 * 3);
    final List<int> pairs = <int>[];
    for (final (int c, PointOctreeCell cell) in cells.indexed) {
      final Vector3 lo = cell.bounds.min, hi = cell.bounds.max;
      for (var k = 0; k < 8; k++) {
        corners.setAll((c * 8 + k) * 3, <double>[
          if (k & 1 == 0) lo.x else hi.x,
          if (k & 2 == 0) lo.y else hi.y,
          if (k & 4 == 0) lo.z else hi.z,
        ]);
      }
      for (var k = 0; k < 8; k++) {
        for (final int bit in const <int>[1, 2, 4]) {
          if (k & bit == 0) pairs.addAll(<int>[c * 8 + k, c * 8 + (k | bit)]);
        }
      }
    }
    return LineSetNode(
      device: device,
      positions: corners,
      indices: Uint32List.fromList(pairs),
      color: const LinearColor(0.35, 0.75, 1.0),
      width: 1.0,
      name: 'octree',
    );
  }
  // #endregion boxes

  @override
  void update(DemoContext context, double dt) {
    context.orbit.update(dt);
    // #region window
    // The boxes are one buffer; the slider moves the window drawn from it, a
    // box being twelve segments of six indices. Nothing is uploaded again.
    final int shown = (cellsShown * _cellCount).round().clamp(1, _cellCount);
    _cells.drawRange = DrawRange(count: shown * 12 * 6);
    // #endregion window

    // #region find
    // A ray straight down finds the point nearest the eye within two
    // centimetres of it, by its index in the cloud's positions.
    final Raycaster down = Raycaster()
      ..ray.setFrom(Vector3(0.4, 3.0, -0.3), Vector3(0.0, -1.0, 0.0));
    found = down.intersectPoints(_cloud, radius: 0.02);
    if (found case final PointHit hit) _bead.setPositionFrom(hit.point);
    // #endregion find
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    SliderControl(
      'Octree cells shown',
      min: 0.0,
      max: 1.0,
      value: () => cellsShown,
      format: (double value) =>
          '${(value * _cellCount).round().clamp(1, _cellCount)} of $_cellCount',
      onChanged: (double value) => cellsShown = value,
    ),
    SliderControl(
      'Point size',
      min: 1.0,
      max: 8.0,
      value: () => _cloud.pointSize,
      format: (double value) => '${value.toStringAsFixed(1)} px',
      onChanged: (double value) => _cloud.pointSize = value,
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    // The colour map put the table's left end on the lowest point and its
    // right end, nearly, on the highest.
    var low = 0, high = 0;
    for (var i = 1; i < _heights.length; i++) {
      if (_heights[i] < _heights[low]) low = i;
      if (_heights[i] > _heights[high]) high = i;
    }
    final Uint8List colors = _cloud.colors!;
    final List<double> lowAt = _lookUp((_heights[low] + 0.6) / 1.2);
    final List<double> highAt = _lookUp((_heights[high] + 0.6) / 1.2);
    for (var c = 0; c < 3; c++) {
      if ((colors[low * 4 + c] - lowAt[c] * 255).abs() > 1.5 ||
          (colors[high * 4 + c] - highAt[c] * 255).abs() > 1.5) {
        throw StateError('the colour map did not colour the dune by height');
      }
    }
    final PointHit? hit = found;
    if (hit == null) throw StateError('the ray from above found no point');
    final Float32List p = _cloud.positions;
    final int i = hit.instanceIndex;
    final double off = math.sqrt(
      math.pow(p[i * 3] - 0.4, 2) + math.pow(p[i * 3 + 2] + 0.3, 2),
    );
    if (off > 0.02 || (p[i * 3 + 1] - hit.point.y).abs() > 1e-5) {
      throw StateError('point $i is $off m from the ray');
    }
    final int shown = (cellsShown * _cellCount).round().clamp(1, _cellCount);
    if (_cellCount < 2 || _cells.drawRange?.count != shown * 12 * 6) {
      throw StateError('the line set drew ${_cells.drawRange}');
    }
    if (frame.drawCalls < 3) throw StateError('the scan was not drawn');
  }
}
