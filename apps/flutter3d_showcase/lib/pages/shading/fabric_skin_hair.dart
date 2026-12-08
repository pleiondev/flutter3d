// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The surfaces metal-rough cannot draw: wax the light passes into, velvet
/// that shines at its rim, strands with two highlights, and a coated lacquer
/// that keeps every one of its layer textures.
///
/// Quoted by `fabric_skin_hair.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `fabric-skin-hair` page: four balls in a row under a light from
/// behind, each lit by a model of its own, with a slider or a switch for the
/// number that model is about. Its check is that each ball drew with its own
/// model and that the lacquer carries the textures the full layered model is
/// for.
final class FabricSkinHairDemo extends ShowcaseDemo {
  late final RenderMaterial _wax;
  late final RenderMaterial _velvet;
  late final RenderMaterial _hair;
  late final RenderMaterial _lacquer;

  /// How thick the wax is, from a sheet of paper (0) to solid stone (1).
  double thickness = 0.15;

  /// Whether the velvet's sheen takes its colour from the cloth.
  bool sheenFromCloth = true;

  /// How far the hair's white highlight slides along the strand.
  double primaryShift = 0.05;

  /// Whether the lacquer draws with every layer texture it carries.
  bool everyLayerTexture = true;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 5.2
      ..yaw = 0.0
      ..pitch = 0.12;
  }

  @override
  Scene build(DemoContext context) {
    // #region wax
    // Wax: light goes in, scatters, and comes out again on the far side, so a
    // thin ball glows where it stands between the eye and the light.
    _wax = RenderMaterial(
      name: 'wax',
      lighting: LightingModel.subsurface,
      baseColor: LinearColor.fromSrgb(0.92, 0.85, 0.72, 1.0),
      roughness: 0.5,
      parameters: MaterialParameters()
        ..['thickness'] = <double>[thickness]
        ..['subsurfaceColor'] = <double>[1.0, 0.35, 0.15],
    );
    // #endregion wax

    // #region velvet
    // Velvet: no metal and no sharp highlight, a sheen that grows towards the
    // rim, here a paler red taken from the cloth's own colour.
    _velvet = RenderMaterial(
      name: 'velvet',
      lighting: LightingModel.cloth,
      baseColor: LinearColor.fromSrgb(0.55, 0.05, 0.1, 1.0),
      roughness: 0.6,
      parameters: MaterialParameters()..['sheenFromAlbedo'] = <double>[1.0],
    );
    // #endregion velvet

    // #region hair
    // Hair: strands along the mesh's tangent, a white highlight off the
    // cuticle and a second in the hair's colour, shifted apart.
    _hair = RenderMaterial(
      name: 'hair',
      lighting: LightingModel.hair,
      baseColor: LinearColor.fromSrgb(0.35, 0.2, 0.1, 1.0),
      roughness: 0.35,
      parameters: MaterialParameters()
        ..['primaryShift'] = <double>[primaryShift]
        ..['secondaryShift'] = <double>[-0.1],
    );
    // #endregion hair

    // #region lacquer
    // A coated, brushed lacquer with the three textures only the full
    // layered model reads: ripples in the coat, a brushing direction that
    // turns round the ball, and bands where the reflection fades.
    _lacquer = RenderMaterial(
      name: 'lacquer',
      lighting: LightingModel.pbrLayeredFull,
      baseColor: LinearColor.fromSrgb(0.08, 0.16, 0.45, 1.0),
      roughness: 0.35,
      extensions: MaterialExtensions(
        clearcoat: 1.0,
        clearcoatRoughness: 0.08,
        anisotropyStrength: 0.8,
      ),
      coatNormalMap: _texture(context.device, (double u, double v) {
        final Vector3 n = Vector3(
          0.25 * math.sin(u * 8.0 * math.pi),
          0.15 * math.cos(v * 6.0 * math.pi),
          1.0,
        ).normalized();
        return <double>[n.x, n.y, n.z, 1.0];
      }),
      anisotropyMap: _texture(
        context.device,
        (double u, double v) => <double>[
          math.cos(u * math.pi),
          math.sin(u * math.pi),
          1.0,
          1.0,
        ],
      ),
      specularMap: _texture(
        context.device,
        (double u, double v) => <double>[
          1.0,
          0.88,
          0.72,
          0.5 + 0.5 * math.cos(v * 6.0 * math.pi),
        ],
      ),
    );
    // #endregion lacquer

    final List<RenderMaterial> row = <RenderMaterial>[
      _wax,
      _velvet,
      _hair,
      _lacquer,
    ];
    final DeviceMesh ball = DeviceMesh.upload(
      context.device,
      const SphereShape(radius: 0.5, segments: 48, rings: 24).build(),
    );
    final Scene scene = Scene()..ambientIntensity = 0.08 * LightNode.legacyUnit;
    for (final (int i, RenderMaterial material) in row.indexed) {
      scene.add(
        MeshNode(ball, material, name: material.name)
          ..setPositionFrom(Vector3((i - 1.5) * 1.2, 0.0, 0.0)),
      );
    }
    // #region light
    // The light comes from behind and to the side: the angle at which these
    // four part company with metal-rough. A weak fill from the front keeps
    // the faces readable.
    return scene
      ..add(
        LightNode(name: 'back light', intensity: 2.5 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(0.6, -0.3, 0.8)),
      )
      ..add(
        LightNode(name: 'fill', intensity: 0.8 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.3, -0.4, -1.0)),
      );
    // #endregion light
  }

  /// A 64 by 64 texture whose texel at [u], [v] is [texel]'s four numbers
  /// from −1 to 1 for the first three and 0 to 1 for the fourth, written as
  /// bytes the way a normal map stores them.
  static TextureHandle _texture(
    GraphicsDevice device,
    List<double> Function(double u, double v) texel,
  ) {
    const int size = 64;
    int signed(double value) =>
        ((value.clamp(-1.0, 1.0) * 0.5 + 0.5) * 255.0).round();
    final Uint8List bytes = Uint8List(size * size * 4);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final List<double> t = texel((x + 0.5) / size, (y + 0.5) / size);
        final int at = (y * size + x) * 4;
        bytes
          ..[at] = signed(t[0])
          ..[at + 1] = signed(t[1])
          ..[at + 2] = signed(t[2])
          ..[at + 3] = signed(t[3] * 2.0 - 1.0);
      }
    }
    return device.createTextureFromPixels(
      width: size,
      height: size,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(bytes),
    );
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    // #region controls
    SliderControl(
      'Wax thickness',
      min: 0.0,
      max: 1.0,
      value: () => thickness,
      onChanged: (double value) {
        thickness = value;
        _wax.parameters['thickness'] = <double>[value];
      },
    ),
    ToggleControl(
      'Velvet sheen from its colour',
      value: () => sheenFromCloth,
      onChanged: (bool on) {
        sheenFromCloth = on;
        _velvet.parameters['sheenFromAlbedo'] = <double>[if (on) 1.0 else 0.0];
      },
    ),
    SliderControl(
      'Hair highlight shift',
      min: -0.2,
      max: 0.2,
      value: () => primaryShift,
      onChanged: (double value) {
        primaryShift = value;
        _hair.parameters['primaryShift'] = <double>[value];
      },
    ),
    ToggleControl(
      'Every layer texture',
      value: () => everyLayerTexture,
      onChanged: (bool on) {
        everyLayerTexture = on;
        _lacquer.lighting = on
            ? LightingModel.pbrLayeredFull
            : LightingModel.pbrLayered;
      },
    ),
    // #endregion controls
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 4 || frame.pipelineRefusals.isNotEmpty) {
      throw StateError(
        'the four balls were not drawn: ${frame.pipelineRefusals}',
      );
    }
    final Set<String> stages = <String>{
      for (final RenderMaterial m in <RenderMaterial>[
        _wax,
        _velvet,
        _hair,
        _lacquer,
      ])
        m.lighting.shaderName,
    };
    if (stages.length != 4 || !stages.contains('Subsurface')) {
      throw StateError('the balls share a lighting model: $stages');
    }
    // The full model is for a surface that carries the three maps the
    // lighter layered model leaves undrawn.
    if (!_lacquer.lighting.isLayered ||
        _lacquer.coatNormalMap == null ||
        _lacquer.anisotropyMap == null ||
        _lacquer.specularMap == null) {
      throw StateError('the lacquer lost the full model\'s maps');
    }
  }
}
