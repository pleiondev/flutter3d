/// A configurator written as widgets: one armchair read once into a
/// `ModelAssetCache`, shown twice, the one on the left dressed by the panel
/// (`Model3D(variant:, parts:, morphs:)`) and the one on the right as it
/// ships.
///
/// Quoted by `configurator.md` and shown whole in the Source tab.
library;

import 'dart:typed_data';

import 'package:flutter/widgets.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `configurator` page: an armchair with two finishes, arms that come
/// off, a cushion that plumps and a fabric tint, shown beside the same
/// chair as it ships. Its check is one read for two chairs, each part of
/// the left one dressed as the panel says, the right one untouched, and a
/// part taken out of the map going back to how the file has it.
final class ConfiguratorDemo extends ShowcaseDemo {
  /// 0 is the file's own look, then one option for each of its variants.
  int finish = 1;

  /// Whether the left chair keeps its arms.
  bool arms = true;

  /// The cushion's `plump` morph target, nought to one.
  double plump = 0.5;

  /// 0 leaves the cushion as the finish has it, then [_tints] by index.
  int fabric = 0;

  late final ModelAssetCache _cache;
  late final ResourceHandle<ModelAsset> _yours;
  late final ResourceHandle<ModelAsset> _showroom;
  late final SceneWidgetsMount _mount;
  final Model3DController _yoursController = Model3DController();
  final Model3DController _showroomController = Model3DController();
  final OrbitCamera3DController _orbit = OrbitCamera3DController();
  int _reads = 0;

