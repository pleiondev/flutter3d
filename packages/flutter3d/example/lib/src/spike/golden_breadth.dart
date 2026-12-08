// An example's frame code, not a fixed step.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_game_kit/world.dart'
    show GrassField, GrassGround, GrassSettings, grassBladeMesh;
import 'package:flutter3d_particles/flutter3d_particles.dart';

import 'golden_scene.dart';

/// The arrangements of the golden scenes rc.3 added: labels and cards, point
/// clouds, display-referred surfaces, the bladed iris, glossy reflections,
/// the bloom's firefly filter, the orthographic fits, the five lit models
/// outside the picker and a ribbon trail.
///
/// **A file of their own rather than more of `GoldenStages`**, so the rows
/// that added these capabilities and this one never edit the same lines.
/// The construction is the one each capability's software test makes, grown
/// to the golden's frame, as `GoldenStages` says of its own.
abstract final class GoldenBreadth {
  // ---------------------------------------------------------------- helpers

  static void _look(
    CameraNode camera,
    Vector3 eye,
    Vector3 target, {
    double fieldOfView = math.pi / 4,
    double far = 200.0,
  }) {
    camera
      ..projection = PerspectiveProjection(
        fieldOfView: fieldOfView,
        near: 0.1,
        far: far,
      )
      ..setPosition(eye.x, eye.y, eye.z)
      ..lookAt(target);
  }

  static MeshNode _box(
    GraphicsDevice device,
    Vector3 size,
    Vector3 at,
    RenderMaterial material,
  ) => MeshNode(
    DeviceMesh.upload(device, CuboidShape(size: size).build()),
    material,
  )..setPositionFrom(at);

