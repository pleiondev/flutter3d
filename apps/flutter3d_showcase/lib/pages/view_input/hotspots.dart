/// Labels pinned to the parts of a desk lamp with `Anchored3D`, and the
/// orbit's controller flying to the part a label names
/// (`OrbitCamera3DController.flyTo`) or framing the whole lamp (`frame`).
///
/// Quoted by `hotspots.md` and shown whole in the Source tab.
library;

import 'package:flutter/widgets.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// One part of the lamp a label names: what it is called and where the
/// label stands on it.
typedef _Spot = ({String name, WorldPosition at});

/// The `hotspots` page: a desk lamp with a label on its shade, its switch
/// and its base; a tap on a label flies the camera to that part, and the
/// panel frames the whole lamp again. Its check is that every label
/// stands on the part it names and that the box `frame` is given holds
/// every part.
final class HotspotsDemo extends ShowcaseDemo {
  /// 0 frames the whole lamp, then one option for each label.
  int lookAt = 0;

  /// Whether a label behind the lamp is hidden.
  bool occlude = true;

  /// Whether a label whose point leaves the view stays at its edge.
  bool clamp = false;

  final OrbitCamera3DController _orbit = OrbitCamera3DController();

  /// What the labels and the panel move the camera with; a test reads
  /// where it went.
  OrbitCamera3DController get orbit => _orbit;
  late final SceneWidgetsMount _mount;

  final RenderMaterial _metal = RenderMaterial(
    name: 'brushed steel',
    baseColor: LinearColor.fromSrgb(0.7, 0.7, 0.72, 1.0),
    metallic: 1.0,
    roughness: 0.35,
  );
  final RenderMaterial _shade = RenderMaterial(
    name: 'shade',
    baseColor: LinearColor.fromSrgb(0.95, 0.5, 0.2, 1.0),
    roughness: 0.5,
  );
  final RenderMaterial _floor = RenderMaterial(
    name: 'desk',
    baseColor: LinearColor.fromSrgb(0.35, 0.28, 0.22, 1.0),
    roughness: 0.8,
  );

  // #region spots
  /// The labels, each on the surface of its part: a point a click on the
  /// model handed back would do as well (`ModelViewerTap.point`).
  static const List<_Spot> _spots = <_Spot>[
    (name: 'Shade', at: WorldPosition(0.0, 0.95, 0.42)),
    (name: 'Switch', at: WorldPosition(0.2, 0.1, 0.2)),
    (name: 'Base', at: WorldPosition(-0.15, 0.06, 0.15)),
  ];

