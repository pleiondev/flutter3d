// An example's frame code, not a fixed step.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show Widget;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart'
    show Decal3D, Material3D, Mesh3D, Mirror3D, Particles3D, SceneWidgets;
// The two bakes are plain Dart and reach a browser build, but the package's
// barrel also exports the converter, which does not; importing the two
// libraries alone is what keeps the web build of this demo compiling.
// ignore: implementation_imports
import 'package:flutter3d_build/src/impostor_bake.dart';
// ignore: implementation_imports
import 'package:flutter3d_mesh/flutter3d_mesh.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';

import 'golden_extras.dart';
import 'golden_scene.dart';

/// The arrangements the golden scenes 0.8 added draw, and the settings they draw
/// them with.
///
/// **Each is the construction of the software test that carries the scene's
/// name**, grown to the golden's frame: the same slabs, lights and materials,
/// placed where that test places them, so a difference between this picture
/// and the test's assertion is a difference in the backend and not in the
/// scene. Where a test measured one property on a 48-pixel frame, the scene
/// sometimes shows two or three variations side by side — three roughnesses
/// rather than one — because a golden is looked at, and a row says more than
/// a single sample of it.
///
/// Every scene places its own camera through [GoldenStaged.everyFrame]
/// rather than through the orbit: the tests fix an eye and a target, and the
/// orbit frames whatever bounds it is handed, which a room seen from inside
/// or a cloud with no mesh at all does not have.
abstract final class GoldenStages {
  // ---------------------------------------------------------------- helpers

  /// Puts [camera] at [eye] looking at [target], through a lens whose depth
  /// range suits a room rather than whatever the orbit derived.
  static void _look(
    CameraNode camera,
    Vector3 eye,
    Vector3 target, {
    double fieldOfView = math.pi / 4,
    double near = 0.1,
    double far = 200.0,
    Vector3? up,
  }) {
    camera
      ..projection = PerspectiveProjection(
        fieldOfView: fieldOfView,
        near: near,
        far: far,
      )
      ..setPosition(eye.x, eye.y, eye.z)
      ..lookAt(target, up: up);
  }

  /// A box of [size] at [at], drawn with [material].
  static MeshNode _slab(
    GraphicsDevice device,
    Vector3 size,
    Vector3 at,
    RenderMaterial material, {
    String? name,
  }) => MeshNode(
    DeviceMesh.upload(device, CuboidShape(size: size).build()),
    material,
    name: name,
  )..setPositionFrom(at);

  static MeshNode _sphere(
    GraphicsDevice device,
    Vector3 at,
    RenderMaterial material, {
    double radius = 0.5,
  }) => MeshNode(
    DeviceMesh.upload(
      device,
      SphereShape(radius: radius, segments: 48, rings: 24).build(),
    ),
    material,
  )..setPositionFrom(at);

  static RenderMaterial _unlit(Vector4 color, {bool doubleSided = false}) =>
      RenderMaterial(
        lighting: LightingModel.unlit,
        baseColor: _fromSrgb(color),
        doubleSided: doubleSided,
      );

  /// A directional light of the scene's own, since the demo's sun and key
  /// light are aimed for a model on a turntable.
  static LightNode _directional(
    Vector3 forward, {
    double intensity = 3.0,
    bool castsShadow = false,
  }) => LightNode(
    intensity: intensity * LightNode.legacyUnit,
    castsShadow: castsShadow,
  )..setLocalForward(forward.normalized());

  /// The temporal resolve, on, with [settings]' other choices kept.
  static RenderSettings _temporal(
    RenderSettings settings, {
    TemporalSettings temporal = const TemporalSettings(enabled: true),
  }) => settings.copyWith(
    antiAlias: settings.antiAlias.copyWith(temporal: temporal),
  );

  // ------------------------------------------------------------------ R1