  static MeshNode _ball(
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

  static LightNode _directional(Vector3 forward, {double intensity = 3.0}) =>
      LightNode(intensity: intensity * LightNode.legacyUnit, castsShadow: false)
        ..setLocalForward(forward.normalized());

  static MaterialParameters _parameters(Map<String, List<double>> values) =>
      MaterialParameters.over(<String, Float32List>{
        for (final MapEntry(:key, :value) in values.entries)
          key: Float32List.fromList(value),
      });

  static TextureHandle _rgba(
    GraphicsDevice device,
    int width,
    int height,
    List<int> Function(int x, int y) texel,
  ) => device.createTextureFromPixels(
    width: width,
    height: height,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: ByteData.sublistView(
      Uint8List.fromList(<int>[
        for (var y = 0; y < height; y++)
          for (var x = 0; x < width; x++) ...texel(x, y),
      ]),
    ),
  );

  static RenderMaterial _grey(double value, {double roughness = 0.8}) =>
      RenderMaterial(
        baseColor: LinearColor.fromSrgb(value, value, value, 1.0),
        roughness: roughness,
      );

  // ------------------------------------------------------------- 4.8C (A3)

  /// The three swatches a product card shows — a white, a brand red and a
  /// teal — as unlit panels: the upper row drawn as scene light, the lower
  /// row `displayReferred`, beside a lit ball and with a box standing in
  /// front of the lower row's right panel.
  ///
  /// The upper row comes out of the exposure and the curve as a grey, a
  /// dulled red and a darker teal; the lower row is the colour the material
  /// names, encoded and nothing else, and the box hides the corner of the
  /// panel behind it because the layer is tested against the scene's depth.
  static Future<GoldenStaged> displayReferred(GoldenStage stage) async {
    final device = stage.device;
    stage.sun
      ..setLocalForward(Vector3(-0.4, -1.0, -0.6).normalized())
      ..intensity = 1.2 * LightNode.legacyUnit;
    stage.scene.ambientIntensity = 0.3 * LightNode.legacyUnit;
    const swatches = <List<double>>[
      <double>[1.0, 1.0, 1.0],
      <double>[0.86, 0.08, 0.16],
      <double>[0.0, 0.55, 0.55],
    ];
    MeshNode panel(int column, int row, {required bool display}) {
      final c = swatches[column];
      return MeshNode(
        DeviceMesh.upload(device, billboardQuad(width: 0.9, height: 0.6)),
        RenderMaterial(
          lighting: LightingModel.unlit,
          baseColor: LinearColor.fromSrgb(c[0], c[1], c[2], 1.0),
          displayReferred: display,
        ),
      )..setPosition((column - 1) * 1.05, 1.15 - row * 0.75, 0.0);
    }

    return GoldenStaged(
      nodes: <SceneNode>[
        _box(
          device,
          Vector3(8.0, 0.1, 8.0),
          Vector3(0.0, -0.05, 0.0),
          _grey(0.4),
        ),
        for (var column = 0; column < 3; column++) ...<SceneNode>[
          panel(column, 0, display: false),
          panel(column, 1, display: true),
        ],
        _ball(
          device,
          Vector3(-1.6, 0.35, 0.6),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.86, 0.08, 0.16, 1.0),
            roughness: 0.35,
          ),
          radius: 0.35,
        ),
        _box(
          device,
          Vector3(0.4, 0.4, 0.4),
          Vector3(1.25, 0.2, 0.45),
          _grey(0.7, roughness: 0.5),
        ),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 1.0, 4.2), Vector3(0.0, 0.7, 0.0)),
    );
  }

  // ------------------------------------------------------------------- 5B

  /// `billboard-labels`: the three ways a card turns, a sprite sheet on two
  /// cards (cut out and blended), and labels set in [_PixelFont] — one
  /// sized in metres, one held at a size on the screen, one aligned to its
  /// start — over a floor, seen from above and to the side so that a card
  /// facing the screen, one standing upright and one fixed in the world
  /// each read as what they are.
  static Future<GoldenStaged> billboardLabels(GoldenStage stage) async {
    final device = stage.device;
    stage.sun
      ..setLocalForward(Vector3(-0.3, -1.0, -0.5).normalized())
      ..intensity = 1.2 * LightNode.legacyUnit;
    stage.scene.ambientIntensity = 0.3 * LightNode.legacyUnit;
    BillboardNode card(BillboardMode mode, LinearColor color, Vector3 at) =>
        BillboardNode(
          DeviceMesh.upload(device, billboardQuad(width: 0.8, height: 0.8)),
          RenderMaterial(lighting: LightingModel.unlit, baseColor: color),
          mode: mode,
        )..setPositionFrom(at);
    // Two frames across and two down: a ring, a cross, a dot and a bar,
    // each in its own colour on a transparent ground.
    final sheet = _rgba(device, 32, 32, (x, y) {
      final fx = x % 16 - 7.5, fy = y % 16 - 7.5;
      final frame = (y ~/ 16) * 2 + x ~/ 16;
      final r = math.sqrt(fx * fx + fy * fy);
      final inside = switch (frame) {
        0 => r > 4.0 && r < 7.0,
        1 => fx.abs() < 1.5 || fy.abs() < 1.5,
        2 => r < 4.0,
        _ => fy.abs() < 2.5,
      };
      if (!inside) return const <int>[0, 0, 0, 0];
      return switch (frame) {
        0 => const <int>[240, 200, 40, 255],
        1 => const <int>[40, 200, 240, 255],
        2 => const <int>[240, 80, 160, 255],
        _ => const <int>[120, 240, 80, 200],
      };
    });
    final atlas = TextAtlas(
      device: device,
      rasterizer: const _PixelFont(),
      pageSize: 512,
    );
    const style = TextNodeStyle(fontSize: 32.0);
    return GoldenStaged(
      nodes: <SceneNode>[
        _box(
          device,
          Vector3(10.0, 0.1, 10.0),
          Vector3(0.0, -0.05, 0.0),
          _grey(0.35),
        ),
        card(
          BillboardMode.screen,
          const LinearColor(0.9, 0.2, 0.1),
          Vector3(-1.8, 0.5, 0.0),
        ),
        card(
          BillboardMode.axial,
          const LinearColor(0.1, 0.7, 0.3),
          Vector3(0.0, 0.6, 0.0),
        ),
        card(
          BillboardMode.fixed,
          const LinearColor(0.2, 0.3, 0.9),
          Vector3(1.8, 0.5, 0.0),
        ),
        SpriteNode(
          device: device,
          texture: sheet,
          width: 0.7,
          height: 0.7,
          columns: 2,
          rows: 2,
          cutout: true,
        )..setPosition(-1.0, 1.55, -0.8),
        SpriteNode(
            device: device,
            texture: sheet,
            width: 0.7,
            height: 0.7,
            columns: 2,
            rows: 2,
          )
          ..frame = 3
          ..setPosition(1.0, 1.55, -0.8),
        TextNode(
          atlas: atlas,
          text: 'FLUTTER3D',
          style: style,
          size: 0.35,
          color: LinearColor.white,
        )..setPosition(0.0, 2.35, -0.8),
        TextNode(
          atlas: atlas,
          text: 'SALE 49',
          style: style,
          screenHeight: 22.0,
          color: const LinearColor(1.0, 0.85, 0.1),
        )..setPosition(-1.8, 1.1, 0.0),
        TextNode(
          atlas: atlas,
          text: 'AREA 3',
          style: style,
          size: 0.2,
          align: TextNodeAlign.start,
          verticalAnchor: 0.0,
          color: const LinearColor(0.4, 0.9, 1.0),
        )..setPosition(1.45, 1.0, 0.0),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.8, 1.7, 5.2), Vector3(0.0, 1.1, 0.0)),
    );
  }

  /// `point-cloud`: two clouds through the point pass — a shell of points
  /// sized in pixels and coloured by where they lie, and a helix sized in
  /// metres, whose near points stand larger than its far ones.
  static Future<GoldenStaged> pointCloud(GoldenStage stage) async {
    stage.sun.isVisible = false;
    const shellCount = 1200;
    final shell = Float32List(shellCount * 3);
    final shellColors = Uint8List(shellCount * 4);
    // A Fibonacci lattice, so the points are spread evenly with no seed.
    const golden = 2.399963229728653;
    for (var i = 0; i < shellCount; i++) {
      final y = 1.0 - 2.0 * (i + 0.5) / shellCount;
      final r = math.sqrt(1.0 - y * y);
      final a = golden * i;
      final x = math.cos(a) * r, z = math.sin(a) * r;
      shell
        ..[i * 3] = x - 0.9
        ..[i * 3 + 1] = y
        ..[i * 3 + 2] = z;
      shellColors
        ..[i * 4] = ((x * 0.5 + 0.5) * 255).round()
        ..[i * 4 + 1] = ((y * 0.5 + 0.5) * 255).round()
        ..[i * 4 + 2] = ((z * 0.5 + 0.5) * 255).round()
        ..[i * 4 + 3] = 255;
    }
    const helixCount = 160;
    final helix = Float32List(helixCount * 3);
    for (var i = 0; i < helixCount; i++) {
      final t = i / helixCount;
      final a = t * math.pi * 6.0;
      helix
        ..[i * 3] = 1.3 + math.cos(a) * 0.5
        ..[i * 3 + 1] = -1.0 + 2.0 * t
        ..[i * 3 + 2] = math.sin(a) * 0.5;
    }
    final dots = PointCloudNode(
      PointCloud(positions: shell, colors: shellColors),
      pointSize: 5.0,
    );
    final beads = PointCloudNode(
      PointCloud(positions: helix),
      pointSize: 0.06,
      sizing: PointSizing.scene,
      defaultColor: const <int>[255, 210, 90, 255],
    );
    stage.renderer.renderSteps
      ..addContributor(PointCloudContributor(dots))
      ..addContributor(PointCloudContributor(beads));
    return GoldenStaged(
      nodes: <SceneNode>[dots, beads],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.3, 0.9, 4.0), Vector3(0.2, 0.0, 0.0)),
    );
  }

  // ------------------------------------------------------------------- 5I

  /// `dof-hexagon`: a small box in focus a metre off, and a row of small
  /// bright balls eighteen metres behind it in front of a black wall, each
  /// spread by the lens into the six-bladed iris's hexagon.
  static Future<GoldenStaged> dofHexagon(GoldenStage stage) async {
    final device = stage.device;
    // The sun out and a light of the scene's own on the box, so the wall
    // stays black and every bright thing behind the focus is a ball.
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.05 * LightNode.legacyUnit;
    return GoldenStaged(
      nodes: <SceneNode>[
        _directional(Vector3(-0.4, -0.5, -1.0), intensity: 2.0),
        _box(
          device,
          Vector3(0.22, 0.22, 0.22),
          Vector3(0.0, -0.08, -1.0),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.7, 0.55, 0.35, 1.0),
            roughness: 0.5,
          ),
        ),
        for (var i = 0; i < 5; i++)
          _ball(
            device,
            Vector3(-4.0 + i * 2.0, 0.6 + (i.isEven ? 0.0 : 1.2), -18.0),
            RenderMaterial(
              baseColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
              emissive: switch (i % 3) {
                0 => const LinearColor(60.0, 50.0, 30.0),
                1 => const LinearColor(20.0, 40.0, 60.0),
                _ => const LinearColor(60.0, 25.0, 40.0),
              },
            ),
            radius: 0.15,
          ),
        _box(
          device,
          Vector3(60.0, 40.0, 1.0),
          Vector3(0.0, 0.0, -21.0),
          // Unlit, so no highlight of the box's light lands on it.
          RenderMaterial(
            lighting: LightingModel.unlit,
            baseColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
          ),
        ),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.2, 0.0), Vector3(0.0, 0.1, -10.0)),
    );
  }

  /// `dof-hexagon`'s settings: the lens focused on the box, wide open, with
  /// a six-bladed iris on a hundred-millimetre lens, which spreads the balls
  /// to the twenty-pixel bound.
  static RenderSettings dofHexagonSettings(RenderSettings settings) =>
      settings.copyWith(
        depthOfField: const DepthOfFieldSettings(
          enabled: true,
          focusDistance: 1.0,
          focalLength: 0.1,
          aperture: 1.0,
          samples: 64,
          maxRadius: 20.0,
          blades: 6,
        ),
      );

  /// `ssr-glossy`: two glowing blocks on a satin floor — roughness 0.45,
  /// rougher than the march reaches by default — reflected glossy and
  /// fading out with distance.
  static Future<GoldenStaged> ssrGlossy(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.25 * LightNode.legacyUnit;
    MeshNode block(Vector3 size, Vector3 at, LinearColor glow) => _box(
      device,
      size,
      at,
      RenderMaterial(
        baseColor: LinearColor.fromSrgb(0.02, 0.02, 0.02, 1.0),
        emissive: glow,
        roughness: 0.8,
      ),
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        _box(
          device,
          Vector3(8.0, 0.2, 14.0),
          Vector3(0.0, -0.1, -3.0),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.14, 0.14, 0.17, 1.0),
            roughness: 0.45,
            metallic: 0.1,
          ),
        ),
        block(
          Vector3(0.6, 1.4, 0.6),
          Vector3(-0.75, 0.7, 0.1),
          const LinearColor(1.0, 0.35, 0.08),
        ),
        block(
          Vector3(0.6, 0.8, 0.6),
          Vector3(0.8, 0.4, -0.35),
          const LinearColor(0.12, 0.55, 1.0),
        ),
        block(
          Vector3(0.6, 1.0, 0.6),
          Vector3(0.2, 0.5, -6.0),
          const LinearColor(0.6, 1.0, 0.2),
        ),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.6, 1.4, 4.0), Vector3(0.0, 0.3, -1.0)),
    );
  }

  /// `ssr-glossy`'s settings: the march reaching up to roughness 0.7 and
  /// fading between six and ten metres.
  static RenderSettings ssrGlossySettings(RenderSettings settings) =>
      settings.copyWith(
        reflections: const ReflectionSettings(
          enabled: true,
          steps: 40,
          stride: 0.12,
          thickness: 0.2,
          intensity: 0.9,
          glossyRoughness: 0.7,
          fadeStart: 6.0,
          fadeEnd: 10.0,
        ),
      );

  /// `ssr-long-half`'s settings: two hundred steps of five centimetres, the
  /// march at half the picture's size, on the satin floor.
  static RenderSettings ssrLongHalfSettings(RenderSettings settings) =>
      settings.copyWith(
        reflections: const ReflectionSettings(
          enabled: true,
          steps: 200,
          stride: 0.05,
          thickness: 0.12,
          intensity: 0.9,
          glossyRoughness: 0.7,
          resolutionScale: 0.5,
        ),
      );

  /// `ssr-hit-points`'s settings: the same march as [ssrGlossySettings], shown
  /// as where each hit was read from.
  static RenderSettings ssrHitPointsSettings(RenderSettings settings) =>
      ssrGlossySettings(settings).copyWith(
        reflections: ssrGlossySettings(
          settings,
        ).reflections.copyWith(debugView: ReflectionDebugView.hitPoint),
      );

  /// `smaa-low`: `smaa-teapot` at the low preset — a higher threshold and
  /// four pixels of search.
  static RenderSettings smaaLow(RenderSettings settings) => settings.copyWith(
    antiAlias: settings.antiAlias.copyWith(
      enabled: true,
      method: EdgeSmoothing.smaa,
      smaa: SmaaSettings.low,
    ),
  );

  // ------------------------------------------------------------- 4.8A (A1)

  /// `bloom-firefly`: specks of light two units square through a lens of a
  /// unit a pixel, laid at odd and even pixels across the frame, each
  /// glowing evenly through the Karis-weighted first step and their glow
  /// rolled off by `highlight`.
  static Future<GoldenStaged> bloomFirefly(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    final speck = DeviceMesh.upload(
      device,
      const PlaneShape(width: 2.0, depth: 2.0).build(),
    );
    return GoldenStaged(
      nodes: <SceneNode>[
        for (var i = 0; i < 12; i++)
          MeshNode(
              speck,
              RenderMaterial(
                baseColor: const LinearColor(0.0, 0.0, 0.0, 1.0),
                emissive: switch (i % 3) {
                  0 => const LinearColor(50.0, 50.0, 50.0),
                  1 => const LinearColor(60.0, 30.0, 10.0),
                  _ => const LinearColor(10.0, 30.0, 60.0),
                },
              ),
            )
            ..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0)
            // A pixel further along each, so the specks land on every way
            // a quad of four can be straddled. Whole pixels, so the specks
            // cover theirs entirely: a speck's multisampled edge is partly
            // covered, and the highlight's roll-off lifts a dim pixel almost
            // to a bright one's glow, which would make the picture a
            // measure of the multisampling rather than of the filter.
            ..setPosition(
              -165.0 + (i % 4) * 110.0 + i,
              -90.0 + (i ~/ 4) * 90.0 + i,
              0.0,
            ),
      ],
      everyFrame: (_, _) => stage.camera
        ..projection = const OrthographicProjection.pixelPerfect(
          pixelsPerUnit: 1.0,
          far: 10.0,
        )
        ..setPosition(0.0, 0.0, 5.0)
        ..lookAt(Vector3.zero()),
    );
  }

  /// `bloom-firefly`'s settings: a wide glow with the firefly filter on and
  /// its highlights compressed above four.
  static RenderSettings bloomFireflySettings(RenderSettings settings) =>
      settings.copyWith(
        bloom: settings.bloom.copyWith(
          intensity: 1.0,
          fireflySuppression: true,
          highlight: 4.0,
        ),
      );

  // ------------------------------------------------------------- 4.8A (A4)

  /// A square board, six units a side, of grey tiles with a red tile at
  /// each corner and a green one in the middle, seen straight on — the
  /// picture each orthographic fit is told apart by.
  static List<SceneNode> _board(GraphicsDevice device) {
    final tile = DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(0.75, 0.75, 0.1)).build(),
    );
    final nodes = <SceneNode>[];
    for (var y = 0; y < 6; y++) {
      for (var x = 0; x < 6; x++) {
        final corner = (x == 0 || x == 5) && (y == 0 || y == 5);
        final middle = (x == 2 || x == 3) && (y == 2 || y == 3);
        final grey = (x + y).isEven ? 0.55 : 0.35;
        nodes.add(
          MeshNode(
            tile,
            RenderMaterial(
              lighting: LightingModel.unlit,
              baseColor: corner
                  ? LinearColor.fromSrgb(0.9, 0.15, 0.1, 1.0)
                  : middle
                  ? LinearColor.fromSrgb(0.2, 0.75, 0.3, 1.0)
                  : LinearColor.fromSrgb(grey, grey, grey, 1.0),
            ),
          )..setPosition(x - 2.5, y - 2.5, 0.0),
        );
      }
    }
    return nodes;
  }

  static GoldenStaged _orthographic(GoldenStage stage, Projection lens) {
    stage.sun.isVisible = false;
    return GoldenStaged(
      nodes: _board(stage.device),
      everyFrame: (_, _) => stage.camera
        ..projection = lens
        ..setPosition(0.0, 0.0, 10.0)
        ..lookAt(Vector3.zero()),
    );
  }

  /// `orthographic-contain`: the whole six-unit board on a frame wider than
  /// it is tall — all four red corners in, the frame's sides left empty —
  /// zoomed out to four fifths and moved off centre.
  static Future<GoldenStaged> orthographicContain(GoldenStage stage) async =>
      _orthographic(
        stage,
        // Forty-eight pixels a unit once fitted and zoomed, so every tile's
        // edge lands on a whole pixel and the picture is the fit's alone.
        const OrthographicProjection.contain(
          width: 6.0,
          height: 6.0,
          far: 20.0,
          zoom: 0.8,
          offsetX: 0.5,
        ),
      );

  /// `orthographic-pixel-perfect`: forty pixels a unit, whatever the frame's
  /// size, so the board is two hundred and forty pixels square and its tiles
  /// land on whole pixels.
  static Future<GoldenStaged> orthographicPixelPerfect(
    GoldenStage stage,
  ) async => _orthographic(
    stage,
    const OrthographicProjection.pixelPerfect(pixelsPerUnit: 40.0, far: 20.0),
  );

  // ------------------------------------------------------------------- 5C

  /// Three spheres of [model], one for each of [parameters], in a row under
  /// a light from behind and to the left — the angle that tells the five
  /// lit models from the metal-rough one — and a weak fill from the front.
  static GoldenStaged _litRow(
    GoldenStage stage,
    LightingModel model,
    List<Map<String, List<double>>> parameters, {
    LinearColor? color,
    double roughness = 0.5,
    Map<String, TextureHandle> extraTextures = const <String, TextureHandle>{},
  }) {
    final device = stage.device;
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.05 * LightNode.legacyUnit;
    return GoldenStaged(
      nodes: <SceneNode>[
        for (final (i, values) in parameters.indexed)
          _ball(
            device,
            Vector3((i - (parameters.length - 1) / 2.0) * 1.2, 0.0, 0.0),
            RenderMaterial(
              lighting: model,
              baseColor: color ?? LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0),
              roughness: roughness,
              parameters: _parameters(values),
              extraTextures: extraTextures,
            ),
          ),
        _directional(Vector3(0.6, -0.3, 0.8), intensity: 2.5),
        _directional(Vector3(-0.3, -0.4, -1.0), intensity: 0.8),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 0.3, 4.2), Vector3.zero()),
    );
  }

  /// `subsurface-backlit`: thick, thin and red-scattering wax.
  static Future<GoldenStaged> subsurface(GoldenStage stage) async => _litRow(
    stage,
    LightingModel.subsurface,
    const <Map<String, List<double>>>[
      <String, List<double>>{
        'thickness': <double>[0.8],
      },
      <String, List<double>>{
        'thickness': <double>[0.15],
      },
      <String, List<double>>{
        'thickness': <double>[0.15],
        'subsurfaceColor': <double>[1.0, 0.25, 0.1],
      },
    ],
  );

  /// `cloth-velvet`: a red velvet, its sheen from the colour, then white,
  /// then wrapped past the terminator in a subsurface colour.
  static Future<GoldenStaged> cloth(GoldenStage stage) async => _litRow(
    stage,
    LightingModel.cloth,
    const <Map<String, List<double>>>[
      <String, List<double>>{},
      <String, List<double>>{
        'sheenFromAlbedo': <double>[0.0],
      },
      <String, List<double>>{
        'subsurfaceColor': <double>[0.5, 0.1, 0.2],
      },
    ],
    color: LinearColor.fromSrgb(0.55, 0.05, 0.1, 1.0),
    roughness: 0.6,
  );

  /// `hair-strands`: dark-brown strands along the sphere's tangent, with the
  /// two highlights shifted apart, together, and without the light through.
  static Future<GoldenStaged> hair(GoldenStage stage) async => _litRow(
    stage,
    LightingModel.hair,
    const <Map<String, List<double>>>[
      <String, List<double>>{},
      <String, List<double>>{
        'primaryShift': <double>[0.0],
        'secondaryShift': <double>[0.0],
      },
      <String, List<double>>{
        'transmission': <double>[0.0],
        'alongBitangent': <double>[1.0],
      },
    ],
    color: LinearColor.fromSrgb(0.35, 0.2, 0.1, 1.0),
    roughness: 0.35,
  );

  /// `terrain-layers`: a hill of rolling ground, painted grass where it is
  /// flat, rock where it is steep and snow above its height band, under a
  /// sun from the side.
  static Future<GoldenStaged> terrainLayers(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.2 * LightNode.legacyUnit;
    const n = 48;
    const size = 12.0;
    double heightAt(double x, double z) {
      final r = math.sqrt(x * x + z * z);
      return 4.5 * math.exp(-r * r / 4.0) +
          0.3 * math.sin(x * 1.3) * math.cos(z);
    }

    final vertices = <double>[];
    for (var j = 0; j <= n; j++) {
      for (var i = 0; i <= n; i++) {
        final x = (i / n - 0.5) * size, z = (j / n - 0.5) * size;
        const e = 0.01;
        final nx = heightAt(x - e, z) - heightAt(x + e, z);
        final nz = heightAt(x, z - e) - heightAt(x, z + e);
        final normal = Vector3(nx, 2.0 * e, nz)..normalize();
        vertices.addAll(<double>[
          x, heightAt(x, z), z, //
          normal.x, normal.y, normal.z,
          i / n, j / n,
          1, 0, 0, 1,
          1, 1, 1, 1,
        ]);
      }
    }
    final indices = <int>[
      for (var j = 0; j < n; j++)
        for (var i = 0; i < n; i++) ...<int>[
          j * (n + 1) + i,
          (j + 1) * (n + 1) + i,
          j * (n + 1) + i + 1,
          j * (n + 1) + i + 1,
          (j + 1) * (n + 1) + i,
          (j + 1) * (n + 1) + i + 1,
        ],
    ];
    return GoldenStaged(
      nodes: <SceneNode>[
        MeshNode(
          DeviceMesh.upload(
            device,
            MeshData(
              layout: VertexLayout.standard,
              vertices: Float32List.fromList(vertices),
              indices: Uint32List.fromList(indices),
            ),
          ),
          RenderMaterial(
            lighting: LightingModel.terrainLayers,
            parameters: _parameters(const <String, List<double>>{
              // Snow from three and a half metres, so the hill's crown wears
              // it and its steep flanks below are rock.
              'rule2': <double>[3.5, 1.0e6, 0.0, 0.5],
              'soften': <double>[0.4, 0.08, 0.0, 0.0],
            }),
          ),
        ),
        _directional(Vector3(-0.8, -0.6, -0.3), intensity: 0.7),
      ],
      everyFrame: (_, _) =>
          _look(stage.camera, Vector3(0.0, 6.0, 9.5), Vector3(0.0, 0.8, 0.0)),
    );
  }

  /// A patch of [count] blades in one mesh, each a tapering strip of two
  /// quads standing on its root at y nought, [height] tall, with v nought at
  /// the root and one at the tip, scattered by a fixed sequence.
  static MeshData _bladePatch({
    int count = 500,
    double extent = 3.0,
    double height = 0.6,
  }) {
    final vertices = <double>[];
    final indices = <int>[];
    var seed = 12345;
    double next() {
      // `seed * 1103515245` modulo 2^31, in pieces that stay under 2^53: in
      // a browser an int is a double, and the whole product rounded, so
      // the blades stood elsewhere there than on a native backend.
      const high = 1103515245 ~/ 65536, low = 1103515245 % 65536;
      seed = ((seed * high % 32768) * 65536 + seed * low + 12345) % 0x80000000;
      return seed / 0x7fffffff;
    }

    for (var b = 0; b < count; b++) {
      final x = (next() - 0.5) * extent * 2.0;
      final z = (next() - 0.5) * extent * 2.0;
      final turn = next() * math.pi;
      final h = height * (0.7 + 0.6 * next());
      final dx = math.cos(turn), dz = math.sin(turn);
      final base = vertices.length ~/ 16;
      for (var k = 0; k <= 2; k++) {
        final v = k / 2.0;
        final w = 0.05 * (1.0 - v * 0.85);
        for (final side in const <double>[-1.0, 1.0]) {
          vertices.addAll(<double>[
            x + dx * w * side, v * h, z + dz * w * side, //
            -dz, 0.0, dx,
            (side + 1.0) / 2.0, v,
            dx, 0.0, dz, 1.0,
            1, 1, 1, 1,
          ]);
        }
      }
      for (var k = 0; k < 2; k++) {
        final a = base + k * 2;
        indices.addAll(<int>[a, a + 1, a + 2, a + 1, a + 3, a + 2]);
      }
    }
    return MeshData(
      layout: VertexLayout.standard,
      vertices: Float32List.fromList(vertices),
      indices: Uint32List.fromList(indices),
    );
  }

  /// `grass-blades`: a patch of blades lit from behind, so the light comes
  /// through them, bent by a wind frozen at one time.
  static Future<GoldenStaged> grass(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.15 * LightNode.legacyUnit;
    final eye = Vector3(0.0, 1.2, 4.2);
    return GoldenStaged(
      nodes: <SceneNode>[
        _box(
          device,
          Vector3(8.0, 0.1, 8.0),
          Vector3(0.0, -0.05, 0.0),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.2, 0.17, 0.1, 1.0),
            roughness: 0.9,
          ),
        ),
        MeshNode(
          DeviceMesh.upload(device, _bladePatch()),
          RenderMaterial(
            lighting: LightingModel.grass,
            baseColor: LinearColor.fromSrgb(0.35, 0.6, 0.2, 1.0),
            roughness: 0.7,
            doubleSided: true,
            parameters: _parameters(<String, List<double>>{
              'bladeHeight': const <double>[0.8],
              'wind': const <double>[1.0, 0.3, 0.12, 1.5],
              'eye': <double>[eye.x, eye.y, eye.z],
              'time': const <double>[1.25],
            }),
          ),
        ),
        _directional(Vector3(0.3, -0.5, 1.0), intensity: 3.0),
      ],
      everyFrame: (_, _) => _look(stage.camera, eye, Vector3(0.0, 0.3, 0.0)),
    );
  }

  // ------------------------------------------------------------------- 5D

  /// `grass-field`: a `GrassField` streamed round the eye over a gentle
  /// rise, its kit's own blade drawn instanced through the grass stage —
  /// each chunk one batch, thinned by its distance — and lit from behind.
  ///
  /// The blades are the kit's (`grassBladeMesh`, widened so a blade is
  /// several pixels across rather than an edge) and stand where the
  /// ground's rules let them, so the picture is the field as a game gets it
  /// rather than a patch built for the frame: the rise's flanks are past the
  /// slope limit and bare, its crest and the flat round it grown over.
  static Future<GoldenStaged> grassField(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.15 * LightNode.legacyUnit;
    final eye = Vector3(0.0, 1.6, 6.0);
    double rise(double x, double z) =>
        2.2 * math.exp(-((x - 0.5) * (x - 0.5) + (z + 4.0) * (z + 4.0)) / 3.0);
    const n = 40;
    const size = 24.0;
    final vertices = <double>[];
    for (var j = 0; j <= n; j++) {
      for (var i = 0; i <= n; i++) {
        final x = (i / n - 0.5) * size, z = (j / n - 0.5) * size;
        const e = 0.01;
        final normal = Vector3(
          rise(x - e, z) - rise(x + e, z),
          2.0 * e,
          rise(x, z - e) - rise(x, z + e),
        )..normalize();
        vertices.addAll(<double>[
          x, rise(x, z), z, //
          normal.x, normal.y, normal.z,
          i / n, j / n,
          1, 0, 0, 1,
          1, 1, 1, 1,
        ]);
      }
    }
    final field = GrassField(
      ground: GrassGround(height: rise, maxSlope: 0.5),
      blade: DeviceMesh.upload(device, grassBladeMesh(width: 0.22)),
      material: RenderMaterial(
        lighting: LightingModel.grass,
        baseColor: LinearColor.fromSrgb(0.4, 0.65, 0.25, 1.0),
        roughness: 0.7,
        doubleSided: true,
        parameters: _parameters(<String, List<double>>{
          // The kit's blade is a metre tall before its instance scales it.
          'bladeHeight': const <double>[1.0],
          'wind': const <double>[1.0, 0.3, 0.1, 1.5],
          'eye': <double>[eye.x, eye.y, eye.z],
          'time': const <double>[1.25],
        }),
      ),
      settings: const GrassSettings(
        density: 14.0,
        chunkSize: 6.0,
        viewDistance: 18.0,
        fullDensityDistance: 6.0,
        chunksPerUpdate: 64,
      ),
      seed: 7,
    )..update(eye);
    return GoldenStaged(
      nodes: <SceneNode>[
        MeshNode(
          DeviceMesh.upload(
            device,
            MeshData(
              layout: VertexLayout.standard,
              vertices: Float32List.fromList(vertices),
              indices: Uint32List.fromList(<int>[
                for (var j = 0; j < n; j++)
                  for (var i = 0; i < n; i++) ...<int>[
                    j * (n + 1) + i,
                    (j + 1) * (n + 1) + i,
                    j * (n + 1) + i + 1,
                    j * (n + 1) + i + 1,
                    (j + 1) * (n + 1) + i,
                    (j + 1) * (n + 1) + i + 1,
                  ],
              ]),
            ),
          ),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.22, 0.18, 0.1, 1.0),
            roughness: 0.9,
          ),
        ),
        field.node,
        _directional(Vector3(0.3, -0.5, 1.0), intensity: 3.0),
      ],
      everyFrame: (_, _) => _look(stage.camera, eye, Vector3(0.0, 0.6, -2.0)),
    );
  }

  /// `ribbon-trail`: two trails laid along fixed paths — a spiral facing
  /// the eye and tapering, and a wave lying flat on the floor in a colour
  /// running from orange to blue — aged by the same steps every run.
  static Future<GoldenStaged> ribbonTrail(GoldenStage stage) async {
    final device = stage.device;
    stage.sun.isVisible = false;
    stage.scene.ambientIntensity = 0.3 * LightNode.legacyUnit;
    final eye = Vector3(0.0, 1.6, 4.4);
    final spiral = RibbonTrail(
      capacity: 96,
      lifetimeSeconds: 2.0,
      width: 0.18,
      spacing: 0.04,
      color: const LinearColor(1.0, 0.8, 0.3),
    );
    final wave = RibbonTrail(
      capacity: 96,
      lifetimeSeconds: 4.0,
      width: 0.3,
      spacing: 0.06,
      taper: false,
      normal: Vector3(0.0, 1.0, 0.0),
    );
    const steps = 90;
    for (var i = 0; i < steps; i++) {
      final t = i / steps;
      final a = t * math.pi * 4.0;
      spiral
        ..moveTo(
          Vector3(
            -0.9 + math.cos(a) * 0.6 * (1.0 - t * 0.5),
            0.4 + t * 1.4,
            math.sin(a) * 0.6 * (1.0 - t * 0.5),
          ),
        )
        ..update(1.0 / 60.0);
      wave
        ..moveTo(
          Vector3(
            0.2 + t * 2.0,
            0.02,
            -0.8 + math.sin(t * math.pi * 3.0) * 0.5,
          ),
          color: LinearColor(1.0 - t, 0.4, t),
        )
        ..update(1.0 / 60.0);
    }
    final spiralNode = RibbonTrailNode(device: device, trail: spiral)
      ..refresh(eye);
    final waveNode = RibbonTrailNode(device: device, trail: wave)..refresh(eye);
    return GoldenStaged(
      nodes: <SceneNode>[
        _box(
          device,
          Vector3(8.0, 0.1, 8.0),
          Vector3(0.0, -0.05, 0.0),
          _grey(0.3),
        ),
        spiralNode,
        waveNode,
      ],
      everyFrame: (_, _) => _look(stage.camera, eye, Vector3(0.0, 0.6, 0.0)),
    );
  }
}