  static const List<String> _variants = <String>['walnut', 'steel'];
  static const List<String> _tintNames = <String>[
    'as finished',
    'rust',
    'ochre',
  ];
  static List<LinearColor> get _tints => <LinearColor>[
    LinearColor.fromSrgb(0.85, 0.42, 0.3, 1.0),
    LinearColor.fromSrgb(0.95, 0.75, 0.35, 1.0),
  ];

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 3.6
      ..pitch = 0.35
      ..yaw = 0.5;
    context.orbit.target.setValues(0.0, 0.45, 0.0);
  }

  // #region chair
  /// The armchair as a model file would have it: named nodes for the
  /// parts, two material variants and a morph target on the cushion. A
  /// shipped product reads this from a `.glb`; here it is written out so
  /// the page needs no download.
  static ModelDocument _armchair() {
    MeshData box(double x, double y, double z) =>
        CuboidShape(size: Vector3(x, y, z)).build();
    final MeshData cushion = box(0.66, 0.12, 0.58);
    // `plump` lifts the cushion's top face by eight centimetres.
    final Float32List lift = Float32List(cushion.vertexCount * 3);
    for (var v = 0; v < cushion.vertexCount; v++) {
      if (cushion.positionAt(v).y > 0.0) lift[v * 3 + 1] = 0.08;
    }
    ModelSurface surface(MeshData mesh, int material, Map<int, int> variants) =>
        ModelSurface(
          mesh: mesh,
          materialIndex: material,
          variantMaterials: variants,
        );
    // Legs wear oak, then walnut or black steel; the upholstery wears
    // linen, then sage or charcoal.
    const Map<int, int> legs = <int, int>{0: 2, 1: 3};
    const Map<int, int> cloth = <int, int>{0: 4, 1: 5};
    return PlainModelDocument(
      materials: <SurfaceMaterial>[
        SurfaceMaterial(
          name: 'oak',
          baseColor: LinearColor.fromSrgb(0.62, 0.45, 0.28, 1),
          roughness: 0.6,
        ),
        SurfaceMaterial(
          name: 'linen',
          baseColor: LinearColor.fromSrgb(0.82, 0.78, 0.7, 1),
          roughness: 0.9,
        ),
        SurfaceMaterial(
          name: 'walnut',
          baseColor: LinearColor.fromSrgb(0.32, 0.2, 0.12, 1),
          roughness: 0.5,
        ),
        SurfaceMaterial(
          name: 'black steel',
          baseColor: LinearColor.fromSrgb(0.12, 0.12, 0.13, 1),
          metallic: 1.0,
          roughness: 0.35,
        ),
        SurfaceMaterial(
          name: 'sage',
          baseColor: LinearColor.fromSrgb(0.5, 0.6, 0.48, 1),
          roughness: 0.9,
        ),
        SurfaceMaterial(
          name: 'charcoal',
          baseColor: LinearColor.fromSrgb(0.25, 0.25, 0.27, 1),
          roughness: 0.9,
        ),
      ],
      surfaces: <ModelSurface>[
        for (final (double x, double z) in <(double, double)>[
          (-0.34, -0.3), (0.34, -0.3), (-0.34, 0.3), (0.34, 0.3), //
        ])
          surface(
            box(
              0.06,
              0.3,
              0.06,
            ).transformed(Matrix4.translationValues(x, 0.15, z)),
            0,
            legs,
          ),
        surface(
          box(
            0.8,
            0.14,
            0.72,
          ).transformed(Matrix4.translationValues(0.0, 0.37, 0.0)),
          1,
          cloth,
        ),
        surface(
          box(
            0.8,
            0.55,
            0.12,
          ).transformed(Matrix4.translationValues(0.0, 0.7, -0.3)),
          1,
          cloth,
        ),
        for (final double x in <double>[-0.46, 0.46])
          surface(
            box(
              0.12,
              0.26,
              0.72,
            ).transformed(Matrix4.translationValues(x, 0.57, 0.0)),
            1,
            cloth,
          ),
        surface(
          cushion.withMorphTargets(<MorphTarget>[
            MorphTarget(
              vertexCount: cushion.vertexCount,
              positions: lift,
              name: 'plump',
            ),
          ]),
          1,
          cloth,
        ),
      ],
      nodes: <ModelNode>[
        ModelNode(name: 'legs', surfaces: <int>[0, 1, 2, 3]),
        ModelNode(name: 'frame', surfaces: <int>[4, 5]),
        ModelNode(name: 'arms', surfaces: <int>[6, 7]),
        ModelNode(
          name: 'cushion',
          surfaces: <int>[8],
          translation: Vector3(0.0, 0.5, 0.04),
        ),
      ],
      variants: _variants,
    );
  }
  // #endregion chair

  // #region cache
  @override
  Future<void> prepare(DemoContext context) async {
    // One cache for the device; it reads a source once, however many
    // widgets show it, and keeps it while anyone holds a handle.
    _cache = ModelAssetCache(
      device: context.device,
      load: (String source) async {
        _reads++;
        return ModelAsset.fromDocument(_armchair(), device: context.device);
      },
    );
    _yours = await _cache.acquire('armchair');
    _showroom = await _cache.acquire('armchair');
    await _mountForTheFrame(context);
  }
  // #endregion cache

  // #region look
  /// Both chairs, as a function of the panel. The left one is dressed by
  /// it; the right one is handed the same asset and nothing else. The
  /// controllers, when given, hand out what each chair became.
  List<Widget> _chairs({
    Model3DController? yours,
    Model3DController? showroom,
  }) => <Widget>[
    Light3D.directional(
      direction: Vector3(-0.5, -0.9, -0.4),
      intensity: 12000.0,
    ),
    Model3D(
      asset: _yours.value,
      controller: yours,
      position: Vector3(-0.6, 0.0, 0.0),
      variant: finish == 0 ? null : _variants[finish - 1],
      parts: <String, Part3D>{
        if (!arms) 'arms': const Part3D.hidden(),
        if (fabric > 0) 'cushion': Part3D(tint: _tints[fabric - 1]),
      },
      morphs: <String, double>{'plump': plump},
    ),
    Model3D(
      asset: _showroom.value,
      controller: showroom,
      position: Vector3(0.6, 0.0, 0.0),
    ),
  ];
  // #endregion look

  late final Scene _scene;

  /// The chairs mounted into a scene of the page's own, for the frame the
  /// test draws, and held until both are in it.
  Future<void> _mountForTheFrame(DemoContext context) async {
    _scene = Scene()
      ..ambientColor = LinearColor(0.55, 0.58, 0.65)
      ..ambientIntensity = 0.35 * LightNode.legacyUnit
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            const PlaneShape(width: 6.0, depth: 6.0).build(),
          ),
          RenderMaterial(
            name: 'floor',
            baseColor: LinearColor.fromSrgb(0.42, 0.42, 0.44, 1.0),
            roughness: 0.9,
          ),
          name: 'floor',
        ),
      );
    _mount = SceneWidgets.mount(
      scene: _scene,
      renderer: context.renderer,
      device: context.device,
      children: _held(),
    );
    // A model is put in its scene in the order the widgets were built, a
    // turn of the event loop after its build.
    for (
      var i = 0;
      i < 100 &&
          (_yoursController.instance == null ||
              _showroomController.instance == null);
      i++
    ) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  List<Widget> _held() =>
      _chairs(yours: _yoursController, showroom: _showroomController);

  @override
  Scene build(DemoContext context) => _scene;

  @override
  void update(DemoContext context, double dt) => _mount.update(_held());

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
        target: Vector3(0.0, 0.45, 0.0),
        distance: 3.2,
        yaw: 0.5,
        minPitch: 0.0,
        maxPitch: 1.2,
      ),
      ..._chairs(),
    ],
  );
  // #endregion view

  @override
  void dispose() {
    _mount.dispose();
    _yours.release();
    _showroom.release();
    _cache.dispose();
    _orbit.dispose();
    _yoursController.dispose();
    _showroomController.dispose();
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Finish',
      options: const <String>[
        'oak and linen',
        'walnut and sage',
        'steel and charcoal',
      ],
      index: () => finish,
      onChanged: (int i) => finish = i,
    ),
    ToggleControl('Arms', value: () => arms, onChanged: (bool v) => arms = v),
    SliderControl(
      'Cushion',
      min: 0.0,
      max: 1.0,
      value: () => plump,
      onChanged: (double v) => plump = v,
    ),
    ChoiceControl(
      'Cushion fabric',
      options: _tintNames,
      index: () => fabric,
      onChanged: (int i) => fabric = i,
    ),
  ];

  /// The node of [instance] called [name].
  static SceneNode _node(ModelInstance instance, String name) =>
      instance.nodes.firstWhere((SceneNode n) => n.name == name);

  /// The first mesh under the node of [instance] called [name].
  static MeshNode _mesh(ModelInstance instance, String name) =>
      instance.meshes.firstWhere((MeshNode m) => m.parent?.name == name);

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) throw StateError('nothing reached the frame');
    final ModelInstance? yours = _yoursController.instance;
    final ModelInstance? showroom = _showroomController.instance;
    if (yours == null || showroom == null) {
      throw StateError('a chair the cache handed out is not in the scene');
    }
    // #region check
    // Two chairs, one read, and two holders of it.
    if (_reads != 1 || _cache.referenceCount('armchair') != 2) {
      throw StateError('$_reads reads for two chairs');
    }
    // The left chair wears the variant, the right one the file's look.
    final String cloth = <String>['linen', 'sage', 'charcoal'][finish];
    if (_mesh(yours, 'frame').material.name != cloth ||
        _mesh(showroom, 'frame').material.name != 'linen') {
      throw StateError('the variant reached the wrong chair');
    }
    // The morph target is set by name on the left cushion only.
    final MorphState? morph = _mesh(yours, 'cushion').morph;
    if (morph == null ||
        morph.weights[morph.indexOfTarget('plump')!] != plump ||
        _mesh(showroom, 'cushion').morph!.weights.single != 0.0) {
      throw StateError('the cushion did not plump as the slider says');
    }
    // A part named hides; taken out of the map, it comes back.
    final bool before = arms;
    arms = false;
    _mount.update(_held());
    final bool hidden = !_node(yours, 'arms').isVisible;
    arms = true;
    _mount.update(_held());
    final bool back = _node(yours, 'arms').isVisible;
    arms = before;
    _mount.update(_held());
    if (!hidden || !back || !_node(showroom, 'arms').isVisible) {
      throw StateError('the arms did not come off and back');
    }
    // #endregion check
  }
}
