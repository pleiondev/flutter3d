// An example's frame code, not a fixed step.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show CollisionOverlay;
import 'package:flutter3d_physics/flutter3d_physics.dart';

import 'golden_scene.dart';

/// The arrangements of the golden scenes for the looks rc.3 added behind a
/// setting or a model of their own, each off until asked for: fog volumes,
/// the patterned line, feature edges and the full layered material.
///
/// **A file of its own**, as `GoldenEffects` is, so the rows that draw into
/// the golden set at the same time never edit the same lines. Each frame is
/// the construction the look's software test makes (`fog_volume_test.dart`,
/// `polyline_patterned_test.dart`, `feature_edges_test.dart`,
/// `material_layers_full_test.dart`), grown to the golden's frame.
abstract final class GoldenLooks {
  // ---------------------------------------------------------------- helpers

  static void _look(CameraNode camera, Vector3 eye, Vector3 target) => camera
    ..projection = PerspectiveProjection(
      fieldOfView: math.pi / 4,
      near: 0.1,
      far: 50.0,
    )
    ..setPositionFrom(eye)
    ..lookAt(target);

  static MeshNode _mesh(
    GraphicsDevice device,
    MeshData data,
    Vector3 at,
    RenderMaterial material,
  ) => MeshNode(DeviceMesh.upload(device, data), material)..setPositionFrom(at);

  static RenderMaterial _matte(double r, double g, double b) => RenderMaterial(
    baseColor: LinearColor.fromSrgb(r, g, b, 1.0),
    roughness: 0.7,
  );

  /// A [size] by [size] texture whose texel at ([x], [y]) is [texel]'s four
  /// bytes.
  static TextureHandle _rgba(
    GraphicsDevice device,
    int size,
    List<int> Function(int x, int y) texel,
  ) => device.createTextureFromPixels(
    width: size,
    height: size,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: ByteData.sublistView(
      Uint8List.fromList(<int>[
        for (var y = 0; y < size; y++)
          for (var x = 0; x < size; x++) ...texel(x, y),
      ]),
    ),
  );

  /// [value] from minus one to one as a byte.
  static int _signed(double value) =>
      ((value.clamp(-1.0, 1.0) * 0.5 + 0.5) * 255.0).round();

  // ------------------------------------------------------------------ F15