  /// What `frame` is given: the box round every part of the lamp.
  static Aabb3 get _lamp =>
      Aabb3.minMax(Vector3(-0.3, 0.0, -0.3), Vector3(0.3, 1.15, 0.42));
  // #endregion spots

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 2.6
      ..pitch = 0.4
      ..yaw = 0.6;
    context.orbit.target.setValues(0.0, 0.5, 0.0);
  }

  /// The lamp: a steel base and post, an arm out to the shade, and a
  /// switch on the base.
  List<Widget> _lampParts() => <Widget>[
    Light3D.directional(
      direction: Vector3(-0.4, -0.9, -0.3),
      intensity: 14000.0,
    ),
    Mesh3D(
      shape: const PlaneShape(width: 4.0, depth: 4.0),
      material: _floor,
      name: 'desk',
    ),
    Mesh3D(
      shape: CuboidShape(size: Vector3(0.6, 0.06, 0.6)),
      material: _metal,
      position: Vector3(0.0, 0.03, 0.0),
      name: 'base',
    ),
    Mesh3D(
      shape: CuboidShape(size: Vector3(0.05, 0.9, 0.05)),
      material: _metal,
      position: Vector3(0.0, 0.5, -0.1),
      name: 'post',
    ),
    Mesh3D(
      shape: CuboidShape(size: Vector3(0.05, 0.05, 0.3)),
      material: _metal,
      position: Vector3(0.0, 0.95, 0.02),
      name: 'arm',
    ),
    Mesh3D(
      shape: SphereShape(radius: 0.2, segments: 32, rings: 16),
      material: _shade,
      position: Vector3(0.0, 0.95, 0.22),
      name: 'shade',
    ),
    Mesh3D(
      shape: CuboidShape(size: Vector3(0.1, 0.04, 0.1)),
      material: _shade,
      position: Vector3(0.2, 0.08, 0.2),
      name: 'switch',
    ),
  ];

  // #region labels
  /// A label on each spot, standing on its point with a leader down to it.
  /// A tap on it flies the camera there.
  List<Widget> _labels() => <Widget>[
    for (final (int i, _Spot spot) in _spots.indexed)
      Anchored3D(
        position: spot.at,
        alignment: Alignment.bottomCenter,
        offset: const Offset(0.0, -18.0),
        occlude: occlude,
        clamp: clamp,
        leader: const AnchorLeader3D(color: Color(0xCCFFFFFF)),
        child: GestureDetector(
          onTap: () => look(i + 1),
          child: _Label(spot.name, chosen: lookAt == i + 1),
        ),
      ),
  ];
  // #endregion labels

  // #region fly
  /// Frames the whole lamp (0) or flies to the part of the label `option
  /// - 1`, closer in and from a little above, on one ease.
  void look(int option) {
    lookAt = option;
    if (!_orbit.isAttached) return;
    if (option == 0) {
      _orbit.frame(_lamp);
    } else {
      _orbit.flyTo(
        target: _spots[option - 1].at,
        distance: 0.9,
        pitch: 0.45,
        duration: const Duration(milliseconds: 600),
      );
    }
  }
  // #endregion fly

  // #region view
  @override
  Widget? customBody(BuildContext buildContext, DemoContext context) => Scene3D(
    device: DeviceSettings(device: context.device),
    // Drawn when something changes, as a product page should be: a move
    // of the orbit or a rebuild asks for the frames it needs.
    view: const ViewSettings(frames: FrameDemand.onRequest),
    clearColor: LinearColor.fromSrgb(0.09, 0.1, 0.12, 1.0),
    children: <Widget>[
      OrbitCamera3D(
        controller: _orbit,
        target: Vector3(0.0, 0.5, 0.0),
        distance: 2.6,
        yaw: 0.6,
        pitch: 0.4,
        minPitch: 0.0,
        maxPitch: 1.3,
      ),
      ..._lampParts(),
      ..._labels(),
    ],
  );
  // #endregion view

  @override
  Scene build(DemoContext context) {
    final Scene scene = Scene()
      ..ambientColor = LinearColor(0.55, 0.58, 0.65)
      ..ambientIntensity = 0.3 * LightNode.legacyUnit;
    // The same lamp for the frame the test draws; an anchored label shows
    // nothing where there is no picture to draw it over.
    _mount = SceneWidgets.mount(
      scene: scene,
      renderer: context.renderer,
      device: context.device,
      children: <Widget>[..._lampParts(), ..._labels()],
    );
    return scene;
  }

  @override
  void dispose() {
    _mount.dispose();
    _orbit.dispose();
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Look at',
      options: <String>[
        'the whole lamp',
        for (final _Spot spot in _spots) spot.name.toLowerCase(),
      ],
      index: () => lookAt,
      onChanged: look,
    ),
    ToggleControl(
      'Hide labels behind the lamp',
      value: () => occlude,
      onChanged: (bool v) => occlude = v,
    ),
    ToggleControl(
      'Keep labels on screen',
      value: () => clamp,
      onChanged: (bool v) => clamp = v,
    ),
    ToggleControl(
      'Turntable',
      value: () => _orbit.isAttached && _orbit.isAutoRotating,
      onChanged: (bool v) {
        if (_orbit.isAttached) _orbit.isAutoRotating = v;
      },
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) throw StateError('the lamp was not drawn');
    // #region check
    // Each label's point is on the part it names: inside the box of that
    // part's mesh, a centimetre either way.
    final Map<String, Aabb3> drawn = <String, Aabb3>{
      for (final MeshNode mesh in scene.meshes) ?mesh.name: mesh.subtreeBounds!,
    };
    for (final _Spot spot in _spots) {
      final Aabb3 part = drawn[spot.name.toLowerCase()]!;
      final Vector3 at = Vector3(spot.at.x, spot.at.y, spot.at.z);
      final Aabb3 near = Aabb3.copy(part)
        ..min.sub(Vector3.all(0.01))
        ..max.add(Vector3.all(0.01));
      if (!near.containsVector3(at)) {
        throw StateError('the ${spot.name} label is off its part');
      }
    }
    // And the box the panel frames holds every part of the lamp.
    final Aabb3 framed = _lamp
      ..min.sub(Vector3.all(1e-3))
      ..max.add(Vector3.all(1e-3));
    for (final String name in <String>['base', 'post', 'arm', 'shade']) {
      if (!framed.containsAabb3(drawn[name]!)) {
        throw StateError('"the whole lamp" leaves the $name out');
      }
    }
    // #endregion check
  }
}

/// A label: the part's name on a dark chip, outlined when it is the part
/// the camera went to.
final class _Label extends StatelessWidget {
  const _Label(this.text, {required this.chosen});

  final String text;
  final bool chosen;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xE0181B21),
      borderRadius: BorderRadius.circular(12.0),
      border: Border.all(
        color: chosen ? const Color(0xFFFFB03B) : const Color(0x66FFFFFF),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
      child: Text(
        text,
        style: const TextStyle(color: Color(0xFFEDEFF3), fontSize: 12.0),
      ),
    ),
  );
}
