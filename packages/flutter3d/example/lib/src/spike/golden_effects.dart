import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/data_plugins.dart' show RuntimeShaders;
import 'package:flutter3d_post/accessibility.dart';
import 'package:flutter3d_post/distortion.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show EngineLoop, InputState;

import 'backend.dart';
import 'golden_scene.dart';

/// The arrangements of the golden scenes rc.3 added last: the shockwave and
/// the colour-vision steps of `flutter3d_post`, light kept over a
/// transparent ground, and section cuts.
///
/// **A file of its own**, as `GoldenBreadth` is, so the rows that draw into
/// the golden set at the same time never edit the same lines.
///
/// **The two addons are installed as an application installs them**: into
/// a loop of their own whose registries are the renderer's steps and a
/// `RuntimeShaders`, the pair a `Flutter3dView` hands its plugins. Each
/// builds its full-screen stage from the material language on the software
/// rasteriser and both browser backends, and on Impeller finds the stage
/// `tool/build_material.dart` compiled from the package's `assets_src/`, as
/// a game's build hook would.
abstract final class GoldenEffects {
  /// The loops the addons live in, held for the run: a loop dropped is a
  /// plugin nothing keeps.
  static final List<EngineLoop> _loops = <EngineLoop>[];

  /// The bundles the build compiled of `flutter3d_post`'s two stages, by
  /// stage name.
  static const Map<String, String> _compiled = <String, String>{
    'PostShockwave': 'assets/shaders/post_shockwave.f3dshaders',
    'PostColorVision': 'assets/shaders/post_color_vision.f3dshaders',
  };

  /// Installs [addons] beside [stage]'s renderer and waits for their stages,
  /// so the first frame counted draws them. Throws when a stage is off,
  /// with the reason `RuntimeShaders` gives: a golden of a step that did
  /// not draw would record the frame without it.
  static Future<void> _install(
    GoldenStage stage,
    List<Flutter3dPlugin> addons,
  ) async {
    final device = stage.device;
    final backend = device.backendId;
    final shaders = RuntimeShaders(
      backend: backend,
      loadShaders: device.loadShaders,
      addMaterials: stage.renderer.renderSteps.addMaterials,
      engineSources: backend == BackendId.webgl ? await _headers() : null,
      webGpuFullscreenUvLocation: fullscreenUvLocation(device),
      prebuilt: (String name) async => switch (_compiled[name]) {
        final asset? => await rootBundle.load(asset),
        null => null,
      },
    );
    _loops.add(
      EngineLoop(
        input: InputState(),
        backend: backend,
        registries: <PluginRegistry>[stage.renderer.renderSteps, shaders],
        plugins: addons,
      ),
    );
    await Future.wait(<Future<void>>[
      stage.renderer.renderSteps.whenPlaced(),
      shaders.settled,
    ]);
    final off = <String>[
      for (final MapEntry(:key, :value) in shaders.statuses.entries)
        if (value != null) '$key: $value',
    ];
    if (off.isNotEmpty) {
      throw StateError('a golden step did not build: ${off.join('; ')}');
    }
  }

  /// The engine's GLSL headers, as `tool/build_material.dart` wrote them.
  static Future<Map<String, String>> _headers() async {
    final text = await rootBundle.loadString('assets/shaders/engine_glsl.json');
    return (jsonDecode(text) as Map<String, Object?>).cast<String, String>();
  }

