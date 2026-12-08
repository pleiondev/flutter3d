// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Labels standing in the scene, a tree card that stays upright, and a
/// sprite sheet playing on a card: three things that turn to the eye.
///
/// Quoted by `text_and_billboards.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `text-and-billboards` page: three pillars named by labels, one of
/// them held at a size in pixels, a tree drawn on an upright card and a
/// pulsing marker from a sheet of four frames. Its check is that every card
/// turned to the camera the way its mode says, and that the label held in
/// pixels was scaled to the view.
final class TextAndBillboardsDemo extends ShowcaseDemo {
  /// How the tree's card turns: an index into [BillboardMode.values].
  int treeMode = 1;

  late final CameraNode _eye;
  late final TextAtlas _atlas;
  late final List<TextNode> _labels;
  late final SpriteNode _tree;
  late final SpriteNode _marker;
  double _time = 0.0;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 6.0
      ..yaw = 0.5
      ..pitch = 0.35;
  }

  @override
  Future<void> prepare(DemoContext context) async {
    // #region atlas
    // One atlas for every label: the platform's text engine sets each run,
    // and the atlas keeps it as a signed distance field on a shared page.
    _atlas = TextAtlas(
      device: context.device,
      rasterizer: const FlutterTextRasterizer(),
    );
    // #endregion atlas
    // #region labels
    const TextNodeStyle style = TextNodeStyle(fontSize: 48.0);
    _labels = <TextNode>[
      await TextNode.load(atlas: _atlas, text: 'Pump', style: style),
      await TextNode.load(atlas: _atlas, text: 'Valve', style: style),
      // Twenty-four pixels to the em at any distance: a label that reads
      // the same across the room as at arm's length.
      await TextNode.load(
        atlas: _atlas,
        text: 'Tank',
        style: style,
        screenHeight: 24.0,
        color: LinearColor.fromSrgb(1.0, 0.85, 0.3, 1.0),
      ),
    ];
    // #endregion labels
  }

  @override
  Scene build(DemoContext context) {
    _eye = context.camera;
    final GraphicsDevice device = context.device;
    final DeviceMesh pillar = DeviceMesh.upload(
      device,
      CuboidShape(size: Vector3(0.4, 1.0, 0.4)).build(),
    );
    final RenderMaterial stone = RenderMaterial(
      name: 'stone',
      baseColor: LinearColor.fromSrgb(0.5, 0.52, 0.55, 1.0),
      roughness: 0.8,
    );
    final Scene scene = Scene()
      ..ambientIntensity = 0.3 * LightNode.legacyUnit
      ..add(
        MeshNode(
          DeviceMesh.upload(
            device,
            const PlaneShape(width: 8.0, depth: 8.0).build(),
          ),
          RenderMaterial(
            name: 'ground',
            baseColor: LinearColor.fromSrgb(0.3, 0.36, 0.28, 1.0),
            roughness: 0.95,
          ),
          name: 'ground',
        ),
      )
      ..add(
        LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.4, -1.0, -0.3)),
      );
    for (var i = 0; i < _labels.length; i++) {
      final double x = (i - 1) * 1.6;
      scene
        ..add(MeshNode(pillar, stone, name: 'pillar')..setPosition(x, 0.5, 0))
        ..add(_labels[i]..setPosition(x, 1.35, 0.0));
    }
    // #region tree
    _tree = SpriteNode(
      device: device,
      texture: _treeTexture(device),
      width: 1.2,
      height: 1.8,
      // The card's foot, not its middle, stands on the node.
      anchor: Vector2(0.5, 0.0),
      cutout: true,
      mode: BillboardMode.values[treeMode],
      name: 'tree',
    )..setPosition(-1.2, 0.0, -1.6);
    // #endregion tree
    // #region sheet
    _marker = SpriteNode(
      device: device,
      texture: _pulseSheet(device),
      width: 0.6,
      height: 0.6,
      columns: 4,
      name: 'marker',
    )..setPosition(1.4, 0.9, 1.2);
    // #endregion sheet
    return scene
      ..add(_tree)
      ..add(_marker);
  }

  @override
  void update(DemoContext context, double dt) {
    _time += dt;
    _tree.mode = BillboardMode.values[treeMode];
    // #region frames
    // Eight frames a second; `frame` rewrites the card's four texture
    // coordinates and wraps round the sheet.
    _marker.frame = (_time * 8).floor();
    // #endregion frames
  }

  /// A dark green tree on a transparent card, 32 by 48 texels.
  static TextureHandle _treeTexture(GraphicsDevice device) {
    const int w = 32, h = 48;
    final Uint8List pixels = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        // Row 0 is the top of the card.
        final double up = 1.0 - y / (h - 1);
        final double dx = (x - (w - 1) / 2).abs() / (w / 2);
        final bool crown = up > 0.2 && dx < (1.0 - up) * 1.1;
        final bool trunk = up <= 0.2 && dx < 0.15;
        if (!crown && !trunk) continue;
        final int at = (y * w + x) * 4;
        pixels
          ..[at] = trunk ? 90 : 30
          ..[at + 1] = trunk ? 60 : 110
          ..[at + 2] = trunk ? 30 : 40
          ..[at + 3] = 255;
      }
    }
    return device.createTextureFromPixels(
      width: w,
      height: h,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(pixels),
    );
  }

  /// Four frames side by side, 16 texels square each: a ring that grows and
  /// fades.
  static TextureHandle _pulseSheet(GraphicsDevice device) {
    const int side = 16, frames = 4;
    final Uint8List pixels = Uint8List(side * frames * side * 4);
    for (var f = 0; f < frames; f++) {
      final double radius = 2.5 + f * 1.6;
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          final double r = math.sqrt(
            math.pow(x - 7.5, 2) + math.pow(y - 7.5, 2),
          );
          final double ring = 1.0 - ((r - radius).abs() / 1.5).clamp(0.0, 1.0);
          final int at = (y * side * frames + f * side + x) * 4;
          pixels
            ..[at] = 255
            ..[at + 1] = 120
            ..[at + 2] = 40
            ..[at + 3] = (ring * 255 * (1.0 - f * 0.2)).round();
        }
      }
    }
    return device.createTextureFromPixels(
      width: side * frames,
      height: side,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(pixels),
    );
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Tree card turns',
      options: <String>[for (final m in BillboardMode.values) m.name],
      index: () => treeMode,
      onChanged: (int index) => treeMode = index,
    ),
  ];

  @override
  void dispose() {
    for (final TextNode label in _labels) {
      label.dispose();
    }
  }

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) {
      throw StateError('nothing was drawn');
    }
    // #region check
    if (scene.billboards.length != _labels.length + 2) {
      throw StateError('the scene lists ${scene.billboards.length} cards');
    }
    // A screen card turns as the camera does; an upright one keeps its up.
    final Quaternion eye = _eye.readRotation();
    final Quaternion pump = _labels.first.readRotation();
    final double same =
        pump.x * eye.x + pump.y * eye.y + pump.z * eye.z + pump.w * eye.w;
    if ((same.abs() - 1.0).abs() > 1e-4) {
      throw StateError('the Pump label does not face the screen');
    }
    if (_tree.mode == BillboardMode.axial) {
      final Vector3 up = _tree.readRotation().rotated(Vector3(0, 1, 0));
      if ((up.y - 1.0).abs() > 1e-4) {
        throw StateError('the upright tree card leans: up is $up');
      }
    }
    // The label held at 24 pixels to the em was scaled to this view.
    if ((_labels.last.readScale().y - 1.0).abs() < 1e-3) {
      throw StateError('the Tank label kept its size in metres');
    }
    // #endregion check
  }
}
