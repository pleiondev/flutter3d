/// A CAD part as a review tool draws it: its feature edges inked over the
/// shading, and a section plane that cuts the housing open, which a ray and
/// a pick respect as the picture does.
///
/// Quoted by `cad_edges_and_clip.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `cad-edges-and-clip` page: a housing with a hexagonal shaft through
/// it and a round boss beside it, inked along their creases and cut through
/// the middle by a plane. Its check is that the prism has the eighteen edges
/// it should, and that a ray through the cut passes the housing and lands on
/// the shaft inside, which the cut leaves whole.
final class CadEdgesAndClipDemo extends ShowcaseDemo {
  late final MeshData _prism;
  late final MeshNode _housing;
  late final MeshNode _shaft;
  late final Scene _scene;

  /// Whether the edges are inked.
  bool edges = true;

  /// How far the faces either side of an edge must turn for it to be inked,
  /// in degrees.
  double creaseDegrees = 45.0;

  /// How many pixels across an edge is.
  double edgeWidth = 1.5;

  /// Whether the housing is cut open.
  bool cut = true;

  /// What the ray through the cut found, for the readout and the check.
  HitResult? throughCut;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 4.6
      ..yaw = 0.55
      ..pitch = 0.4;
  }

  @override
  Scene build(DemoContext context) {
    MeshNode part(String name, MeshData mesh, Vector3 at, Vector4 color) =>
        MeshNode(
          DeviceMesh.upload(context.device, mesh),
          RenderMaterial(
            name: name,
            baseColor: LinearColor.fromSrgb(color.x, color.y, color.z, 1.0),
            roughness: 0.6,
            doubleSided: true,
          ),
          name: name,
        )..setPositionFrom(at);

    _prism = const CylinderShape(
      radiusTop: 0.28,
      radiusBottom: 0.28,
      height: 1.6,
      segments: 6,
    ).build();
    // #region parts
    _housing = part(
      'housing',
      CuboidShape(size: Vector3(1.6, 1.0, 1.0)).build(),
      Vector3(0.0, 0.5, 0.0),
      Vector4(0.62, 0.66, 0.7, 1.0),
    );
    _shaft = part(
      'shaft',
      _prism,
      Vector3(0.0, 0.7, 0.0),
      Vector4(0.85, 0.35, 0.2, 1.0),
    )..clippable = false;
    final MeshNode boss = part(
      'boss',
      const CylinderShape(
        radiusTop: 0.3,
        radiusBottom: 0.3,
        height: 0.5,
        segments: 48,
      ).build(),
      Vector3(1.2, 0.25, 0.3),
      Vector4(0.25, 0.55, 0.85, 1.0),
    );
    // The floor is on a layer of its own, which the edges leave alone.
    final MeshNode floor = part(
      'floor',
      CuboidShape(size: Vector3(6.0, 0.1, 6.0)).build(),
      Vector3(0.0, -0.05, 0.0),
      Vector4(0.36, 0.38, 0.37, 1.0),
    )..layerMask = 2;
    // #endregion parts

    return _scene = Scene()
      ..ambientIntensity = 0.35 * LightNode.legacyUnit
      ..add(floor)
      ..add(_housing)
      ..add(_shaft)
      ..add(boss)
      ..add(
        LightNode(name: 'sun', intensity: 1.8 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.5, -1.0, -0.4)),
      );
  }

  // #region section
  /// The cut: a plane through the middle of the housing that keeps what is
  /// behind it, the side its normal faces.
  ClippingSettings get _section => cut
      ? ClippingSettings(
          planes: <ClipPlane>[ClipPlane(normal: Vector3(0.0, 0.0, -1.0))],
        )
      : const ClippingSettings();
  // #endregion section

  // #region settings
  @override
  RenderSettings settings(DemoContext context) => RenderSettings(
    edges: EdgeSettings(
      enabled: edges,
      creaseAngle: creaseDegrees * math.pi / 180.0,
      width: edgeWidth,
      color: const LinearColor(0.02, 0.02, 0.03),
      layerMask: RenderLayers.standard,
    ),
    clipping: _section,
  );
  // #endregion settings

  @override
  void update(DemoContext context, double dt) {
    context.orbit.update(dt);
    // #region ray
    // A ray straight at the housing's front, through the cut. Given the same
    // cut, it passes through what the cut took away, as the eye does, and
    // finds the shaft the cut leaves whole.
    final Raycaster caster = Raycaster()
      ..ray.setFrom(Vector3(0.0, 0.6, 4.0), Vector3(0.0, 0.0, -1.0))
      ..clipping = _section;
    throughCut = caster.intersectScene(_scene);
    // #endregion ray
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ToggleControl(
      'Edges',
      value: () => edges,
      onChanged: (bool on) => edges = on,
    ),
    SliderControl(
      'Crease angle',
      min: 5.0,
      max: 80.0,
      value: () => creaseDegrees,
      format: (double value) => '${value.round()}°',
      onChanged: (double value) => creaseDegrees = value,
    ),
    SliderControl(
      'Edge width',
      min: 0.5,
      max: 4.0,
      value: () => edgeWidth,
      format: (double value) => '${value.toStringAsFixed(1)} px',
      onChanged: (double value) => edgeWidth = value,
    ),
    ToggleControl(
      'Section',
      value: () => cut,
      onChanged: (bool on) => cut = on,
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region finder
    // The finder on its own: a hexagonal prism has six creases down its
    // sides and six round each cap, segments of two points of three floats.
    final int segments =
        findFeatureEdges(_prism, creaseAngle: math.pi / 4).length ~/ 6;
    // #endregion finder
    if (segments != 18) {
      throw StateError('the prism has $segments edges, not eighteen');
    }
    final HitResult? hit = throughCut;
    final MeshNode expected = cut ? _shaft : _housing;
    if (hit?.node != expected) {
      throw StateError(
        'the ray found ${hit?.node?.name}, not ${expected.name}',
      );
    }
    if (frame.drawCalls < 4) {
      throw StateError('the part was not drawn');
    }
  }
}