/// A rasteriser that sets capitals, digits and the space from a five by
/// seven bitmap, each dot a square [TextNodeStyle.fontSize] / 8 pixels
/// across, so every backend reads the same coverage — a platform's text
/// engine would draw each in its own fonts, and the four sets would differ
/// in the glyphs rather than in the drawing.
final class _PixelFont extends TextRasterizer {
  const _PixelFont();

  static const Map<String, List<String>> _glyphs = <String, List<String>>{
    'A': <String>[
      '01110',
      '10001',
      '10001',
      '11111',
      '10001',
      '10001',
      '10001',
    ],
    'D': <String>[
      '11110',
      '10001',
      '10001',
      '10001',
      '10001',
      '10001',
      '11110',
    ],
    'E': <String>[
      '11111',
      '10000',
      '10000',
      '11110',
      '10000',
      '10000',
      '11111',
    ],
    'F': <String>[
      '11111',
      '10000',
      '10000',
      '11110',
      '10000',
      '10000',
      '10000',
    ],
    'L': <String>[
      '10000',
      '10000',
      '10000',
      '10000',
      '10000',
      '10000',
      '11111',
    ],
    'R': <String>[
      '11110',
      '10001',
      '10001',
      '11110',
      '10100',
      '10010',
      '10001',
    ],
    'S': <String>[
      '01111',
      '10000',
      '10000',
      '01110',
      '00001',
      '00001',
      '11110',
    ],
    'T': <String>[
      '11111',
      '00100',
      '00100',
      '00100',
      '00100',
      '00100',
      '00100',
    ],
    'U': <String>[
      '10001',
      '10001',
      '10001',
      '10001',
      '10001',
      '10001',
      '01110',
    ],
    '3': <String>[
      '11110',
      '00001',
      '00001',
      '01110',
      '00001',
      '00001',
      '11110',
    ],
    '4': <String>[
      '00010',
      '00110',
      '01010',
      '10010',
      '11111',
      '00010',
      '00010',
    ],
    '9': <String>[
      '01110',
      '10001',
      '10001',
      '01111',
      '00001',
      '00010',
      '01100',
    ],
  };

  @override
  RasterizedText rasterize(TextRasterRequest request) {
    final dot = math.max(1, request.style.fontSize ~/ 8);
    final chars = request.text.split('');
    final width = math.max(1, chars.length * 6 * dot);
    final height = 8 * dot;
    final coverage = Uint8List(width * height);
    for (final (i, char) in chars.indexed) {
      final rows = _glyphs[char];
      if (rows == null) continue;
      for (final (row, bits) in rows.indexed) {
        for (var column = 0; column < 5; column++) {
          if (bits[column] != '1') continue;
          for (var y = 0; y < dot; y++) {
            for (var x = 0; x < dot; x++) {
              final px = (i * 6 + column) * dot + x;
              final py = row * dot + y;
              coverage[py * width + px] = 255;
            }
          }
        }
      }
    }
    return RasterizedText(
      width: width,
      height: height,
      coverage: coverage,
      baseline: 7.0 * dot,
    );
  }
}
