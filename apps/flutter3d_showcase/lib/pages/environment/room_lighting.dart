/// Two rooms lit the way rooms are: a softbox in the ceiling that can be a
/// rectangle, a disc or a tube and casts a soft shadow of its own size, a
/// neon bar next door with a cloud of fog round it, and a reflection probe
/// boxed to each room, so a chrome ball rolled through the doorway crosses
/// from one room's reflection to the other's.
///
/// Quoted by `room_lighting.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `room-lighting` page: two rooms joined by a doorway. Its check is that
/// the ceiling light has the chosen shape and casts through a cube row with
/// its own shadow settings, that the fog volume was marched, and that the
/// ball in the doorway reads a cube mixed from both rooms' probes.
final class RoomLightingDemo extends ShowcaseDemo {
  /// Which shape the left room's ceiling light is, an index into [_shapes].
  int shapeChoice = 1;

  /// The penumbra's radius in metres, 0 to 0.6; nought leaves it to the
  /// light's own size.
  double softness = 0.0;

  /// The fog cloud's density per metre, 0 to 2.
  double fogDensity = 0.5;

  /// Where the chrome ball stands along the rooms, -3 (left room) to 3
  /// (right room); nought is the doorway, and the ball starts just past it.
  double ballX = 0.2;

  static const List<AreaLightShape> _shapes = <AreaLightShape>[
    AreaLightShape.rectangle,
    AreaLightShape.disc,
    AreaLightShape.tube,
  ];

