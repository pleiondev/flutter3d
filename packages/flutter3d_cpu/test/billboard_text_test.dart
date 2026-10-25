/// Cards that turn to the eye, sprites on them, and text drawn from a
/// distance field: `BillboardNode`, `SpriteNode`, `TextNode`, `TextAtlas`.
///
///     dart test test/billboard_text_test.dart
///
/// Drawn on the software device, which draws them through the same unlit
/// stage and alpha cut every backend has — the nodes need no stage of their
/// own, so what draws here draws on the other three.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 64;

final class _SceneProbe extends RenderNode {
  _SceneProbe(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'scene probe';

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    final scene = frame.resources.texture(FrameResourceIds.hdrColor);
    last = _device.readHdrPixels(scene);
    frame.resources.provide(FrameResourceIds.hdrColor, scene);
  }
}

final class _Stage {
  _Stage({Vector3? eye}) {
    device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    camera = CameraNode()
      ..setPositionFrom(eye ?? Vector3(0.0, 0.0, 5.0))
      ..lookAt(Vector3.zero());
    scene = Scene()..add(camera);
    probe = _SceneProbe(device);
    renderer = Renderer.create(device: device)..renderSteps.addNode(probe);
  }

  late final CpuDevice device;
  late final CameraNode camera;
  late final Scene scene;
  late final _SceneProbe probe;
  late final Renderer renderer;

  Float32List draw() {
    renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: const RenderSettings(
        bloom: BloomSettings(enabled: false),
        tonemap: false,
      ),
    );
    return probe.last!;
  }

  TextureHandle texture(int width, int height, List<int> rgba) =>
      device.createTextureFromPixels(
        width: width,
        height: height,
        format: TextureFormat.r8g8b8a8UNormInt,
        pixels: ByteData.sublistView(Uint8List.fromList(rgba)),
      );
}

Vector4 _at(Float32List frame, int x, int y) {
  final i = (y * _size + x) * 4;
  return Vector4(frame[i], frame[i + 1], frame[i + 2], frame[i + 3]);
}

/// Rows of the frame [frame] holds some red in.
int _redRows(Float32List frame) {
  var rows = 0;
  for (var y = 0; y < _size; y++) {
    for (var x = 0; x < _size; x++) {
      if (_at(frame, x, y).x > 0.5) {
        rows++;
        break;
      }
    }
  }
  return rows;
}

/// A solid card of [color], one metre square.
BillboardNode _card(
  GraphicsDevice device, {
  BillboardMode mode = BillboardMode.screen,
  double? screenHeight,
  LinearColor color = const LinearColor(1, 0, 0),
}) => BillboardNode(
  DeviceMesh.upload(device, billboardQuad()),
  RenderMaterial(lighting: LightingModel.unlit, baseColor: color),
  mode: mode,
  screenHeight: screenHeight,
);

/// A card that keeps every view it is turned to, as a subclass that adds
/// its own turn would read it.
final class _ToldCard extends BillboardNode {
  _ToldCard(GraphicsDevice device)
    : super(
        DeviceMesh.upload(device, billboardQuad()),
        RenderMaterial(
          lighting: LightingModel.unlit,
          baseColor: const LinearColor(1, 0, 0),
        ),
      );

  final List<BillboardView> told = <BillboardView>[];

  @override
  void faceView(BillboardView view) {
    told.add(view);
    super.faceView(view);
  }
}

/// The card's front, +Z, in the world.
Vector3 _facing(SceneNode node) {
  final m = node.sceneMatrix;
  return Vector3(m.entry(0, 2), m.entry(1, 2), m.entry(2, 2))..normalize();
}

/// Draws every character as a block [advance] pixels wide and [em] tall, in
/// visual order — reversed for right to left, as a real engine paints it —
/// with a gap a pixel wide where the character is a space.
final class _BlockRasterizer extends TextRasterizer {
  final List<(String, TextDirection3D)> calls = <(String, TextDirection3D)>[];