  /// `velocity-shapes`: the rigged and morphing robot playing, and a rigid
  /// box sliding beside it, drawn as the velocity buffer's colours — the
  /// three ways a vertex moves between frames in one picture.
  ///
  /// The robot is the demo's own model, kept rather than replaced, and its
  /// clip is sought and its expression weighted by the frame index: the
  /// skinned stage has last frame's joints to answer to, the morph stage
  /// last frame's weights. The box is placed off the orbit's own target, to
  /// the right of the robot at the orbit's distance, so it is in the frame
  /// whatever size the file is.
  ///
  /// **Large steps, and down and to the right**, because the view shows
  /// motion in UV units through the output encoding: a hundredth of the frame
  /// a frame is a black picture, and a negative channel lights nothing. So
  /// the box steps a twentieth of the frame down-right each frame and starts
  /// over every eight (the capture, frame 89, is the first step after a
  /// restart, never the jump back), the clip jumps a fifth of a second a
  /// frame, and the expression flips between its two shapes every frame.
  static Future<GoldenStaged> velocityShapes(GoldenStage stage) async {
    final box = MeshNode(
      DeviceMesh.upload(stage.device, CuboidShape().build()),
      RenderMaterial(baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0)),
      name: 'sliding box',
    );
    return GoldenStaged(
      nodes: <SceneNode>[box],
      keepModel: true,
      everyFrame: (frame, model) {
        // Round the clip, since a seek past its end holds the last pose and
        // the skeleton would stop moving a few seconds in.
        if (model.player case final player? when player.durationSeconds > 0.0) {
          player.seek((1.2 + 0.2 * frame) % player.durationSeconds);
        }
        final smile = (frame % 2).toDouble();
        for (final mesh in model.meshes) {
          mesh.morph?.setWeights(<double>[smile, 1.0 - smile, 0.0]);
        }
        final distance = stage.orbit.distance;
        final world = stage.camera.sceneMatrix.storage;
        final right = Vector3(world[0], world[1], world[2]);
        final up = Vector3(world[4], world[5], world[6]);
        final step = (frame % 8).toDouble();
        final at =
            stage.orbit.target +
            right * (distance * (0.12 + 0.05 * step)) +
            up * (distance * (0.2 - 0.03 * step));
        final size = distance * 0.1;
        box
          ..setPositionFrom(at)
          ..setScale(size, size, size);
      },
    );
  }

  /// `velocity-shapes`' settings: temporal anti-aliasing on, for the velocity
  /// buffer it needs, and that buffer shown in place of the picture.
  static RenderSettings velocityShapesSettings(RenderSettings settings) =>
      _temporal(settings).copyWith(showVelocity: true);

  // ------------------------------------------------------------------ R2

  /// The resolve settled on the teapot `teapot-generated-normals` draws, so
  /// the two frames differ by what the history made of the jittered edges.
  static RenderSettings taaConverge(RenderSettings settings) =>
      _temporal(settings);

  /// The frame `taa-railing` settles on before anything changes.
  static const int _railingTurn = 78;

  /// `taa-railing`: blue bars in front of a wall that turns from red to
  /// green, the railing sliding for the twelve frames after the turn, and the
  /// capture on the twelfth — `temporal_kdop_test.dart`'s railing, with the
  /// motion R2's own golden asked for.
  ///
  /// The wall is close behind the bars, so the resolve keeps its history
  /// across the two and only the clip stands between the red it remembers
  /// and the green it now sees; which clip is the difference between the
  /// variants.
  static Future<GoldenStaged> railing(GoldenStage stage) async {
    stage.sun.isVisible = false;
    final device = stage.device;
    final wall = _unlit(Vector4(1.0, 0.0, 0.0, 1.0));
    final bar = _unlit(Vector4(0.0, 0.0, 1.0, 1.0));
    final cube = DeviceMesh.upload(device, CuboidShape().build());
    final bars = SceneNode(name: 'railing');
    for (var i = -6; i <= 6; i++) {
      bars.add(
        MeshNode(cube, bar)
          ..setPosition(i * 0.45, 0.0, -4.0)
          ..setRotationYawPitchRoll(0.0, 0.0, 0.3)
          ..setScale(0.05, 6.0, 0.05),
      );
    }
    return GoldenStaged(
      nodes: <SceneNode>[
        MeshNode(cube, wall)
          ..setPosition(0.0, 0.0, -4.3)
          ..setScale(20.0, 20.0, 0.1),
        bars,
      ],
      everyFrame: (frame, _) {
        _look(stage.camera, Vector3.zero(), Vector3(0.0, 0.0, -1.0));
        final moving = math.max(0, frame - _railingTurn);
        if (moving > 0) {
          wall.baseColor = LinearColor.fromSrgb(0.0, 1.0, 0.0, 1.0);
        }
        bars.setPosition(0.03 * moving, 0.0, 0.0);
      },
    );
  }

  static RenderSettings _railingSettings(
    RenderSettings settings, {
    TemporalClip clip = TemporalClip.aabb,
    double renderScale = 1.0,
  }) => _temporal(
    settings,
    temporal: TemporalSettings(enabled: true, sharpen: 0.0, clip: clip),
  ).copyWith(renderScale: renderScale);

  /// The railing under the box clip, at full size.
  static RenderSettings railingSettings(RenderSettings settings) =>
      _railingSettings(settings);

  /// The railing drawn at six tenths and resolved up to the frame — TAAU.
  static RenderSettings railingScaledSettings(RenderSettings settings) =>
      _railingSettings(settings, renderScale: 0.6);

  /// The railing under the eight-sided clip — `N4`.
  static RenderSettings railingKdop8Settings(RenderSettings settings) =>
      _railingSettings(settings, clip: TemporalClip.kdop8);

  /// The railing under the sixteen-sided clip — `N4`.
  static RenderSettings railingKdop16Settings(RenderSettings settings) =>
      _railingSettings(settings, clip: TemporalClip.kdop16);

  // ------------------------------------------------------------------ R3

  /// `ao-temporal`: `ambient-occlusion-corner`'s room and occlusion, the
  /// kernel at half its samples, turned by the blue noise each frame and
  /// accumulated in its own history under the resolve.
  static RenderSettings aoTemporal(RenderSettings settings) =>
      _temporal(settings);

  // ------------------------------------------------------------------ L1

  /// A row of five spheres, roughness 0.1 to 0.9, of [color] and
  /// [metallic], lit by a light from the upper right of the camera.
  static List<SceneNode> _sphereRow(
    GraphicsDevice device,
    Vector4 color, {
    double metallic = 1.0,
    List<double> roughness = const <double>[0.1, 0.3, 0.5, 0.7, 0.9],
    LightingModel lighting = LightingModel.pbr,
  }) => <SceneNode>[
    for (var i = 0; i < roughness.length; i++)
      _sphere(
        device,
        Vector3((i - (roughness.length - 1) / 2) * 1.15, 0.0, 0.0),
        RenderMaterial(
          lighting: lighting,
          baseColor: _fromSrgb(color.clone()),
          metallic: metallic,
          roughness: roughness[i],
        ),
      ),
  ];

  /// `rough-metals`: gold spheres from polished to rough, which is where
  /// single scattering loses the most light and the compensation puts it
  /// back — `energy_compensation_test.dart`'s sphere, five times.
  static Future<GoldenStaged> roughMetals(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.3 * LightNode.legacyUnit;
    return GoldenStaged(
      nodes: <SceneNode>[
        ..._sphereRow(stage.device, Vector4(1.0, 0.78, 0.34, 1.0)),
        _directional(Vector3(-0.4, -0.5, -1.0)),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.6, 6.6), Vector3(0.0, 0.0, 0.0)),
    );
  }

  /// `rough-metals`' settings: multiple-scattering energy compensation on.
  static RenderSettings roughMetalsSettings(RenderSettings settings) =>
      settings.copyWith(energyCompensation: true);

  // ------------------------------------------------------------------ L8

  /// `rough-dielectrics`: grey clay from half rough to fully rough, lit from
  /// the eye, with the energy-preserving diffuse — `eon_diffuse_test.dart`'s
  /// sphere, the last one drawn by the layered model.
  static Future<GoldenStaged> roughDielectrics(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.05 * LightNode.legacyUnit;
    final device = stage.device;
    return GoldenStaged(
      nodes: <SceneNode>[
        ..._sphereRow(
          device,
          Vector4(0.8, 0.8, 0.8, 1.0),
          metallic: 0.0,
          roughness: const <double>[0.5, 0.75, 1.0],
        ),
        _sphere(
          device,
          Vector3(2.3, 0.0, 0.0),
          RenderMaterial(
            lighting: LightingModel.pbrLayered,
            baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0),
            roughness: 1.0,
          ),
        )..setPositionFrom(Vector3(2.3, 0.0, 0.0)),
        _directional(Vector3(0.0, 0.0, -1.0), intensity: 0.9),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.6, 0.0, 5.0), Vector3(0.6, 0.0, 0.0)),
    );
  }

  /// `rough-dielectrics`' settings: the EON diffuse model.
  static RenderSettings roughDielectricsSettings(RenderSettings settings) =>
      settings.copyWith(diffuseModel: DiffuseModel.eon);

  // ------------------------------------------------------------------ L2

  /// `tonemap-aces2`: an HDR test card, emissive patches a stop apart from
  /// four stops under mid grey to six over, in white and in the three
  /// primaries, under the ACES 2.0 table.
  ///
  /// Emissive on black rather than unlit, because an unlit colour is an
  /// sRGB value and stops at one; the card has to reach past the display's
  /// white for the table's shoulder to have anything to do.
  static Future<GoldenStaged> hdrTestCard(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.0;
    final device = stage.device;
    final patch = DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(0.44, 0.44, 0.05)).build(),
    );
    final rows = <Vector3>[
      Vector3(1.0, 1.0, 1.0),
      Vector3(1.0, 0.0, 0.0),
      Vector3(0.0, 1.0, 0.0),
      Vector3(0.0, 0.0, 1.0),
    ];
    const stops = 11;
    return GoldenStaged(
      nodes: <SceneNode>[
        for (var row = 0; row < rows.length; row++)
          for (var stop = 0; stop < stops; stop++)
            MeshNode(
              patch,
              RenderMaterial(
                baseColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
                roughness: 1.0,
                emissive: (rows[row] * (0.18 * math.pow(2.0, stop - 4)))
                    .toLinearColor(),
              ),
            )..setPosition(
              (stop - (stops - 1) / 2) * 0.5,
              (1.5 - row) * 0.5,
              0.0,
            ),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.0, 6.0), Vector3.zero()),
    );
  }

  /// `tonemap-aces2`' settings: the ACES 2 tonemap curve at an exposure of
  /// one.
  static RenderSettings tonemapAces2(RenderSettings settings) =>
      settings.copyWith(tonemapCurve: TonemapCurve.aces2, exposure: 1.0);

  // ------------------------------------------------------------------ L3

  /// `irradiance-room`: a white floor with a red wall standing along its
  /// left side, lit by nothing but an irradiance field whose probes by the
  /// wall hold its red — the bleed across the floor's width that a field
  /// read once per object could not show. `irradiance_per_pixel_test.dart`'s
  /// field, with a third column of probes between the red and the white.
  static Future<GoldenStaged> irradianceRoom(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene
      ..ambientIntensity = 1.0 * LightNode.legacyUnit
      ..irradianceField = _redWallField();
    final device = stage.device;
    final white = RenderMaterial(
      lighting: LightingModel.lambert,
      baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(device, Vector3(4.0, 0.1, 4.0), Vector3(0.0, -0.05, 0.0), white),
        _slab(
          device,
          Vector3(0.1, 1.6, 4.0),
          Vector3(-2.05, 0.8, 0.0),
          RenderMaterial(
            lighting: LightingModel.lambert,
            baseColor: LinearColor.fromSrgb(0.9, 0.12, 0.1, 1.0),
          ),
        ),
        _slab(device, Vector3(4.0, 1.6, 0.1), Vector3(0.0, 0.8, -2.05), white),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.6, 3.2, 4.4), Vector3(-0.2, 0.2, -0.3)),
    );
  }

  static IrradianceField _redWallField() {
    final field = IrradianceField(
      origin: Vector3(-2.0, -1.0, -2.0),
      spacing: Vector3(2.0, 2.0, 2.0),
      countX: 3,
      countY: 2,
      countZ: 3,
      tile: 4,
      depthTile: 4,
    );
    final colors = <Vector3>[
      Vector3(1.0, 0.1, 0.1),
      Vector3(1.0, 0.6, 0.55),
      Vector3(1.0, 1.0, 1.0),
    ];
    for (var z = 0; z < field.countZ; z++) {
      for (var y = 0; y < field.countY; y++) {
        for (var x = 0; x < field.countX; x++) {
          final probe = field.probeIndex(x, y, z);
          for (var ty = 0; ty < field.tile; ty++) {
            for (var tx = 0; tx < field.tile; tx++) {
              field.writeIrradianceTexel(
                probe,
                tx,
                ty,
                colors[x].toLinearColor(),
              );
            }
          }
          // Far walls: nothing between any probe and any point.
          for (var ty = 0; ty < field.depthTile; ty++) {
            for (var tx = 0; tx < field.depthTile; tx++) {
              field.writeDepthTexel(probe, tx, ty, 100.0, 10000.0);
            }
          }
        }
      }
    }
    field.fillGutters();
    return field;
  }

  // ------------------------------------------------------------------ L5

  /// `ssil-room`: a white floor with a red wall across the back, lit from
  /// behind the camera — `ssil_test.dart`'s room: the floor at the wall's
  /// foot reddens by what the wall bounces, and the crease darkens.
  static Future<GoldenStaged> ssilRoom(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.05 * LightNode.legacyUnit;
    final device = stage.device;
    RenderMaterial lambert(Vector4 color) => RenderMaterial(
      lighting: LightingModel.lambert,
      baseColor: _fromSrgb(color),
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(8.0, 0.1, 8.0),
          Vector3(0.0, -0.05, 0.0),
          lambert(Vector4(1.0, 1.0, 1.0, 1.0)),
        ),
        _slab(
          device,
          Vector3(8.0, 2.0, 0.2),
          Vector3(0.0, 1.0, -1.0),
          lambert(Vector4(0.9, 0.1, 0.08, 1.0)),
        ),
        LightNode(intensity: 1.0 * LightNode.legacyUnit, castsShadow: false)
          ..setRotationYawPitchRoll(0.0, -0.6, 0.0),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 2.5, 3.0), Vector3(0.0, 0.0, -0.5)),
    );
  }

  /// `ssil-room`' settings: screen-space indirect lighting as the ambient
  /// occlusion method, over a 0.6-metre radius at full strength.
  static RenderSettings ssilRoomSettings(RenderSettings settings) =>
      settings.copyWith(
        ambientOcclusion: const AmbientOcclusionSettings(
          enabled: true,
          radius: 0.6,
          strength: 1.0,
          method: AmbientOcclusionMethod.ssil,
        ),
      );

  // ------------------------------------------------------------------ L6, S4

  /// Sixty-four small lights over a white floor, each its own hue —
  /// `clustered_lights_test.dart`'s floor, where the per-draw list keeps
  /// thirty-two and leaves half the grid dark.
  static List<SceneNode> _lightGrid(
    GraphicsDevice device, {
    required double intensity,
    required double range,
  }) => <SceneNode>[
    _slab(
      device,
      Vector3(12.0, 0.1, 12.0),
      Vector3(0.0, -0.05, 0.0),
      RenderMaterial(lighting: LightingModel.lambert),
    ),
    for (var i = 0; i < 8; i++)
      for (var j = 0; j < 8; j++)
        LightNode(
            type: LightType.point,
            intensity: intensity * LightNode.legacyUnit,
            range: range,
            color: _hue((i * 8 + j) / 64.0).toLinearColor(),
          )
          ..castsShadow = false
          ..setPosition(i - 3.5, 0.3, j - 3.5),
  ];

  /// A saturated colour at [t] round the hue circle.
  static Vector3 _hue(double t) {
    double channel(double offset) =>
        (0.5 + 0.5 * math.cos(2 * math.pi * (t + offset))).clamp(0.0, 1.0);
    return Vector3(channel(0.0), channel(2 / 3), channel(1 / 3));
  }

  /// `many-lights`: the grid with the cells on, every spot lit — the
  /// test's reach of 0.8 m, so each light is its own spot on the floor.
  static Future<GoldenStaged> manyLights(GoldenStage stage) =>
      _lightFloor(stage, intensity: 1.5, range: 0.8);

  /// The fog test's lights, which reach a metre and a half, at half its
  /// intensity: at the test's, the floor under them is white at the demo's
  /// exposure and the glow in the air has nothing darker to show against.
  static Future<GoldenStaged> fogTorches(GoldenStage stage) =>
      _lightFloor(stage, intensity: 1.0, range: 1.5);

  static Future<GoldenStaged> _lightFloor(
    GoldenStage stage, {
    required double intensity,
    required double range,
  }) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.03 * LightNode.legacyUnit;
    return GoldenStaged(
      nodes: _lightGrid(stage.device, intensity: intensity, range: range),
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 9.0, 4.0), Vector3.zero()),
    );
  }

  /// `many-lights`' settings: clustered light culling on.
  static RenderSettings manyLightsSettings(RenderSettings settings) =>
      settings.copyWith(clusteredLights: true);

  /// `fog-torches`: the same grid in thin air that glows around each light
  /// the cells hold — `volumetric_fog_test.dart`'s torches.
  static RenderSettings fogTorchesSettings(RenderSettings settings) =>
      settings.copyWith(
        clusteredLights: true,
        volumetricFog: const VolumetricFogSettings(
          enabled: true,
          density: 0.3,
          heightFalloff: 1.0,
          steps: 16,
          distance: 20.0,
        ).copyWith(color: LinearColor.white),
      );

  // ------------------------------------------------------------------ L7

  /// `area-light-gloss`: a rectangle light over a floor of three strips,
  /// polished, satin and rough, seen past the panel's reflection in them —
  /// `ltc_test.dart`'s panel, a metre wide, facing down where the mirror
  /// direction points.
  static Future<GoldenStaged> areaLightGloss(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.03 * LightNode.legacyUnit;
    final device = stage.device;
    return GoldenStaged(
      nodes: <SceneNode>[
        for (final (x, roughness) in <(double, double)>[
          (-1.25, 0.1),
          (0.0, 0.35),
          (1.25, 0.7),
        ])
          _slab(
            device,
            Vector3(1.2, 0.1, 5.0),
            Vector3(x, -0.05, 0.0),
            RenderMaterial(
              baseColor: LinearColor.fromSrgb(0.25, 0.25, 0.27, 1.0),
              roughness: roughness,
            ),
          ),
        LightNode(
            type: LightType.area,
            intensity: 12.0 * LightNode.legacyUnit,
            name: 'panel',
          )
          ..width = 2.6
          ..height = 0.6
          ..setPosition(0.0, 1.5, -1.8)
          ..setRotationYawPitchRoll(0.0, -math.pi / 2.0, 0.0),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 1.3, 3.6), Vector3(0.0, 0.0, -0.4)),
    );
  }

  // ------------------------------------------------------------------ 41 R4

  /// The floor and the two boxes the light-shadow scenes share: a pale floor
  /// and a box held over each half of it, as `light_shadow_test.dart` holds
  /// one under its lamp.
  static List<SceneNode> _twoBoxes(GraphicsDevice device) => <SceneNode>[
    _slab(
      device,
      Vector3(12.0, 0.2, 8.0),
      Vector3(0.0, -0.1, 0.0),
      RenderMaterial(
        name: 'floor',
        baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0),
      ),
    ),
    for (final x in const <double>[-2.0, 2.0])
      _slab(
        device,
        Vector3(1.0, 0.3, 1.0),
        Vector3(x + 0.4, 1.4, 0.0),
        RenderMaterial(
          name: 'box',
          baseColor: LinearColor.fromSrgb(0.7, 0.3, 0.2, 1.0),
        ),
      ),
  ];

  /// `light-shadow-rows`: two lamps over the two boxes, the left one with
  /// the frame's shadow and the right one with its own — a quarter of the
  /// tile and a wider bulb — so one frame shows a row at its own resolution
  /// and softness beside a row at the frame's (`light_shadow_test.dart`).
  static Future<GoldenStaged> lightShadowRows(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.05 * LightNode.legacyUnit;
    LightNode lamp(double x, LightShadow? shadow) =>
        LightNode(
            type: LightType.point,
            intensity: 25.0 * LightNode.legacyUnit,
            range: 12.0,
            castsShadow: true,
            name: 'lamp',
          )
          ..setPosition(x, 3.4, 0.0)
          ..shadow = shadow;
    return GoldenStaged(
      nodes: <SceneNode>[
        ..._twoBoxes(stage.device),
        lamp(-2.0, null),
        lamp(2.0, const LightShadow(resolution: 128, softness: 0.25)),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 6.5, 6.5), Vector3(0.0, 0.0, 0.3)),
    );
  }

  /// `area-light-shadow`: a two-metre panel facing down over the two boxes,
  /// casting from its centre with a penumbra its own size spreads — the
  /// panel `light_shadow_test.dart` draws.
  static Future<GoldenStaged> areaLightShadow(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.05 * LightNode.legacyUnit;
    return GoldenStaged(
      nodes: <SceneNode>[
        ..._twoBoxes(stage.device),
        LightNode(
            type: LightType.area,
            intensity: 30.0 * LightNode.legacyUnit,
            range: 12.0,
            castsShadow: true,
            name: 'panel',
          )
          ..width = 2.0
          ..height = 1.0
          ..setPosition(0.0, 3.4, 0.0)
          ..setLocalForward(Vector3(0.0, -1.0, 0.0)),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 6.5, 6.5), Vector3(0.0, 0.0, 0.3)),
    );
  }

  // ------------------------------------------------------------------ 41 N1

  /// A two-by-two picture of one grey, the three colour channels [level].
  static Rgba8Image _grey(int level) => Rgba8Image(
    width: 2,
    height: 2,
    pixels: Uint8List.fromList(<int>[
      for (var i = 0; i < 4; i++) ...<int>[level, level, level, 255],
    ]),
  );

  /// `texture-color-space`: three unlit panels, an sRGB grey of 128, the
  /// same 128 uploaded as linear light, and a linear 55 that is the first
  /// panel's light — so the outer two match and the middle one is brighter,
  /// the decode done once on each (`texture_color_space_test.dart`).
  static Future<GoldenStaged> textureColorSpace(GoldenStage stage) async {
    stage.sun.isVisible = false;
    final device = stage.device;
    MeshNode panel(double x, TextureHandle texture) => _slab(
      device,
      Vector3(1.0, 1.6, 0.05),
      Vector3(x, 0.0, 0.0),
      RenderMaterial(
        name: 'panel',
        albedo: texture,
        lighting: LightingModel.unlit,
      ),
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        panel(-1.2, uploadRgba8(device, _grey(128))),
        panel(
          0.0,
          uploadRgba8(device, _grey(128), colorSpace: TextureColorSpace.linear),
        ),
        panel(
          1.2,
          uploadRgba8(device, _grey(55), colorSpace: TextureColorSpace.linear),
        ),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.0, 4.0), Vector3.zero()),
    );
  }

  // ------------------------------------------------------------------ S1

  /// The last frame before `cascade-walk` starts walking.
  static const int _walkStart = 82;

  /// `cascade-walk`: a camera stepping along a row of blocks on a wide
  /// floor for the last eight frames before the capture, the sun's cascades
  /// kept and scrolled rather than redrawn — `cascade_walk_test.dart`'s
  /// scene and walk.
  static Future<GoldenStaged> cascadeWalk(GoldenStage stage) async {
    final device = stage.device;
    // The test's light, from (4, 5, 0.01) towards the origin.
    stage.sun.setLocalForward(Vector3(-4.0, -5.0, -0.01).normalized());
    final block = DeviceMesh.upload(device, CuboidShape().build());
    final floor =
        MeshNode(
            DeviceMesh.upload(
              device,
              CuboidShape(size: Vector3(40, 0.1, 40)).build(),
            ),
            RenderMaterial(
              name: 'floor',
              baseColor: LinearColor.fromSrgb(0.9, 0.9, 0.9, 1.0),
            ),
            name: 'floor',
          )
          ..setPosition(0.0, -1.0, 0.0)
          ..shadowCasting = ShadowCastingMode.off;
    return GoldenStaged(
      nodes: <SceneNode>[
        floor,
        for (var i = 0; i < 6; i++)
          MeshNode(block, RenderMaterial(name: 'block $i'))
            ..setPosition(-5.0 + i * 2.0, 0.0, -2.0),
        MeshNode(block, RenderMaterial(name: 'corner'))
          ..setPosition(15.0, 0.0, -15.0),
        MeshNode(block, RenderMaterial(name: 'far'))
          ..setPosition(10.0, 0.0, -12.0),
      ],
      everyFrame: (frame, _) {
        final step = (frame - _walkStart).clamp(0, 7);
        final x = -4.0 + step * 0.6;
        _look(stage.camera, Vector3(x, 2.0, 4.0), Vector3(x, 0.0, -2.0));
      },
    );
  }

  // ------------------------------------------------------------------ S2, S3

  /// `evsm-soft`: a box held above a floor under a sun from nearly
  /// overhead, its shadow filtered as blurred exponential moments —
  /// `evsm_shadow_test.dart`'s floor and box, seen at an angle rather than
  /// from straight above so the frame also shows the box.
  static Future<GoldenStaged> evsmSoft(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.setLocalForward(Vector3(-0.85, -1.0, -0.2).normalized());
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(14.0, 0.2, 14.0),
          Vector3(0.0, -0.1, 0.0),
          RenderMaterial(
            name: 'floor',
            baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0),
          ),
        ),
        _slab(
          device,
          Vector3(1.6, 0.2, 1.6),
          Vector3(0.0, 0.6, 0.0),
          RenderMaterial(
            name: 'box',
            baseColor: LinearColor.fromSrgb(0.7, 0.7, 0.7, 1.0),
          ),
        ),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(1.5, 6.0, 5.5), Vector3(0.0, 0.0, 0.0)),
    );
  }

  /// `evsm-soft`' settings: one shadow cascade over 20 metres, filtered as an
  /// EVSM with a four-texel blur.
  static RenderSettings evsmSoftSettings(RenderSettings settings) =>
      settings.copyWith(
        shadows: settings.shadows.copyWith(
          cascades: 1,
          viewDistance: 20.0,
          filter: ShadowFilter.evsm,
          evsmBlurRadius: 4,
        ),
      );

  /// `sun-contact-hardening`: a pole leaning from the floor up to a height
  /// of three metres and a slab held two metres up, under a sun of a
  /// visible size: the pole's shadow is sharp at its foot and spreads along
  /// its length, and the slab's is soft all round.
  static Future<GoldenStaged> sunContactHardening(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.setLocalForward(Vector3(-0.6, -1.0, -0.35).normalized());
    final stone = RenderMaterial(
      baseColor: LinearColor.fromSrgb(0.75, 0.73, 0.7, 1.0),
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(12.0, 0.2, 12.0),
          Vector3(0.0, -0.1, 0.0),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.82, 0.82, 0.82, 1.0),
            roughness: 0.9,
          ),
        ),
        _slab(device, Vector3(0.25, 3.2, 0.25), Vector3(-1.2, 1.5, 0.0), stone)
          ..setRotationYawPitchRoll(0.0, 0.0, -0.35),
        _slab(device, Vector3(1.2, 0.1, 1.2), Vector3(1.2, 2.0, -0.4), stone),
        _slab(device, Vector3(0.2, 2.0, 0.2), Vector3(1.2, 1.0, -0.4), stone),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(1.0, 4.5, 6.5), Vector3(0.0, 0.5, 0.0)),
    );
  }

  /// `sun-contact-hardening`' settings: one shadow cascade over 20 metres,
  /// filtered with PCSS for a sun 0.04 radians wide.
  static RenderSettings sunContactHardeningSettings(RenderSettings settings) =>
      settings.copyWith(
        shadows: settings.shadows.copyWith(
          cascades: 1,
          viewDistance: 20.0,
          filter: ShadowFilter.pcss,
          directionalLightRadius: 0.04,
        ),
      );

  // ------------------------------------------------------------------ M1–M3

  /// Two spheres, [bare] on the left and [layered] on the right, lit by a
  /// light from the camera's upper right — `material_layers_test.dart`'s
  /// sphere, beside the one it is measured against.
  static Future<GoldenStaged> _layerPair(
    GoldenStage stage,
    List<RenderMaterial> materials,
  ) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.15 * LightNode.legacyUnit;
    final device = stage.device;
    final spacing = 1.2;
    return GoldenStaged(
      nodes: <SceneNode>[
        for (var i = 0; i < materials.length; i++)
          _sphere(
            device,
            Vector3((i - (materials.length - 1) / 2) * spacing, 0.0, 0.0),
            materials[i],
          ),
        _directional(Vector3(-0.35, -0.45, -1.0)),
      ],
      everyFrame: (_, _) => _look(
        stage.camera,
        Vector3(0.0, 0.2, 1.6 + materials.length * 0.9),
        Vector3.zero(),
      ),
    );
  }

  static RenderMaterial _paint({
    MaterialExtensions? layers,
    double roughness = 0.6,
  }) => RenderMaterial(
    lighting: LightingModel.pbrLayered,
    baseColor: LinearColor.fromSrgb(0.8, 0.05, 0.05, 1.0),
    roughness: roughness,
    extensions: layers,
  );

  /// `clearcoat-car-paint`: red paint, bare and under a sharp coat.
  static Future<GoldenStaged> clearcoat(GoldenStage stage) =>
      _layerPair(stage, <RenderMaterial>[
        _paint(),
        _paint(
          layers: MaterialExtensions(clearcoat: 1.0, clearcoatRoughness: 0.15),
        ),
      ]);

  /// `sheen-fabric`: the red cloth, bare and with a blue sheen at its rim.
  static Future<GoldenStaged> sheen(GoldenStage stage) =>
      _layerPair(stage, <RenderMaterial>[
        _paint(),
        _paint(
          layers: MaterialExtensions(
            sheenColor: LinearColor(0.2, 0.4, 1.0),
            sheenRoughness: 0.5,
          ),
        ),
      ]);

  /// `anisotropy-disc`: the brushed lobe isotropic, then stretched along the
  /// tangent, then turned a quarter across it.
  static Future<GoldenStaged> anisotropy(GoldenStage stage) =>
      _layerPair(stage, <RenderMaterial>[
        _paint(roughness: 0.3),
        _paint(
          roughness: 0.3,
          layers: MaterialExtensions(anisotropyStrength: 0.9),
        ),
        _paint(
          roughness: 0.3,
          layers: MaterialExtensions(
            anisotropyStrength: 0.9,
            anisotropyRotation: math.pi / 2,
          ),
        ),
      ]);

  /// `transmission-glass`: three panes of the layered model in front of a
  /// wall that is red on the left and blue on the right — clear, frosted,
  /// and thick with an index that bends what is behind it — reading the
  /// copy of the scene drawn before them. `transmission_glass_test.dart`'s
  /// wall and pane, three times.
  static Future<GoldenStaged> transmissionGlass(GoldenStage stage) async {
    stage.sun.setLocalForward(Vector3(-0.3, -0.6, -1.0).normalized());
    stage.scene.ambientIntensity = 0.2 * LightNode.legacyUnit;
    final device = stage.device;
    final pane = DeviceMesh.upload(
      device,
      const PlaneShape(width: 1.2, depth: 1.6).build(),
    );
    final half = DeviceMesh.upload(
      device,
      const PlaneShape(width: 4.0, depth: 9.0).build(),
    );
    MeshNode wall(double x, Vector4 color) => MeshNode(half, _unlit(color))
      ..setPosition(x, 0.0, -4.0)
      ..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0);
    MeshNode glass(double x, MaterialExtensions layers, double roughness) =>
        MeshNode(
            pane,
            RenderMaterial(
              lighting: LightingModel.pbrLayered,
              baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
              roughness: roughness,
              extensions: layers,
              doubleSided: true,
            ),
          )
          ..setPosition(x, 0.0, -2.0)
          ..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0);
    // Stripes on the wall, so a blur and a bend have edges to act on.
    final stripes = <SceneNode>[
      for (var i = 0; i < 7; i++)
        MeshNode(
            DeviceMesh.upload(
              device,
              const PlaneShape(width: 0.12, depth: 9.0).build(),
            ),
            _unlit(Vector4(0.95, 0.95, 0.9, 1.0)),
          )
          ..setPosition(-3.0 + i, 0.0, -3.98)
          ..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0),
    ];
    return GoldenStaged(
      nodes: <SceneNode>[
        wall(-2.0, Vector4(0.8, 0.1, 0.1, 1.0)),
        wall(2.0, Vector4(0.1, 0.2, 0.9, 1.0)),
        ...stripes,
        glass(-1.35, MaterialExtensions(transmission: 1.0), 0.0),
        glass(0.0, MaterialExtensions(transmission: 1.0), 0.35),
        glass(
          1.35,
          MaterialExtensions(transmission: 1.0, thickness: 1.0, ior: 1.8),
          0.0,
        ),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.0, 2.5), Vector3(0.0, 0.0, -2.0)),
    );
  }

  // ------------------------------------------------------------------ C1, N5

  /// `splat-gltf`: `splat_gltf_test.dart`'s file — nine splats on a grid,
  /// red, green and blue by column, the middle one long and turned — placed
  /// by its node, in front of a dark wall that gives the frame bounds.
  static Future<GoldenStaged> splatGltf(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.0;
    final bytes = await rootBundle.load('assets/models/splat_grid.glb');
    final asset = await GltfLoader().load(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    final splat = asset.splats.single;
    final placement = asset.nodes[splat.node];
    final node = SceneNode(name: 'splats')
      ..setPosition(
        placement.translation.x,
        placement.translation.y,
        placement.translation.z,
      )
      ..setScale(placement.scale.x, placement.scale.y, placement.scale.z);
    stage.renderer.renderSteps.addContributor(
      SplatContributor(splat.cloud, node: node),
    );
    return GoldenStaged(
      nodes: <SceneNode>[node, _backdrop(stage.device, z: -3.0)],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.5, 0.0, 4.0), Vector3(0.5, 0.0, 0.0)),
    );
  }

  /// A wide unlit wall, nearly black: something with bounds for the demo to
  /// measure, behind content that has none.
  static MeshNode _backdrop(GraphicsDevice device, {required double z}) =>
      _slab(
        device,
        Vector3(40.0, 40.0, 0.1),
        Vector3(0.0, 0.0, z),
        _unlit(Vector4(0.04, 0.04, 0.05, 1.0)),
        name: 'backdrop',
      );

  /// `splat-stochastic`: three half-transparent splats, listed far to near,
  /// kept or dropped per pixel by a hash of the frame and averaged by the
  /// temporal resolve — `splat_stochastic_test.dart`'s layers.
  static Future<GoldenStaged> splatStochastic(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.0;
    final splats = <(Vector3, Vector4)>[
      (Vector3(0.3, 0.2, -1.0), Vector4(0.0, 0.0, 1.0, 0.9)),
      (Vector3(0.0, 0.0, 1.0), Vector4(1.0, 0.0, 0.0, 0.5)),
      (Vector3(-0.3, -0.1, 0.0), Vector4(0.0, 1.0, 0.0, 0.5)),
    ];
    const sigma = 0.6;
    final n = splats.length;
    final centers = Float32List(n * 3);
    final colors = Float32List(n * 4);
    final scales = Float32List(n * 3);
    final rotations = Float32List(n * 4);
    for (var i = 0; i < n; i++) {
      final (where, color) = splats[i];
      centers.setAll(i * 3, <double>[where.x, where.y, where.z]);
      colors.setAll(i * 4, <double>[color.x, color.y, color.z, color.w]);
      scales.setAll(i * 3, <double>[sigma, sigma, sigma]);
      rotations[i * 4 + 3] = 1.0;
    }
    stage.renderer.renderSteps.addContributor(
      SplatContributor(
        SplatCloud(
          centers: centers,
          colors: colors,
          scales: scales,
          rotations: rotations,
        ),
      ),
    );
    return GoldenStaged(
      nodes: <SceneNode>[_backdrop(stage.device, z: -8.0)],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.0, 5.0), Vector3.zero()),
    );
  }

  /// `splat-stochastic`' settings: temporal anti-aliasing on, to resolve the
  /// stochastic splats, and bloom off.
  static RenderSettings splatStochasticSettings(RenderSettings settings) =>
      _temporal(
        settings,
      ).copyWith(bloom: settings.bloom.copyWith(enabled: false));

  // ------------------------------------------------------------------ C4

  /// `impostor-forest`: five trees baked into an octahedral atlas on the
  /// software rasteriser and drawn as cards, each turned so the atlas is
  /// read from a different side, at the distance their chain switches to
  /// the card — `impostor_bake_test.dart`'s tree and forest.
  ///
  /// Baked here rather than read from a file, because the bake is the
  /// software device's and so the same bytes on every backend: the
  /// difference between two backends' pictures is then only the drawing.
  static Future<GoldenStaged> impostorForest(GoldenStage stage) async {
    stage.sun.setLocalForward(Vector3(-0.4, -1.0, -0.5).normalized());
    stage.scene.ambientIntensity = 0.2 * LightNode.legacyUnit;
    final baked = await bakeImpostors(_tree(), cell: 32);
    final lod = baked.nodes.single.lods.single;
    final impostor = lod.impostor!;
    TextureHandle upload(EncodedImage image) {
      final decoded = decodePng(image.bytes);
      return stage.device.createTextureFromPixels(
        width: decoded.width,
        height: decoded.height,
        format: TextureFormat.r8g8b8a8UNormInt,
        pixels: ByteData.sublistView(decoded.rgba),
      );
    }

    final albedo = upload(baked.images[impostor.albedoImage]);
    final normalDepth = upload(baked.images[impostor.normalDepthImage]);
    final distance =
        impostor.radius /
        (math.tan(20 * math.pi / 180) * lod.maxScreenFraction);
    const forest = <(double, double, double)>[
      (-7.0, 0.0, 0.3),
      (-3.5, 2.0, 1.4),
      (0.0, -1.0, 2.6),
      (3.5, 1.5, 4.0),
      (7.0, -0.5, 5.3),
    ];
    return GoldenStaged(
      nodes: <SceneNode>[
        for (final (x, z, yaw) in forest)
          ImpostorNode(
            stage.device,
            albedo: albedo,
            normalDepth: normalDepth,
            center: impostor.center,
            radius: impostor.radius,
          )..setLocalMatrix(Matrix4.translationValues(x, 0, z)..rotateY(yaw)),
      ],
      everyFrame: (_, _) => _look(
        stage.camera,
        Vector3(0.0, 4.0, distance),
        Vector3(0.0, 1.6, 0.0),
        fieldOfView: 40 * math.pi / 180,
        near: 0.5,
        far: distance * 4,
      ),
    );
  }

  /// A trunk, a cone of a crown and a red ball hung off one side, which is
  /// what makes the tree look different from each side.
  static PlainModelDocument _tree() {
    final trunk = const CylinderShape(
      radiusTop: 0.12,
      radiusBottom: 0.18,
      height: 1.2,
      segments: 12,
    ).build(layout: VertexLayout.standard);
    final crown = const CylinderShape(
      radiusTop: 0.0,
      radiusBottom: 0.9,
      height: 2.2,
      segments: 16,
    ).build(layout: VertexLayout.standard);
    return PlainModelDocument(
      surfaces: <ModelSurface>[
        ModelSurface(
          mesh: trunk.transformed(Matrix4.translationValues(0, 0.6, 0)),
          materialIndex: 0,
          name: 'trunk',
        ),
        ModelSurface(
          mesh: crown.transformed(Matrix4.translationValues(0, 2.2, 0)),
          materialIndex: 1,
          name: 'crown',
        ),
        ModelSurface(
          mesh: const SphereShape(radius: 0.4, segments: 12, rings: 8)
              .build(layout: VertexLayout.standard)
              .transformed(Matrix4.translationValues(0.95, 1.5, 0)),
          materialIndex: 2,
          name: 'fruit',
        ),
      ],
      materials: <SurfaceMaterial>[
        SurfaceMaterial(
          name: 'bark',
          baseColor: LinearColor.fromSrgb(0.45, 0.3, 0.18, 1),
        ),
        SurfaceMaterial(
          name: 'leaves',
          baseColor: LinearColor.fromSrgb(0.25, 0.6, 0.2, 1),
        ),
        SurfaceMaterial(
          name: 'fruit',
          baseColor: LinearColor.fromSrgb(0.85, 0.15, 0.1, 1),
        ),
      ],
      nodes: <ModelNode>[
        ModelNode(name: 'tree', surfaces: <int>[0, 1, 2]),
      ],
    );
  }

  // ------------------------------------------------------------------ R4

  /// `taa-embers`: three embers crossing a dark wall, each a little more
  /// than its own width a frame, twelve steps and round again, under the
  /// resolve with the reactive mask at full — `reactive_mask_test.dart`'s
  /// ember, three rows of it.
  static Future<GoldenStaged> taaEmbers(GoldenStage stage) async {
    stage.sun.isVisible = false;
    final particles = ParticleSystem(capacity: 8, seed: 1);
    final ember = ParticleEffect(
      count: 1,
      emitter: const SphereEmitter(speed: Range.exact(0.0)),
      lifetime: const Range.exact(10.0),
      size: const Range.exact(0.3),
      color: LinearColor(1.0, 0.6, 0.2, 1.0),
    );
    stage.renderer.renderSteps.addContributor(ParticleContributor(particles));
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          stage.device,
          Vector3(20.0, 20.0, 1.0),
          Vector3(0.0, 0.0, -6.5),
          _unlit(Vector4(0.2, 0.2, 0.2, 1.0)),
        ),
      ],
      everyFrame: (frame, _) {
        _look(stage.camera, Vector3.zero(), Vector3(0.0, 0.0, -1.0));
        particles.clear();
        for (final (row, offset) in <(double, int)>[
          (0.8, 0),
          (0.0, 4),
          (-0.8, 8),
        ]) {
          particles.burst(
            ember,
            Vector3(-2.2 + 0.4 * ((frame + offset) % 12), row, -5.0),
          );
        }
      },
    );
  }

  /// `taa-embers`' settings: temporal anti-aliasing with a reactive mask at
  /// full strength, and bloom off.
  static RenderSettings taaEmbersSettings(RenderSettings settings) => _temporal(
    settings,
    temporal: const TemporalSettings(enabled: true, reactive: 1.0),
  ).copyWith(bloom: settings.bloom.copyWith(enabled: false));

  // ------------------------------------------------------------------ R5

  /// `easu-half`: `shadow-teapot` drawn at half its size and brought back up
  /// by the edge-adaptive filter and its sharpen.
  static RenderSettings easuHalf(RenderSettings settings) => settings.copyWith(
    renderScale: 0.5,
    spatialUpscale: const SpatialUpscaleSettings(enabled: true),
  );

  // ------------------------------------------------------------------ P1

  /// `smaa-teapot`: `shadow-teapot`'s silhouette and shadow edge smoothed by
  /// SMAA 1x on the finished picture.
  static RenderSettings smaaTeapot(RenderSettings settings) =>
      settings.copyWith(
        antiAlias: settings.antiAlias.copyWith(
          enabled: true,
          method: EdgeSmoothing.smaa,
        ),
      );

  // ------------------------------------------------------------------ P2

  /// `lens-flare`: one small, very bright panel up and to the left on black,
  /// and the ghosts and ring its reflections throw across the middle of the
  /// frame. The glow is kept tight so the ghosts read as discs.
  static Future<GoldenStaged> lensFlare(GoldenStage stage) async {
    final device = stage.device;
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(0.25, 0.25, 0.05),
          Vector3(-1.1, 0.7, -3.0),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
            emissive: LinearColor(30.0, 26.0, 20.0),
          ),
        )..shadowCasting = ShadowCastingMode.off,
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -3.0)),
    );
  }

  /// `lens-flare`' settings: a three-level bloom at 0.05 intensity with a lens
  /// flare at 3.
  static RenderSettings lensFlareSettings(RenderSettings settings) =>
      settings.copyWith(
        bloom: settings.bloom.copyWith(
          enabled: true,
          intensity: 0.05,
          levels: 3,
          scatter: 0.5,
          lensFlare: const LensFlareSettings(enabled: true, intensity: 3.0),
        ),
      );

  /// `lens-distortion`: `shadow-teapot` through a barrel lens, the floor's
  /// straight edges bowed and the corners held where they were.
  static RenderSettings lensDistortion(RenderSettings settings) =>
      settings.copyWith(look: settings.look.copyWith(distortion: 0.3));

  // ------------------------------------------------------------------ P7

  /// `alpha-to-coverage`: six leaf cards lying at different turns, each a
  /// disc of green whose alpha falls from one at its middle to nought at its
  /// rim, masked at a half with `RenderMaterial.alphaToCoverage`. Where the device
  /// can — WebGL2 and WebGPU, in their multisampled scene pass — the disc's
  /// edge is the resolve's smooth one; Impeller and the software rasteriser
  /// draw the same disc cut hard at the cutoff, so this scene's references
  /// differ between the two pairs at the edges and nowhere else.
  static Future<GoldenStaged> alphaToCoverage(GoldenStage stage) async {
    final device = stage.device;
    const size = 64;
    final pixels = Uint8List(size * size * 4);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final dx = (x + 0.5) / size - 0.5;
        final dy = (y + 0.5) / size - 0.5;
        final r = math.sqrt(dx * dx + dy * dy);
        final i = (y * size + x) * 4;
        pixels
          ..[i] = 60
          ..[i + 1] = 170
          ..[i + 2] = 70
          ..[i + 3] = ((1.0 - r / 0.5).clamp(0.0, 1.0) * 255).round();
      }
    }
    final leaf = device.createTextureFromPixels(
      width: size,
      height: size,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(pixels),
    );
    final card = DeviceMesh.upload(
      device,
      const PlaneShape(width: 1.6, depth: 1.6).build(),
    );
    final material = RenderMaterial(
      lighting: LightingModel.unlit,
      albedo: leaf,
      alphaMode: MaterialAlphaMode.mask,
      alphaCutoff: 0.5,
      alphaToCoverage: true,
      doubleSided: true,
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        for (var i = 0; i < 6; i++)
          MeshNode(card, material)
            ..setPosition((i % 3 - 1) * 1.7, (i ~/ 3 - 0.5) * 1.6, 0.0)
            ..setRotationYawPitchRoll(i * 0.4, math.pi / 2 - 0.3 * i, i * 0.5),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.0, 6.0), Vector3.zero()),
    );
  }

  /// `orthographic-metal`: three metal spheres, rough to smooth, on a floor
  /// that ends under a sky, in light fog, through an orthographic camera
  /// looking down at them from the corner — the three things that read the
  /// eye's position as a point the light travels to. Their highlights sit
  /// in the same place on each sphere rather than sliding towards where the
  /// eye's point projects, the fog lies flat rather than in rings round it,
  /// and the sky is a gradient seen through a sixty-degree lens rather than
  /// one colour.
  static Future<GoldenStaged> orthographicMetal(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.setLocalForward(Vector3(-1.0, -2.0, -1.5).normalized());
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(6.0, 0.2, 6.0),
          Vector3(0.0, -0.1, 0.0),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.6, 0.6, 0.58, 1.0),
            roughness: 0.9,
          ),
        ),
        for (final (i, roughness) in <double>[0.6, 0.35, 0.15].indexed)
          _sphere(
            device,
            Vector3(-1.5 + i * 1.5, 0.5, 0.0),
            RenderMaterial(
              baseColor: LinearColor.fromSrgb(0.9, 0.75, 0.5, 1.0),
              metallic: 1.0,
              roughness: roughness,
            ),
          ),
      ],
      everyFrame: (_, _) => stage.camera
        ..projection = const OrthographicProjection(height: 5.0, far: 100.0)
        ..setPosition(7.0, 6.0, 9.0)
        ..lookAt(Vector3(0.0, 0.3, 0.0)),
    );
  }

  /// `orthographic-metal`' settings: the default sky and a light blue-grey fog
  /// of density 0.03.
  static RenderSettings orthographicMetalSettings(RenderSettings settings) =>
      settings.copyWith(
        sky: const SkySettings(enabled: true),
        fog: FogSettings(color: LinearColor(0.7, 0.75, 0.8), density: 0.03),
      );

  /// `orthographic-shadows`: a level far longer than the view — a floor a
  /// hundred and sixty metres long with posts down all of it — seen from
  /// above through an orthographic camera zoomed in on its middle, under
  /// three shadow cascades. Through this lens the near cascades are slabs of
  /// what the frame shows; when they were spheres sized by distance from the
  /// eye they covered the air before it, every shadow fell to the cascade
  /// fitted to the whole level, and the posts' shadows went to mush.
  static Future<GoldenStaged> orthographicShadows(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.setLocalForward(Vector3(-0.6, -1.6, 0.5).normalized());
    final floor = RenderMaterial(
      baseColor: LinearColor.fromSrgb(0.42, 0.42, 0.4, 1.0),
      roughness: 0.9,
    );
    final post = RenderMaterial(
      baseColor: LinearColor.fromSrgb(0.8, 0.45, 0.3, 1.0),
      roughness: 0.6,
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(12.0, 0.2, 160.0),
          Vector3(0.0, -0.1, 0.0),
          floor,
        ),
        for (var i = 0; i < 32; i++)
          _slab(
            device,
            Vector3(0.6, 2.4, 0.6),
            Vector3(i.isEven ? -2.0 : 2.0, 1.2, -77.5 + i * 5.0),
            post,
          ),
      ],
      everyFrame: (_, _) => stage.camera
        ..projection = const OrthographicProjection(height: 17.0, far: 400.0)
        ..setPosition(9.0, 14.0, -26.0)
        ..lookAt(Vector3(0.0, 0.0, 1.0)),
    );
  }

  /// `orthographic-shadows`' settings: three shadow cascades.
  static RenderSettings orthographicShadowsSettings(RenderSettings settings) =>
      settings.copyWith(shadows: settings.shadows.copyWith(cascades: 3));

  /// `orthographic-particles`: three rows across a dark wall in fog, seen
  /// through an orthographic camera — billboards above, splats in the
  /// middle, mesh particles below, five of each at the same depth. Through
  /// this lens the eye is only where the camera was put along its axis, so
  /// every column must fog alike; measured from the eye's position, as the
  /// three stages did, the outer columns came out darker than the middle
  /// one, and the shards' faces dimmer.
  static Future<GoldenStaged> orthographicParticles(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    ParticleEffect still(double size, LinearColor color) => ParticleEffect(
      count: 1,
      emitter: const SphereEmitter(speed: Range.exact(0.0)),
      lifetime: const Range.exact(10.0),
      size: Range.exact(size),
      color: color,
    );
    final billboards = ParticleSystem(capacity: 8, seed: 1);
    final shards = ParticleSystem(capacity: 8, seed: 1);
    for (var i = 0; i < 5; i++) {
      final x = -3.0 + i * 1.5;
      billboards.burst(
        still(0.9, LinearColor(1.0, 0.6, 0.2, 1.0)),
        Vector3(x, 1.4, -5.0),
      );
      shards.burst(
        still(0.35, LinearColor(0.3, 0.8, 1.0, 1.0)),
        Vector3(x, -1.4, -5.0),
      );
    }
    final splats = SplatCloud(
      centers: Float32List.fromList(<double>[
        for (var i = 0; i < 5; i++) ...<double>[-3.0 + i * 1.5, 0.0, -5.0],
      ]),
      colors: Float32List.fromList(<double>[
        for (var i = 0; i < 5; i++) ...<double>[0.9, 0.3, 0.6, 1.0],
      ]),
      scales: Float32List.fromList(<double>[
        for (var i = 0; i < 5; i++) ...<double>[0.25, 0.25, 0.25],
      ]),
      rotations: Float32List.fromList(<double>[
        for (var i = 0; i < 5; i++) ...<double>[0.0, 0.0, 0.0, 1.0],
      ]),
    );
    stage.renderer
      ..renderSteps.addContributor(ParticleContributor(billboards))
      ..renderSteps.addContributor(SplatContributor(splats))
      ..renderSteps.addContributor(
        MeshParticleContributor(
          shards,
          mesh: DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3.all(1.0)).build(),
          ),
        ),
      );
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(20.0, 20.0, 1.0),
          Vector3(0.0, 0.0, -9.5),
          _unlit(Vector4(0.15, 0.15, 0.15, 1.0)),
        ),
      ],
      everyFrame: (_, _) => stage.camera
        ..projection = const OrthographicProjection(height: 5.0, far: 100.0)
        ..setPosition(0.0, 0.0, 0.0)
        ..lookAt(Vector3(0.0, 0.0, -1.0)),
    );
  }

  /// `orthographic-particles`' settings: a dense blue-grey fog, density 0.12.
  static RenderSettings orthographicParticlesSettings(
    RenderSettings settings,
  ) => settings.copyWith(
    fog: FogSettings(color: LinearColor(0.35, 0.4, 0.5), density: 0.12),
  );

  /// `material-instance-data`: five spheres, one instanced batch drawn with
  /// `shaders/instance_tint.f3dmat`, each copy given its own four numbers —
  /// a colour round the hue circle and a rim growing left to right. One draw;
  /// what differs between the copies is only what the game handed each.
  static Future<GoldenStaged> materialInstanceData(GoldenStage stage) async {
    final device = stage.device;
    final batch = InstancedMeshNode(
      DeviceMesh.upload(
        device,
        SphereShape(radius: 0.5, segments: 48, rings: 24).build(),
      ),
      RenderMaterial(lighting: GoldenExtras.instanceTint),
      capacity: 5,
      name: 'copies',
    );
    const colors = <(double, double, double)>[
      (0.95, 0.3, 0.25),
      (0.95, 0.75, 0.2),
      (0.35, 0.85, 0.35),
      (0.25, 0.6, 0.95),
      (0.7, 0.35, 0.9),
    ];
    for (final (i, (r, g, b)) in colors.indexed) {
      batch.addInstance(
        Matrix4.translationValues(-2.4 + i * 1.2, 0.0, 0.0),
        data: Vector4(r, g, b, i / 4.0),
      );
    }
    return GoldenStaged(
      nodes: <SceneNode>[batch],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.8, 6.8), Vector3.zero()),
    );
  }

  // ----------------------------------------------------------------- P10

  /// `widget-scene`: `planar-mirror`'s room written as widgets and mounted
  /// into the runner's own scene through `SceneWidgets.mount` — a floor and
  /// two boxes under shared `Material3D`s, a mirror whose surface is the
  /// `Mesh3D` below its `Mirror3D`, a ball with a material of its own, an
  /// orange `Decal3D` on the floor and a `Particles3D` plume over the post,
  /// advanced a sixtieth of a second a frame from a fixed seed. Every widget
  /// `P10` adds draws in it, through the graph the imperative scenes use.
  static Future<GoldenStaged> widgetScene(GoldenStage stage) async {
    stage.sun.setLocalForward(Vector3(-0.6, -1.0, -0.4).normalized());
    stage.scene.ambientIntensity = 0.2 * LightNode.legacyUnit;
    final mount = SceneWidgets.mount(
      scene: stage.scene,
      renderer: stage.renderer,
      device: stage.device,
      children: <Widget>[
        Material3D(
          lighting: LightingModel.lambert,
          baseColor: LinearColor.fromSrgb(0.45, 0.45, 0.45, 1.0),
          children: <Widget>[
            Mesh3D(
              shape: CuboidShape(size: Vector3(14.0, 0.2, 14.0)),
              position: Vector3(0.0, -0.1, 0.0),
              name: 'floor',
            ),
          ],
        ),
        Mirror3D(
          position: Vector3(0.0, 0.005, 0.3),
          tint: LinearColor(0.85, 0.9, 1.0),
          children: <Widget>[
            Material3D(
              lighting: LightingModel.unlit,
              baseColor: LinearColor.fromSrgb(0.02, 0.02, 0.03, 1.0),
              children: <Widget>[
                Mesh3D(
                  shape: const PlaneShape(width: 3.2, depth: 2.4),
                  name: 'mirror',
                ),
              ],
            ),
          ],
        ),
        // Two boxes, one material: the batch the widget shares.
        Material3D(
          baseColor: LinearColor.fromSrgb(0.8, 0.15, 0.1, 1.0),
          children: <Widget>[
            Mesh3D(
              shape: CuboidShape(size: Vector3(0.8, 0.8, 0.8)),
              position: Vector3(-0.7, 0.4, -0.3),
            ),
            Mesh3D(
              shape: CuboidShape(size: Vector3(0.25, 1.6, 0.25)),
              position: Vector3(0.2, 0.8, -1.2),
            ),
          ],
        ),
        Mesh3D(
          shape: SphereShape(radius: 0.45, segments: 48, rings: 24),
          material: RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.15, 0.3, 0.85, 1.0),
          ),
          position: Vector3(0.6, 0.45, 0.2),
        ),
        // Stamped down its y axis, so with no rotation it lies on the floor.
        Decal3D(
          position: Vector3(1.6, 0.0, 1.2),
          scale: Vector3(0.9, 0.6, 0.9),
          color: LinearColor.fromSrgb(1.0, 0.5, 0.1, 1.0),
        ),
        Particles3D(
          position: Vector3(0.2, 1.7, -1.2),
          effect: ParticleEffect(
            count: 1,
            emitter: const SphereEmitter(speed: Range(0.3, 0.6)),
            lifetime: const Range.exact(1.2),
            size: const Range.exact(0.18),
            color: LinearColor(1.0, 0.7, 0.3, 1.0),
          ),
          perSecond: 40.0,
          seed: 7,
        ),
      ],
    );
    return GoldenStaged(
      nodes: const <SceneNode>[],
      everyFrame: (_, _) {
        mount.advance(1.0 / 60.0);
        _look(stage.camera, Vector3(0.4, 2.2, 4.6), Vector3(0.0, 0.4, -0.2));
      },
    );
  }

  /// `widget-scene`' settings: planar reflections and decals on.
  static RenderSettings widgetSceneSettings(RenderSettings settings) =>
      settings.copyWith(
        planarReflections: const PlanarReflectionSettings(enabled: true),
        decals: const DecalSettings(enabled: true),
      );

  // ------------------------------------------------------------------ P6

  /// `debug-view-split`: the lit teapot left of the middle and its shading
  /// normal right of it, in one draw — the wipe `DebugViewSettings.split`
  /// makes, and the composite leaving the right half out of the tone curve.
  static RenderSettings debugViewSplit(RenderSettings settings) =>
      settings.copyWith(
        debugView: const DebugViewSettings(view: DebugView.normal, split: 0.5),
      );

  // ------------------------------------------------------------------ R6

  /// `motion-blur-spin`: a wheel of three spokes round a hub, turning at a
  /// steady rate, blurred along what each pixel travelled between frames:
  /// the rim streaks and the hub stays sharp — `motion_blur_test.dart`'s
  /// spoke, made a wheel.
  static Future<GoldenStaged> motionBlurSpin(GoldenStage stage) async {
    stage.sun.setLocalForward(Vector3(-2.0, -3.0, -4.0).normalized());
    final device = stage.device;
    final spoke = DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(3.0, 0.3, 0.3)).build(),
    );
    final wheel = SceneNode(name: 'wheel')..setPosition(0.0, 0.0, -5.0);
    for (var i = 0; i < 3; i++) {
      wheel.add(
        MeshNode(
          spoke,
          RenderMaterial(
            baseColor: <LinearColor>[
              LinearColor.fromSrgb(0.9, 0.8, 0.2, 1.0),
              LinearColor.fromSrgb(0.2, 0.7, 0.9, 1.0),
              LinearColor.fromSrgb(0.9, 0.3, 0.3, 1.0),
            ][i],
          ),
        )..setRotationYawPitchRoll(0.0, 0.0, i * math.pi / 3),
      );
    }
    wheel.add(
      MeshNode(
        DeviceMesh.upload(
          device,
          const CylinderShape(
            radiusTop: 0.35,
            radiusBottom: 0.35,
            height: 0.5,
          ).build(),
        ),
        RenderMaterial(baseColor: LinearColor.fromSrgb(0.5, 0.5, 0.5, 1.0)),
      )..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0),
    );
    return GoldenStaged(
      nodes: <SceneNode>[wheel],
      everyFrame: (frame, _) {
        _look(stage.camera, Vector3.zero(), Vector3(0.0, 0.0, -1.0));
        // Fast enough that the rim moves tens of pixels between frames: at
        // a slower turn the streak is a pixel or two and the reference would
        // not show the effect it exists for.
        wheel.setRotationYawPitchRoll(0.0, 0.0, frame * 0.35);
      },
    );
  }

  /// `motion-blur-spin`' settings: the surface buffer on, which motion blur
  /// reads, and a full-frame shutter.
  static RenderSettings motionBlurSpinSettings(RenderSettings settings) =>
      settings.copyWith(
        surfaceBuffer: true,
        motionBlur: const MotionBlurSettings(
          enabled: true,
          shutterFraction: 1.0,
        ),
      );

  // ------------------------------------------------------------------ R7

  /// `window-interior`: a room lit through one window by the sun, seen from
  /// inside against the bright sky beyond it — the frame a global exposure
  /// has to choose between, and local exposure need not.
  static Future<GoldenStaged> windowInterior(GoldenStage stage) async {
    stage.sun
      ..intensity = 6.0 * LightNode.legacyUnit
      ..setLocalForward(Vector3(0.25, -0.55, 1.0).normalized());
    stage.scene.ambientIntensity = 0.03 * LightNode.legacyUnit;
    final device = stage.device;
    final plaster = RenderMaterial(
      baseColor: LinearColor.fromSrgb(0.75, 0.72, 0.68, 1.0),
      roughness: 0.9,
    );
    // The back wall is four pieces round a window a metre and a half wide.
    //
    // **Every slab runs a wall's thickness past the ones it meets**, because
    // two slabs that only touch leave a seam the sun comes through: the
    // first recording had a dotted line of light along every corner of the
    // room, which a shadow map cannot close and which was nothing to do
    // with exposure.
    const width = 6.0;
    const height = 3.0;
    const depth = 6.0;
    const t = 0.2;
    const outer = width / 2 + t;
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(width + 4 * t, t, depth + 4 * t),
          Vector3(0, -t / 2, 0),
          plaster,
        ),
        _slab(
          device,
          Vector3(width + 4 * t, t, depth + 4 * t),
          Vector3(0, height + t / 2, 0),
          plaster,
        ),
        for (final side in <double>[-1.0, 1.0])
          _slab(
            device,
            Vector3(t, height + 2 * t, depth + 2 * t),
            Vector3(side * (width / 2 + t / 2), height / 2, 0),
            plaster,
          ),
        // Back wall: left, right, below and above the opening.
        for (final side in <double>[-1.0, 1.0])
          _slab(
            device,
            Vector3(outer - 0.75, height + 2 * t, t),
            Vector3(side * (outer + 0.75) / 2, height / 2, -depth / 2),
            plaster,
          ),
        _slab(
          device,
          Vector3(1.6, 0.9, t),
          Vector3(0.0, 0.45, -depth / 2),
          plaster,
        ),
        _slab(
          device,
          Vector3(1.6, 0.7, t),
          Vector3(0.0, height - 0.35, -depth / 2),
          plaster,
        ),
        // The sky seen through it.
        _slab(
          device,
          Vector3(8.0, 8.0, 0.1),
          Vector3(0.0, 1.5, -depth / 2 - 2.0),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
            emissive: LinearColor(5.0, 6.0, 8.0),
          ),
        )..shadowCasting = ShadowCastingMode.off,
        // Something in the dark half of the room for the lift to find.
        _slab(
          device,
          Vector3(0.8, 0.8, 0.8),
          Vector3(-1.8, 0.4, -1.2),
          RenderMaterial(baseColor: LinearColor.fromSrgb(0.6, 0.25, 0.15, 1.0)),
        ),
      ],
      everyFrame: (_, _) => _look(
        stage.camera,
        Vector3(0.8, 1.5, 2.6),
        Vector3(-0.2, 1.1, -3.0),
        fieldOfView: 1.1,
      ),
    );
  }

  /// `window-interior`' settings: local exposure at full strength, an exposure
  /// of one and bloom off.
  static RenderSettings windowInteriorSettings(RenderSettings settings) =>
      settings.copyWith(
        exposure: 1.0,
        bloom: settings.bloom.copyWith(enabled: false),
        localExposure: const LocalExposureSettings(
          enabled: true,
          strength: 1.0,
        ),
      );

  // ------------------------------------------------------------------ R8

  /// `glass-stack-oit`: three overlapping panes at three depths and two
  /// crossing through each other, in front of a grey wall, composited
  /// without a sort — `weighted_blended_test.dart`'s stack.
  static Future<GoldenStaged> glassStack(GoldenStage stage) async {
    stage.sun.isVisible = false;
    final device = stage.device;
    final quad = DeviceMesh.upload(
      device,
      const PlaneShape(width: 1.2, depth: 1.2).build(),
    );
    final panes = <({double x, double z, double yaw, Vector4 color})>[
      (x: -0.3, z: -1.0, yaw: 0.0, color: Vector4(0.9, 0.1, 0.1, 0.5)),
      (x: 0.0, z: -1.6, yaw: 0.0, color: Vector4(0.1, 0.9, 0.1, 0.45)),
      (x: 0.3, z: -2.2, yaw: 0.0, color: Vector4(0.1, 0.2, 0.9, 0.6)),
      (x: 0.1, z: -1.3, yaw: 0.6, color: Vector4(0.9, 0.8, 0.1, 0.4)),
      (x: 0.1, z: -1.3, yaw: -0.6, color: Vector4(0.8, 0.1, 0.9, 0.35)),
    ];
    return GoldenStaged(
      nodes: <SceneNode>[
        MeshNode(
            DeviceMesh.upload(
              device,
              const PlaneShape(width: 8, depth: 8).build(),
            ),
            _unlit(Vector4(0.45, 0.45, 0.45, 1.0), doubleSided: true),
          )
          ..setPosition(0.0, 0.0, -3.0)
          ..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0),
        for (final pane in panes)
          MeshNode(
              quad,
              RenderMaterial(
                lighting: LightingModel.unlit,
                baseColor: _fromSrgb(pane.color),
                alphaMode: MaterialAlphaMode.blend,
                doubleSided: true,
              ),
            )
            ..setPosition(pane.x, 0.0, pane.z)
            ..setRotationYawPitchRoll(pane.yaw, math.pi / 2, 0.0),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, 0.0)),
    );
  }

  /// `glass-stack-oit`' settings: weighted blended transparency.
  static RenderSettings glassStackSettings(RenderSettings settings) =>
      settings.copyWith(transparency: TransparencyMode.weightedBlended);

  // ------------------------------------------------------------------ C8

  /// Four texels, one colour each, read without filtering.
  static TextureHandle _quadrants(GraphicsDevice device) =>
      device.createTextureFromPixels(
        width: 2,
        height: 2,
        format: TextureFormat.r8g8b8a8UNormInt,
        pixels: ByteData.sublistView(
          Uint8List.fromList(<int>[
            ...<int>[230, 20, 20, 255],
            ...<int>[20, 230, 20, 255],
            ...<int>[20, 20, 230, 255],
            ...<int>[230, 230, 230, 255],
          ]),
        ),
      );

  /// A normal map whose four texels lean four different ways.
  static TextureHandle _leaningNormals(GraphicsDevice device) =>
      device.createTextureFromPixels(
        width: 2,
        height: 2,
        format: TextureFormat.r8g8b8a8UNormInt,
        pixels: ByteData.sublistView(
          Uint8List.fromList(<int>[
            ...<int>[220, 128, 190, 255],
            ...<int>[128, 220, 190, 255],
            ...<int>[40, 128, 190, 255],
            ...<int>[128, 40, 190, 255],
          ]),
        ),
      );

  /// `texture-transform-per-map`: four plates from above, left to right —
  /// the quadrant texture as it is; turned, scaled and moved by its own
  /// transform; its colour and its glow moved two different ways; and a
  /// leaning normal map turned by its transform, lit from one side —
  /// `texture_transform_test.dart`'s plane and maps.
  static Future<GoldenStaged> textureTransforms(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.25 * LightNode.legacyUnit;
    final device = stage.device;
    final plane = DeviceMesh.upload(
      device,
      const PlaneShape(width: 2.0, depth: 2.0).build(),
    );
    final turned = TextureTransform(
      offset: Vector2(0.75, 0.25),
      scale: Vector2(0.5, -0.75),
      rotation: math.pi / 2,
    );
    MeshNode plate(double x, RenderMaterial material) =>
        MeshNode(plane, material)..setPosition(x, 0.0, 0.0);
    return GoldenStaged(
      nodes: <SceneNode>[
        plate(
          -3.3,
          RenderMaterial(
            lighting: LightingModel.pbrLayered,
            albedo: _quadrants(device),
            albedoSampler: SamplerDescriptor.nearestClamp,
          ),
        ),
        plate(
          -1.1,
          RenderMaterial(
            lighting: LightingModel.pbrLayered,
            albedo: _quadrants(device),
            albedoSampler: SamplerDescriptor.nearestClamp,
            textureTransforms: <MaterialMap, TextureTransform>{
              MaterialMap.baseColor: turned,
            },
          ),
        ),
        plate(
          1.1,
          RenderMaterial(
            lighting: LightingModel.pbrLayered,
            baseColor: LinearColor.fromSrgb(0.3, 0.3, 0.3, 1.0),
            albedo: _quadrants(device),
            albedoSampler: SamplerDescriptor.nearestClamp,
            emissiveTexture: _quadrants(device),
            emissiveSampler: SamplerDescriptor.nearestClamp,
            emissive: LinearColor(0.5, 0.5, 0.5),
            textureTransforms: <MaterialMap, TextureTransform>{
              MaterialMap.baseColor: TextureTransform(
                offset: Vector2(0.5, 0.0),
                scale: Vector2(0.5, 1.0),
              ),
              MaterialMap.emissive: TextureTransform(
                offset: Vector2(0.0, 0.5),
                scale: Vector2(1.0, 0.5),
              ),
            },
          ),
        ),
        plate(
          3.3,
          RenderMaterial(
            lighting: LightingModel.pbrLayered,
            normal: _leaningNormals(device),
            normalSampler: SamplerDescriptor.nearestClamp,
            textureTransforms: <MaterialMap, TextureTransform>{
              MaterialMap.normal: turned,
            },
          ),
        ),
        LightNode(intensity: 3.0 * LightNode.legacyUnit, castsShadow: false)
          ..setRotationYawPitchRoll(0.4, -1.0, 0.0),
      ],
      everyFrame: (_, _) => _look(
        stage.camera,
        Vector3(0.0, 8.0, 0.0),
        Vector3.zero(),
        up: Vector3(0.0, 0.0, -1.0),
      ),
    );
  }

  // ------------------------------------------------------------------ C9

  /// A lumpy sphere of about thirty thousand triangles: what a scan of a
  /// stone looks like to the renderer — `scan_chunks_test.dart`'s scan.
  static MeshData _scan() {
    final sphere = const SphereShape(
      radius: 1.0,
      segments: 160,
      rings: 96,
    ).build();
    final vertices = Float32List.fromList(sphere.vertices);
    final stride = sphere.layout.floatsPerVertex;
    for (var o = 0; o < vertices.length; o += stride) {
      final x = vertices[o], y = vertices[o + 1], z = vertices[o + 2];
      final bump =
          1.0 + 0.05 * math.sin(5 * x) * math.sin(4 * y) * math.sin(6 * z);
      vertices[o] = x * bump;
      vertices[o + 1] = y * bump;
      vertices[o + 2] = z * bump;
    }
    return MeshData(
      layout: sphere.layout,
      vertices: vertices,
      indices: sphere.indices,
    );
  }

  /// `scan-chunks`: the scan split into clusters of 128 to 512 triangles,
  /// culled by the frustum, their cones and the occlusion test behind a
  /// slab across the left of the view. The picture is the unsplit scan's.
  static Future<GoldenStaged> scanChunks(GoldenStage stage) async {
    stage.sun.isVisible = false;
    final device = stage.device;
    final split = clusterMesh(_scan(), maxTriangles: 512, minTriangles: 128);
    return GoldenStaged(
      nodes: <SceneNode>[
        MeshNode(
          DeviceMesh.upload(device, split),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.8, 0.75, 0.7, 1.0),
            roughness: 0.8,
          ),
        )..setRotationYawPitchRoll(0.3, 0.1, 0.0),
        _slab(
          device,
          Vector3(1.6, 3.0, 0.1),
          Vector3(-0.9, 0.0, 1.4),
          RenderMaterial(baseColor: LinearColor.fromSrgb(0.3, 0.35, 0.4, 1.0)),
        )..occluder = true,
        LightNode(intensity: 1.2 * LightNode.legacyUnit, castsShadow: false)
          ..setRotationYawPitchRoll(0.4, -0.7, 0.0),
      ],
      // The test's first eye, drawn back a little: the slab hides the
      // scan's left half and the frame crops its top and bottom, so both
      // the occlusion and the frustum cull have chunks to leave out.
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.2, 3.4), Vector3(0.2, 0.1, 0.0)),
    );
  }

  /// `scan-chunks`' settings: software occlusion culling.
  static RenderSettings scanChunksSettings(RenderSettings settings) =>
      settings.copyWith(occlusion: OcclusionMode.software);

  // ------------------------------------------------------------------ N6

  /// `smoke-six-way`: three puffs of the engine's own baked smoke in a row,
  /// a red light on the left and a blue one on the right: each side of each
  /// puff takes the light on that side — `smoke_six_way_test.dart`'s puffs.
  ///
  /// Baked here, for the reason the impostors are: it is plain Dart and so
  /// the same sheet on every backend.
  static Future<GoldenStaged> smokeSixWay(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene
      ..ambientIntensity = 0.0
      ..defaultLightWhenUnlit = false;
    final device = stage.device;
    final sheet = bakeSixWay(
      density: smokePuff(),
      frames: 1,
      columns: 1,
      cell: 32,
    );
    TextureHandle upload(Uint8List bytes) => device.createTextureFromPixels(
      width: sheet.width,
      height: sheet.height,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(bytes),
    );
    final particles = ParticleSystem(capacity: 8);
    for (final x in <double>[-0.4, 0.0, 0.4]) {
      particles.burst(
        ParticleEffect(
          count: 1,
          emitter: const SphereEmitter(speed: Range.exact(0.0)),
          lifetime: const Range.exact(5.0),
          size: const Range.exact(1.6),
          color: LinearColor(1.0, 1.0, 1.0, 1.0),
        ),
        Vector3(x, 0.0, x * 0.5),
      );
    }
    stage.renderer.renderSteps.addContributor(
      ParticleContributor(
        particles,
        sixWay: SixWayMaterial(
          positive: upload(sheet.positive),
          negative: upload(sheet.negative),
        ),
      ),
    );
    LightNode point(Vector3 at, Vector3 color) =>
        LightNode(
            type: LightType.point,
            intensity: 12.0 * LightNode.legacyUnit,
            color: color.toLinearColor(),
          )
          ..castsShadow = false
          ..setPosition(at.x, at.y, at.z);
    return GoldenStaged(
      nodes: <SceneNode>[
        _backdrop(device, z: -6.0),
        point(Vector3(-3.0, 0.0, 0.0), Vector3(1.0, 0.2, 0.1)),
        point(Vector3(3.0, 0.0, 0.0), Vector3(0.1, 0.2, 1.0)),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.0, 4.0), Vector3.zero()),
    );
  }

  // ------------------------------------------------------------------ P3

  /// `decal-floor`: three decals on a floor beside a box under the sun —
  /// `decal_test.dart`'s floor, with each of its claims in one frame.
  ///
  /// A ring with a hole in it, half in the box's shadow and reaching up the
  /// box's side, which its angle limit keeps it off; an orange square of a
  /// higher order over the ring's corner; and a cyan stripe that glows. The
  /// ring's picture is drawn here, in Dart, so every backend reads the same
  /// texels, and its four quarters are four colours so a mirrored picture
  /// shows.
  static Future<GoldenStaged> decalFloor(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.setLocalForward(Vector3(-0.9, -1.0, -0.3).normalized());
    // Enough sky in the shadow for the ring's colours to show there too.
    stage.scene.ambientIntensity = 0.25 * LightNode.legacyUnit;
    const size = 64;
    final pixels = Uint8List(size * size * 4);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final dx = (x + 0.5) / size - 0.5;
        final dy = (y + 0.5) / size - 0.5;
        final r = math.sqrt(dx * dx + dy * dy);
        final quarter = (dx < 0.0 ? 0 : 1) + (dy < 0.0 ? 0 : 2);
        final color = const <List<int>>[
          <int>[220, 40, 40],
          <int>[40, 180, 60],
          <int>[50, 80, 220],
          <int>[240, 230, 210],
        ][quarter];
        final at = (y * size + x) * 4;
        pixels
          ..[at] = color[0]
          ..[at + 1] = color[1]
          ..[at + 2] = color[2]
          ..[at + 3] = r > 0.18 && r < 0.48 ? 255 : 0;
      }
    }
    final ring = device.createTextureFromPixels(
      width: size,
      height: size,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(pixels),
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(14.0, 0.2, 14.0),
          Vector3(0.0, -0.1, 0.0),
          RenderMaterial(
            name: 'floor',
            lighting: LightingModel.lambert,
            baseColor: LinearColor.fromSrgb(0.45, 0.45, 0.45, 1.0),
          ),
        ),
        _slab(
          device,
          Vector3(1.0, 1.0, 1.0),
          Vector3(-0.2, 0.5, -0.6),
          RenderMaterial(
            name: 'box',
            baseColor: LinearColor.fromSrgb(0.6, 0.6, 0.65, 1.0),
          ),
        ),
        DecalNode(texture: ring, name: 'ring')
          ..setScale(3.0, 1.2, 3.0)
          ..setRotationYawPitchRoll(0.4, 0.0, 0.0)
          ..setPosition(0.3, 0.0, 0.2),
        DecalNode(
            color: LinearColor.fromSrgb(1.0, 0.55, 0.1, 0.85),
            order: 1,
            name: 'tag',
          )
          ..setScale(0.9, 0.6, 0.9)
          ..setPosition(1.4, 0.0, 1.0),
        DecalNode(
            color: LinearColor.fromSrgb(0.2, 0.9, 1.0, 1.0),
            emissive: const LinearColor(1.5, 1.5, 1.5),
            name: 'glow',
          )
          ..setScale(2.4, 0.6, 0.25)
          ..setPosition(-0.6, 0.0, 1.9),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(1.0, 4.0, 5.0), Vector3(0.0, 0.0, 0.2)),
    );
  }

  /// `decal-floor`' settings: decals on.
  static RenderSettings decalFloorSettings(RenderSettings settings) =>
      settings.copyWith(decals: const DecalSettings(enabled: true));
  // ------------------------------------------------------------------ P4

  /// The floor `planar-mirror` and `render-texture` stand on: grey, lit.
  static MeshNode _p4Floor(GraphicsDevice device) => _slab(
    device,
    Vector3(14.0, 0.2, 14.0),
    Vector3(0.0, -0.1, 0.0),
    RenderMaterial(
      name: 'floor',
      lighting: LightingModel.lambert,
      baseColor: LinearColor.fromSrgb(0.45, 0.45, 0.45, 1.0),
    ),
  );

  /// What both P4 scenes look at: a red box, a blue ball and a yellow post,
  /// lit by the sun, so a picture of them has shading and shadows to get
  /// right and no two of its sides look alike.
  static List<SceneNode> _p4Props(GraphicsDevice device) => <SceneNode>[
    _slab(
      device,
      Vector3(0.8, 0.8, 0.8),
      Vector3(-0.7, 0.4, -0.3),
      RenderMaterial(
        name: 'box',
        baseColor: LinearColor.fromSrgb(0.8, 0.15, 0.1, 1.0),
      ),
    ),
    _sphere(
      device,
      Vector3(0.6, 0.45, 0.2),
      RenderMaterial(
        name: 'ball',
        baseColor: LinearColor.fromSrgb(0.15, 0.3, 0.85, 1.0),
      ),
      radius: 0.45,
    ),
    _slab(
      device,
      Vector3(0.25, 1.6, 0.25),
      Vector3(0.2, 0.8, -1.2),
      RenderMaterial(
        name: 'post',
        baseColor: LinearColor.fromSrgb(0.9, 0.75, 0.15, 1.0),
      ),
    ),
  ];

  /// `planar-mirror`: a black mirror set into the floor, the props standing
  /// on and around it — `planar_reflection_test.dart`'s mirror under a sun.
  ///
  /// A slightly blue tint, so the reflection cannot be mistaken for a hole
  /// in the floor showing the world upside down, and the reflection at half
  /// the view's resolution, which is the default and the path a game takes.
  static Future<GoldenStaged> planarMirror(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.setLocalForward(Vector3(-0.6, -1.0, -0.4).normalized());
    stage.scene.ambientIntensity = 0.2 * LightNode.legacyUnit;
    final mirror = MeshNode(
      DeviceMesh.upload(
        device,
        const PlaneShape(width: 3.2, depth: 2.4).build(),
      ),
      RenderMaterial(
        name: 'mirror',
        lighting: LightingModel.unlit,
        baseColor: LinearColor.fromSrgb(0.02, 0.02, 0.03, 1.0),
      ),
      name: 'mirror',
    )..setPosition(0.0, 0.005, 0.3);
    return GoldenStaged(
      nodes: <SceneNode>[
        _p4Floor(device),
        mirror,
        ..._p4Props(device),
        PlanarReflectorNode(
          surfaces: <MeshNode>[mirror],
          tint: LinearColor(0.85, 0.9, 1.0),
          name: 'reflector',
        )..setPosition(0.0, 0.005, 0.0),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.4, 2.2, 4.6), Vector3(0.0, 0.4, -0.2)),
    );
  }

  /// `planar-mirror`' settings: planar reflections on.
  static RenderSettings planarMirrorSettings(RenderSettings settings) =>
      settings.copyWith(
        planarReflections: const PlanarReflectionSettings(enabled: true),
      );

  /// `render-texture`: a monitor on a stand showing what a camera off to the
  /// side sees of the props — `planar_reflection_test.dart`'s screen.
  ///
  /// The screen is unlit, so it shows the picture as the camera took it, and
  /// left out of the camera's own picture, which would otherwise hold the
  /// screen's back.
  static Future<GoldenStaged> renderTexture(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.setLocalForward(Vector3(-0.6, -1.0, -0.4).normalized());
    stage.scene.ambientIntensity = 0.2 * LightNode.legacyUnit;
    final watcher = CameraNode(name: 'watcher')
      ..projection = const PerspectiveProjection(
        fieldOfView: math.pi / 4,
        near: 0.1,
        far: 50.0,
      )
      ..setPosition(-3.2, 1.6, 2.0)
      ..lookAt(Vector3(0.0, 0.5, -0.4));
    final picture = CameraView.texture(
      device,
      camera: watcher,
      width: 128,
      height: 96,
      clearColor: LinearColor.fromSrgb(0.35, 0.45, 0.6, 1.0),
      // The exposure the picture was recorded at, before a view took the
      // frame's by default.
      settings: const CameraViewSettings(exposure: 1.0),
    );
    // A plane stood up to face the eye: its v runs down the screen, the way
    // a picture's rows do. A box's sides run v up and would show it upside
    // down, as they would a photograph.
    const turn = -0.5;
    final facing = Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), turn);
    final screen = MeshNode(
      DeviceMesh.upload(
        device,
        const PlaneShape(width: 1.6, depth: 1.2).build(),
      ),
      RenderMaterial(
        name: 'screen',
        lighting: LightingModel.unlit,
        albedo: picture.texture,
      ),
      name: 'screen',
    )..setPosition(1.9, 1.3, -0.6);
    screen.setRotation(
      facing * Quaternion.axisAngle(Vector3(1.0, 0.0, 0.0), math.pi / 2),
    );
    final back = _slab(
      device,
      Vector3(1.7, 1.3, 0.04),
      Vector3(1.9 + 0.03 * math.sin(-turn), 1.3, -0.6 - 0.03 * math.cos(turn)),
      RenderMaterial(
        name: 'bezel',
        baseColor: LinearColor.fromSrgb(0.1, 0.1, 0.12, 1.0),
      ),
    )..setRotation(facing);
    final stand = _slab(
      device,
      Vector3(0.12, 0.7, 0.12),
      Vector3(1.9, 0.35, -0.6),
      RenderMaterial(
        name: 'stand',
        baseColor: LinearColor.fromSrgb(0.2, 0.2, 0.22, 1.0),
      ),
    );
    picture.excluded.addAll(<MeshNode>[screen, back, stand]);
    stage.scene.addTextureView(picture);
    return GoldenStaged(
      nodes: <SceneNode>[
        _p4Floor(device),
        ..._p4Props(device),
        screen,
        back,
        stand,
        watcher,
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.6, 2.0, 4.8), Vector3(0.6, 0.7, -0.4)),
    );
  }

  // ------------------------------------------------------------------ N9

  /// The grey of `high-contrast`'s paving at texel ([x], [y]): each stone its
  /// own grey from a hash of where it is, a two-texel joint, and a speckle
  /// from a hash of the texel. Dark, so that the sun on it lands in the
  /// middle of the tone the look pushes apart rather than past white.
  ///
  /// **The same answer under both integer models, and it was not.** The
  /// browser sets are built by dart2js, where an `int` is a double and a shift
  /// or a mask first truncates its operand to thirty-two bits. The first hash
  /// here multiplied by a Knuth constant into the forties of bits and shifted
  /// the product, so the VM and the browser baked two different floors and
  /// both browser references disagreed with Impeller on half their pixels —
  /// by the same amount, which is what pointed at the stage rather than at
  /// either backend. Every product here stays under 2^53, where a double is
  /// exact, and the mask keeps only bits a truncation to thirty-two leaves
  /// alone. `golden_paving_test.dart` holds that.
  static int pavingGrey(int x, int y) {
    final stone = (x ~/ 16) * 7 + (y ~/ 16) * 13;
    final joint = x % 16 < 2 || y % 16 < 2;
    final speckle = (((x * 73 + y * 151) * 40503) & 0xFFFF) >> 11;
    return joint ? 20 : 45 + (stone * 37) % 40 + speckle;
  }

  /// `high-contrast`: the P4 props on a paved floor, with the box ringed as a
  /// monster would be and the ball as a pickup — `high_contrast_test.dart`'s
  /// claims in one frame.
  ///
  /// The paving is the detail the look flattens: stones of different greys
  /// with a dark joint between them and a speckle on each, drawn here in Dart
  /// so every backend reads the same texels. The post is not marked, so the
  /// frame shows a node outlined by its geometry beside two ringed by role.
  static Future<GoldenStaged> highContrast(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.setLocalForward(Vector3(-0.6, -1.0, -0.4).normalized());
    stage.scene.ambientIntensity = 0.25 * LightNode.legacyUnit;
    // Thirty-two stones a side, so a stone is under half a metre of the
    // slab: a slab's face runs its coordinate once across, and the
    // texture transforms are the layered model's, not the plain ones'.
    const size = 512;
    final pixels = Uint8List(size * size * 4);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final grey = pavingGrey(x, y);
        final at = (y * size + x) * 4;
        pixels
          ..[at] = grey
          ..[at + 1] = grey
          ..[at + 2] = (grey * 0.92).round()
          ..[at + 3] = 255;
      }
    }
    final paving = device.createTextureFromPixels(
      width: size,
      height: size,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(pixels),
    );
    final props = _p4Props(device);
    // Okabe and Ito's orange and bluish green: a monster and a pickup.
    (props[0] as MeshNode).outlineColor = LinearColor.fromSrgb(
      0.902,
      0.624,
      0.0,
    );
    (props[1] as MeshNode).outlineColor = LinearColor.fromSrgb(
      0.0,
      0.62,
      0.451,
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(14.0, 0.2, 14.0),
          Vector3(0.0, -0.1, 0.0),
          RenderMaterial(
            name: 'paving',
            lighting: LightingModel.lambert,
            albedo: paving,
            albedoSampler: SamplerDescriptor.linearClamp,
          ),
        ),
        ...props,
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.4, 2.2, 4.6), Vector3(0.0, 0.4, -0.2)),
    );
  }

  /// `high-contrast`' settings: the high-contrast look on.
  static RenderSettings highContrastSettings(RenderSettings settings) =>
      settings.copyWith(
        highContrast: const HighContrastSettings(enabled: true),
      );

  // ------------------------------------------------------------------ P5

  /// The sun for `sky-physical-dusk`, four degrees up and ahead of the camera.
  static Vector3 get _duskSun => Vector3(0.35, 0.07, -0.93).normalized();

  /// The sun for `sky-physical-night`, eight degrees below the horizon: the
  /// glow it leaves behind on one side, and the stars out everywhere else.
  static Vector3 get _nightSun => Vector3(0.6, -0.139, -0.79).normalized();

  static const PhysicalSky _air = PhysicalSky(starBrightness: 2.0);

  /// A floor reaching to the far plane, and blocks of rising height going
  /// away from the camera through ground fog — `sky_physical_test.dart`'s
  /// claims, in one frame: the sky reddens towards the sun, the disc is
  /// red, and the fog is thick at the foot of each block and thin at its top.
  static Future<GoldenStaged> skyPhysicalDusk(GoldenStage stage) async {
    final device = stage.device;
    final toSun = _duskSun;
    stage.sun
      ..setLocalForward(-toSun)
      ..color = _air.sunlight(toSun).toLinearColor()
      ..intensity = 3.0 * LightNode.legacyUnit;
    final grey = RenderMaterial(
      baseColor: LinearColor.fromSrgb(0.55, 0.55, 0.55, 1.0),
      roughness: 0.8,
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(800.0, 0.1, 800.0),
          Vector3(0.0, -0.05, 0.0),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.3, 0.32, 0.28, 1.0),
            roughness: 0.9,
          ),
        ),
        for (final (i, distance) in <double>[6.0, 12.0, 24.0, 48.0].indexed)
          _slab(
            device,
            Vector3(1.6, 1.5 + i * 1.5, 1.6),
            Vector3(-2.5 + i * 1.8, 0.75 + i * 0.75, -distance),
            grey,
          ),
      ],
      everyFrame: (_, _) => _look(
        stage.camera,
        Vector3(0.0, 1.6, 4.0),
        Vector3(0.6, 2.4, -20.0),
        fieldOfView: math.pi / 3,
        far: 500.0,
      ),
    );
  }

  /// `sky-physical-dusk`' settings: the physical sky with the sun just above
  /// the horizon, an exposure of 0.8 and a fog coloured from the horizon.
  static RenderSettings skyPhysicalDuskSettings(RenderSettings settings) {
    final sky = SkySettings(
      enabled: true,
      directionToSun: _duskSun,
      sunAngularRadius: 1.2 * math.pi / 180.0,
      sunSoftness: 0.3 * math.pi / 180.0,
      sunIntensity: 2.0 * LightNode.legacyUnit,
      physical: _air,
    );
    // The fog fades to the sky across the camera's line of sight, so the far
    // blocks sink into the horizon rather than into a grey of their own.
    final horizon = sky.sample(Vector3(-0.93, 0.02, -0.35));
    return settings.copyWith(
      sky: sky,
      // Under the default 1.6 the horizon a few degrees from a setting sun is
      // white; half that keeps the band of colour in it readable.
      exposure: 0.8,
      fog: FogSettings(
        color: horizon.toLinearColor(),
        density: 0.035,
        heightFalloff: 0.5,
      ),
    );
  }

  /// A floor and a block under a sky an hour after sunset, looking up past
  /// the glow — `sky_physical_test.dart`'s stars.
  static Future<GoldenStaged> skyPhysicalNight(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.02 * LightNode.legacyUnit;
    return GoldenStaged(
      nodes: <SceneNode>[
        _slab(
          device,
          Vector3(800.0, 0.1, 800.0),
          Vector3(0.0, -0.05, 0.0),
          RenderMaterial(baseColor: LinearColor.fromSrgb(0.2, 0.2, 0.2, 1.0)),
        ),
        _slab(
          device,
          Vector3(2.0, 3.0, 2.0),
          Vector3(-3.0, 1.5, -10.0),
          RenderMaterial(baseColor: LinearColor.fromSrgb(0.2, 0.2, 0.2, 1.0)),
        ),
      ],
      everyFrame: (_, _) => _look(
        stage.camera,
        Vector3(0.0, 1.6, 0.0),
        Vector3(3.0, 5.0, -10.0),
        fieldOfView: math.pi / 3,
        far: 500.0,
      ),
    );
  }

  /// `sky-physical-night`' settings: the physical sky with the sun below the
  /// horizon.
  static RenderSettings skyPhysicalNightSettings(RenderSettings settings) =>
      settings.copyWith(
        sky: SkySettings(
          enabled: true,
          directionToSun: _nightSun,
          physical: _air,
        ),
      );

  // ------------------------------------------------------- occlusionAffects

  /// Sixteen texels across, white and black by turns, read without filtering:
  /// an occlusion map whose bands show which light it took.
  static TextureHandle _occlusionBands(GraphicsDevice device) =>
      device.createTextureFromPixels(
        width: 16,
        height: 1,
        format: TextureFormat.r8g8b8a8UNormInt,
        pixels: ByteData.sublistView(
          Uint8List.fromList(<int>[
            for (var i = 0; i < 16; i++)
              ...(i.isEven
                  ? const <int>[255, 255, 255, 255]
                  : const <int>[0, 0, 0, 255]),
          ]),
        ),
      );

  /// `occlusion-affects`: a row of spheres for each of
  /// `RenderMaterial.occlusionAffects`' values, top to bottom both, direct
  /// and indirect, and in each row the five lit models — lambert,
  /// blinn-phong, toon, pbr and layered pbr — under a sun from the upper
  /// left and a sky ambient, banded by an occlusion map of black and white —
  /// `occlusion_affects_test.dart`'s sphere, fifteen times. In the black
  /// bands the top row is black, the middle row keeps the sky's light and
  /// the bottom row the sun's.
  static Future<GoldenStaged> occlusionAffects(GoldenStage stage) async {
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.3 * LightNode.legacyUnit;
    final device = stage.device;
    final bands = _occlusionBands(device);
    const models = <LightingModel>[
      LightingModel.lambert,
      LightingModel.blinnPhong,
      LightingModel.toon,
      LightingModel.pbr,
      LightingModel.pbrLayered,
    ];
    return GoldenStaged(
      nodes: <SceneNode>[
        for (final (row, affects) in OcclusionAffects.values.indexed)
          for (final (column, lighting) in models.indexed)
            _sphere(
              device,
              Vector3((column - 2) * 1.15, (1 - row) * 1.15, 0.0),
              RenderMaterial(
                lighting: lighting,
                baseColor: LinearColor.fromSrgb(0.6, 0.6, 0.6, 1.0),
                roughness: 0.6,
                occlusion: bands,
                occlusionSampler: SamplerDescriptor.nearestClamp,
                occlusionAffects: affects,
              ),
            ),
        _directional(Vector3(0.5, -0.4, -1.0), intensity: 0.8),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.0, 7.5), Vector3(0.0, 0.0, 0.0)),
    );
  }
}

/// A `Vector4` holding a colour sRGB-encoded, as the linear colour it names.
LinearColor _fromSrgb(Vector4 c) => LinearColor.fromSrgb(c.x, c.y, c.z, c.w);