  late final Renderer _renderer;
  late final LightNode _softbox;
  late final LightNode _neon;
  late final FogVolumeNode _fog;
  late final ReflectionProbeNode _leftProbe;
  late final ReflectionProbeNode _rightProbe;
  late final MeshNode _ball;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 8.0
      ..yaw = 0.0
      ..pitch = 0.08;
    context.orbit.target.setValues(0.0, 1.4, 0.0);
  }

  MeshNode _box(
    DemoContext context,
    String name,
    Vector3 size,
    Vector3 at,
    RenderMaterial material,
  ) => MeshNode(
    DeviceMesh.upload(context.device, CuboidShape(size: size).build()),
    material,
    name: name,
  )..setPosition(at.x, at.y, at.z);

  @override
  Scene build(DemoContext context) {
    _renderer = context.renderer;
    final Scene scene = Scene()
      ..ambientColor = LinearColor(0.6, 0.65, 0.75)
      ..ambientIntensity = 0.05 * LightNode.legacyUnit;

    // #region rooms
    // Two rooms 4 m wide side by side, open towards the camera, with a
    // wall between them and a doorway in it.
    final RenderMaterial plaster = RenderMaterial(
      name: 'plaster',
      baseColor: LinearColor.fromSrgb(0.75, 0.72, 0.68, 1.0),
      roughness: 0.9,
    );
    final RenderMaterial floorMaterial = RenderMaterial(
      name: 'floor',
      baseColor: LinearColor.fromSrgb(0.35, 0.3, 0.27, 1.0),
      roughness: 0.3,
    );
    scene
      ..add(
        _box(
          context,
          'floor',
          Vector3(8.0, 0.1, 4.0),
          Vector3(0.0, -0.05, 0.0),
          floorMaterial,
        ),
      )
      ..add(
        _box(
          context,
          'back wall',
          Vector3(8.0, 3.0, 0.1),
          Vector3(0.0, 1.5, -2.0),
          plaster,
        ),
      )
      ..add(
        _box(
          context,
          'ceiling',
          Vector3(8.0, 0.1, 4.0),
          Vector3(0.0, 3.05, 0.0),
          plaster,
        ),
      )
      // The dividing wall: a piece either side of the doorway and a lintel.
      ..add(
        _box(
          context,
          'wall behind the door',
          Vector3(0.1, 3.0, 2.0),
          Vector3(0.0, 1.5, -1.0),
          plaster,
        ),
      )
      ..add(
        _box(
          context,
          'wall before the door',
          Vector3(0.1, 3.0, 0.6),
          Vector3(0.0, 1.5, 1.7),
          plaster,
        ),
      )
      ..add(
        _box(
          context,
          'lintel',
          Vector3(0.1, 0.8, 1.4),
          Vector3(0.0, 2.6, 0.7),
          plaster,
        ),
      );
    // A table in the left room, for the softbox's shadow to fall from.
    scene.add(
      _box(
        context,
        'table',
        Vector3(1.2, 0.8, 0.8),
        Vector3(-2.2, 0.4, -0.6),
        plaster,
      ),
    );
    // #endregion rooms

    // #region softbox
    // An area light in the left room's ceiling, facing down. Its shape is a
    // choice: a rectangle, a disc 0.8 m across, or a tube 1.2 m long.
    _softbox =
        LightNode(
            name: 'softbox',
            type: LightType.area,
            intensity: 14.0 * LightNode.legacyUnit,
            castsShadow: true,
          )
          ..width = 0.8
          ..height = 0.8
          ..areaShape = _shapes[shapeChoice]
          ..setPosition(-2.0, 2.9, 0.0);
    _softbox.lookAt(Vector3(-2.0, 0.0, 0.01));
    // #endregion softbox

    // #region shadow
    // The light carries its own shadow settings; a field left null takes
    // the frame's. Softness null leaves the penumbra to the light's size.
    _softbox.shadow = const LightShadow(resolution: 256, bias: 0.02);
    // #endregion shadow

    // #region neon
    // A neon bar along the right room's back wall: a tube 2 m long along
    // its +X and 6 cm across, which lights the floor and the ceiling alike.
    _neon =
        LightNode(
            name: 'neon',
            type: LightType.area,
            intensity: 10.0 * LightNode.legacyUnit,
            color: LinearColor(0.4, 0.7, 1.0),
          )
          ..width = 2.0
          ..height = 0.06
          ..areaShape = AreaLightShape.tube
          ..setPosition(2.0, 1.8, -1.7);
    _neon.lookAt(Vector3(2.0, 1.8, 1.0));
    // #endregion neon

    // #region fog
    // A sphere of fog round the bar, 2.4 m across: thicker air in a colour
    // of its own, marched by the volumetric fog where it stands.
    _fog =
        FogVolumeNode(
            name: 'haze',
            shape: FogVolumeShape.sphere,
            density: fogDensity,
            color: LinearColor(0.6, 0.8, 1.0),
            edge: 0.4,
          )
          ..setPosition(2.0, 1.6, -1.0)
          ..setScale(2.4, 2.4, 2.4);
    // #endregion fog

    // #region probes
    // A probe in each room, its box hugging the room's walls, so the floor
    // reflects the wall behind itself. Each box reaches 0.4 m past the
    // doorway and fades over 0.6 m, so in the doorway both have weight.
    _leftProbe = ReflectionProbeNode(
      name: 'left room',
      faceSize: 32,
      levels: 3,
      box: ProbeBox(size: Vector3(4.4, 3.0, 4.0), blendDistance: 0.6),
    )..setPosition(-1.8, 1.5, 0.0);
    _rightProbe = ReflectionProbeNode(
      name: 'right room',
      faceSize: 32,
      levels: 3,
      box: ProbeBox(size: Vector3(4.4, 3.0, 4.0), blendDistance: 0.6),
    )..setPosition(1.8, 1.5, 0.0);
    // #endregion probes

    // #region ball
    _ball = MeshNode(
      DeviceMesh.upload(
        context.device,
        SphereShape(radius: 0.35, segments: 32, rings: 16).build(),
      ),
      RenderMaterial(
        name: 'chrome',
        baseColor: LinearColor.fromSrgb(0.95, 0.95, 0.95, 1.0),
        metallic: 1.0,
        roughness: 0.05,
      ),
      name: 'ball',
    )..setPosition(ballX, 0.35, 0.7);
    // #endregion ball

    return scene
      ..add(_softbox)
      ..add(_neon)
      ..add(_fog)
      ..add(_leftProbe)
      ..add(_rightProbe)
      ..add(_ball);
  }

  @override
  void update(DemoContext context, double dt) {
    // #region live
    _softbox
      ..areaShape = _shapes[shapeChoice]
      // A tube is long along +X and thin across.
      ..width = _shapes[shapeChoice] == AreaLightShape.tube ? 1.2 : 0.8
      ..height = _shapes[shapeChoice] == AreaLightShape.tube ? 0.08 : 0.8
      ..shadow = LightShadow(
        resolution: 256,
        bias: 0.02,
        softness: softness > 0.0 ? softness : null,
      );
    _fog.density = fogDensity;
    _ball.setPosition(ballX, 0.35, 0.7);
    // #endregion live
  }

  @override
  RenderSettings settings(DemoContext context) => const RenderSettings(
    // #region march
    // The march must be on for a volume to be drawn; with the air's own
    // density at nought the cloud is the only fog there is.
    volumetricFog: VolumetricFogSettings(
      enabled: true,
      density: 0.0,
      steps: 32,
      distance: 14.0,
    ),
    // #endregion march
  );

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Ceiling light',
      options: const <String>['Rectangle', 'Disc', 'Tube'],
      index: () => shapeChoice,
      onChanged: (int i) => shapeChoice = i,
    ),
    SliderControl(
      'Shadow softness',
      min: 0,
      max: 0.6,
      value: () => softness,
      onChanged: (double v) => softness = v,
      format: (double v) =>
          v == 0.0 ? 'the light\'s size' : '${v.toStringAsFixed(2)} m',
    ),
    SliderControl(
      'Fog density',
      min: 0,
      max: 2,
      value: () => fogDensity,
      onChanged: (double v) => fogDensity = v,
      format: (double v) => '${v.toStringAsFixed(2)} per m',
    ),
    SliderControl(
      'Ball',
      min: -3,
      max: 3,
      value: () => ballX,
      onChanged: (double v) => ballX = v,
      format: (double v) => v.abs() < 0.6
          ? 'in the doorway'
          : (v < 0 ? 'left room' : 'right room'),
    ),
  ];

  /// The memory report's name for the cube the ball should read where it
  /// stands, or null where it reads one probe whole: the probe with the
  /// more weight first, then the other's share in eighths.
  String? get _ballMix {
    final Vector3 at = _ball.sceneBoundsCenter;
    final double left = _leftProbe.boxWeightAt(at) ?? 0.0;
    final double right = _rightProbe.boxWeightAt(at) ?? 0.0;
    final (
      ReflectionProbeNode first,
      double lead,
      ReflectionProbeNode other,
    ) = right > left
        ? (_rightProbe, right, _leftProbe)
        : (_leftProbe, left, _rightProbe);
    final double rest = math.min(left, right);
    if (lead >= 1.0 || rest <= 0.0) return null;
    final int eighths = (rest / (lead + rest) * 8.0).round();
    return eighths == 0
        ? null
        : 'probe ${first.name} blend ${other.name} $eighths/8';
  }

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region check
    if (_softbox.areaShape != _shapes[shapeChoice]) {
      throw StateError('the ceiling light is not the chosen shape');
    }
    if (!frame.passes.any((FramePass p) => p.name == 'point shadows')) {
      throw StateError('the softbox cast no shadow through a cube row');
    }
    if (_softbox.shadow?.resolution != 256) {
      throw StateError('the softbox lost its own shadow settings');
    }
    if (!scene.fogVolumes.contains(_fog)) {
      throw StateError('the fog volume is not in the scene');
    }
    final PassSkip? fogSkip = frame.skipReasonOf('volumetric fog');
    if (fogDensity > 0.0 &&
        (fogSkip != null ||
            !frame.passes.any((FramePass p) => p.name == 'volumetric fog'))) {
      throw StateError('the fog volume was not marched: $fogSkip');
    }
    // The frame that captures the probes draws with them as they were; the
    // mix is made from the next frame on, once both cubes exist.
    final bool capturing = frame.passes.any(
      (FramePass p) => p.name.startsWith('reflection probe'),
    );
    final String? mix = _ballMix;
    if (mix != null &&
        !capturing &&
        !_renderer.memoryReport().entries.any(
          (MemoryEntry e) => e.label == mix,
        )) {
      throw StateError('the ball in the doorway read one room alone');
    }
    // #endregion check
  }
}