  @override
  RasterizedText rasterize(TextRasterRequest request) {
    final TextRasterRequest(:text, :style, :direction) = request;
    calls.add((text, direction));
    final em = style.fontSize.round();
    final advance = em ~/ 2;
    final chars = direction == TextDirection3D.rtl
        ? text.runes.toList().reversed.toList()
        : text.runes.toList();
    final width = math.max(1, chars.length * advance);
    final coverage = Uint8List(width * em);
    for (var i = 0; i < chars.length; i++) {
      if (chars[i] == 0x20) continue;
      for (var y = em ~/ 5; y < em - em ~/ 5; y++) {
        for (var x = i * advance + 1; x < (i + 1) * advance - 1; x++) {
          coverage[y * width + x] = 255;
        }
      }
    }
    return RasterizedText(
      width: width,
      height: em,
      coverage: coverage,
      baseline: em * 0.8,
    );
  }
}

/// [_BlockRasterizer], answering a turn later, as Flutter's text engine
/// does once its pixels are read back.
final class _LaterRasterizer extends TextRasterizer {
  final _BlockRasterizer _now = _BlockRasterizer();

  @override
  Future<RasterizedText> rasterize(TextRasterRequest request) =>
      Future<RasterizedText>(() => _now.rasterize(request));
}

void main() {
  group('BillboardNode', () {
    test('a card turns to face the camera, under a turned parent too', () {
      // Mutation: skip the parent's rotation — the child faces the camera
      // turned by its parent's quarter turn, sideways.
      final it = _Stage(eye: Vector3(5.0, 0.0, 0.0));
      final parent = SceneNode()
        ..setRotation(Quaternion.axisAngle(Vector3(0, 1, 0), math.pi / 2));
      final card = _card(it.device);
      parent.add(card);
      it.scene.add(parent);
      final frame = it.draw();
      expect(_facing(card).x, closeTo(1.0, 1e-5));
      expect(_at(frame, _size ~/ 2, _size ~/ 2).x, greaterThan(0.5));
    });

    test('an axial card stays upright when looked down on', () {
      final it = _Stage(eye: Vector3(0.0, 4.0, 3.0));
      final card = _card(it.device, mode: BillboardMode.axial);
      it.scene.add(card);
      it.draw();
      final front = _facing(card);
      expect(front.y, closeTo(0.0, 1e-6));
      expect(front.z, closeTo(1.0, 1e-5));
      final screen = _card(it.device)..setPosition(0.0, 0.0, 0.0);
      it.scene.add(screen);
      it.draw();
      expect(_facing(screen).y, greaterThan(0.5));
    });

    test('a card of its own is told the view it is turned to', () {
      // Mutation: face the cards with anything but the view's camera and
      // pixels, and the override sees another camera or size.
      final it = _Stage(eye: Vector3(5.0, 0.0, 0.0));
      final card = _ToldCard(it.device);
      it.scene.add(card);
      it.draw();
      final told = card.told.single;
      expect(told.camera, same(it.camera));
      expect(told.viewportWidth, _size.toDouble());
      expect(told.viewportHeight, _size.toDouble());
      expect(_facing(card).x, closeTo(1.0, 1e-5), reason: 'still turned');
    });

    test('a fixed card is left as its node placed it', () {
      final it = _Stage(eye: Vector3(5.0, 0.0, 0.0));
      final card = _card(it.device, mode: BillboardMode.fixed);
      it.scene.add(card);
      it.draw();
      expect(_facing(card).z, closeTo(1.0, 1e-6));
    });

    test('screenHeight keeps the card the same height on screen', () {
      // Sixteen pixels to its metre near and far. Mutation: scale by depth
      // alone without the lens — the far card is a different size.
      int rowsAt(double z) {
        final it = _Stage();
        it.scene.add(
          _card(it.device, screenHeight: 16.0)..setPosition(0, 0, z),
        );
        return _redRows(it.draw());
      }

      final near = rowsAt(0.0), far = rowsAt(-20.0);
      expect(near, inInclusiveRange(15, 17));
      expect(far, inInclusiveRange(15, 17));
    });

    test('screenHeight follows an orthographic lens', () {
      final it = _Stage();
      it.camera.projection = const OrthographicProjection(height: 8, far: 100);
      it.scene.add(_card(it.device, screenHeight: 20.0));
      expect(_redRows(it.draw()), inInclusiveRange(19, 21));
    });

    test('a ray meets the card where it was turned to', () {
      final it = _Stage(eye: Vector3(5.0, 0.0, 0.0));
      final card = _card(it.device);
      it.scene.add(card);
      it.draw();
      final hit = (Raycaster()..setFromNdc(it.camera, 0.0, 0.0, aspect: 1.0))
          .intersectScene(it.scene);
      expect(hit?.node, same(card));
      expect(hit!.point.x, closeTo(0.0, 1e-4));
    });

    test('the scene lists its cards while they are attached', () {
      final it = _Stage();
      final card = _card(it.device);
      it.scene.add(card);
      expect(it.scene.billboards, <BillboardNode>[card]);
      expect(it.scene.meshes, contains(card));
      it.scene.remove(card);
      expect(it.scene.billboards, isEmpty);
    });
  });

  group('SpriteNode', () {
    test(
      'draws its frame of the sheet, blended, and changes frame in place',
      () {
        // A sheet of two frames, red then green. Mutation: read frames down
        // the sheet instead of across — frame one is off the sheet.
        final it = _Stage();
        final sheet = it.texture(2, 1, <int>[255, 0, 0, 255, 0, 255, 0, 255]);
        final sprite = SpriteNode(
          device: it.device,
          texture: sheet,
          width: 2.0,
          height: 2.0,
          columns: 2,
        );
        it.scene.add(sprite);
        final first = _at(it.draw(), _size ~/ 2, _size ~/ 2);
        expect(first.x, greaterThan(0.5));
        expect(first.y, lessThan(0.1));
        sprite.frame = 1;
        final second = _at(it.draw(), _size ~/ 2, _size ~/ 2);
        expect(second.y, greaterThan(0.5));
        expect(second.x, lessThan(0.1));
        sprite.frame = 3;
        expect(sprite.frame, 1);
        expect(sprite.material.alphaMode, MaterialAlphaMode.blend);
        expect(sprite.castsShadow, isFalse);
      },
    );
  });

  group('text', () {
    test('the first strong letter decides the direction', () {
      expect(paragraphDirection('Hello'), TextDirection3D.ltr);
      expect(paragraphDirection('שלום'), TextDirection3D.rtl);
      expect(paragraphDirection('42 مرحبا'), TextDirection3D.rtl);
      expect(paragraphDirection('(Привет)'), TextDirection3D.ltr);
      expect(paragraphDirection('3.14'), TextDirection3D.ltr);
      expect(TextDirection3D.ltr.resolve('שלום'), TextDirection3D.ltr);
    });

    test('a distance field is half on the edge and runs to the spread', () {
      // A block of ink eight wide in a row of twenty-four.
      final coverage = Uint8List(24 * 3);
      for (var y = 0; y < 3; y++) {
        for (var x = 8; x < 16; x++) {
          coverage[y * 24 + x] = 255;
        }
      }
      final field = signedDistanceField(coverage, 24, 3, spread: 4);
      const w = 24 + 8;
      int at(int x) => field[(1 + 4) * w + x + 4];
      expect(at(12), 191); // two pixels in (the rows above and below): ¾
      expect(at(0), 0); // beyond the spread outside
      expect(at(8), inInclusiveRange(128, 160)); // first inked pixel
      expect(at(7), inInclusiveRange(96, 128)); // last clear pixel
      expect(at(7) < at(8), isTrue);
    });

    test('labels share entries and pages, and a let-go page starts over', () {
      final it = _Stage();
      final raster = _BlockRasterizer();
      final atlas = TextAtlas(
        device: it.device,
        rasterizer: raster,
        pageSize: 128,
      );
      final a = atlas.acquire('ab', const TextNodeStyle(fontSize: 16));
      final b = atlas.acquire('ab', const TextNodeStyle(fontSize: 16));
      expect(identical(a, b), isTrue);
      expect(raster.calls, hasLength(1));
      final c = atlas.acquire('cd', const TextNodeStyle(fontSize: 16));
      expect(c.texture, same(a.texture));
      expect(c.x, greaterThanOrEqualTo(a.x + a.width));
      atlas
        ..release(a)
        ..release(b)
        ..release(c);
      expect(atlas.entryCount, 0);
      final d = atlas.acquire('ef', const TextNodeStyle(fontSize: 16));
      expect((d.x, d.y), (0, 0));
      expect(atlas.pageCount, 1);
      expect(
        () => atlas.acquire('x' * 40, const TextNodeStyle(fontSize: 16)),
        throwsArgumentError,
      );
    });

    test('a label draws, cut crisp at the field\'s middle', () {
      // Magnified well past its raster, the edge stays a cut: every pixel is
      // the text's colour or the background's, nothing between. Mutation:
      // draw the field blended instead of cut — the edge goes soft.
      final it = _Stage();
      final atlas = TextAtlas(
        device: it.device,
        rasterizer: _BlockRasterizer(),
      );
      final label = TextNode(
        atlas: atlas,
        text: 'II',
        style: const TextNodeStyle(fontSize: 16),
        color: const LinearColor(1, 0, 0),
        size: 2.0,
      );
      it.scene.add(label);
      final frame = it.draw();
      var red = 0, between = 0;
      for (var p = 0; p < _size * _size; p++) {
        final r = frame[p * 4];
        if (r > 0.99) {
          red++;
        } else if (r > 0.01) {
          between++;
        }
      }
      expect(red, greaterThan(100));
      expect(between, 0);
      expect(label.clippable, isFalse);
      expect(label.direction, TextDirection3D.ltr);
    });

    test('right to left: laid out from the right, started at the right', () {
      // Mutation: hand the rasteriser `auto` rather than the resolved
      // direction — it lays the Hebrew out left to right; anchor `start` at
      // the left edge — the card sits to the right of its node.
      final it = _Stage();
      final raster = _BlockRasterizer();
      final atlas = TextAtlas(device: it.device, rasterizer: raster);
      final hebrew = TextNode(
        atlas: atlas,
        text: 'שלום',
        style: const TextNodeStyle(fontSize: 16),
        align: TextNodeAlign.start,
      );
      expect(raster.calls.last, ('שלום', TextDirection3D.rtl));
      expect(hebrew.direction, TextDirection3D.rtl);
      final rtlBounds = hebrew.localBounds;
      expect(rtlBounds.max.x, closeTo(0.0, 1e-6));
      expect(rtlBounds.min.x, lessThan(0.0));

      final latin = TextNode(
        atlas: atlas,
        text: 'abcd',
        style: const TextNodeStyle(fontSize: 16),
        align: TextNodeAlign.start,
      );
      expect(latin.localBounds.min.x, closeTo(0.0, 1e-6));
      expect(latin.localBounds.max.x, greaterThan(0.0));
    });

    test('changing the text rewrites the card and lets the old entry go', () {
      final it = _Stage();
      final atlas = TextAtlas(
        device: it.device,
        rasterizer: _BlockRasterizer(),
      );
      final label = TextNode(
        atlas: atlas,
        text: '1 m',
        style: const TextNodeStyle(fontSize: 16),
      );
      final narrow = label.emSize.x;
      label.text = '12.5 m';
      expect(label.text, '12.5 m');
      expect(label.emSize.x, greaterThan(narrow));
      expect(
        label.localBounds.max.x - label.localBounds.min.x,
        closeTo(label.emSize.x * label.size, 1e-5),
      );
      expect(atlas.entryCount, 1);
      label.dispose();
      expect(atlas.entryCount, 0);
    });

    test(
      'a rasteriser that answers later fills the atlas through load',
      () async {
        // Mutation: let acquire take a future as if it were the raster — it
        // throws a type error instead of saying which call to use.
        final it = _Stage();
        final atlas = TextAtlas(
          device: it.device,
          rasterizer: _LaterRasterizer(),
        );
        expect(
          () => atlas.acquire('now', const TextNodeStyle(fontSize: 16)),
          throwsStateError,
        );
        final label = await TextNode.load(
          atlas: atlas,
          text: 'later',
          style: const TextNodeStyle(fontSize: 16),
          color: const LinearColor(1, 0, 0),
          size: 1.0,
        );
        it.scene.add(label);
        expect(_redRows(it.draw()), greaterThan(0));
        final narrow = label.emSize.x;
        await label.setText('later still');
        expect(label.text, 'later still');
        expect(label.emSize.x, greaterThan(narrow));
        expect(atlas.entryCount, 1);
      },
    );

    test('screenHeight sizes a label in pixels to the em', () {
      final it = _Stage();
      final atlas = TextAtlas(
        device: it.device,
        rasterizer: _BlockRasterizer(),
      );
      final label = TextNode(
        atlas: atlas,
        text: 'I',
        style: const TextNodeStyle(fontSize: 16),
        color: const LinearColor(1, 0, 0),
        screenHeight: 20.0,
      )..setPosition(0, 0, -30);
      it.scene.add(label);
      // The block is three fifths of an em tall: twelve of twenty pixels.
      expect(_redRows(it.draw()), inInclusiveRange(11, 13));
    });
  });
}