  /// Twelve columns of hue by nine rows of lightness, a unit a tile, with
  /// every other tile paler, seen straight on at forty pixels a unit, so the
  /// board fills the frame and every tile's edge lands on a whole pixel.
  static GoldenStaged _board(GoldenStage stage) {
    stage.sun.isVisible = false;
    final tile = DeviceMesh.upload(
      stage.device,
      CuboidShape(size: Vector3(1.0, 1.0, 0.1)).build(),
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        for (var y = 0; y < 9; y++)
          for (var x = 0; x < 12; x++)
            MeshNode(
              tile,
              RenderMaterial(
                lighting: LightingModel.unlit,
                baseColor: _hsv(
                  x / 12.0,
                  (x + y).isEven ? 0.8 : 0.4,
                  0.3 + 0.65 * y / 8.0,
                ),
              ),
            )..setPosition(x - 5.5, y - 4.0, 0.0),
      ],
      everyFrame: (_, _) => stage.camera
        ..projection = const OrthographicProjection.pixelPerfect(
          pixelsPerUnit: 40.0,
          far: 20.0,
        )
        ..setPosition(0.0, 0.0, 10.0)
        ..lookAt(Vector3.zero()),
    );
  }

  /// The colour of [hue] (a turn), [saturation] and [value], in sRGB.
  static LinearColor _hsv(double hue, double saturation, double value) {
    double channel(double n) {
      final k = (n + hue * 6.0) % 6.0;
      return value -
          value * saturation * math.max(0.0, math.min(1.0, math.min(k, 4 - k)));
    }

    return LinearColor.fromSrgb(channel(5.0), channel(3.0), channel(1.0), 1.0);
  }

  // ------------------------------------------------------------- 4.8B (A2)

  /// `post-shockwave`: two rings over the board, each spawned at nought
  /// speed with a lifetime of months, so the frame shows the crest's band
  /// round where it started at its full push, whatever the clock did
  /// between the first frame and the ninetieth: a ring that ran outwards
  /// would be captured wherever the wall clock left it. The board bulges
  /// out under each and splits red from blue at the band's edge.
  static Future<GoldenStaged> shockwave(GoldenStage stage) async {
    final waves = ShockwaveAddon(thickness: 0.3, fringe: 0.35)
      ..spawn(
        const Shockwave(
          x: 0.55,
          y: 0.5,
          speed: 0.0,
          durationSeconds: 1e7,
          strength: 0.06,
        ),
      )
      ..spawn(
        const Shockwave(
          x: 0.2,
          y: 0.3,
          speed: 0.0,
          durationSeconds: 1e7,
          strength: 0.03,
        ),
      );
    await _install(stage, <Flutter3dPlugin>[waves]);
    return _board(stage);
  }

  // ------------------------------------------------------------- 4.8B (B7)

  /// `color-vision`: the board as a deutan sees it on the right, and as it
  /// came on the left of the debug view's compare line, which falls on a
  /// tile's edge in the middle of the frame.
  static Future<GoldenStaged> colorVision(GoldenStage stage) async {
    await _install(stage, <Flutter3dPlugin>[
      ColorVisionAddon(
        vision: const ColorVision.simulate(ColorVisionDeficiency.deutan),
        compare: 0.5,
      ),
    ]);
    return _board(stage);
  }

  // ------------------------------------------------------------- 4.8C (A3)

  /// `glow-overlay`: a lit ball, two glowing ones and a soft additive
  /// sprite on a transparent ground, under a wide bloom. Where the bloom
  /// and the sprite add light over nothing, the frame holds that light with
  /// the coverage the clear left, which is what `PhotoAlpha.glow` then
  /// raises the alpha from; the lit ball keeps its own coverage.
  static Future<GoldenStaged> glowOverlay(GoldenStage stage) async {
    final device = stage.device;
    stage.view.clearColor = LinearColor.transparent;
    stage.sun
      ..setLocalForward(Vector3(-0.4, -1.0, -0.6).normalized())
      ..intensity = 1.2 * LightNode.legacyUnit;
    stage.scene.ambientIntensity = 0.3 * LightNode.legacyUnit;
    MeshNode ball(Vector3 at, RenderMaterial material, double radius) =>
        MeshNode(
          DeviceMesh.upload(
            device,
            SphereShape(radius: radius, segments: 48, rings: 24).build(),
          ),
          material,
        )..setPositionFrom(at);
    // A round falloff, white at the middle and nothing at the rim.
    const size = 64;
    final falloff = Uint8List(size * size * 4);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final dx = (x + 0.5) / size * 2.0 - 1.0;
        final dy = (y + 0.5) / size * 2.0 - 1.0;
        final r = math.min(1.0, math.sqrt(dx * dx + dy * dy));
        final v = ((1.0 - r) * (1.0 - r) * 255.0).round();
        // The alpha falls off with the light: the additive blend adds the
        // texel's alpha to the coverage as well, so an opaque texel would
        // claim the whole quad over the transparent ground, black corners
        // and all.
        falloff.setAll((y * size + x) * 4, <int>[v, v, v, v]);
      }
    }
    final sprite = device.createTextureFromPixels(
      width: size,
      height: size,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(falloff),
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        ball(
          Vector3(0.0, 0.0, 0.0),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.7, 0.7, 0.72, 1.0),
            roughness: 0.4,
          ),
          0.6,
        ),
        ball(
          Vector3(-1.4, 0.3, 0.2),
          RenderMaterial(
            baseColor: LinearColor.black,
            emissive: const LinearColor(12.0, 5.0, 1.5),
          ),
          0.18,
        ),
        ball(
          Vector3(1.3, -0.4, 0.3),
          RenderMaterial(
            baseColor: LinearColor.black,
            emissive: const LinearColor(1.5, 6.0, 12.0),
          ),
          0.14,
        ),
        MeshNode(
          DeviceMesh.upload(device, billboardQuad(width: 1.2, height: 1.2)),
          RenderMaterial(
            lighting: LightingModel.unlit,
            baseColor: const LinearColor(0.9, 0.5, 1.0),
            albedo: sprite,
            alphaMode: MaterialAlphaMode.blend,
            blendMode: MaterialBlendMode.additive,
            depthWrite: false,
          ),
        )..setPosition(0.9, 0.75, 0.4),
      ],
      everyFrame: (_, _) => stage.camera
        ..projection = PerspectiveProjection(
          fieldOfView: math.pi / 4,
          near: 0.1,
          far: 50.0,
        )
        ..setPosition(0.0, 0.4, 5.0)
        ..lookAt(Vector3(0.0, 0.1, 0.0)),
    );
  }

  /// `glow-overlay`'s settings: a wide bloom, so its halo reaches well out
  /// over the transparent ground.
  static RenderSettings glowOverlaySettings(RenderSettings settings) => settings
      .copyWith(bloom: settings.bloom.copyWith(intensity: 0.25, levels: 6));

  // ------------------------------------------------------------------- 5B

  /// `section-clip`: a ball and a cube cut open by a slanted plane, the
  /// cube with a box's worth notched out of its near corner, on a floor
  /// that stays whole; both shapes drawn two-sided, so the cut shows their
  /// insides. The shadows are the whole shapes', as the cut's contract says.
  static Future<GoldenStaged> sectionClip(GoldenStage stage) async {
    final device = stage.device;
    stage.sun
      ..setLocalForward(Vector3(-0.5, -1.0, -0.4).normalized())
      ..intensity = 1.5 * LightNode.legacyUnit;
    stage.scene.ambientIntensity = 0.35 * LightNode.legacyUnit;
    return GoldenStaged(
      nodes: <SceneNode>[
        MeshNode(
            DeviceMesh.upload(
              device,
              CuboidShape(size: Vector3(8.0, 0.1, 8.0)).build(),
            ),
            RenderMaterial(
              baseColor: LinearColor.fromSrgb(0.5, 0.5, 0.5, 1.0),
              roughness: 0.8,
            ),
          )
          ..setPosition(0.0, -0.05, 0.0)
          ..clippable = false,
        MeshNode(
          DeviceMesh.upload(
            device,
            const SphereShape(radius: 0.7, segments: 48, rings: 24).build(),
          ),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.85, 0.25, 0.15, 1.0),
            roughness: 0.4,
            doubleSided: true,
          ),
        )..setPosition(-0.95, 0.7, 0.0),
        MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3.all(1.2)).build(),
          ),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.2, 0.45, 0.85, 1.0),
            roughness: 0.5,
            doubleSided: true,
          ),
        )..setPosition(0.95, 0.6, 0.0),
      ],
      everyFrame: (_, _) => stage.camera
        ..projection = PerspectiveProjection(
          fieldOfView: math.pi / 4,
          near: 0.1,
          far: 50.0,
        )
        ..setPosition(0.6, 3.0, 4.2)
        ..lookAt(Vector3(0.0, 0.5, 0.0)),
    );
  }

  /// `section-clip`'s cuts: the plane keeps what is below a line rising
  /// from left to right, and the box takes the cube's near top corner away.
  static RenderSettings sectionClipSettings(RenderSettings settings) =>
      settings.copyWith(
        clipping: ClippingSettings(
          planes: <ClipPlane>[
            ClipPlane(
              normal: Vector3(0.35, -1.0, -0.2),
              point: const WorldPosition(0.0, 0.9, 0.0),
            ),
          ],
          box: ClipBox(
            center: const WorldPosition(1.45, 1.05, 0.5),
            halfExtents: Vector3.all(0.4),
            keep: ClipBoxKeep.outside,
          ),
        ),
      );
}
