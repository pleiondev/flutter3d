/// Joined lines whose width is measured in screen pixels.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `polylines` page: coloured routes drawn as joined lines a fixed
/// number of pixels wide. Its check is that the routes are drawn with their
/// viewport set.
final class PolylinesDemo extends ShowcaseDemo {
  static const double _viewportWidth = 1280;
  static const double _viewportHeight = 720;

  final List<MeshData> _meshes = <MeshData>[];
  final List<RenderMaterial> _materials = <RenderMaterial>[];
  final List<MeshNode> _lines = <MeshNode>[];

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 8.2
      ..pitch = 0.08
      ..yaw = 0.12;
  }

  @override
  Scene build(DemoContext context) {
    // #region routes
    final List<List<Vector3>> routes = <List<Vector3>>[
      <Vector3>[
        Vector3(-3.2, 1.35, 0.0),
        Vector3(-2.0, 1.75, 0.2),
        Vector3(-0.8, 1.05, -0.1),
        Vector3(0.4, 1.62, 0.15),
        Vector3(1.7, 1.12, -0.05),
        Vector3(3.2, 1.52, 0.1),
      ],
      <Vector3>[
        Vector3(-3.2, 0.25, 0.0),
        Vector3(-2.2, -0.35, 0.15),
        Vector3(-1.0, 0.42, -0.1),
        Vector3(0.0, -0.28, 0.1),
        Vector3(1.25, 0.38, -0.15),
        Vector3(2.15, -0.3, 0.1),
        Vector3(3.2, 0.2, 0.0),
      ],
      <Vector3>[
        Vector3(-3.2, -1.45, 0.0),
        Vector3(-1.9, -0.85, -0.1),
        Vector3(-0.55, -1.62, 0.15),
        Vector3(0.8, -0.92, -0.1),
        Vector3(2.0, -1.55, 0.12),
        Vector3(3.2, -1.05, 0.0),
      ],
    ];
    final List<double> widths = <double>[6, 12, 22];
    final List<LinearColor> palette = <LinearColor>[
      const LinearColor(0.12, 0.78, 1.0),
      const LinearColor(0.48, 0.3, 0.96),
      const LinearColor(1.0, 0.34, 0.2),
      const LinearColor(1.0, 0.76, 0.15),
    ];
    // #endregion routes

    // #region geometry
    _meshes.clear();
    for (var routeIndex = 0; routeIndex < routes.length; routeIndex++) {
      final List<Vector3> route = routes[routeIndex];
      _meshes.add(
        buildPolyline(
          route,
          width: widths[routeIndex],
          colors: <LinearColor>[
            for (var point = 0; point < route.length; point++)
              palette[(point + routeIndex) % palette.length],
          ],
        ),
      );
    }
    // #endregion geometry

    // #region material
    _materials
      ..clear()
      ..addAll(<RenderMaterial>[
        for (var i = 0; i < _meshes.length - 1; i++)
          RenderMaterial.polyline(
            name: 'route ${i + 1}',
            viewportWidth: _viewportWidth,
            viewportHeight: _viewportHeight,
          ),
      ]);
    // #endregion material

    // #region pattern
    // The last route is cut into dashes 0.25 m long with 0.15 m gaps, which
    // run towards its end at half a metre a second.
    _materials.add(
      RenderMaterial.polyline(
        name: 'route ${_meshes.length}',
        viewportWidth: _viewportWidth,
        viewportHeight: _viewportHeight,
        segment: 0.25,
        gap: 0.15,
        flowSpeed: 0.5,
      ),
    );
    // #endregion pattern

    // #region nodes
    _lines
      ..clear()
      ..addAll(<MeshNode>[
        for (var i = 0; i < _meshes.length; i++)
          MeshNode(
            DeviceMesh.upload(context.device, _meshes[i]),
            _materials[i],
            name: 'route ${i + 1}',
          ),
      ]);
    // #endregion nodes

    final Scene scene = Scene();
    for (final MeshNode line in _lines) {
      scene.add(line);
    }
    return scene;
  }

  // #region resize
  /// Tells every route's material that the view is [width] by [height]
  /// pixels, which their widths are measured against. The page starts them at
  /// 1280 by 720.
  void setViewport(double width, double height) {
    _drawnWidth = width;
    _drawnHeight = height;
    for (final RenderMaterial material in _materials) {
      final viewport = material.polylineViewport!;
      viewport[0] = width;
      viewport[1] = height;
    }
  }

  /// Every frame, before it is drawn: a route six pixels wide stays six
  /// pixels wide whatever the canvas measures.
  @override
  void resize(DemoContext context, int width, int height) =>
      setViewport(width.toDouble(), height.toDouble());
  // #endregion resize

  double _drawnWidth = _viewportWidth;
  double _drawnHeight = _viewportHeight;

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region check
    final bool geometryMatches = _meshes.every(
      (MeshData mesh) =>
          mesh.vertexCount >= 12 &&
          mesh.indexCount == (mesh.vertexCount - 2) * 3,
    );
    final RenderMaterial dashed = _materials.last;
    final bool dashedMatches =
        dashed.lighting == LightingModel.polylinePatterned &&
        dashed.polylinePattern != null &&
        // Single-precision floats, as the renderer binds them: 0.15 is not
        // exactly 0.15 there.
        (dashed.polylinePattern![0] - 0.25).abs() < 1e-6 &&
        (dashed.polylinePattern![1] - 0.15).abs() < 1e-6;
    final bool viewportsMatch = _materials.every((RenderMaterial material) {
      final viewport = material.polylineViewport;
      return (material.lighting == LightingModel.polyline ||
              identical(material, dashed)) &&
          viewport != null &&
          viewport[0] == _drawnWidth &&
          viewport[1] == _drawnHeight;
    });
    if (_lines.length != 3 ||
        !geometryMatches ||
        !viewportsMatch ||
        !dashedMatches ||
        frame.drawCalls < 3) {
      throw StateError('the joined pixel-width routes were not drawn');
    }
    // #endregion check
  }
}