  /// `fog-volumes`: a box of red haze on the left and a ball of blue steam
  /// on the right, standing on a floor before a dark wall, in air of no
  /// density of its own, so the volumes are the only fog there is. The box
  /// has a hard edge but for a fifth of the way in; the ball fades in over
  /// half its radius. The wall shows through both, dimmed and tinted, and
  /// untouched between them.
  static Future<GoldenStaged> fogVolumes(GoldenStage stage) async {
    final device = stage.device;
    stage.sun
      ..setLocalForward(Vector3(-0.4, -1.0, -0.5).normalized())
      ..intensity = 1.5 * LightNode.legacyUnit;
    stage.scene.ambientIntensity = 0.3 * LightNode.legacyUnit;
    return GoldenStaged(
      nodes: <SceneNode>[
        _mesh(
          device,
          CuboidShape(size: Vector3(10.0, 0.1, 10.0)).build(),
          Vector3(0.0, -0.05, 0.0),
          _matte(0.55, 0.55, 0.55),
        ),
        _mesh(
          device,
          CuboidShape(size: Vector3(10.0, 4.0, 0.2)).build(),
          Vector3(0.0, 2.0, -2.0),
          _matte(0.12, 0.14, 0.18),
        ),
        _mesh(
          device,
          const CylinderShape(radiusTop: 0.15, radiusBottom: 0.15).build(),
          Vector3(0.0, 0.5, -0.6),
          _matte(0.85, 0.75, 0.3),
        ),
        FogVolumeNode(
            density: 1.2,
            color: const LinearColor(1.0, 0.25, 0.15),
            edge: 0.2,
          )
          ..setPosition(-1.15, 0.7, 0.0)
          ..setScale(1.5, 1.4, 1.5),
        FogVolumeNode(
            shape: FogVolumeShape.sphere,
            density: 2.0,
            color: const LinearColor(0.2, 0.45, 1.0),
            edge: 0.5,
          )
          ..setPosition(1.15, 0.85, 0.0)
          ..setScale(1.7, 1.7, 1.7),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 1.6, 4.6), Vector3(0.0, 0.7, 0.0)),
    );
  }

  /// `fog-volumes`' settings: the volumetric fog on with no density of its
  /// own, and steps short enough for the ball's width to take a dozen.
  static RenderSettings fogVolumesSettings(RenderSettings settings) =>
      settings.copyWith(
        volumetricFog: const VolumetricFogSettings(
          enabled: true,
          density: 0.0,
          steps: 64,
          distance: 10.0,
          ambient: LinearColor(0.6, 0.6, 0.6),
        ),
      );

  // ------------------------------------------------------------------- d7

  /// `polyline-patterned`: four lines straight on against the slate, each
  /// six pixels across. From the top: a solid line, for the band the
  /// pattern cuts; a zigzag of short segments and shorter gaps, the pattern
  /// running on round every elbow; a closed ring of long dashes, flowing,
  /// held at a fixed time by the settings; and a gradient line of dots.
  static Future<GoldenStaged> polylinePatterned(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    MeshNode line(
      List<Vector3> points,
      RenderMaterial material, {
      List<LinearColor>? colors,
      LinearColor? color,
      bool closed = false,
    }) => MeshNode(
      DeviceMesh.upload(
        device,
        buildPolyline(
          points,
          width: 6.0,
          colors: colors,
          color: color,
          closed: closed,
        ),
      ),
      material,
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        line(
          <Vector3>[Vector3(-2.6, 1.5, 0.0), Vector3(2.6, 1.5, 0.0)],
          RenderMaterial.polyline(),
          color: const LinearColor(0.9, 0.9, 0.9),
        ),
        line(
          <Vector3>[
            for (var i = 0; i <= 8; i++)
              Vector3(-2.6 + i * 0.65, i.isEven ? 0.35 : 0.85, 0.0),
          ],
          RenderMaterial.polyline(segment: 0.25, gap: 0.12),
          color: const LinearColor(1.0, 0.55, 0.1),
        ),
        line(
          <Vector3>[
            for (var i = 0; i < 24; i++)
              Vector3(
                -1.2 + 0.75 * math.cos(i * math.pi / 12),
                -0.75 + 0.5 * math.sin(i * math.pi / 12),
                0.0,
              ),
          ],
          RenderMaterial.polyline(segment: 0.4, gap: 0.2, flowSpeed: 0.3),
          color: const LinearColor(0.2, 0.8, 1.0),
          closed: true,
        ),
        line(
          <Vector3>[Vector3(0.4, -1.4, 0.0), Vector3(2.6, -0.2, 0.0)],
          RenderMaterial.polyline(segment: 0.06, gap: 0.1),
          colors: const <LinearColor>[
            LinearColor(1.0, 0.2, 0.5),
            LinearColor(0.4, 1.0, 0.3),
          ],
        ),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.0, 6.5), Vector3.zero()),
    );
  }

  /// `polyline-patterned`'s settings: the frame's time held at a second and
  /// a half, so the flowing ring is drawn where that time puts it whatever
  /// the clock did between frames.
  static RenderSettings polylinePatternedSettings(RenderSettings settings) =>
      settings.withExtension(
        MaterialTime.slot,
        const MaterialTime(seconds: 1.5),
      );

  // ------------------------------------------------------------------- e9

  /// `feature-edges`: a hexagonal prism, a round cylinder and an open cone
  /// on a floor, lit, with their feature edges inked over the shading. The
  /// prism's six creases and its caps' rims are drawn; the cylinder's wall,
  /// whose segments turn by a few degrees, is not, and its rims are; the
  /// cone's open base is drawn as a boundary. The floor is on a layer the
  /// edges do not ink, so its own rim stays clean.
  static Future<GoldenStaged> featureEdges(GoldenStage stage) async {
    final device = stage.device;
    stage.sun
      ..setLocalForward(Vector3(-0.5, -1.0, -0.4).normalized())
      ..intensity = 1.5 * LightNode.legacyUnit;
    stage.scene.ambientIntensity = 0.35 * LightNode.legacyUnit;
    return GoldenStaged(
      nodes: <SceneNode>[
        _mesh(
          device,
          CuboidShape(size: Vector3(8.0, 0.1, 8.0)).build(),
          Vector3(0.0, -0.05, 0.0),
          _matte(0.6, 0.6, 0.6),
        )..layerMask = 2,
        _mesh(
          device,
          const CylinderShape(
            radiusTop: 0.5,
            radiusBottom: 0.5,
            segments: 6,
          ).build(),
          Vector3(-1.35, 0.5, 0.0),
          _matte(0.85, 0.35, 0.2),
        ),
        _mesh(
          device,
          const CylinderShape(
            radiusTop: 0.45,
            radiusBottom: 0.45,
            height: 1.2,
            segments: 48,
          ).build(),
          Vector3(0.0, 0.6, -0.3),
          _matte(0.25, 0.55, 0.85),
        ),
        _mesh(
          device,
          const ConeShape(radius: 0.5, height: 1.0, capped: false).build(),
          Vector3(1.35, 0.5, 0.2),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.4, 0.75, 0.35, 1.0),
            roughness: 0.7,
            doubleSided: true,
          ),
        )..setRotationYawPitchRoll(0.0, 0.0, math.pi),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.4, 2.6, 4.4), Vector3(0.0, 0.45, 0.0)),
    );
  }

  /// `feature-edges`' settings: the edges on, two pixels of near black, for
  /// the first layer only.
  static RenderSettings featureEdgesSettings(RenderSettings settings) =>
      settings.copyWith(
        edges: const EdgeSettings(
          enabled: true,
          width: 2.0,
          color: LinearColor(0.02, 0.02, 0.03),
          layerMask: RenderLayers.standard,
        ),
      );

  // ------------------------------------------------------------------- d8

  /// `layered-full`: two balls of the same coated, brushed blue lacquer
  /// carrying all three of the layer textures the layered model keeps and
  /// does not draw: a coat normal map of ripples, an anisotropy texture
  /// whose direction turns round the map, and a specular map whose alpha
  /// fades the dielectric reflection out and in again in three soft bands
  /// from pole to pole. The left ball is
  /// drawn with `PbrLayered`, so its textures are not; the right with
  /// `PbrLayeredFull`, so the ripples ride on the coat, the highlight
  /// smears along the turning direction and the reflection comes and goes
  /// in bands.
  static Future<GoldenStaged> layeredFull(GoldenStage stage) async {
    final device = stage.device;
    stage.sun
      ..setLocalForward(Vector3(-0.3, -0.6, -1.0).normalized())
      ..intensity = 2.5 * LightNode.legacyUnit;
    stage.scene.ambientIntensity = 0.3 * LightNode.legacyUnit;
    const size = 64;
    final coatNormal = _rgba(device, size, (x, y) {
      final u = (x + 0.5) / size;
      final v = (y + 0.5) / size;
      final slope = 0.25 * math.sin(u * 8.0 * math.pi);
      final tilt = 0.15 * math.cos(v * 6.0 * math.pi);
      final n = Vector3(slope, tilt, 1.0).normalized();
      return <int>[_signed(n.x), _signed(n.y), _signed(n.z), 255];
    });
    final anisotropy = _rgba(device, size, (x, y) {
      final angle = (x + 0.5) / size * math.pi;
      return <int>[
        _signed(math.cos(angle)),
        _signed(math.sin(angle)),
        255,
        255,
      ];
    });
    final specular = _rgba(
      device,
      size,
      (_, y) => <int>[
        255,
        240,
        220,
        (127.5 + 127.5 * math.cos((y + 0.5) / size * 6.0 * math.pi)).round(),
      ],
    );
    RenderMaterial lacquer(LightingModel lighting) => RenderMaterial(
      lighting: lighting,
      baseColor: LinearColor.fromSrgb(0.08, 0.16, 0.45, 1.0),
      roughness: 0.35,
      extensions: MaterialExtensions(
        clearcoat: 1.0,
        clearcoatRoughness: 0.08,
        anisotropyStrength: 0.8,
      ),
      coatNormalMap: coatNormal,
      anisotropyMap: anisotropy,
      specularMap: specular,
    );
    MeshNode ball(double x, LightingModel lighting) => _mesh(
      device,
      const SphereShape(radius: 0.8, segments: 64, rings: 32).build(),
      Vector3(x, 0.0, 0.0),
      lacquer(lighting),
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        ball(-0.95, LightingModel.pbrLayered),
        ball(0.95, LightingModel.pbrLayeredFull),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.5, 4.6), Vector3.zero()),
    );
  }

  // ------------------------------------------------------------- lighting

  /// `point-light-radius`: a polished floor under three lamps, a point and
  /// two bulbs of growing radius, so the three highlights grow from a
  /// pinprick to a round patch and dim as they spread (`LightNode.radius`).
  /// The construction `sphere_light_test.dart` makes, three times across.
  static Future<GoldenStaged> pointLightRadius(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.02 * LightNode.legacyUnit;
    LightNode lamp(double x, double radius) => LightNode(
      type: LightType.point,
      intensity: 0.012 * LightNode.legacyUnit,
      radius: radius,
      castsShadow: false,
    )..setPosition(x, 1.2, 0.0);
    return GoldenStaged(
      nodes: <SceneNode>[
        _mesh(
          device,
          const PlaneShape(width: 9, depth: 6).build(),
          Vector3.zero(),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.9, 0.9, 0.9, 1.0),
            metallic: 1.0,
            roughness: 0.12,
          ),
        ),
        lamp(-2.2, 0.0),
        lamp(0.0, 0.15),
        lamp(2.2, 0.4),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 2.4, 3.6), Vector3(0.0, 0.0, -0.6)),
    );
  }

  /// `shadow-catcher`: a box held over a floor that draws nothing but the
  /// shadow on it (`LightingModel.shadowCatcher`), against the clear
  /// colour, as an AR placement or a product shot composites one. The
  /// construction `shadow_catcher_test.dart` makes.
  static Future<GoldenStaged> shadowCatcher(GoldenStage stage) async {
    final device = stage.device;
    stage.sun
      ..setLocalForward(Vector3(-0.3, -1.0, -0.2).normalized())
      ..intensity = 3.0 * LightNode.legacyUnit;
    stage.scene.ambientIntensity = 0.3 * LightNode.legacyUnit;
    return GoldenStaged(
      nodes: <SceneNode>[
        _mesh(
          device,
          const PlaneShape(width: 8, depth: 8).build(),
          Vector3.zero(),
          RenderMaterial(
            lighting: LightingModel.shadowCatcher,
            baseColor: const LinearColor(0.0, 0.0, 0.0, 0.8),
          )..alphaMode = MaterialAlphaMode.blend,
        )..shadowCasting = ShadowCastingMode.off,
        _mesh(
          device,
          CuboidShape(size: Vector3(1.0, 1.0, 1.0)).build(),
          Vector3(0.0, 1.1, 0.0),
          _matte(0.75, 0.3, 0.2),
        ),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 3.4, 4.8), Vector3(0.0, 0.4, 0.0)),
    );
  }

  /// `light-channels`: two balls under one warm lamp, the right one on a
  /// channel the lamp does not shine on (`LightNode.channels` meeting
  /// `SceneNode.lightChannels`), so it is lit by the cool fill alone.
  static Future<GoldenStaged> lightChannels(GoldenStage stage) async {
    final device = stage.device;
    stage.sun
      ..setLocalForward(Vector3(0.4, -0.5, -1.0).normalized())
      ..intensity = 0.6 * LightNode.legacyUnit
      ..color = const LinearColor(0.6, 0.75, 1.0);
    stage.scene.ambientIntensity = 0.05 * LightNode.legacyUnit;
    final warm =
        LightNode(
            type: LightType.point,
            color: const LinearColor(1.0, 0.7, 0.4),
            intensity: 1.2 * LightNode.legacyUnit,
            castsShadow: false,
          )
          ..setPosition(0.0, 1.8, 1.8)
          ..channels = LightChannels.only(1);
    MeshNode ball(double x, int channels) => _mesh(
      device,
      const SphereShape(radius: 0.7, segments: 48, rings: 24).build(),
      Vector3(x, 0.7, 0.0),
      _matte(0.8, 0.8, 0.8),
    )..lightChannels = channels;
    return GoldenStaged(
      nodes: <SceneNode>[
        _mesh(
          device,
          const PlaneShape(width: 8, depth: 6).build(),
          Vector3.zero(),
          _matte(0.4, 0.4, 0.4),
        ),
        ball(-1.0, LightChannels.all),
        ball(1.0, LightChannels.only(0)),
        warm,
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 2.0, 5.0), Vector3(0.0, 0.5, 0.0)),
    );
  }

  /// `collision-overlay`: a floor, a crate settled on it, a ball and a
  /// capsule standing beside it and a trigger, drawn as the physics holds
  /// them by `CollisionOverlay` — attached to the renderer and switched on
  /// by the scene's `DebugDrawSettings.colliders` and `contacts` alone.
  /// The crate is stepped a fixed count of steps before the frame, so its
  /// contacts are the same contacts on every backend.
  static Future<GoldenStaged> collisionOverlay(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.6 * LightNode.legacyUnit;
    final world = CollisionWorld()
      ..addBox(Vector3(0.0, -0.25, 0.0), Vector3(5.0, 0.5, 3.0))
      ..add(
        Collider(
          shape: CollisionSphere(0.45),
          position: Vector3(-1.5, 0.45, 0.0),
        ),
      )
      ..add(
        Collider(
          shape: CollisionCapsule(radius: 0.3, halfHeight: 0.4),
          position: Vector3(1.6, 0.7, 0.0),
        ),
      )
      ..add(
        Collider(
          shape: CollisionBox(Vector3(0.6, 0.6, 0.6)),
          position: Vector3(0.0, 0.6, -1.4),
          kind: ColliderKind.trigger,
        ),
      );
    final dynamics = Dynamics(world: world)
      ..add(
        RigidBody(
          world: world,
          shape: CollisionBox(Vector3.all(0.35)),
          position: Vector3(0.0, 0.6, 0.4),
        ),
      );
    for (var i = 0; i < 90; i++) {
      dynamics.step(1 / 60);
    }
    CollisionOverlay(world, dynamics: dynamics).attach(stage.renderer);
    return GoldenStaged(
      nodes: <SceneNode>[
        _mesh(
          device,
          const PlaneShape(width: 8, depth: 6).build(),
          Vector3.zero(),
          _matte(0.12, 0.12, 0.12),
        ),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 2.6, 4.4), Vector3(0.0, 0.4, 0.0)),
    );
  }
}
