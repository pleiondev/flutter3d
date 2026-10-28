/// What a product viewer adds to a scene: a measurement snapped to corners,
/// an exploded view, an element tree that isolates, sections and bookmarks.
///
/// Quoted by `viewer_kit.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';

/// The `viewer-kit` page: a small gearbox, measured corner to corner from two
/// rays that miss the corners, pulled apart by a slider, with its gears
/// isolated by a switch, cut open by a choice of sections and two saved
/// views. Its check is that the measurement reads the housing's width
/// exactly.
final class ViewerKitDemo extends ShowcaseDemo {
  late final CameraNode _camera;
  late final OrbitController _orbit;
  late final MeshOverlay _overlay;
  late final ElementTree _tree;
  late final ExplodedView _exploded;
  late final List<MeshNode> _gears;
  final MeasureTool _measure = MeasureTool();
  final BookmarkShelf _shelf = BookmarkShelf();
  bool _isolated = false;
  int _bookmark = 0;
  int _height = 1;
  ViewSections _sections = ViewSections.none;

  // #region section-choices
  /// The cuts the section choice offers: none, the front half away, and a
  /// box round the gears.
  static final List<(String, ViewSections)> _cuts = <(String, ViewSections)>[
    ('None', ViewSections.none),
    (
      'Front half',
      ViewSections(
        planes: <SectionPlane>[
          SectionPlane(point: Vector3(0, 0, 0.1), normal: Vector3(0, 0, -1)),
        ],
      ),
    ),
    (
      'Box round the gears',
      ViewSections(
        box: SectionBox(
          min: Vector3(-0.9, -0.3, 0.2),
          max: Vector3(0.9, 0.7, 1),
        ),
      ),
    ),
  ];
  // #endregion section-choices

  @override
  Scene build(DemoContext context) {
    _camera = context.camera;
    _orbit = context.orbit;
    MeshNode part(String name, Vector3 size, Vector3 at, LinearColor color) =>
        MeshNode(
          DeviceMesh.upload(context.device, CuboidShape(size: size).build()),
          RenderMaterial(name: name, baseColor: color, roughness: 0.6),
          name: name,
        )..setPositionFrom(at);

    final steel = LinearColor.fromSrgb(0.62, 0.66, 0.7, 1.0);
    final brass = LinearColor.fromSrgb(0.8, 0.62, 0.3, 1.0);
    _gears = <MeshNode>[
      part('gear in', Vector3(0.5, 0.5, 0.2), Vector3(-0.4, 0.2, 0.6), brass),
      part('gear out', Vector3(0.7, 0.7, 0.2), Vector3(0.4, 0.2, 0.6), brass),
    ];
    final gearbox = SceneNode(name: 'gearbox')
      ..add(part('housing', Vector3(2, 1, 1), Vector3.zero(), steel))
      ..add(part('shaft', Vector3(0.15, 0.15, 2.4), Vector3(0, 0.2, 0), steel))
      ..add(
        SceneNode(name: 'gears')
          ..add(_gears[0])
          ..add(_gears[1]),
      );

    // #region tools
    _tree = ElementTree(gearbox);
    _exploded = ExplodedView(gearbox);
    _overlay = MeshOverlay(
      vertexShader: context.renderer.shaders['DebugLineVertex']!,
      fragmentShader: context.renderer.shaders['DebugLine']!,
    );
    context.renderer.renderSteps.addContributor(_overlay);
    // #endregion tools

    final scene = Scene()
      ..add(gearbox)
      ..add(
        LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.4, -1.0, -0.3)),
      );

    // #region measure
    // Two taps a little off the housing's front corners, as a person makes
    // them: the snapper moves each onto the corner it was meant for.
    final snapper = Snapper(radiusPixels: 12);
    final view = ViewScale.perspective(
      eye: Vector3(0, 0, 5),
      fieldOfView: 0.8,
      viewportHeight: 600,
    );
    for (final Vector3 tap in <Vector3>[
      Vector3(-0.96, -0.47, 0.5),
      Vector3(0.97, -0.45, 0.5),
    ]) {
      final caster = Raycaster()
        ..ray.setFrom(Vector3(0, 0, 5), (tap - Vector3(0, 0, 5))..normalize());
      final point = snapper.pick(scene, caster, view);
      if (point != null) _measure.add(point);
    }
    // #endregion measure

    // #region bookmarks
    _shelf
      ..save(
        ViewBookmark.capture(name: 'Front', pose: _orbit.pose, tree: _tree),
      )
      ..save(
        ViewBookmark(
          name: 'Gears from above',
          target: Vector3(0, 0.2, 0.6),
          distance: 3,
          yaw: 0.3,
          pitch: 1.1,
          hidden: <String>{'housing'},
          sections: _cuts[2].$2,
          explode: 0.6,
        ),
      );
    // #endregion bookmarks
    return scene;
  }

  @override
  void resize(DemoContext context, int width, int height) {
    _height = height;
    // #region draw
    _overlay
      ..clear()
      ..lookThrough(_camera, width.toDouble(), height.toDouble());
    _measure.drawInto(_overlay);
    // #endregion draw
  }

  @override
  void update(DemoContext context, double dt) => _orbit.update(dt);

  // #region sections
  /// The renderer cuts what the sections cut, read every frame; a snap or a
  /// measurement honours the same `ViewSections`.
  @override
  RenderSettings settings(DemoContext context) =>
      RenderSettings(clipping: _sections.toClipping());
  // #endregion sections

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    // #region explode
    SliderControl(
      'Explode',
      min: 0,
      max: 1,
      value: () => _exploded.factor,
      onChanged: (double value) => _exploded.factor = value,
    ),
    // #endregion explode
    // #region isolate
    ToggleControl(
      'Isolate the gears',
      value: () => _isolated,
      onChanged: (bool on) {
        _isolated = on;
        if (on) {
          _tree.isolate(_gears);
        } else {
          _tree.showAll();
        }
      },
    ),
    // #endregion isolate
    ChoiceControl(
      'Section',
      options: <String>[for (final (name, _) in _cuts) name],
      index: () => math.max(0, _cuts.indexWhere((c) => c.$2 == _sections)),
      onChanged: (int index) => _sections = _cuts[index].$2,
    ),
    // #region apply
    ChoiceControl(
      'View',
      options: <String>[for (final b in _shelf.bookmarks) b.name],
      index: () => _bookmark,
      onChanged: (int index) {
        _bookmark = index;
        _isolated = false;
        // The bookmark's sections come back for the renderer to cut by.
        _sections = _shelf.bookmarks[index]
            .applyTo(
              orbit: _orbit,
              tree: _tree,
              exploded: _exploded,
              seconds: 0.6,
            )
            .sections;
      },
    ),
    // #endregion apply
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) {
      throw StateError('the gearbox was not drawn');
    }
    // Both taps missed their corners by a few centimetres; snapped, the
    // distance is the housing's width to the float.
    final measured = _measure.measurements;
    if (measured.length != 1 || (measured.single.value - 2.0).abs() > 1e-5) {
      throw StateError(
        'the measurement read ${measured.map((m) => m.value)}, not 2 m',
      );
    }
    if (_height <= 1 || _overlay.handlesThrough.isEmpty) {
      throw StateError('the measurement was not drawn');
    }
  }
}
